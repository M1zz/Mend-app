import SwiftUI

/// Renders a doctor-friendly PDF: a cover page plus one page per episode (A4 width, height fits content).
@MainActor
enum ReportRenderer {
    static let pageWidth: CGFloat = 595
    static let maxRowsPerEpisode = 60

    static func render(episodes: [Episode], unit: TemperatureUnit, thresholdC: Double) -> URL? {
        let sorted = episodes.sorted { $0.startedAt < $1.startedAt }
        guard !sorted.isEmpty else { return nil }

        // 시간대를 적지 않은 `.iso8601` 은 세계 표준시의 날짜라, 한국 새벽에는 하루 전이 된다.
        let stamp = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let url = FileManager.default.temporaryDirectory.appending(path: "Mend-report-\(stamp).pdf")
        var defaultBox = CGRect(x: 0, y: 0, width: pageWidth, height: 842)
        guard let pdf = CGContext(url as CFURL, mediaBox: &defaultBox, nil) else { return nil }

        func addPage<V: View>(_ view: V) {
            let renderer = ImageRenderer(content: view.frame(width: pageWidth).background(Color.white).environment(\.colorScheme, .light))
            renderer.proposedSize = ProposedViewSize(width: pageWidth, height: nil)
            renderer.render { size, draw in
                var box = CGRect(origin: .zero, size: CGSize(width: pageWidth, height: max(size.height, 200)))
                let info = [kCGPDFContextMediaBox as String: NSData(bytes: &box, length: MemoryLayout<CGRect>.size)] as CFDictionary
                pdf.beginPDFPage(info)
                draw(pdf)
                pdf.endPDFPage()
            }
        }

        addPage(ReportCover(episodes: sorted, unit: unit))
        for ep in sorted {
            addPage(ReportEpisodePage(episode: ep, unit: unit, thresholdC: thresholdC, maxRows: maxRowsPerEpisode))
        }
        pdf.closePDF()
        return url
    }
}

private struct ReportCover: View {
    let episodes: [Episode]
    let unit: TemperatureUnit

    var body: some View {
        let names = Set(episodes.compactMap { $0.person.map { "\($0.emoji) \($0.name)" } }).sorted()
        VStack(alignment: .leading, spacing: 16) {
            Text("Illness report").font(.largeTitle.bold())
            Text(names.joined(separator: ", ")).font(.title3)
            Text("Generated \(Date.now.formatted(date: .long, time: .shortened))").foregroundStyle(.secondary)
            Divider()
            ForEach(episodes) { ep in
                let days = StatsCalculator.durationDays(start: ep.startedAt, end: ep.endedAt, now: .now)
                HStack {
                    Text(ep.person?.emoji ?? "")
                    Text(ep.title.isEmpty ? Fmt.day(ep.startedAt) : "\(Fmt.day(ep.startedAt)) · \(ep.title)")
                    Spacer()
                    Text("\(Fmt.int(days)) days")
                    if let peak = StatsCalculator.peakTemperatureC(ep.logPoints) {
                        Text(unit.format(celsius: peak)).frame(width: 70, alignment: .trailing)
                    }
                }
                .font(.callout)
            }
            Divider()
            Text("Recorded by family members in the Mend app. This is a diary, not a medical assessment.")
                .font(.body).foregroundStyle(.secondary)
        }
        .padding(40)
        .foregroundStyle(.black)
    }
}

private struct ReportEpisodePage: View {
    let episode: Episode
    let unit: TemperatureUnit
    let thresholdC: Double
    let maxRows: Int

    var body: some View {
        let entries = episode.sortedEntries
        let points = entries.map(\.logPoint)
        let days = StatsCalculator.durationDays(start: episode.startedAt, end: episode.endedAt, now: .now)
        VStack(alignment: .leading, spacing: 14) {
            Text("\(episode.person?.displayName ?? "") · \(episode.title.isEmpty ? Fmt.day(episode.startedAt) : episode.title)")
                .font(.title2.bold())
            Text("\(Fmt.dayTime(episode.startedAt)) – \(episode.endedAt.map(Fmt.dayTime) ?? String(localized: "ongoing")) · \(Fmt.int(days)) days")
                .foregroundStyle(.secondary)

            HStack(spacing: 24) {
                if let peak = StatsCalculator.peakTemperatureC(points) { Stat(title: "Peak", value: unit.format(celsius: peak)) }
                Stat(title: "Doses", value: Fmt.int(points.filter { $0.kind == .medication }.count))
                Stat(title: "Symptoms", value: Fmt.int(Set(points.compactMap(\.symptomName)).count))
            }

            if points.contains(where: { $0.kind == .temperature }) {
                TemperatureChart(entries: entries, unit: unit, thresholdC: thresholdC).frame(height: 200)
            }

            let symptoms = StatsCalculator.topSymptoms(points, limit: 8)
            if !symptoms.isEmpty {
                Text(symptoms.map { "\($0.name.localizedSymptom) ×\($0.count)" }.joined(separator: " · "))
                    .font(.callout)
            }

            Divider()
            ForEach(entries.prefix(maxRows)) { e in
                HStack(alignment: .top) {
                    Text(Fmt.dayTime(e.timestamp)).frame(width: 120, alignment: .leading).monospacedDigit()
                    Text(describe(e))
                    Spacer()
                }
                .font(.body)
            }
            if entries.count > maxRows {
                Text("+ \(Fmt.int(entries.count - maxRows)) more entries (see CSV export)").font(.body).foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .foregroundStyle(.black)
    }

    private func describe(_ e: Entry) -> String {
        var parts: [String] = []
        switch e.kind {
        case .temperature: parts.append(e.temperatureC.map(unit.format(celsius:)) ?? "")
        case .symptom:
            let sev = [1: String(localized: "Mild"), 2: String(localized: "Moderate"), 3: String(localized: "Severe")][e.severity ?? 1] ?? ""
            parts.append("\((e.symptomName ?? "").localizedSymptom) (\(sev))")
        case .medication:
            parts.append([e.medicationName, e.doseText].compactMap { $0 }.joined(separator: " "))
        case .note: break
        }
        if !e.note.isEmpty { parts.append(e.note) }
        return parts.joined(separator: " — ")
    }
}
