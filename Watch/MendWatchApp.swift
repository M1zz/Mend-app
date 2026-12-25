import SwiftUI
import WatchConnectivity

@main
struct MendWatchApp: App {
    @State private var session = WatchSession.shared

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "scene") == "temperature", let person = session.context?.people.first {
                NavigationStack { WatchTemperatureView(person: person) }.environment(session)
            } else if UserDefaults.standard.string(forKey: "scene") == "person", let person = session.context?.people.first {
                NavigationStack { WatchPersonView(person: person) }.environment(session)
            } else {
                WatchRootView().environment(session)
            }
            #else
            WatchRootView().environment(session)
            #endif
        }
    }
}

@Observable
final class WatchSession: NSObject, WCSessionDelegate {
    static let shared = WatchSession()

    private(set) var context: WatchContext?
    var lastSent: Date?

    private let cacheKey = "watchContextCache"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let cached = WatchContext(dictionary: [WatchContext.key: data]) {
            context = cached
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "demo") {
            context = .demo   // App Store screenshots
            return
        }
        #endif
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var unit: TemperatureUnit { TemperatureUnit(rawValue: context?.unitRaw ?? "") ?? .localeDefault }

    func send(_ message: WatchLogMessage) {
        WCSession.default.transferUserInfo(message.encoded())   // queued; delivered even if the phone is asleep
        lastSent = .now
    }

    private func apply(_ dict: [String: Any]) {
        guard let ctx = WatchContext(dictionary: dict) else { return }
        if let data = dict[WatchContext.key] as? Data { UserDefaults.standard.set(data, forKey: cacheKey) }
        DispatchQueue.main.async { self.context = ctx }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        apply(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(applicationContext)
    }
}

// MARK: - Views

struct WatchRootView: View {
    @Environment(WatchSession.self) private var session

    var body: some View {
        NavigationStack {
            if let people = session.context?.people, !people.isEmpty {
                List(people) { p in
                    NavigationLink(value: p) {
                        HStack {
                            Text(p.emoji)
                            Text(p.name)
                            Spacer()
                            if p.isSick { Circle().fill(.red).frame(width: 6, height: 6) }
                        }
                    }
                }
                .navigationTitle("Mend")
                .navigationDestination(for: WatchPerson.self) { WatchPersonView(person: $0) }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "iphone").font(.title2)
                    Text("Open Mend on your iPhone once to sync your family.")
                        .font(.body).multilineTextAlignment(.center)
                }
            }
        }
    }
}

struct WatchPersonView: View {
    @Environment(WatchSession.self) private var session
    let person: WatchPerson

    var body: some View {
        List {
            NavigationLink {
                WatchTemperatureView(person: person)
            } label: {
                Label("Temperature", systemImage: "thermometer.medium")
            }
            Section("Medicine") {
                ForEach(session.context?.medications ?? []) { med in
                    NavigationLink {
                        WatchMedicationConfirmView(person: person, medication: med)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(med.name)
                            if !med.doseText.isEmpty { Text(med.doseText).font(.body).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle(Text("\(person.emoji) \(person.name)"))
    }
}

struct WatchTemperatureView: View {
    @Environment(WatchSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let person: WatchPerson
    @State private var value: Double = 37.0
    @State private var ready = false

    var body: some View {
        let unit = session.unit
        let range: ClosedRange<Double> = unit == .celsius ? 34.0...42.5 : 93.0...108.5
        VStack(spacing: 8) {
            Text(String(format: "%.1f%@", value, unit.symbol))
                .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(unit.toCelsius(value) >= 38 ? Color.red : Color.primary)
                .focusable()
                .digitalCrownRotation($value, from: range.lowerBound, through: range.upperBound, by: 0.1,
                                      sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                .accessibilityLabel(Text("Temperature"))
                .accessibilityValue(Text(String(format: "%.1f%@", value, unit.symbol)))
            Text("Turn the Digital Crown").font(.body).foregroundStyle(.secondary)
            Button("Save") {
                session.send(WatchLogMessage(kind: .temperature, personID: person.id, timestamp: .now,
                                             temperatureC: unit.toCelsius((value * 10).rounded() / 10)))
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .onAppear {
            guard !ready else { return }
            let c = session.context?.lastTemperatureC[person.id] ?? 37.0
            value = (unit.fromCelsius(c) * 10).rounded() / 10
            ready = true
        }
    }
}

struct WatchMedicationConfirmView: View {
    @Environment(WatchSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let person: WatchPerson
    let medication: WatchMedication

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(medication.name).font(.headline)
                if !medication.doseText.isEmpty { Text(medication.doseText).font(.body) }
                Text("Record that this was given to \(person.name) now?")
                    .font(.body).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Given now") {
                    session.send(WatchLogMessage(kind: .medication, personID: person.id, timestamp: .now,
                                                 medicationID: medication.id))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
        }
    }
}

#if DEBUG
extension WatchContext {
    static var demo: WatchContext {
        let ko = Locale.current.language.languageCode == .korean
        let child = WatchPerson(id: UUID(), name: ko ? "민아" : "Mina", emoji: "👧", isSick: true)
        return WatchContext(
            people: [child,
                     WatchPerson(id: UUID(), name: ko ? "나" : "Me", emoji: "🙂", isSick: true),
                     WatchPerson(id: UUID(), name: ko ? "지훈" : "Alex", emoji: "👨", isSick: false)],
            medications: [WatchMedication(id: UUID(), name: ko ? "아세트아미노펜" : "Acetaminophen", doseText: "", isFeverReducer: true),
                          WatchMedication(id: UUID(), name: ko ? "이부프로펜" : "Ibuprofen", doseText: "", isFeverReducer: true)],
            unitRaw: ko ? "celsius" : "fahrenheit", lastTemperatureC: [child.id: 38.4])
    }
}
#endif
