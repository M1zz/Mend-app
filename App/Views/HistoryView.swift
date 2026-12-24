import SwiftData
import SwiftUI

struct HistoryView: View {
    @Query(sort: \Person.sortIndex) private var people: [Person]
    @Query(sort: \Episode.startedAt, order: .reverse) private var episodes: [Episode]
    @Query(sort: \Prescription.issuedAt, order: .reverse) private var prescriptions: [Prescription]
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var personFilter: UUID?

    private var filtered: [Episode] {
        guard let personFilter else { return episodes }
        return episodes.filter { $0.person?.id == personFilter }
    }

    private var marks: [Date: [Color]] {
        var result: [Date: [Color]] = [:]
        for ep in filtered {
            guard let person = ep.person else { continue }
            for day in StatsCalculator.sickDays(episodes: [(ep.startedAt, ep.endedAt)], now: .now) {
                var colors = result[day, default: []]
                if !colors.contains(person.color) { colors.append(person.color) }
                result[day] = colors
            }
        }
        return result
    }

    private var outbreaks: [[OutbreakItem]] {
        let items = episodes.compactMap { ep -> OutbreakItem? in
            guard let pid = ep.person?.id else { return nil }
            return OutbreakItem(episodeID: ep.id, personID: pid, start: ep.startedAt, end: ep.endedAt)
        }
        return OutbreakDetector.clusters(items, now: .now)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    MonthCalendar(month: $month, marks: marks)
                    Picker("Show", selection: $personFilter) {
                        Text("Everyone").tag(UUID?.none)
                        ForEach(people) { p in Text("\(p.emoji) \(p.name)").tag(UUID?.some(p.id)) }
                    }
                }

                if personFilter == nil, !outbreaks.isEmpty {
                    Section {
                        ForEach(Array(outbreaks.prefix(3).enumerated()), id: \.offset) { _, cluster in
                            OutbreakRow(cluster: cluster, people: people)
                        }
                    } header: {
                        Text("Passed around at home")
                    } footer: {
                        Text("Episodes of different people that started within 3 days of each other.")
                    }
                }

                Section("Episodes") {
                    ForEach(filtered) { ep in
                        NavigationLink {
                            EpisodeDetailView(episode: ep)
                        } label: {
                            EpisodeListRow(episode: ep)
                        }
                    }
                }

                let shownPrescriptions = prescriptions.filter { personFilter == nil || $0.person?.id == personFilter }
                if !shownPrescriptions.isEmpty {
                    Section("Prescriptions") {
                        ForEach(shownPrescriptions) { prescription in
                            NavigationLink {
                                PrescriptionDetailView(prescription: prescription)
                            } label: {
                                PrescriptionListRow(prescription: prescription)
                            }
                        }
                    }
                }
            }
            .navigationTitle("History")
            .overlay {
                if episodes.isEmpty {
                    ContentUnavailableView("No sick days yet", systemImage: "sun.max",
                                           description: Text("Episodes you log will show up here."))
                }
            }
        }
    }
}

struct EpisodeListRow: View {
    let episode: Episode

    var body: some View {
        let days = StatsCalculator.durationDays(start: episode.startedAt, end: episode.endedAt, now: .now)
        HStack {
            Text(episode.person?.emoji ?? "🙂").font(.title2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(episode.title.isEmpty ? (episode.person?.name ?? "") : "\(episode.person?.name ?? "") · \(episode.title)")
                    .font(.body.weight(.semibold))
                Text("\(Fmt.day(episode.startedAt)) · \(Fmt.int(days)) days")
                    .foregroundStyle(.secondary)
                let details = summary
                if !details.isEmpty {
                    Text(details).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            if episode.isActive {
                Text("Ongoing").font(.body.weight(.semibold)).foregroundStyle(.orange)
            }
        }
    }
}

extension EpisodeListRow {
    /// What it was like at a glance: peak temperature, main symptoms, prescribed medicines.
    var summary: String {
        let points = episode.logPoints
        var parts: [String] = []
        if let peak = StatsCalculator.peakTemperatureC(points) {
            parts.append(AppSettings().unit.format(celsius: peak))
        }
        parts += StatsCalculator.topSymptoms(points, limit: 3).map(\.name.localizedSymptom)
        parts += (episode.prescriptions ?? []).flatMap(\.sortedDrugs).prefix(3).map(\.name)
        return parts.joined(separator: " · ")
    }
}

struct OutbreakRow: View {
    let cluster: [OutbreakItem]
    let people: [Person]

    var body: some View {
        let start = cluster.map(\.start).min() ?? .now
        let end = cluster.map { $0.end ?? .now }.max() ?? .now
        let chain = cluster.compactMap { item in people.first { $0.id == item.personID }?.emoji }
        let personCount = Set(cluster.map(\.personID)).count
        let totalDays = cluster.reduce(0) { $0 + StatsCalculator.durationDays(start: $1.start, end: $1.end, now: .now) }

        VStack(alignment: .leading, spacing: 4) {
            Text(chain.joined(separator: " → ")).font(.title3)
            Text("\(Fmt.day(start)) – \(Fmt.day(end)) · \(Fmt.int(personCount)) people · \(Fmt.int(totalDays)) sick days in total")
                .font(.body).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MonthCalendar: View {
    @Binding var month: Date
    let marks: [Date: [Color]]
    private let calendar = Calendar.current

    private var days: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let dates = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        return Array(repeating: nil, count: leading) + dates.map { Optional($0) }
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.year().month(.wide))).font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)

            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.body).foregroundStyle(.secondary)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        let colors = marks[calendar.startOfDay(for: day)] ?? []
                        VStack(spacing: 3) {
                            Text(verbatim: String(calendar.component(.day, from: day)))
                                .font(.body.monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .fontWeight(calendar.isDateInToday(day) ? .bold : .regular)
                            HStack(spacing: 2) {
                                ForEach(Array(colors.prefix(4).enumerated()), id: \.offset) { _, c in
                                    Circle().fill(c).frame(width: 5, height: 5)
                                }
                            }
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(colors.isEmpty ? Color.clear : Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(colors.isEmpty
                                            ? Text(day.formatted(date: .abbreviated, time: .omitted))
                                            : Text("\(day.formatted(date: .abbreviated, time: .omitted)), \(Fmt.int(colors.count)) sick"))
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func shift(_ value: Int) {
        if let d = calendar.date(byAdding: .month, value: value, to: month) { month = d }
    }
}
