import LeeoKit
import Foundation
import HealthKit
import Observation
import StoreKit
import SwiftData
import UserNotifications

// MARK: - Notifications

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()

    func install() {
        center.delegate = self
        LogService.onMedicationLogged = { [weak self] entry, person in
            self?.scheduleIntervalReminder(for: entry, person: person)
        }
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func scheduleIntervalReminder(for entry: Entry, person: Person) {
        guard let hours = entry.minIntervalHours, hours > 0, let name = entry.medicationName else { return }
        let fireDate = entry.timestamp.addingTimeInterval(hours * 3600)
        let seconds = fireDate.timeIntervalSinceNow
        guard seconds > 5 else { return }

        let personLabel = "\(person.emoji) \(person.name)"
        Task {
            guard await requestAuthorization() else { return }
            let content = UNMutableNotificationContent()
            content.title = "\(personLabel) · \(name)"
            content.body = String(localized: "The minimum interval you set has passed. Check the label or your doctor's instructions before giving another dose.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            let request = UNNotificationRequest(identifier: "interval-\(entry.id.uuidString)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

// MARK: - Apple Health

final class HealthService {
    static let shared = HealthService()
    private let store = HKHealthStore()

    struct Signals {
        var restingHeartRate: PreIllnessAnalyzer.Result?
        var hrv: PreIllnessAnalyzer.Result?
    }

    enum HealthError: LocalizedError {
        case unavailable
        var errorDescription: String? { String(localized: "Apple Health isn't available on this device.") }
    }

    private var rhrType: HKQuantityType { HKQuantityType(.restingHeartRate) }
    private var hrvType: HKQuantityType { HKQuantityType(.heartRateVariabilitySDNN) }

    func preIllnessSignals(episodeStarts: [Date]) async throws -> Signals {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthError.unavailable }
        try await store.requestAuthorization(toShare: [], read: [rhrType, hrvType])

        guard let earliest = episodeStarts.min() else { return Signals() }
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -40, to: cal.startOfDay(for: earliest)) ?? earliest
        let to = Date.now

        let rhr = try await dailyAverages(rhrType, unit: HKUnit.count().unitDivided(by: .minute()), from: from, to: to)
        let hrv = try await dailyAverages(hrvType, unit: .secondUnit(with: .milli), from: from, to: to)
        return Signals(
            restingHeartRate: PreIllnessAnalyzer.analyze(daily: rhr, episodeStarts: episodeStarts),
            hrv: PreIllnessAnalyzer.analyze(daily: hrv, episodeStarts: episodeStarts)
        )
    }

    private func dailyAverages(_ type: HKQuantityType, unit: HKUnit, from: Date, to: Date) async throws -> [Date: Double] {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: from)
        let predicate = HKSamplePredicate.quantitySample(
            type: type, predicate: HKQuery.predicateForSamples(withStart: anchor, end: to))
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: .discreteAverage, anchorDate: anchor,
            intervalComponents: DateComponents(day: 1))
        let collection = try await descriptor.result(for: store)
        var result: [Date: Double] = [:]
        collection.enumerateStatistics(from: anchor, to: to) { stats, _ in
            if let q = stats.averageQuantity() {
                result[cal.startOfDay(for: stats.startDate)] = q.doubleValue(for: unit)
            }
        }
        return result
    }
}

// MARK: - In-app purchase

@Observable
@MainActor
final class ProStore {
    static let productIDs = ["com.leeo.mend.pro.lifetime", "com.leeo.mend.pro.yearly"]

    var products: [Product] = []
    private(set) var isPro = false
    var debugUnlock: Bool = UserDefaults.standard.bool(forKey: "debugUnlockPro") {
        didSet {
            UserDefaults.standard.set(debugUnlock, forKey: "debugUnlockPro")
            Task { await refresh() }
        }
    }

    @ObservationIgnored private var updates: Task<Void, Never>?

    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update { await transaction.finish() }
                    await self?.refresh()
                }
            }
        }
        products = ((try? await Product.products(for: Self.productIDs)) ?? []).sorted { $0.price > $1.price }
        await refresh()
    }

    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil {
                owned = true
            }
        }
        #if DEBUG
        isPro = owned || debugUnlock
        #else
        isPro = owned
        #endif
    }

    func purchase(_ product: Product) async throws {
        let wasPro = isPro
        let result = try await product.purchase()
        if case .success(let verification) = result, case .verified(let transaction) = verification {
            await transaction.finish()
        }
        await refresh()
        if isPro, !wasPro { LeeoCelebration.shared.noteOwned(tierID: "pro", tierName: "Mend Pro", justNow: true) }
    }

    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }
}

// MARK: - Backup / export (data safety first)

enum BackupService {
    struct BackupFile: Codable {
        var format = "mend-backup"
        var version = 1
        var exportedAt = Date()
        var people: [PersonDTO]
        var medications: [MedicationDTO]
        var customSymptoms: [String]
    }

