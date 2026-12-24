import SwiftData
import SwiftUI

struct LogSheet: View {
    let kind: LogKind
    let person: Person

    var body: some View {
        switch kind {
        case .temperature: TemperatureLogView(person: person)
        case .symptom: SymptomLogView(person: person)
        case .medication: MedicationLogView(person: person)
        case .note: NoteLogView(person: person)
        }
    }
}

/// Shared chrome for all log sheets.
private struct LogForm<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let person: Person
    let title: LocalizedStringKey
    let canSave: Bool
    let onSave: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            Form { content }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(title).font(.headline)
                            Text("\(person.emoji) \(person.name)").font(.body).foregroundStyle(.secondary)
                        }
                    }
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave()
                            dismiss()
                        }
                        .disabled(!canSave)
                    }
                }
        }
    }
}

// MARK: - Temperature

struct TemperatureLogView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    let person: Person

    @State private var value: Double = 0
    @State private var date = Date.now
    @State private var note = ""

    var body: some View {
        let unit = settings.unit
        LogForm(person: person, title: "Temperature", canSave: value > 0, onSave: save) {
            Section {
                Picker("Temperature", selection: $value) {
                    ForEach(unit.pickerValues, id: \.self) { v in
                        Text(String(format: "%.1f%@", v, unit.symbol)).tag(v)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()
            } footer: {
                if value > 0, unit.toCelsius(value) >= settings.feverThresholdC {
                    Text("At or above your fever threshold.").foregroundStyle(.red)
                }
            }
            Section {
                DatePicker("Time", selection: $date, in: ...Date.now)
                TextField("Note (optional)", text: $note, axis: .vertical)
            }
        }
        .onAppear {
            let lastC = person.activeEpisode?.latestTemperature?.temperatureC ?? 37.0
            let target = unit.fromCelsius(lastC)
            value = unit.pickerValues.min { abs($0 - target) < abs($1 - target) } ?? target
        }
    }

    private func save() {
        LogService.logTemperature(settings.unit.toCelsius(value), for: person, at: date, note: note, context: context)
    }
}

// MARK: - Symptoms

struct SymptomLogView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SymptomPreset.sortIndex) private var custom: [SymptomPreset]
    let person: Person

    @State private var selected: [String: Int] = [:]
    @State private var newSymptom = ""
    @State private var date = Date.now
    @State private var note = ""

    private var allSymptoms: [String] { DefaultSymptoms.all + custom.map(\.name) }

    var body: some View {
        LogForm(person: person, title: "Symptoms", canSave: !selected.isEmpty, onSave: save) {
            Section("Tap all that apply") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                    ForEach(allSymptoms, id: \.self) { name in
                        let isOn = selected[name] != nil
                        Button {
                            if isOn { selected[name] = nil } else { selected[name] = 1 }
                        } label: {
                            SymptomText(name: name)
                                .font(.body)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(isOn ? Color.orange.opacity(0.25) : Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
                HStack {
                    TextField("Add your own", text: $newSymptom)
                        .submitLabel(.done)
                        .onSubmit(addCustom)
                    Button("Add", action: addCustom)
                        .disabled(newSymptom.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            if !selected.isEmpty {
                Section("How bad?") {
                    ForEach(selected.keys.sorted(), id: \.self) { name in
                        Picker(selection: Binding(get: { selected[name] ?? 1 }, set: { selected[name] = $0 })) {
                            Text("Mild").tag(1)
                            Text("Moderate").tag(2)
                            Text("Severe").tag(3)
                        } label: {
                            SymptomText(name: name)
                        }
                    }
                }
            }

            Section {
                DatePicker("Time", selection: $date, in: ...Date.now)
                TextField("Note (optional)", text: $note, axis: .vertical)
            }
        }
    }

    private func addCustom() {
        let name = newSymptom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !allSymptoms.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            context.insert(SymptomPreset(name: name, sortIndex: custom.count))
        }
        selected[name] = 1
        newSymptom = ""
    }

    private func save() {
        for (name, severity) in selected {
            LogService.logSymptom(name, severity: severity, for: person, at: date, note: note, context: context)
        }
    }
}

// MARK: - Medication

struct MedicationLogView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MedicationPreset.sortIndex) private var presets: [MedicationPreset]
    let person: Person

    @State private var name = ""
    @State private var doseText = ""
    @State private var intervalText = ""
    @State private var isFeverReducer = false
    @State private var rememberPreset = true
    @State private var date = Date.now
    @State private var note = ""

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var intervalHours: Double? {
        Double(intervalText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private var intervalWarning: DoseStatus? {
        guard !trimmedName.isEmpty, let ep = person.activeEpisode else { return nil }
        let key = DoseScheduler.normalizedKey(trimmedName)
        return DoseScheduler.statuses(points: ep.logPoints, now: date)
            .first { $0.key == key && $0.isWaiting(now: date) }
    }

    var body: some View {
        LogForm(person: person, title: "Medicine", canSave: !trimmedName.isEmpty, onSave: save) {
            if !presets.isEmpty {
                Section("My medicines") {
                    ForEach(presets) { preset in
                        Button {
                            apply(preset)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(preset.name).foregroundStyle(.primary)
                                    if let h = preset.minIntervalHours {
                                        Text("Min. interval \(Fmt.hours(h)) h").font(.body).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if DoseScheduler.normalizedKey(preset.name) == DoseScheduler.normalizedKey(name) {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }

            Section {
                TextField("Medicine name", text: $name)
                TextField("Amount given (as on label or prescription)", text: $doseText)
                Toggle("Fever reducer", isOn: $isFeverReducer)
            } footer: {
                Text("Fever reducers pause the back-to-daycare timer.")
            }

            Section {
                HStack {
                    Text("Minimum hours between doses")
                    Spacer()
                    TextField("hours", text: $intervalText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                }
                Toggle("Save to My medicines", isOn: $rememberPreset)
            } footer: {
                Text("Copy this from the label or your prescription. Mend only reminds you when the interval you entered has passed; it never suggests amounts.")
            }

            if let warning = intervalWarning, let next = warning.nextAllowedAt {
                Section {
                    Label("Last dose of \(warning.medicationName) was at \(Fmt.time(warning.lastDoseAt)). The interval you set ends at \(Fmt.time(next)).",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                DatePicker("Time given", selection: $date, in: ...Date.now)
                TextField("Note (optional)", text: $note, axis: .vertical)
            }
        }
    }

    private func apply(_ preset: MedicationPreset) {
        name = preset.name
        doseText = preset.defaultDoseText
        intervalText = preset.minIntervalHours.map { Fmt.hours($0) } ?? ""
        isFeverReducer = preset.isFeverReducer
    }

    private func save() {
        let interval = (intervalHours ?? 0) > 0 ? intervalHours : nil
        if rememberPreset {
            let key = DoseScheduler.normalizedKey(trimmedName)
            if let existing = presets.first(where: { DoseScheduler.normalizedKey($0.name) == key }) {
                existing.defaultDoseText = doseText
                existing.minIntervalHours = interval
                existing.isFeverReducer = isFeverReducer
            } else {
                let preset = MedicationPreset(name: trimmedName, isFeverReducer: isFeverReducer, sortIndex: presets.count)
                preset.defaultDoseText = doseText
                preset.minIntervalHours = interval
                context.insert(preset)
            }
        }
        LogService.logMedication(trimmedName, doseText: doseText, minIntervalHours: interval,
                                 isFeverReducer: isFeverReducer, for: person, at: date, note: note, context: context)
    }
}

// MARK: - Note

struct NoteLogView: View {
    @Environment(\.modelContext) private var context
    let person: Person
    @State private var text = ""
    @State private var date = Date.now

    var body: some View {
        LogForm(person: person, title: "Note",
                canSave: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, onSave: save) {
            Section {
                TextField("What happened? (e.g. saw pediatrician, slept well)", text: $text, axis: .vertical)
                    .lineLimit(4...10)
            }
            Section {
                DatePicker("Time", selection: $date, in: ...Date.now)
            }
        }
    }

    private func save() {
        LogService.logNote(text, for: person, at: date, context: context)
    }
}
