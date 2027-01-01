import LeeoKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ProStore.self) private var pro
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.sortIndex) private var people: [Person]
    @Query(sort: \MedicationPreset.sortIndex) private var meds: [MedicationPreset]
    @Query(sort: \SymptomPreset.sortIndex) private var customSymptoms: [SymptomPreset]

    @State private var editingPerson: Person?
    @State private var addingPerson = false
    @State private var exportURL: URL?
    @State private var csvURL: URL?
    @State private var importing = false
    @State private var message: String?
    @State private var showPaywall = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Family") {
                    ForEach(people) { p in
                        Button {
                            editingPerson = p
                        } label: {
                            HStack {
                                Circle().fill(p.color).frame(width: 10, height: 10).accessibilityHidden(true)
                                Text("\(p.emoji) \(p.name)").foregroundStyle(.primary)
                                Spacer()
                                if p.isSelf { Text("You").foregroundStyle(.secondary) }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { context.delete(people[i]) }
                        LogService.commit(context)
                    }
                    .onMove { from, to in
                        var ordered = people
                        ordered.move(fromOffsets: from, toOffset: to)
                        for (i, p) in ordered.enumerated() { p.sortIndex = i }
                        LogService.commit(context)
                    }
                    Button {
                        addingPerson = true
                    } label: {
                        Label("Add family member", systemImage: "person.badge.plus")
                    }
                }

                Section {
                    Picker("Temperature unit", selection: $settings.unit) {
                        Text("Celsius (°C)").tag(TemperatureUnit.celsius)
                        Text("Fahrenheit (°F)").tag(TemperatureUnit.fahrenheit)
                    }
                    let unit = settings.unit
                    Stepper(value: Binding(get: { unit.fromCelsius(settings.feverThresholdC) },
                                           set: { settings.feverThresholdC = unit.toCelsius($0) }),
                            in: unit.fromCelsius(37.5)...unit.fromCelsius(39.5), step: 0.1) {
                        LabeledContent("Fever threshold", value: unit.format(celsius: settings.feverThresholdC))
                    }
                    Stepper(value: $settings.feverFreeHours, in: 12...72, step: 1) {
                        LabeledContent("Fever-free hours needed") { Text("\(Fmt.hours(settings.feverFreeHours)) h") }
                    }
                } header: {
                    Text("Rules")
                } footer: {
                    Text("Daycares and schools set their own return rules. Enter yours; Mend only counts the time.")
                }

                Section("My medicines") {
                    ForEach(meds) { med in
                        NavigationLink {
                            MedicationEditView(preset: med)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(med.name)
                                if let h = med.minIntervalHours {
                                    Text("Min. interval \(Fmt.hours(h)) h").font(.body).foregroundStyle(.secondary)
                                } else {
                                    Text("No interval set").font(.body).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { context.delete(meds[i]) }
                        LogService.commit(context)
                    }
                }

                if !customSymptoms.isEmpty {
                    Section("My symptoms") {
                        ForEach(customSymptoms) { Text($0.name) }
                            .onDelete { offsets in
                                for i in offsets { context.delete(customSymptoms[i]) }
                                LogService.commit(context)
                            }
                    }
                }

                Section {
                    Button("Export backup (JSON)") {
                        exportURL = try? BackupService.exportBackupFile(context: context)
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Share backup file", systemImage: "square.and.arrow.up") }
                    }
                    Button("Import backup…") { importing = true }
                    Button("Export spreadsheet (CSV)") {
                        csvURL = try? BackupService.exportCSV(context: context, unit: settings.unit)
                    }
                    if let csvURL {
                        ShareLink(item: csvURL) { Label("Share CSV", systemImage: "tablecells") }
                    }
                    if let message { Text(message).font(.body).foregroundStyle(.secondary) }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Your records stay on this iPhone. A backup is also saved daily to Files › On My iPhone › Mend › Backups (last 14 days). Importing never deletes anything.")
                }

                Section("Mend Pro") {
                    if pro.isPro {
                        Label("Pro is unlocked. Thank you!", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button("See Pro features") { showPaywall = true }
                    }
                    Button("Restore purchases") { Task { await pro.restore() } }
                    #if DEBUG
                    Toggle("Debug: unlock Pro", isOn: Binding(get: { pro.debugUnlock }, set: { pro.debugUnlock = $0 }))
                    #endif
                }

                Section("Notifications") {
                    Button("Allow interval reminders") {
                        Task { _ = await NotificationService.shared.requestAuthorization() }
                    }
                }

                Section("Feedback & Support") {
                    NavigationLink(LeeoRoadmapText.entry) { LeeoRoadmapView<MendSpec>() }
                    LeeoSupportSection<MendSpec>()
                }

                Section {
                    MedicalDisclaimer()
                }
            }
            .navigationTitle("Settings")
            .toolbar { EditButton() }
            .sheet(item: $editingPerson) { PersonEditView(person: $0) }
            .sheet(isPresented: $addingPerson) { PersonEditView(person: nil) }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let count = try BackupService.restore(from: Data(contentsOf: url), context: context)
            message = String(localized: "Imported \(Fmt.int(count)) new entries.")
        } catch {
            message = String(localized: "Import failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Person editor

struct PersonEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.sortIndex) private var people: [Person]
    let person: Person?

    @State private var name = ""
    @State private var emoji = "🙂"
    @State private var colorIndex = 0
    @State private var isSelf = false

    private let emojiChoices = ["👶", "👧", "👦", "🧒", "👩", "👨", "👵", "👴", "🙂", "🐣"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Emoji", text: $emoji)
                        .onChange(of: emoji) { _, new in if new.count > 1 { emoji = String(new.suffix(1)) } }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(emojiChoices, id: \.self) { e in
                                Button(e) { emoji = e }
                                    .font(.title2)
                                    .padding(6)
                                    .background(emoji == e ? Color.accentColor.opacity(0.2) : .clear, in: Circle())
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Section("Color") {
                    HStack {
                        ForEach(PersonPalette.colors.indices, id: \.self) { i in
                            Circle()
                                .fill(PersonPalette.colors[i])
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(.primary, lineWidth: colorIndex == i ? 3 : 0))
                                .onTapGesture { colorIndex = i }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAddTraits(colorIndex == i ? .isSelected : [])
                                .accessibilityLabel("Color \(Fmt.int(i + 1))")
                        }
                    }
                }
                Section {
                    Toggle("This is me", isOn: $isSelf)
                } footer: {
                    Text("Apple Health signals are only read for the profile marked as you.")
                }
            }
            .navigationTitle(person == nil ? Text("New family member") : Text("Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let person {
                    name = person.name; emoji = person.emoji; colorIndex = person.colorIndex; isSelf = person.isSelf
                } else {
                    colorIndex = people.count % PersonPalette.colors.count
                }
            }
        }
    }

    private func save() {
        let target: Person
        if let person {
            target = person
        } else {
            target = Person(name: "", emoji: "🙂", sortIndex: people.count)
            context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.emoji = emoji.isEmpty ? "🙂" : emoji
        target.colorIndex = colorIndex
        if isSelf { for p in people where p.id != target.id { p.isSelf = false } }
        target.isSelf = isSelf
        LogService.commit(context)
        dismiss()
    }
}

// MARK: - Medication editor

struct MedicationEditView: View {
    @Bindable var preset: MedicationPreset
    @Environment(\.modelContext) private var context
    @State private var intervalText = ""

    var body: some View {
        Form {
            TextField("Name", text: $preset.name)
            TextField("Usual amount (from label or prescription)", text: $preset.defaultDoseText)
            HStack {
                Text("Minimum hours between doses")
                Spacer()
                TextField("hours", text: $intervalText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
            }
            Toggle("Fever reducer", isOn: $preset.isFeverReducer)
            Section {
                MedicalDisclaimer()
            }
        }
        .navigationTitle(preset.name)
        .onAppear { intervalText = preset.minIntervalHours.map { Fmt.hours($0) } ?? "" }
        .onDisappear {
            let v = Double(intervalText.replacingOccurrences(of: ",", with: "."))
            preset.minIntervalHours = (v ?? 0) > 0 ? v : nil
            LogService.commit(context)
        }
    }
}
