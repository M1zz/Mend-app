import Foundation
import SwiftData
import WatchConnectivity

/// iPhone side of the Watch link. The Watch only sends tiny log messages; the iPhone owns the data.
@MainActor
final class PhoneSession: NSObject, WCSessionDelegate {
    static let shared = PhoneSession()
    weak var settings: AppSettings?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        LogService.onDataChanged = { [weak self] in self?.sendContext() }
    }

    func sendContext() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }

        let context = MendStore.shared.mainContext
        let people = LogService.people(in: context)
        let meds = (try? context.fetch(FetchDescriptor<MedicationPreset>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        var lastTemps: [UUID: Double] = [:]
        for p in people {
            if let c = p.activeEpisode?.latestTemperature?.temperatureC { lastTemps[p.id] = c }
        }
        let payload = WatchContext(
            people: people.map { WatchPerson(id: $0.id, name: $0.name, emoji: $0.emoji, isSick: $0.activeEpisode != nil) },
            medications: meds.map {
                WatchMedication(id: $0.id, name: $0.name, doseText: $0.defaultDoseText,
                                minIntervalHours: $0.minIntervalHours, isFeverReducer: $0.isFeverReducer)
            },
            unitRaw: (settings?.unit ?? TemperatureUnit.localeDefault).rawValue,
            lastTemperatureC: lastTemps
        )
        try? session.updateApplicationContext(payload.encoded())
    }

    private func handle(_ message: WatchLogMessage) {
        let context = MendStore.shared.mainContext
        guard let person = LogService.person(id: message.personID, in: context) else { return }
        switch message.kind {
        case .temperature:
            guard let c = message.temperatureC else { return }
            LogService.logTemperature(c, for: person, at: message.timestamp, context: context)
        case .medication:
            guard let medID = message.medicationID,
                  let preset = try? context.fetch(FetchDescriptor<MedicationPreset>(predicate: #Predicate { $0.id == medID })).first
            else { return }
            LogService.logMedication(preset.name, doseText: preset.defaultDoseText, minIntervalHours: preset.minIntervalHours,
                                     isFeverReducer: preset.isFeverReducer, for: person, at: message.timestamp, context: context)
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.sendContext() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sendContext() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let message = WatchLogMessage(dictionary: userInfo) else { return }
        Task { @MainActor in self.handle(message) }
    }
}
