import Foundation
import SwiftData

// All properties have defaults and relationships are optional so the schema stays CloudKit-compatible
// for a future sync release. Schema changes MUST go through a new VersionedSchema + migration stage:
// silent data loss on update is exactly what sank SickDays' ratings.

enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Person.self, Episode.self, Entry.self, MedicationPreset.self, SymptomPreset.self,
         Prescription.self, PrescribedDrug.self]
    }

    @Model
    final class Person {
        var id: UUID = UUID()
        var name: String = ""
        var emoji: String = "🙂"
        var isSelf: Bool = false
        var sortIndex: Int = 0
        var colorIndex: Int = 0
        var createdAt: Date = Date()
        @Relationship(deleteRule: .cascade, inverse: \Episode.person)
        var episodes: [Episode]? = []
        @Relationship(deleteRule: .cascade, inverse: \Prescription.person)
        var prescriptions: [Prescription]? = []

        init(name: String, emoji: String, isSelf: Bool = false, sortIndex: Int = 0, colorIndex: Int = 0) {
            self.name = name
            self.emoji = emoji
            self.isSelf = isSelf
            self.sortIndex = sortIndex
            self.colorIndex = colorIndex
        }
    }

    @Model
    final class Episode {
        var id: UUID = UUID()
        var title: String = ""
        var startedAt: Date = Date()
        var endedAt: Date?
        var person: Person?
        @Relationship(deleteRule: .cascade, inverse: \Entry.episode)
        var entries: [Entry]? = []
        /// Deleting an episode keeps the prescription with the person.
        @Relationship(deleteRule: .nullify, inverse: \Prescription.episode)
        var prescriptions: [Prescription]? = []

        init(startedAt: Date, title: String = "") {
            self.startedAt = startedAt
            self.title = title
        }
    }

    @Model
    final class Entry {
        var id: UUID = UUID()
        var timestamp: Date = Date()
        var kindRaw: String = "note"
        var temperatureC: Double?
        var symptomName: String?
        var severity: Int?
        var medicationName: String?
        var doseText: String?
        var minIntervalHours: Double?
        var isFeverReducer: Bool = false
        var note: String = ""
        var episode: Episode?

        init(kind: LogPoint.Kind, timestamp: Date) {
            self.kindRaw = kind.rawValue
            self.timestamp = timestamp
        }
    }

    /// One medicine bag / prescription, transcribed from a photo and confirmed by the user.
    @Model
    final class Prescription {
        var id: UUID = UUID()
        /// First day of the course (normally the dispensing date printed on the bag).
        var issuedAt: Date = Date()
        var pharmacy: String = ""
        @Attribute(.externalStorage) var photo: Data?
        var createdAt: Date = Date()
        var person: Person?
        var episode: Episode?
        @Relationship(deleteRule: .cascade, inverse: \PrescribedDrug.prescription)
        var drugs: [PrescribedDrug]? = []

        init(issuedAt: Date) {
            self.issuedAt = issuedAt
        }
    }

    @Model
    final class PrescribedDrug {
        var id: UUID = UUID()
        var name: String = ""
        /// As printed, e.g. "1정". Never computed.
        var amountPerDose: String = ""
        /// 0 = not set.
        var timesPerDay: Int = 0
        /// 0 = not set.
        var days: Int = 0
        var sortIndex: Int = 0
        var prescription: Prescription?

        init(name: String, sortIndex: Int = 0) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    final class MedicationPreset {
        var id: UUID = UUID()
        var name: String = ""
        var defaultDoseText: String = ""
        /// Entered by the user from the label or prescription. Never pre-filled by the app.
        var minIntervalHours: Double?
        var isFeverReducer: Bool = false
        var sortIndex: Int = 0

        init(name: String, isFeverReducer: Bool, sortIndex: Int = 0) {
            self.name = name
            self.isFeverReducer = isFeverReducer
            self.sortIndex = sortIndex
        }
    }

    @Model
    final class SymptomPreset {
        var id: UUID = UUID()
        var name: String = ""
        var sortIndex: Int = 0

        init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }
}

typealias Person = SchemaV1.Person
typealias Episode = SchemaV1.Episode
typealias Entry = SchemaV1.Entry
typealias MedicationPreset = SchemaV1.MedicationPreset
typealias SymptomPreset = SchemaV1.SymptomPreset
typealias Prescription = SchemaV1.Prescription
typealias PrescribedDrug = SchemaV1.PrescribedDrug

enum MendMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

// MARK: - Convenience

extension Entry {
    var kind: LogPoint.Kind {
        get { LogPoint.Kind(rawValue: kindRaw) ?? .note }
        set { kindRaw = newValue.rawValue }
    }

    var logPoint: LogPoint {
        LogPoint(date: timestamp, kind: kind, temperatureC: temperatureC, symptomName: symptomName,
                 severity: severity, medicationName: medicationName, minIntervalHours: minIntervalHours,
                 isFeverReducer: isFeverReducer)
    }
}

extension Episode {
    var isActive: Bool { endedAt == nil }
    var sortedEntries: [Entry] { (entries ?? []).sorted { $0.timestamp < $1.timestamp } }
    var logPoints: [LogPoint] { sortedEntries.map(\.logPoint) }
    var latestTemperature: Entry? {
        (entries ?? []).filter { $0.kind == .temperature }.max { $0.timestamp < $1.timestamp }
    }
}

extension Person {
    var activeEpisode: Episode? {
        (episodes ?? []).filter(\.isActive).max { $0.startedAt < $1.startedAt }
    }
    var sortedEpisodes: [Episode] {
        (episodes ?? []).sorted { $0.startedAt > $1.startedAt }
    }
    var displayName: String { "\(emoji) \(name)" }

    var sortedPrescriptions: [Prescription] {
        (prescriptions ?? []).sorted { $0.issuedAt > $1.issuedAt }
    }

    /// Medicines whose course covers `day`.
    func currentDrugs(on day: Date) -> [PrescribedDrug] {
        sortedPrescriptions.flatMap { p in
            p.sortedDrugs.filter { PrescriptionSchedule.isActive(start: p.issuedAt, days: $0.days, on: day) && $0.days > 0 }
        }
    }
}

extension Prescription {
    var sortedDrugs: [PrescribedDrug] { (drugs ?? []).sorted { $0.sortIndex < $1.sortIndex } }
    /// Longest course among the medicines; 0 when no medicine has its days set.
    var courseDays: Int { (drugs ?? []).map(\.days).max() ?? 0 }
    var endDate: Date { PrescriptionSchedule.endDate(start: issuedAt, days: courseDays) }

    var draft: PrescriptionDraft {
        var d = PrescriptionDraft()
        d.issuedAt = issuedAt
        d.pharmacy = pharmacy
        d.photo = photo
        d.drugs = sortedDrugs.map {
            DrugDraft(id: $0.id, name: $0.name, amountPerDose: $0.amountPerDose, timesPerDay: $0.timesPerDay, days: $0.days)
        }
        return d
    }
}

/// Built-in symptom keys. Stored in English; displayed through the string catalog.
enum DefaultSymptoms {
    static let all = [
        "Cough", "Runny nose", "Stuffy nose", "Sore throat", "Headache", "Stomachache",
        "Vomiting", "Diarrhea", "Rash", "Fatigue", "Low appetite", "Chills", "Body aches", "Earache"
    ]
}
