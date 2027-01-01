import LeeoKit
import Charts
import SwiftData
import SwiftUI

struct EpisodeDetailView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ProStore.self) private var pro
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var episode: Episode

    @State private var confirmDelete = false
    @State private var showPaywall = false
    @State private var reportURL: URL?

    var body: some View {
        let entries = episode.sortedEntries
        let points = entries.map(\.logPoint)
        List {
            Section {
                summary(points: points)
                TextField("Title (e.g. Flu, Stomach bug)", text: $episode.title)
            }

            if points.contains(where: { $0.kind == .temperature }) {
                Section("Temperature") {
                    TemperatureChart(entries: entries, unit: settings.unit, thresholdC: settings.feverThresholdC)
                        .frame(height: 220)
                }
            }

            let symptoms = StatsCalculator.topSymptoms(points, limit: 6)
            if !symptoms.isEmpty {
                Section("Symptoms") {
                    ForEach(symptoms, id: \.name) { s in
                        HStack {
                            SymptomText(name: s.name)
                            Spacer()
                            Text("×\(Fmt.int(s.count))").foregroundStyle(.secondary)
                        }
                    }
                }
            }

            let prescriptions = (episode.prescriptions ?? []).sorted { $0.issuedAt < $1.issuedAt }
            if !prescriptions.isEmpty {
                Section("Prescribed medicines") {
                    ForEach(prescriptions) { prescription in
                        NavigationLink {
                            PrescriptionDetailView(prescription: prescription)
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(prescription.sortedDrugs) { DrugCourseRow(drug: $0) }
                            }
                        }
                    }
                }
            }

            ForEach(groupedByDay(entries), id: \.day) { group in
                Section(Fmt.day(group.day)) {
                    ForEach(group.entries.reversed()) { entry in
                        EntryRow(entry: entry, unit: settings.unit)
                    }
                    .onDelete { offsets in
                        let reversed = Array(group.entries.reversed())
                        for i in offsets { LogService.delete(reversed[i], context: context) }
                    }
                }
            }

            Section {
                if episode.isActive {
                    Button("Mark as recovered") {
                        LogService.endEpisode(episode, context: context)
                        LeeoAnalyticsCenter.track(.coreAction("recovered"))
                        LeeoEngagement.shared.registerSignificantEvent()
                    }
                } else {
                    Button("Reopen episode") { LogService.reopenEpisode(episode, context: context) }
                }
                Button {
                    if pro.isPro {
                        reportURL = ReportRenderer.render(episodes: [episode], unit: settings.unit,
                                                          thresholdC: settings.feverThresholdC)
                    } else {
                        showPaywall = true
                    }
                } label: {
                    Label("Doctor report (PDF)", systemImage: "doc.richtext")
                }
                if let reportURL {
                    ShareLink(item: reportURL) { Label("Share report", systemImage: "square.and.arrow.up") }
                }
                Button("Delete episode", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(episode.person.map { "\($0.emoji) \($0.name)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete this episode and all its entries?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let target = episode
                dismiss()
                // Delete after the view is gone so it never renders a deleted model.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    LogService.delete(target, context: context)
                }
            }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .onDisappear { try? context.save() }
    }

    @ViewBuilder
    private func summary(points: [LogPoint]) -> some View {
        let days = StatsCalculator.durationDays(start: episode.startedAt, end: episode.endedAt, now: .now)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(Fmt.dayTime(episode.startedAt)) – \(episode.endedAt.map(Fmt.dayTime) ?? String(localized: "now"))")
                Spacer()
                Text(episode.isActive ? "Ongoing" : "Recovered")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((episode.isActive ? Color.orange : Color.green).opacity(0.2), in: Capsule())
            }
            .font(.body)
            HStack(spacing: 20) {
                Stat(title: "Days", value: Fmt.int(days))
                if let peak = StatsCalculator.peakTemperatureC(points) {
                    Stat(title: "Peak", value: settings.unit.format(celsius: peak))
                }
                Stat(title: "Doses", value: Fmt.int(points.filter { $0.kind == .medication }.count))
            }
        }
    }

    private struct DayGroup { let day: Date; let entries: [Entry] }

    private func groupedByDay(_ entries: [Entry]) -> [DayGroup] {
        let cal = Calendar.current
        return Dictionary(grouping: entries) { cal.startOfDay(for: $0.timestamp) }
            .map { DayGroup(day: $0.key, entries: $0.value.sorted { $0.timestamp < $1.timestamp }) }
            .sorted { $0.day > $1.day }
    }
}

struct Stat: View {
    let title: LocalizedStringKey
    let value: String
    var body: some View {
        VStack(alignment: .leading) {
            Text(title).font(.body).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

struct EntryRow: View {
    let entry: Entry
    let unit: TemperatureUnit

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                headline
                if !entry.note.isEmpty {
                    Text(entry.note).font(.body).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Fmt.time(entry.timestamp)).font(.body.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var headline: some View {
        switch entry.kind {
        case .temperature:
            Text(entry.temperatureC.map(unit.format(celsius:)) ?? "–").font(.body.weight(.semibold))
        case .symptom:
            HStack(spacing: 4) {
                SymptomText(name: entry.symptomName ?? "")
                Text("·").foregroundStyle(.secondary)
                Text(Severity.label(entry.severity ?? 1)).foregroundStyle(.secondary)
            }
        case .medication:
            VStack(alignment: .leading) {
                Text(entry.medicationName ?? "").font(.body.weight(.semibold))
                if let dose = entry.doseText { Text(dose).font(.body) }
            }
        case .note:
            Text("Note")
        }
    }

    private var icon: String {
        switch entry.kind {
        case .temperature: "thermometer.medium"
        case .symptom: "allergens"
        case .medication: "pills.fill"
        case .note: "note.text"
        }
    }

    private var tint: Color {
        switch entry.kind {
        case .temperature: .red
        case .symptom: .orange
        case .medication: .blue
        case .note: .gray
        }
    }
}

struct TemperatureChart: View {
    let entries: [Entry]
    let unit: TemperatureUnit
    let thresholdC: Double

    var body: some View {
        let temps = entries.filter { $0.kind == .temperature && $0.temperatureC != nil }
        let meds = entries.filter { $0.kind == .medication }
        let values = temps.map { unit.fromCelsius($0.temperatureC!) }
        let threshold = unit.fromCelsius(thresholdC)
        let lo = (values + [threshold]).min()! - 0.5
        let hi = (values + [threshold]).max()! + 0.5

        Chart {
            RuleMark(y: .value("Fever threshold", threshold))
                .foregroundStyle(.red.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

            ForEach(meds) { med in
                RuleMark(x: .value("Time", med.timestamp))
                    .foregroundStyle(.blue.opacity(0.35))
                    .annotation(position: .top, alignment: .center) {
                        Image(systemName: "pills.fill").font(.body).foregroundStyle(.blue)
                    }
            }

            ForEach(temps) { t in
                LineMark(x: .value("Time", t.timestamp), y: .value("Temperature", unit.fromCelsius(t.temperatureC!)))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.red)
                PointMark(x: .value("Time", t.timestamp), y: .value("Temperature", unit.fromCelsius(t.temperatureC!)))
                    .foregroundStyle(t.temperatureC! >= thresholdC ? Color.red : Color.orange)
            }
        }
        .chartYScale(domain: lo...hi)
        .accessibilityLabel("Temperature chart")
    }
}
