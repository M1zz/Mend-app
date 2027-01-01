import LeeoKit
import SwiftData
import SwiftUI

enum Fmt {
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func dayTime(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().hour().minute()) }
    static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
    static func hours(_ h: Double) -> String { h.formatted(.number.precision(.fractionLength(0...1))) }
    static func int(_ i: Int) -> String { i.formatted() }
}

enum LogKind: String, Identifiable, CaseIterable {
    case temperature, symptom, medication, note
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .temperature: "Temperature"
        case .symptom: "Symptoms"
        case .medication: "Medicine"
        case .note: "Note"
        }
    }

    var systemImage: String {
        switch self {
        case .temperature: "thermometer.medium"
        case .symptom: "allergens"
        case .medication: "pills"
        case .note: "note.text"
        }
    }

    var tint: Color {
        switch self {
        case .temperature: .red
        case .symptom: .orange
        case .medication: .blue
        case .note: .gray
        }
    }
}

struct HomeView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.sortIndex) private var people: [Person]
    @State private var sheet: LogKind?
    @State private var confirmRecover = false
    @State private var showScan = false

    private var person: Person? {
        people.first { $0.id == settings.selectedPersonID } ?? people.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PersonSwitcher(people: people, selectedID: person?.id) { settings.selectedPersonID = $0 }

                    if let person {
                        if let episode = person.activeEpisode {
                            NavigationLink {
                                EpisodeDetailView(episode: episode)
                            } label: {
                                ActiveEpisodeCard(person: person, episode: episode)
                            }
                            .buttonStyle(.plain)
                        } else {
                            AllWellCard(person: person)
                        }

                        CurrentMedicinesCard(person: person)

                        Button {
                            showScan = true
                        } label: {
                            Label("Scan medicine bag", systemImage: "camera.viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityHint("Reads the medicines, amounts and days from a photo")

                        QuickLogGrid { sheet = $0 }

                        if person.activeEpisode != nil {
                            Button {
                                confirmRecover = true
                            } label: {
                                Label("Mark as recovered", systemImage: "checkmark.seal")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .tint(.green)
                        }

                        let others = people.filter { $0.id != person.id && $0.activeEpisode != nil }
                        if !others.isEmpty {
                            AlsoSickSection(people: others) { settings.selectedPersonID = $0 }
                        }
                    }

                    MedicalDisclaimer()
                }
                .padding()
            }
            .navigationTitle("Today")
            .sheet(item: $sheet) { kind in
                if let person {
                    LogSheet(kind: kind, person: person)
                }
            }
            .sheet(isPresented: $showScan) {
                if let person { PrescriptionScanSheet(person: person) }
            }
            .confirmationDialog("Mark this episode as recovered?", isPresented: $confirmRecover, titleVisibility: .visible) {
                Button("Recovered now") {
                    if let episode = person?.activeEpisode {
                        LogService.endEpisode(episode, context: context)
                        LeeoAnalyticsCenter.track(.coreAction("recovered"))
                        LeeoEngagement.shared.registerSignificantEvent()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

// MARK: - Person switcher

struct PersonSwitcher: View {
    let people: [Person]
    let selectedID: UUID?
    let onSelect: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(people) { p in
                    let selected = p.id == selectedID
                    Button {
                        onSelect(p.id)
                    } label: {
                        HStack(spacing: 6) {
                            Text(p.emoji)
                            Text(p.name).fontWeight(selected ? .semibold : .regular)
                            if p.activeEpisode != nil {
                                Circle().fill(.red).frame(width: 7, height: 7)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(selected ? p.color.opacity(0.2) : Color(.secondarySystemBackground), in: Capsule())
                        .overlay(Capsule().strokeBorder(selected ? p.color : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(p.activeEpisode != nil ? Text("\(p.name), sick") : Text(p.name))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - Cards

struct ActiveEpisodeCard: View {
    @Environment(AppSettings.self) private var settings
    let person: Person
    let episode: Episode

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            let points = episode.logPoints
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sick since \(Fmt.dayTime(episode.startedAt))")
                            .font(.body).foregroundStyle(.secondary)
                        Text("Day \(Fmt.int(StatsCalculator.durationDays(start: episode.startedAt, end: nil, now: now)))")
                            .font(.title2.bold())
                    }
                    Spacer()
                    if let t = episode.latestTemperature, let c = t.temperatureC {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(settings.unit.format(celsius: c))
                                .font(.title.bold().monospacedDigit())
                                .foregroundStyle(c >= settings.feverThresholdC ? Color.red : Color.primary)
                            Text(Fmt.time(t.timestamp)).font(.body).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                FeverFreeRow(status: FeverFreeCalculator.status(points: points, rule: settings.feverFreeRule, now: now),
                             requiredHours: settings.feverFreeHours, now: now)

                let doses = DoseScheduler.statuses(points: points, now: now)
                if !doses.isEmpty {
                    Divider()
                    ForEach(doses) { DoseRow(status: $0, now: now) }
                }

                HStack {
                    Text("Open episode")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.tint)
            }
            .padding()
            .background(person.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(person.color.opacity(0.3)))
        }
    }
}

struct FeverFreeRow: View {
    let status: FeverFreeStatus
    let requiredHours: Double
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Back to daycare / school", systemImage: "figure.and.child.holdinghands")
                .font(.body.weight(.semibold))
            switch status {
            case .noFeverRecorded:
                Text("No fever recorded in this episode.").font(.body).foregroundStyle(.secondary)
            case .febrile(let at):
                Text("Fever at \(Fmt.time(at)). The fever-free timer starts after a normal reading.")
                    .font(.body).foregroundStyle(.secondary)
            case .counting(let since, let readyAt):
                let elapsed = now.timeIntervalSince(since) / 3600
                ProgressView(value: min(elapsed / requiredHours, 1))
                    .tint(.orange)
                    .accessibilityLabel("Fever-free progress")
                Text("Fever-free and no fever reducer for \(Fmt.hours(elapsed)) h of \(Fmt.hours(requiredHours)) h · goal at \(Fmt.dayTime(readyAt))")
                    .font(.body).foregroundStyle(.secondary)
            case .met(let since):
                Label("\(Fmt.hours(requiredHours)) h fever-free goal met (since \(Fmt.dayTime(since)))", systemImage: "checkmark.circle.fill")
                    .font(.body).foregroundStyle(.green)
            }
            Text("Uses your own rule from Settings. Check your daycare or school's policy.")
                .font(.body).foregroundStyle(.tertiary)
        }
    }
}

struct DoseRow: View {
    let status: DoseStatus
    let now: Date

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "pills.fill").foregroundStyle(.blue).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.medicationName).font(.body.weight(.semibold))
                Text("Last at \(Fmt.time(status.lastDoseAt)) · \(Fmt.int(status.dosesInLast24h)) in 24 h")
                    .font(.body).foregroundStyle(.secondary)
            }
            Spacer()
            if let next = status.nextAllowedAt {
                if status.isWaiting(now: now) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(timerInterval: now...next, countsDown: true)
                            .font(.body.monospacedDigit())
                        Text("min. interval ends \(Fmt.time(next))").font(.body).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Interval passed").font(.body).foregroundStyle(.green)
                }
            } else {
                Text("No interval set").font(.body).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct AllWellCard: View {
    let person: Person

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(person.emoji) \(person.name) is doing well").font(.title3.bold())
            if let last = person.sortedEpisodes.first, let end = last.endedAt {
                Text("Last recovered \(Fmt.day(end))").foregroundStyle(.secondary)
            }
            Text("Log anything below and a sick episode starts automatically.")
                .font(.body).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}

struct QuickLogGrid: View {
    let onTap: (LogKind) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(LogKind.allCases) { kind in
                Button {
                    onTap(kind)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: kind.systemImage).font(.title2)
                        Text(kind.title).font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .foregroundStyle(kind.tint)
                    .background(kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct AlsoSickSection: View {
    let people: [Person]
    let onSelect: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Also sick at home").font(.headline)
            ForEach(people) { p in
                Button {
                    onSelect(p.id)
                } label: {
                    HStack {
                        Text("\(p.emoji) \(p.name)")
                        Spacer()
                        if let ep = p.activeEpisode {
                            Text("since \(Fmt.day(ep.startedAt))").foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
