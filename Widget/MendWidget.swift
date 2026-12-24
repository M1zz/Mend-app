import SwiftData
import SwiftUI
import WidgetKit

struct SickSnapshot: Identifiable {
    var id: UUID
    var emoji: String
    var name: String
    var day: Int
    var temperatureText: String?
    var isFever: Bool
    var nextDose: (name: String, at: Date)?
}

struct MendEntry: TimelineEntry {
    var date: Date
    var sick: [SickSnapshot]
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> MendEntry {
        MendEntry(date: .now, sick: [SickSnapshot(id: UUID(), emoji: "👧", name: "Mina", day: 2, temperatureText: "38.2°C",
                                                  isFever: true, nextDose: ("Ibuprofen", .now.addingTimeInterval(5400)))])
    }

    func getSnapshot(in context: Context, completion: @escaping (MendEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : load(now: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MendEntry>) -> Void) {
        let entry = load(now: .now)
        let nextDose = entry.sick.compactMap { $0.nextDose?.at }.filter { $0 > .now }.min()
        let refresh = min(nextDose ?? .distantFuture, Date.now.addingTimeInterval(30 * 60))
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }

    private func load(now: Date) -> MendEntry {
        let context = ModelContext(MendStore.shared)
        let settings = AppSettings()
        let episodes = (try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.endedAt == nil }))) ?? []
        let snapshots: [SickSnapshot] = episodes.compactMap { ep in
            guard let person = ep.person else { return nil }
            let points = ep.logPoints
            let latest = ep.latestTemperature?.temperatureC
            let dose = DoseScheduler.statuses(points: points, now: now)
                .compactMap { s in s.nextAllowedAt.map { (name: s.medicationName, at: $0) } }
                .filter { $0.at > now }
                .min { $0.at < $1.at }
            return SickSnapshot(id: person.id, emoji: person.emoji, name: person.name,
                                day: StatsCalculator.durationDays(start: ep.startedAt, end: nil, now: now),
                                temperatureText: latest.map { settings.unit.format(celsius: $0) },
                                isFever: (latest ?? 0) >= settings.feverThresholdC,
                                nextDose: dose)
        }
        .sorted { $0.name < $1.name }
        return MendEntry(date: now, sick: snapshots)
    }
}

struct MendWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MendEntry

    var body: some View {
        if entry.sick.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "sun.max.fill").font(.title).foregroundStyle(.yellow)
                Text("Everyone is well").font(.body.weight(.semibold))
            }
        } else {
            switch family {
            case .accessoryRectangular:
                if let s = entry.sick.first { row(s, compact: true) }
            case .systemMedium:
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.sick.prefix(3)) { row($0, compact: false) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                if let s = entry.sick.first {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(s.emoji) \(s.name)").font(.headline).lineLimit(1)
                        Text("Day \(String(s.day))").font(.body).foregroundStyle(.secondary)
                        if let t = s.temperatureText {
                            Text(t).font(.title2.bold().monospacedDigit()).foregroundStyle(s.isFever ? Color.red : Color.primary)
                        }
                        Spacer(minLength: 0)
                        if let d = s.nextDose {
                            Text(d.name).font(.body).lineLimit(1)
                            Text(d.at, style: .timer).font(.body.monospacedDigit())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ s: SickSnapshot, compact: Bool) -> some View {
        HStack {
            Text("\(s.emoji) \(s.name)").font(.body.weight(.semibold)).lineLimit(1)
            Spacer()
            if let t = s.temperatureText {
                Text(t).font(.body.monospacedDigit()).foregroundStyle(s.isFever ? Color.red : Color.primary)
            }
            if let d = s.nextDose {
                Label { Text(d.at, style: .timer).monospacedDigit() } icon: { Image(systemName: "pills.fill") }
                    .font(.body)
                    .frame(maxWidth: compact ? 70 : 90, alignment: .trailing)
            }
        }
    }
}

struct MendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MendWidget", provider: Provider()) { entry in
            MendWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Who's sick")
        .description("Latest temperature and when the medicine interval you set ends.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

@main
struct MendWidgetBundle: WidgetBundle {
    var body: some Widget {
        MendWidget()
    }
}
