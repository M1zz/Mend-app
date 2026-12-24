import Foundation
import Observation
import SwiftData
import WidgetKit

enum MendStore {
    static let appGroupID = "group.com.leeo.mend"

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static var storeURL: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appending(path: "Mend.store")
    }

    static let shared: ModelContainer = {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, migrationPlan: MendMigrationPlan.self, configurations: [config])
        } catch {
            // Never silently recreate the store: that would wipe user data.
            fatalError("Mend could not open its data store: \(error)")
        }
    }()
}

// MARK: - Settings (shared with the widget through the app group)

@Observable
final class AppSettings {
    private enum Key {
        static let unit = "unit", threshold = "feverThresholdC", hours = "feverFreeHours"
        static let selected = "selectedPersonID", seeded = "didSeed"
    }

    @ObservationIgnored private let defaults = MendStore.sharedDefaults

    var unit: TemperatureUnit { didSet { defaults.set(unit.rawValue, forKey: Key.unit) } }
    var feverThresholdC: Double { didSet { defaults.set(feverThresholdC, forKey: Key.threshold) } }
    var feverFreeHours: Double { didSet { defaults.set(feverFreeHours, forKey: Key.hours) } }
    var selectedPersonID: UUID? { didSet { defaults.set(selectedPersonID?.uuidString, forKey: Key.selected) } }
    var didSeed: Bool { didSet { defaults.set(didSeed, forKey: Key.seeded) } }

    init() {
        let d = MendStore.sharedDefaults
        unit = TemperatureUnit(rawValue: d.string(forKey: Key.unit) ?? "") ?? .localeDefault
        let t = d.double(forKey: Key.threshold)
        feverThresholdC = t > 0 ? t : 38.0
        let h = d.double(forKey: Key.hours)
        feverFreeHours = h > 0 ? h : 24
        selectedPersonID = d.string(forKey: Key.selected).flatMap(UUID.init(uuidString:))
        didSeed = d.bool(forKey: Key.seeded)
    }

    var feverFreeRule: FeverFreeRule { FeverFreeRule(thresholdC: feverThresholdC, requiredHours: feverFreeHours) }
}

// MARK: - Logging (shared by app UI, App Intents and Watch messages)

@MainActor
enum LogService {
    /// Installed by the app target (notifications, watch context). Extensions leave these nil.
    static var onMedicationLogged: ((Entry, Person) -> Void)?
    static var onDataChanged: (() -> Void)?

    @discardableResult
    static func ensureEpisode(for person: Person, at date: Date, context: ModelContext) -> Episode {
        if let active = person.activeEpisode {
            if date < active.startedAt { active.startedAt = date }
            return active
        }
        let episode = Episode(startedAt: date)
        context.insert(episode)
        episode.person = person
        return episode
    }

    @discardableResult
    static func logTemperature(_ celsius: Double, for person: Person, at date: Date = .now, note: String = "",
                               context: ModelContext) -> Entry {
        let entry = Entry(kind: .temperature, timestamp: date)
        entry.temperatureC = (celsius * 10).rounded() / 10
        entry.note = note
        return add(entry, to: person, context: context)
    }

    @discardableResult
    static func logSymptom(_ name: String, severity: Int, for person: Person, at date: Date = .now, note: String = "",
                           context: ModelContext) -> Entry {
        let entry = Entry(kind: .symptom, timestamp: date)
        entry.symptomName = name
        entry.severity = min(max(severity, 1), 3)
        entry.note = note
        return add(entry, to: person, context: context)
    }

    @discardableResult
    static func logMedication(_ name: String, doseText: String, minIntervalHours: Double?, isFeverReducer: Bool,
                              for person: Person, at date: Date = .now, note: String = "",
                              context: ModelContext) -> Entry {
        let entry = Entry(kind: .medication, timestamp: date)
        entry.medicationName = name
        entry.doseText = doseText.isEmpty ? nil : doseText
        entry.minIntervalHours = (minIntervalHours ?? 0) > 0 ? minIntervalHours : nil
        entry.isFeverReducer = isFeverReducer
        entry.note = note
        let saved = add(entry, to: person, context: context)
        onMedicationLogged?(saved, person)
        return saved
    }

    @discardableResult
    static func logNote(_ text: String, for person: Person, at date: Date = .now, context: ModelContext) -> Entry {
        let entry = Entry(kind: .note, timestamp: date)
        entry.note = text
        return add(entry, to: person, context: context)
    }

    static func endEpisode(_ episode: Episode, at date: Date = .now, context: ModelContext) {
        episode.endedAt = max(date, episode.startedAt)
        commit(context)
    }

