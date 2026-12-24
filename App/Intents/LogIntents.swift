import AppIntents
import SwiftData

// Siri / Shortcuts / Spotlight / Action button: log without opening the app.

struct PersonEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Family member"
    static var defaultQuery = PersonQuery()

    var id: UUID
    var name: String
    var emoji: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(emoji) \(name)") }
}

struct PersonQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [PersonEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [PersonEntity] { all() }

    @MainActor
    private func all() -> [PersonEntity] {
        LogService.people(in: MendStore.shared.mainContext).map { PersonEntity(id: $0.id, name: $0.name, emoji: $0.emoji) }
    }
}

struct MedicationEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Medicine"
    static var defaultQuery = MedicationQuery()

    var id: UUID
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct MedicationQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [MedicationEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [MedicationEntity] { all() }

    @MainActor
    private func all() -> [MedicationEntity] {
        let presets = (try? MendStore.shared.mainContext.fetch(
            FetchDescriptor<MedicationPreset>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        return presets.map { MedicationEntity(id: $0.id, name: $0.name) }
    }
}

enum MendIntentError: Error, CustomLocalizedStringResourceConvertible {
    case personNotFound, medicationNotFound, outOfRange

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .personNotFound: "That family member no longer exists."
        case .medicationNotFound: "That medicine no longer exists."
        case .outOfRange: "That temperature looks out of range."
        }
    }
}

struct LogTemperatureIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Temperature"
    static var description = IntentDescription("Adds a temperature reading to the current sick episode.")

    @Parameter(title: "Person") var person: PersonEntity
    @Parameter(title: "Temperature") var temperature: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let unit = AppSettings().unit
        // Accept either unit: values above 50 are treated as Fahrenheit.
        let celsius = temperature > 50 ? TemperatureUnit.fahrenheit.toCelsius(temperature) : temperature
        guard (33...44).contains(celsius) else { throw MendIntentError.outOfRange }
        let context = MendStore.shared.mainContext
        guard let p = LogService.person(id: person.id, in: context) else { throw MendIntentError.personNotFound }
        LogService.logTemperature(celsius, for: p, context: context)
        return .result(dialog: "Logged \(unit.format(celsius: celsius)) for \(p.name).")
    }
}

struct LogMedicationIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Medicine"
    static var description = IntentDescription("Records that a medicine was given, using the amount and interval saved in My medicines.")

    @Parameter(title: "Person") var person: PersonEntity
    @Parameter(title: "Medicine") var medication: MedicationEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = MendStore.shared.mainContext
        guard let p = LogService.person(id: person.id, in: context) else { throw MendIntentError.personNotFound }
        let medID = medication.id
        guard let preset = try? context.fetch(FetchDescriptor<MedicationPreset>(predicate: #Predicate { $0.id == medID })).first
        else { throw MendIntentError.medicationNotFound }
        LogService.logMedication(preset.name, doseText: preset.defaultDoseText, minIntervalHours: preset.minIntervalHours,
                                 isFeverReducer: preset.isFeverReducer, for: p, context: context)
        if let h = preset.minIntervalHours {
            let next = Date.now.addingTimeInterval(h * 3600)
            return .result(dialog: "Logged \(preset.name) for \(p.name). The interval you set ends at \(Fmt.time(next)).")
        }
        return .result(dialog: "Logged \(preset.name) for \(p.name).")
    }
}

struct MendShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTemperatureIntent(),
            phrases: [
                "Log temperature in \(.applicationName)",
                "Log temperature for \(\.$person) in \(.applicationName)"
            ],
            shortTitle: "Log Temperature",
            systemImageName: "thermometer.medium"
        )
        AppShortcut(
            intent: LogMedicationIntent(),
            phrases: [
                "Log medicine in \(.applicationName)",
                "Log \(\.$medication) in \(.applicationName)"
            ],
            shortTitle: "Log Medicine",
            systemImageName: "pills"
        )
    }
}
