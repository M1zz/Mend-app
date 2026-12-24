import Foundation

// Pure, Foundation-only logic. No SwiftData / SwiftUI here so it can be unit-tested in isolation.

// MARK: - Temperature

enum TemperatureUnit: String, CaseIterable, Codable, Identifiable, Sendable {
    case celsius, fahrenheit

    var id: String { rawValue }
    var symbol: String { self == .celsius ? "°C" : "°F" }

    func fromCelsius(_ c: Double) -> Double { self == .celsius ? c : c * 9 / 5 + 32 }
    func toCelsius(_ v: Double) -> Double { self == .celsius ? v : (v - 32) * 5 / 9 }

    /// e.g. "38.4°C"
    func format(celsius c: Double) -> String {
        String(format: "%.1f%@", fromCelsius(c), symbol)
    }

    /// Values offered by pickers, in this unit.
    var pickerValues: [Double] {
        let (lo, hi, step): (Double, Double, Double) = self == .celsius ? (34.0, 42.5, 0.1) : (93.0, 108.5, 0.1)
        let count = Int(((hi - lo) / step).rounded())
        return (0...count).map { (lo * 10 + Double($0)).rounded() / 10 }
    }

    static var localeDefault: TemperatureUnit {
        Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    }
}

// MARK: - Log points (plain value mirror of Entry)

struct LogPoint: Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case temperature, symptom, medication, note }

    var date: Date
    var kind: Kind
    var temperatureC: Double? = nil
    var symptomName: String? = nil
    var severity: Int? = nil
    var medicationName: String? = nil
    var minIntervalHours: Double? = nil
    var isFeverReducer: Bool = false
}

// MARK: - Fever-free ("back to daycare") timer

/// User-configurable rule. Defaults are common daycare/school policies; the UI tells users to check their own institution's rule.
struct FeverFreeRule: Equatable, Sendable {
    var thresholdC: Double = 38.0
    var requiredHours: Double = 24
}

enum FeverFreeStatus: Equatable, Sendable {
    /// No reading at/above the threshold in this episode.
    case noFeverRecorded
    /// The latest temperature reading is at/above the threshold.
    case febrile(lastReadingAt: Date)
    /// No fever and no fever reducer since `since`; the required window ends at `readyAt`.
    case counting(since: Date, readyAt: Date)
    /// Required window has elapsed.
    case met(since: Date)
}

enum FeverFreeCalculator {
    static func status(points: [LogPoint], rule: FeverFreeRule, now: Date) -> FeverFreeStatus {
        let temps = points.filter { $0.kind == .temperature && $0.temperatureC != nil && $0.date <= now }
        let fevers = temps.filter { $0.temperatureC! >= rule.thresholdC }
        guard let lastFever = fevers.map(\.date).max() else { return .noFeverRecorded }

        if let latest = temps.max(by: { $0.date < $1.date }), latest.temperatureC! >= rule.thresholdC {
            return .febrile(lastReadingAt: latest.date)
        }

        let lastReducer = points
            .filter { $0.kind == .medication && $0.isFeverReducer && $0.date <= now }
            .map(\.date).max()
        let since = max(lastFever, lastReducer ?? .distantPast)
        let readyAt = since.addingTimeInterval(rule.requiredHours * 3600)
        return now >= readyAt ? .met(since: since) : .counting(since: since, readyAt: readyAt)
    }
}

// MARK: - Dose timing (never computes amounts)

struct DoseStatus: Equatable, Identifiable, Sendable {
    var id: String { key }
    var key: String
    var medicationName: String
    var lastDoseAt: Date
    /// nil when the user did not set a minimum interval.
    var nextAllowedAt: Date?
    var dosesInLast24h: Int

    func isWaiting(now: Date) -> Bool {
        guard let nextAllowedAt else { return false }
        return now < nextAllowedAt
    }
}

enum DoseScheduler {
    static func normalizedKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func statuses(points: [LogPoint], now: Date) -> [DoseStatus] {
        let meds = points.filter {
            $0.kind == .medication && !($0.medicationName ?? "").trimmingCharacters(in: .whitespaces).isEmpty && $0.date <= now
        }
        let grouped = Dictionary(grouping: meds) { normalizedKey($0.medicationName!) }
        return grouped.compactMap { key, doses -> DoseStatus? in
            guard let last = doses.max(by: { $0.date < $1.date }) else { return nil }
            var next: Date? = nil
            if let h = last.minIntervalHours, h > 0 { next = last.date.addingTimeInterval(h * 3600) }
            let dayAgo = now.addingTimeInterval(-24 * 3600)
            let count = doses.filter { $0.date > dayAgo }.count
            return DoseStatus(key: key, medicationName: last.medicationName!, lastDoseAt: last.date,
                              nextAllowedAt: next, dosesInLast24h: count)
        }
        .sorted { $0.lastDoseAt > $1.lastDoseAt }
    }
}

// MARK: - Episode & year statistics

struct SymptomCount: Equatable, Sendable {
    var name: String
    var count: Int
}