    struct PersonDTO: Codable {
        var id: UUID, name: String, emoji: String, isSelf: Bool, sortIndex: Int, colorIndex: Int
        var episodes: [EpisodeDTO]
        /// Optional so backups written before prescriptions existed still import.
        var prescriptions: [PrescriptionDTO]?
    }

    /// The bag photo is left out to keep daily backups small.
    struct PrescriptionDTO: Codable {
        var id: UUID, episodeID: UUID?, issuedAt: Date, pharmacy: String
        var drugs: [DrugDTO]
    }

    struct DrugDTO: Codable {
        var id: UUID, name: String, amountPerDose: String, timesPerDay: Int, days: Int, sortIndex: Int
    }

    struct EpisodeDTO: Codable {
        var id: UUID, title: String, startedAt: Date, endedAt: Date?
        var entries: [EntryDTO]
    }

    struct EntryDTO: Codable {
        var id: UUID, timestamp: Date, kind: String
        var temperatureC: Double?, symptomName: String?, severity: Int?
        var medicationName: String?, doseText: String?, minIntervalHours: Double?, isFeverReducer: Bool
        var note: String
    }

    struct MedicationDTO: Codable {
        var id: UUID, name: String, defaultDoseText: String, minIntervalHours: Double?, isFeverReducer: Bool, sortIndex: Int
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    @MainActor
    static func makeBackup(context: ModelContext) throws -> Data {
        let people = LogService.people(in: context).map { p in
            PersonDTO(id: p.id, name: p.name, emoji: p.emoji, isSelf: p.isSelf, sortIndex: p.sortIndex, colorIndex: p.colorIndex,
                      episodes: (p.episodes ?? []).map { ep in
                          EpisodeDTO(id: ep.id, title: ep.title, startedAt: ep.startedAt, endedAt: ep.endedAt,
                                     entries: ep.sortedEntries.map { e in
                                         EntryDTO(id: e.id, timestamp: e.timestamp, kind: e.kindRaw, temperatureC: e.temperatureC,
                                                  symptomName: e.symptomName, severity: e.severity, medicationName: e.medicationName,
                                                  doseText: e.doseText, minIntervalHours: e.minIntervalHours,
                                                  isFeverReducer: e.isFeverReducer, note: e.note)
                                     })
                      },
                      prescriptions: p.sortedPrescriptions.map { rx in
                          PrescriptionDTO(id: rx.id, episodeID: rx.episode?.id, issuedAt: rx.issuedAt, pharmacy: rx.pharmacy,
                                          drugs: rx.sortedDrugs.map {
                                              DrugDTO(id: $0.id, name: $0.name, amountPerDose: $0.amountPerDose,
                                                      timesPerDay: $0.timesPerDay, days: $0.days, sortIndex: $0.sortIndex)
                                          })
                      })
        }
        let meds = ((try? context.fetch(FetchDescriptor<MedicationPreset>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []).map {
            MedicationDTO(id: $0.id, name: $0.name, defaultDoseText: $0.defaultDoseText, minIntervalHours: $0.minIntervalHours,
                          isFeverReducer: $0.isFeverReducer, sortIndex: $0.sortIndex)
        }
        let symptoms = ((try? context.fetch(FetchDescriptor<SymptomPreset>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []).map(\.name)
        return try encoder.encode(BackupFile(people: people, medications: meds, customSymptoms: symptoms))
    }

    /// Merges a backup into the store. Existing records (same id) are kept untouched; nothing is ever deleted.
    /// Returns the number of new entries imported.
    @MainActor
    @discardableResult
    static func restore(from data: Data, context: ModelContext) throws -> Int {
        let file = try decoder.decode(BackupFile.self, from: data)
        let existingPeople = Dictionary(LogService.people(in: context).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let existingEpisodes = Set(((try? context.fetch(FetchDescriptor<Episode>())) ?? []).map(\.id))
        let existingEntries = Set(((try? context.fetch(FetchDescriptor<Entry>())) ?? []).map(\.id))
        let existingMeds = ((try? context.fetch(FetchDescriptor<MedicationPreset>())) ?? []).map { DoseScheduler.normalizedKey($0.name) }
        let existingSymptoms = ((try? context.fetch(FetchDescriptor<SymptomPreset>())) ?? []).map(\.name)
        var imported = 0

        for p in file.people {
            let person: Person
            if let found = existingPeople[p.id] {
                person = found
            } else {
                person = Person(name: p.name, emoji: p.emoji, isSelf: p.isSelf, sortIndex: p.sortIndex, colorIndex: p.colorIndex)
                person.id = p.id
                context.insert(person)
            }
            for ep in p.episodes where !existingEpisodes.contains(ep.id) {
                let episode = Episode(startedAt: ep.startedAt, title: ep.title)
                episode.id = ep.id
                episode.endedAt = ep.endedAt
                context.insert(episode)
                episode.person = person
                for e in ep.entries where !existingEntries.contains(e.id) {
                    let entry = Entry(kind: LogPoint.Kind(rawValue: e.kind) ?? .note, timestamp: e.timestamp)
                    entry.id = e.id
                    entry.temperatureC = e.temperatureC
                    entry.symptomName = e.symptomName
                    entry.severity = e.severity
                    entry.medicationName = e.medicationName
                    entry.doseText = e.doseText
                    entry.minIntervalHours = e.minIntervalHours
                    entry.isFeverReducer = e.isFeverReducer
                    entry.note = e.note
                    context.insert(entry)
                    entry.episode = episode
                    imported += 1
                }
            }
        }
        let episodesByID = Dictionary(((try? context.fetch(FetchDescriptor<Episode>())) ?? []).map { ($0.id, $0) },
                                      uniquingKeysWith: { a, _ in a })
        let peopleByID = Dictionary(LogService.people(in: context).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let existingPrescriptions = Set(((try? context.fetch(FetchDescriptor<Prescription>())) ?? []).map(\.id))
        for p in file.people {
            for rx in p.prescriptions ?? [] where !existingPrescriptions.contains(rx.id) {
                let prescription = Prescription(issuedAt: rx.issuedAt)
                prescription.id = rx.id
                prescription.pharmacy = rx.pharmacy
                context.insert(prescription)
                prescription.person = peopleByID[p.id]
                prescription.episode = rx.episodeID.flatMap { episodesByID[$0] }
                for d in rx.drugs {
                    let drug = PrescribedDrug(name: d.name, sortIndex: d.sortIndex)
                    drug.id = d.id
                    drug.amountPerDose = d.amountPerDose
                    drug.timesPerDay = d.timesPerDay
                    drug.days = d.days
                    context.insert(drug)
                    drug.prescription = prescription
                }
                imported += 1
            }
        }
        for m in file.medications where !existingMeds.contains(DoseScheduler.normalizedKey(m.name)) {
            let preset = MedicationPreset(name: m.name, isFeverReducer: m.isFeverReducer, sortIndex: m.sortIndex)
            preset.defaultDoseText = m.defaultDoseText
            preset.minIntervalHours = m.minIntervalHours
            context.insert(preset)
        }
        for (i, s) in file.customSymptoms.enumerated() where !existingSymptoms.contains(s) {
            context.insert(SymptomPreset(name: s, sortIndex: existingSymptoms.count + i))
        }
        LogService.commit(context)
        return imported
    }

    static var backupDirectory: URL {
        let dir = URL.documentsDirectory.appending(path: "Backups")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// One file per day in Files › On My iPhone › Mend › Backups. Keeps the latest 14.
    @MainActor
    static func autoBackupIfNeeded(context: ModelContext) {
        // 시간대를 적지 않은 `.iso8601` 은 세계 표준시의 날짜라, 한국 새벽에는 하루 전이 된다.
        let name = "mend-\(Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())).json"
        let url = backupDirectory.appending(path: name)
        guard let data = try? makeBackup(context: context) else { return }
        try? data.write(to: url, options: .atomic)

        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("mend-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in files.dropFirst(14) { try? fm.removeItem(at: old) }
    }

    @MainActor
    static func exportBackupFile(context: ModelContext) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "Mend-backup-\(Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())).json")
        try makeBackup(context: context).write(to: url, options: .atomic)
        return url
    }

    @MainActor
    static func exportCSV(context: ModelContext, unit: TemperatureUnit) throws -> URL {
        func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        var rows = ["person,episode_start,timestamp,type,temperature_\(unit == .celsius ? "c" : "f"),symptom,severity,medication,amount,min_interval_h,fever_reducer,note"]
        let iso = ISO8601DateFormatter()
        for p in LogService.people(in: context) {
            for ep in p.sortedEpisodes {
                for e in ep.sortedEntries {
                    rows.append([
                        esc(p.name), iso.string(from: ep.startedAt), iso.string(from: e.timestamp), e.kindRaw,
                        e.temperatureC.map { String(format: "%.1f", unit.fromCelsius($0)) } ?? "",
                        esc(e.symptomName ?? ""), e.severity.map(String.init) ?? "",
                        esc(e.medicationName ?? ""), esc(e.doseText ?? ""),
                        e.minIntervalHours.map { String($0) } ?? "", e.kind == .medication ? String(e.isFeverReducer) : "",
                        esc(e.note)
                    ].joined(separator: ","))
                }
            }
        }
        // Prescribed medicines go in the same table: amount as printed, course in the note column.
        for p in LogService.people(in: context) {
            for rx in p.sortedPrescriptions {
                for d in rx.sortedDrugs {
                    let course = [rx.pharmacy, d.timesPerDay > 0 ? "\(d.timesPerDay)/day" : "", d.days > 0 ? "\(d.days) days" : ""]
                        .filter { !$0.isEmpty }.joined(separator: "; ")
                    rows.append([esc(p.name), rx.episode.map { iso.string(from: $0.startedAt) } ?? "", iso.string(from: rx.issuedAt),
                                 "prescription", "", esc(""), "", esc(d.name), esc(d.amountPerDose), "", "", esc(course)]
                        .joined(separator: ","))
                }
            }
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "Mend-export.csv")
        try rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
