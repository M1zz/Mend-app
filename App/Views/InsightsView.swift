import Charts
import SwiftData
import SwiftUI

struct InsightsView: View {
    @Environment(ProStore.self) private var pro
    @Query(sort: \Person.sortIndex) private var people: [Person]
    @State private var personID: UUID?
    @State private var showPaywall = false
    @State private var reportPerson: Person?

    private var person: Person? { people.first { $0.id == personID } ?? people.first }

    var body: some View {
        NavigationStack {
            List {
                if people.count > 1 {
                    Section {
                        Picker("Person", selection: Binding(get: { person?.id }, set: { personID = $0 })) {
                            ForEach(people) { p in Text("\(p.emoji) \(p.name)").tag(UUID?.some(p.id)) }
                        }
                    }
                }

                if let person {
                    let yearAgo = Calendar.current.date(byAdding: .day, value: -365, to: .now) ?? .now
                    let episodes = person.sortedEpisodes.filter { ($0.endedAt ?? .now) >= yearAgo }
                    let stats = StatsCalculator.yearStats(episodes: episodes.map { ($0.startedAt, $0.endedAt) }, now: .now)
                    let points = episodes.flatMap(\.logPoints)

                    Section("Last 12 months") {
                        LabeledContent("Sick episodes", value: Fmt.int(stats.episodeCount))
                        LabeledContent("Sick days", value: Fmt.int(stats.sickDayCount))
                        LabeledContent("Average length") {
                            if let avg = stats.averageDurationDays {
                                Text("\(Fmt.hours(avg)) days")
                            } else {
                                Text("–")
                            }
                        }
                    }

                    if !episodes.isEmpty {
                        Section("Episodes by month") {
                            EpisodesByMonthChart(episodes: episodes).frame(height: 160)
                        }
                    }

                    let symptoms = StatsCalculator.topSymptoms(points, limit: 6)
                    if !symptoms.isEmpty {
                        Section("Most common symptoms") {
                            Chart(symptoms, id: \.name) { s in
                                BarMark(x: .value("Count", s.count), y: .value("Symptom", s.name.localizedSymptom))
                                    .foregroundStyle(.orange)
                            }
                            .frame(height: CGFloat(symptoms.count) * 32 + 20)
                        }
                    }

                    HealthSignalSection(person: person, isPro: pro.isPro) { showPaywall = true }
                }
            }
            .navigationTitle("Insights")
            .toolbar {
                if let person {
                    Button {
                        if pro.isPro { reportPerson = person } else { showPaywall = true }
                    } label: {
                        Label("Doctor report", systemImage: "doc.richtext")
                    }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(item: $reportPerson) { ReportSheet(person: $0) }
        }
    }
}

struct EpisodesByMonthChart: View {
    let episodes: [Episode]

    var body: some View {
        let cal = Calendar.current
        let thisMonth = cal.dateInterval(of: .month, for: .now)?.start ?? .now
        let months = (0..<12).reversed().compactMap { cal.date(byAdding: .month, value: -$0, to: thisMonth) }
        let counts = months.map { m in
            (month: m, count: episodes.filter { cal.isDate($0.startedAt, equalTo: m, toGranularity: .month) }.count)
        }
        Chart(counts, id: \.month) { item in
            BarMark(x: .value("Month", item.month, unit: .month), y: .value("Episodes", item.count))
                .foregroundStyle(.red.gradient)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                AxisValueLabel(format: .dateTime.month(.narrow))
            }
        }
    }
}

struct HealthSignalSection: View {
    let person: Person
    let isPro: Bool
    let onUpgrade: () -> Void

    @State private var result: HealthService.Signals?
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        Section {
            if !isPro {
                Button(action: onUpgrade) {
                    Label("Unlock Apple Health signals with Pro", systemImage: "lock.fill")
                }
            } else if !person.isSelf {
                Text("Apple Health signals are available for the profile marked as you.")
                    .foregroundStyle(.secondary)
            } else if let result {
                signalRow(title: "Resting heart rate", value: result.restingHeartRate, unit: "bpm")
                signalRow(title: "Heart rate variability", value: result.hrv, unit: "ms")
                Button("Refresh") { Task { await load() } }
            } else {
                Button {
                    Task { await load() }
                } label: {
                    if isLoading { ProgressView() } else { Label("Analyze Apple Health", systemImage: "heart.text.square") }
                }
                .disabled(isLoading)
                if let errorText { Text(errorText).font(.body).foregroundStyle(.red) }
            }
        } header: {
            Text("Before getting sick")
        } footer: {
            Text("Compares the 3 days before each past episode with the 4 weeks before that. A pattern, not a prediction or diagnosis.")
        }
    }

    @ViewBuilder
    private func signalRow(title: LocalizedStringKey, value: PreIllnessAnalyzer.Result?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.body.weight(.semibold))
            if let value {
                let sign = value.averageDelta >= 0 ? "+" : ""
                Text("\(sign)\(Fmt.hours(value.averageDelta)) \(unit) vs. your usual, across \(Fmt.int(value.episodesUsed)) episodes")
                    .foregroundStyle(.secondary)
            } else {
                Text("Not enough data yet.").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            result = try await HealthService.shared.preIllnessSignals(episodeStarts: person.sortedEpisodes.map(\.startedAt))
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