    static func reopenEpisode(_ episode: Episode, context: ModelContext) {
        // Only one active episode per person.
        if let person = episode.person, let other = person.activeEpisode, other.id != episode.id {
            other.endedAt = other.endedAt ?? .now
        }
        episode.endedAt = nil
        commit(context)
    }

    static func delete(_ entry: Entry, context: ModelContext) {
        context.delete(entry)
        commit(context)
    }

    static func delete(_ episode: Episode, context: ModelContext) {
        context.delete(episode)
        commit(context)
    }

    // MARK: Prescriptions

    /// Saves a reviewed medicine-bag scan and files it under the illness it belongs to:
    /// an episode that covers the first day, else the active one when the course is still running,
    /// else a new past episode spanning the course (old bags become illness history).
    @discardableResult
    static func savePrescription(_ draft: PrescriptionDraft, for person: Person, now: Date = .now,
                                 calendar: Calendar = .current, context: ModelContext) -> Prescription {
        let prescription = Prescription(issuedAt: draft.issuedAt)
        context.insert(prescription)
        prescription.person = person
        apply(draft, to: prescription, context: context)

        let firstDay = calendar.startOfDay(for: draft.issuedAt)
        let lastDay = PrescriptionSchedule.endDate(start: draft.issuedAt, days: draft.longestCourseDays, calendar: calendar)
        let covering = (person.episodes ?? []).first {
            calendar.startOfDay(for: $0.startedAt) <= firstDay && ($0.endedAt ?? .distantFuture) >= firstDay
        }
        if let covering {
            prescription.episode = covering
        } else if lastDay >= calendar.startOfDay(for: now) {
            prescription.episode = ensureEpisode(for: person, at: min(draft.issuedAt, now), context: context)
        } else {
            let episode = Episode(startedAt: firstDay)
            episode.endedAt = calendar.date(byAdding: .day, value: 1, to: lastDay)?.addingTimeInterval(-1) ?? lastDay
            context.insert(episode)
            episode.person = person
            prescription.episode = episode
        }
        commit(context)
        return prescription
    }

    static func update(_ prescription: Prescription, with draft: PrescriptionDraft, context: ModelContext) {
        apply(draft, to: prescription, context: context)
        commit(context)
    }

    private static func apply(_ draft: PrescriptionDraft, to prescription: Prescription, context: ModelContext) {
        prescription.issuedAt = draft.issuedAt
        prescription.pharmacy = draft.pharmacy.trimmingCharacters(in: .whitespacesAndNewlines)
        prescription.photo = draft.photo
        for old in prescription.drugs ?? [] { context.delete(old) }
        for (index, item) in draft.cleanedDrugs.enumerated() {
            let drug = PrescribedDrug(name: item.name.trimmingCharacters(in: .whitespacesAndNewlines), sortIndex: index)
            drug.amountPerDose = item.amountPerDose.trimmingCharacters(in: .whitespacesAndNewlines)
            drug.timesPerDay = item.timesPerDay
            drug.days = item.days
            context.insert(drug)
            drug.prescription = prescription
        }
    }

    static func delete(_ prescription: Prescription, context: ModelContext) {
        context.delete(prescription)
        commit(context)
    }

    static func commit(_ context: ModelContext) {
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        onDataChanged?()
    }

    private static func add(_ entry: Entry, to person: Person, context: ModelContext) -> Entry {
        let episode = ensureEpisode(for: person, at: entry.timestamp, context: context)
        context.insert(entry)
        entry.episode = episode
        commit(context)
        return entry
    }

    static func people(in context: ModelContext) -> [Person] {
        (try? context.fetch(FetchDescriptor<Person>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }

    static func person(id: UUID, in context: ModelContext) -> Person? {
        var descriptor = FetchDescriptor<Person>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// First-launch content: one "Me" profile plus medication *names* only (no intervals, no doses).
    static func seedIfNeeded(settings: AppSettings, context: ModelContext) {
        guard !settings.didSeed else { return }
        if people(in: context).isEmpty {
            let me = Person(name: String(localized: "Me"), emoji: "🙂", isSelf: true, sortIndex: 0, colorIndex: 2)
            context.insert(me)
            settings.selectedPersonID = me.id
        }
        let medCount = (try? context.fetchCount(FetchDescriptor<MedicationPreset>())) ?? 0
        if medCount == 0 {
            context.insert(MedicationPreset(name: String(localized: "Acetaminophen"), isFeverReducer: true, sortIndex: 0))
            context.insert(MedicationPreset(name: String(localized: "Ibuprofen"), isFeverReducer: true, sortIndex: 1))
        }
        settings.didSeed = true
        commit(context)
    }
}
