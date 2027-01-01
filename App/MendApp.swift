import LeeoKit
import SwiftData
import SwiftUI

@main
struct MendApp: App {
    @State private var settings = AppSettings()
    @State private var pro = ProStore()
    @Environment(\.scenePhase) private var scenePhase

    /// Tests open their own StoreKit session, so the app must not connect to the real store first.
    private static var isRunningTests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    init() {
        // First, so a scheduled restore finishes before the store opens.
        LeeoKit.bootstrap(MendSpec.self)
        NotificationService.shared.install()
        PhoneSession.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(pro)
                .leeoCelebrations(appName: MendSpec.displayName)
                .leeoSatisfactionCheck(MendSpec.self)
                .leeoFeedbackReplyNotice(MendSpec.self)
                .task { if !Self.isRunningTests { await pro.start() } }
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
    #if DEBUG
    @State private var scene = ""
    #endif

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
            scene = UserDefaults.standard.string(forKey: "scene") ?? ""
            #endif
            PhoneSession.shared.settings = settings
            PhoneSession.shared.sendContext()
            BackupService.autoBackupIfNeeded(context: context)
        }
        #if DEBUG
        .fullScreenCover(isPresented: Binding(get: { !scene.isEmpty }, set: { if !$0 { scene = "" } })) {
            DemoScene(name: scene)
        }
        #endif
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