enum StatsCalculator {
    /// Inclusive number of calendar days an episode touches.
    static func durationDays(start: Date, end: Date?, now: Date, calendar: Calendar = .current) -> Int {
        let s = calendar.startOfDay(for: start)
        let e = calendar.startOfDay(for: end ?? now)
        let days = calendar.dateComponents([.day], from: s, to: e).day ?? 0
        return max(1, days + 1)
    }

    static func peakTemperatureC(_ points: [LogPoint]) -> Double? {
        points.compactMap { $0.kind == .temperature ? $0.temperatureC : nil }.max()
    }

    static func topSymptoms(_ points: [LogPoint], limit: Int = 5) -> [SymptomCount] {
        let names = points.compactMap { $0.kind == .symptom ? $0.symptomName : nil }
        let counts = Dictionary(grouping: names, by: { $0 }).map { SymptomCount(name: $0.key, count: $0.value.count) }
        return Array(counts.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }.prefix(limit))
    }

    /// Start-of-day dates covered by any of the intervals (end nil = ongoing until `now`).
    static func sickDays(episodes: [(start: Date, end: Date?)], now: Date, calendar: Calendar = .current) -> Set<Date> {
        var days = Set<Date>()
        for ep in episodes {
            var day = calendar.startOfDay(for: ep.start)
            let last = calendar.startOfDay(for: ep.end ?? now)
            while day <= last {
                days.insert(day)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return days
    }

    struct YearStats: Equatable, Sendable {
        var episodeCount: Int
        var sickDayCount: Int
        var averageDurationDays: Double?
    }

    /// Stats over the trailing 365 days.
    static func yearStats(episodes: [(start: Date, end: Date?)], now: Date, calendar: Calendar = .current) -> YearStats {
        let from = calendar.date(byAdding: .day, value: -365, to: now) ?? now
        let recent = episodes.filter { ($0.end ?? now) >= from && $0.start <= now }
        let durations = recent.map { durationDays(start: $0.start, end: $0.end, now: now, calendar: calendar) }
        let days = sickDays(episodes: recent, now: now, calendar: calendar).filter { $0 >= calendar.startOfDay(for: from) }
        return YearStats(
            episodeCount: recent.count,
            sickDayCount: days.count,
            averageDurationDays: durations.isEmpty ? nil : Double(durations.reduce(0, +)) / Double(durations.count)
        )
    }
}

// MARK: - Household outbreaks ("who got it first")

struct OutbreakItem: Equatable, Sendable {
    var episodeID: UUID
    var personID: UUID
    var start: Date
    var end: Date?
}

enum OutbreakDetector {
    /// Groups episodes of different people whose start falls within `gapDays` of the running cluster's end.
    /// Returns only clusters involving at least two people, newest first, each sorted by start.
    static func clusters(_ items: [OutbreakItem], gapDays: Int = 3, now: Date, calendar: Calendar = .current) -> [[OutbreakItem]] {
        let sorted = items.sorted { $0.start < $1.start }
        var result: [[OutbreakItem]] = []
        var current: [OutbreakItem] = []
        var currentEnd: Date = .distantPast

        for item in sorted {
            let limit = calendar.date(byAdding: .day, value: gapDays, to: currentEnd) ?? currentEnd
            if !current.isEmpty && item.start <= limit {
                current.append(item)
            } else {
                if !current.isEmpty { result.append(current) }
                current = [item]
                currentEnd = .distantPast
            }
            currentEnd = max(currentEnd, item.end ?? now)
        }
        if !current.isEmpty { result.append(current) }

        return result
            .filter { Set($0.map(\.personID)).count >= 2 }
            .sorted { ($0.first?.start ?? .distantPast) > ($1.first?.start ?? .distantPast) }
    }
}

// MARK: - Pre-illness signal (Apple Health)

enum PreIllnessAnalyzer {
    struct Result: Equatable, Sendable {
        var episodesUsed: Int
        /// Mean of (pre-window mean − baseline mean) across usable episodes.
        var averageDelta: Double
    }

    /// - Parameters:
    ///   - daily: daily values keyed by start of day.
    ///   - episodeStarts: start dates of past episodes.
    ///   - preDays: days immediately before the start that form the "pre" window.
    ///   - baselineDays: days before the pre window used as the personal baseline.
    static func analyze(daily: [Date: Double], episodeStarts: [Date], preDays: Int = 3, baselineDays: Int = 28,
                        minPreSamples: Int = 2, minBaselineSamples: Int = 7, calendar: Calendar = .current) -> Result? {
        var deltas: [Double] = []
        for start in episodeStarts {
            let day0 = calendar.startOfDay(for: start)
            func values(_ fromOffset: Int, _ toOffset: Int) -> [Double] {
                (fromOffset...toOffset).compactMap { offset in
                    calendar.date(byAdding: .day, value: -offset, to: day0).flatMap { daily[$0] }
                }
            }
            let pre = values(1, preDays)
            let base = values(preDays + 1, preDays + baselineDays)
            guard pre.count >= minPreSamples, base.count >= minBaselineSamples else { continue }
            deltas.append(mean(pre) - mean(base))
        }
        guard !deltas.isEmpty else { return nil }
        return Result(episodesUsed: deltas.count, averageDelta: mean(deltas))
    }

    private static func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }
}
