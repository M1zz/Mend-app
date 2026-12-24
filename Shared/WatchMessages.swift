import Foundation

// Wire format between the iPhone app and the Watch app (WatchConnectivity).
// Kept dependency-free so the Watch target doesn't need SwiftData.

struct WatchPerson: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var emoji: String
    var isSick: Bool
}

struct WatchMedication: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var doseText: String
    var minIntervalHours: Double?
    var isFeverReducer: Bool
}

struct WatchContext: Codable, Sendable {
    static let key = "context"

    var people: [WatchPerson]
    var medications: [WatchMedication]
    var unitRaw: String
    var lastTemperatureC: [UUID: Double]

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    init(people: [WatchPerson], medications: [WatchMedication], unitRaw: String, lastTemperatureC: [UUID: Double]) {
        self.people = people
        self.medications = medications
        self.unitRaw = unitRaw
        self.lastTemperatureC = lastTemperatureC
    }

    init?(dictionary: [String: Any]) {
        guard let data = dictionary[Self.key] as? Data,
              let value = try? JSONDecoder().decode(WatchContext.self, from: data) else { return nil }
        self = value
    }
}

struct WatchLogMessage: Codable, Sendable {
    static let key = "log"

    enum Kind: String, Codable, Sendable { case temperature, medication }

    var kind: Kind
    var personID: UUID
    var timestamp: Date
    var temperatureC: Double?
    var medicationID: UUID?

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    init(kind: Kind, personID: UUID, timestamp: Date, temperatureC: Double? = nil, medicationID: UUID? = nil) {
        self.kind = kind
        self.personID = personID
        self.timestamp = timestamp
        self.temperatureC = temperatureC
        self.medicationID = medicationID
    }

    init?(dictionary: [String: Any]) {
        guard let data = dictionary[Self.key] as? Data,
              let value = try? JSONDecoder().decode(WatchLogMessage.self, from: data) else { return nil }
        self = value
    }
}
