import SwiftData
import SwiftUI

@main
struct MendApp: App {
    @State private var settings = AppSettings()
    @State private var pro = ProStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        NotificationService.shared.install()
        PhoneSession.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(pro)
                .task { await pro.start() }
        }
        .modelContainer(MendStore.shared)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                BackupService.autoBackupIfNeeded(context: MendStore.shared.mainContext)
            }
        }
    }
}

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    /// `-tab 1` on the command line opens a given tab (screenshots, UI checks).
    @State private var tab = UserDefaults.standard.integer(forKey: "tab")

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "heart.text.square", value: 0) { HomeView() }
            Tab("History", systemImage: "calendar", value: 1) { HistoryView() }
            Tab("Insights", systemImage: "chart.xyaxis.line", value: 2) { InsightsView() }
            Tab("Settings", systemImage: "gearshape", value: 3) { SettingsView() }
        }
        .task {
            LogService.seedIfNeeded(settings: settings, context: context)
            #if DEBUG
            DemoData.seedIfRequested(context: context)
            #endif
            PhoneSession.shared.settings = settings
            PhoneSession.shared.sendContext()
            BackupService.autoBackupIfNeeded(context: context)
        }
    }
}

// MARK: - Shared UI helpers

enum PersonPalette {
    static let colors: [Color] = [.red, .orange, .blue, .green, .purple, .pink, .teal, .brown]
    static func color(_ index: Int) -> Color { colors[((index % colors.count) + colors.count) % colors.count] }
}

extension Person {
    var color: Color { PersonPalette.color(colorIndex) }
}

/// Displays a stored symptom key through the string catalog (custom symptoms fall back to their raw text).
struct SymptomText: View {
    let name: String
    var body: some View { Text(LocalizedStringKey(name)) }
}

extension String {
    var localizedSymptom: String { NSLocalizedString(self, comment: "Symptom name") }
}

enum Severity {
    static func label(_ value: Int) -> LocalizedStringKey {
        switch value {
        case 1: "Mild"
        case 2: "Moderate"
        default: "Severe"
        }
    }
}

struct MedicalDisclaimer: View {
    var body: some View {
        Text("Mend is a diary, not medical advice. It never calculates doses. Follow the label or your doctor, and seek care if you're worried.")
            .font(.body)
            .foregroundStyle(.secondary)
    }
}

#if DEBUG
/// Launch with `-demo YES` to fill an empty store with a sample illness (screenshots, UI checks).
@MainActor
enum DemoData {
    static func seedIfRequested(context: ModelContext) {
        guard UserDefaults.standard.bool(forKey: "demo"), let me = LogService.people(in: context).first,
              (me.episodes ?? []).isEmpty else { return }
        let cal = Calendar.current
        func ago(_ days: Int, _ hour: Int) -> Date {
            cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: -days, to: .now)!)!
        }
        var old = PrescriptionDraft()
        old.issuedAt = ago(40, 10)
        old.pharmacy = "온누리약국"
        old.drugs = [DrugDraft(name: "록소프로펜정", amountPerDose: "1정", timesPerDay: 3, days: 4),
                     DrugDraft(name: "레바미피드정", amountPerDose: "1정", timesPerDay: 3, days: 4)]
        LogService.savePrescription(old, for: me, context: context)

        LogService.logTemperature(38.6, for: me, at: ago(1, 21), context: context)
        LogService.logSymptom("Sore throat", severity: 2, for: me, at: ago(1, 21), context: context)
        LogService.logSymptom("Cough", severity: 1, for: me, at: ago(0, 8), context: context)
        LogService.logTemperature(37.8, for: me, at: ago(0, 8), context: context)
        var bag = PrescriptionDraft()
        bag.issuedAt = ago(1, 18)
        bag.pharmacy = "튼튼약국"
        bag.drugs = [DrugDraft(name: "타이레놀정500mg", amountPerDose: "1정", timesPerDay: 3, days: 3),
                     DrugDraft(name: "코대원에스시럽", amountPerDose: "20ml", timesPerDay: 3, days: 3),
                     DrugDraft(name: "슈다페드정", amountPerDose: "0.5정", timesPerDay: 2, days: 5)]
        LogService.savePrescription(bag, for: me, context: context)
    }
}
#endif
