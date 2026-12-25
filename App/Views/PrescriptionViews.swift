import PhotosUI
import SwiftData
import SwiftUI
import VisionKit

// MARK: - Scan flow

/// Photo of a medicine bag -> recognized fields -> review -> save.
struct PrescriptionScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    let person: Person

    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var isReading = false
    @State private var draft: PrescriptionDraft?
    @State private var readNothing = false

    var body: some View {
        if let draft {
            PrescriptionEditor(person: person, draft: draft, existing: nil, readNothing: readNothing)
        } else {
            NavigationStack {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 64))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Take one photo of the medicine bag")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text("Mend reads the medicine names, amounts and days printed on it. You check the result before it is saved.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if isReading {
                        ProgressView("Reading the bag…")
                    } else {
                        if VNDocumentCameraViewController.isSupported {
                            Button {
                                showCamera = true
                            } label: {
                                Label("Take photo", systemImage: "camera").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Label("Choose from Photos", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button("Type it in instead") {
                            var empty = PrescriptionDraft()
                            empty.drugs = [DrugDraft()]
                            draft = empty
                        }
                        .padding(.top, 4)
                    }
                }
                .controlSize(.large)
                .padding()
                .navigationTitle("Scan medicine bag")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
                .fullScreenCover(isPresented: $showCamera) {
                    DocumentCamera { image in
                        showCamera = false
                        if let image { read(image) }
                    }
                    .ignoresSafeArea()
                }
                .onChange(of: photoItem) { _, item in
                    guard let item else { return }
                    isReading = true
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                            read(image)
                        } else {
                            isReading = false
                        }
                    }
                }
            }
        }
    }

    private func read(_ image: UIImage) {
        isReading = true
        Task {
            let scan = await BagScanner.scan(image)
            var result = PrescriptionDraft(scan: scan, photo: image.downscaledJPEG())
            readNothing = result.drugs.isEmpty
            if result.drugs.isEmpty { result.drugs = [DrugDraft()] }
            isReading = false
            draft = result
        }
    }
}

private struct DocumentCamera: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish(nil) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(nil)
        }
    }
}

extension UIImage {
    /// Keeps the stored photo small enough to live in the database.
    func downscaledJPEG(maxSide: CGFloat = 1600) -> Data? {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return image.jpegData(compressionQuality: 0.7)
    }
}

// MARK: - Review / edit

struct PrescriptionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let person: Person
    @State var draft: PrescriptionDraft
    let existing: Prescription?
    var readNothing = false

    var body: some View {
        NavigationStack {
            Form {
                if readNothing {
                    Section {
                        Label("Couldn't read the medicines from this photo. Type them in from the bag.",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                if let photo = draft.photo, let image = UIImage(data: photo) {
                    Section {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Photo of the medicine bag")
                    }
                }

                Section {
                    DatePicker("First day", selection: $draft.issuedAt, displayedComponents: .date)
                    TextField("Pharmacy (optional)", text: $draft.pharmacy)
                } footer: {
                    Text("Usually the date the medicine was dispensed.")
                }

                ForEach($draft.drugs) { $drug in
                    Section {
                        TextField("Medicine name", text: $drug.name)
                        TextField("Amount each time (as printed)", text: $drug.amountPerDose)
                        Stepper(value: $drug.timesPerDay, in: 0...12) {
                            if drug.timesPerDay > 0 {
                                Text(DrugText.frequency(drug.timesPerDay))
                            } else {
                                Text("Times a day: not set").foregroundStyle(.secondary)
                            }
                        }
                        Stepper(value: $drug.days, in: 0...365) {
                            if drug.days == 1 {
                                Text("For 1 day")
                            } else if drug.days > 0 {
                                Text("For \(Fmt.int(drug.days)) days")
                            } else {
                                Text("Days: not set").foregroundStyle(.secondary)
                            }
                        }
                        if drug.days > 0 {
                            LabeledContent("Period") {
                                Text("\(Fmt.day(draft.issuedAt)) – \(Fmt.day(PrescriptionSchedule.endDate(start: draft.issuedAt, days: drug.days)))")
                            }
                        }
                        if draft.drugs.count > 1 {
                            Button("Remove this medicine", role: .destructive) {
                                draft.drugs.removeAll { $0.id == drug.id }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        draft.drugs.append(DrugDraft())
                    } label: {
                        Label("Add medicine", systemImage: "plus")
                    }
                } footer: {
                    Text("Check every line against the bag. Mend only copies what is printed; it never suggests amounts.")
                }
            }
            .navigationTitle(existing == nil ? "Check the details" : "Edit prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let existing {
                            LogService.update(existing, with: draft, context: context)
                        } else {
                            LogService.savePrescription(draft, for: person, context: context)
                        }
                        dismiss()
                    }
                    .disabled(draft.cleanedDrugs.isEmpty)
                }
            }
        }
    }
}

// MARK: - Display

enum DrugText {
    static func frequency(_ timesPerDay: Int) -> String {
        timesPerDay == 1 ? String(localized: "once a day") : String(localized: "\(Fmt.int(timesPerDay)) times a day")
    }
}

/// One prescribed medicine: what, how much, from when to when.
struct DrugCourseRow: View {
    let drug: PrescribedDrug
    var now: Date = .now

    var body: some View {
        let start = drug.prescription?.issuedAt ?? now
        VStack(alignment: .leading, spacing: 4) {
            Text(drug.name).font(.body.weight(.semibold))
            if let dose = doseLine { Text(dose) }
            if drug.days > 0 {
                let end = PrescriptionSchedule.endDate(start: start, days: drug.days)
                let left = PrescriptionSchedule.daysLeft(start: start, days: drug.days, on: now)
                Text("\(Fmt.day(start)) – \(Fmt.day(end)) · \(status(left: left, end: end))")
                    .foregroundStyle(.secondary)
                if left > 0 {
                    ProgressView(value: Double(drug.days - left + 1), total: Double(drug.days))
                        .accessibilityHidden(true)
                }
            } else {
                Text("From \(Fmt.day(start)) · days not set").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var doseLine: String? {
        let amount = drug.amountPerDose.trimmingCharacters(in: .whitespaces)
        switch (amount.isEmpty, drug.timesPerDay > 0) {
        case (false, true): return "\(amount) · \(DrugText.frequency(drug.timesPerDay))"
        case (true, true): return DrugText.frequency(drug.timesPerDay)
        case (false, false): return amount
        case (true, false): return nil
        }
    }

    private func status(left: Int, end: Date) -> String {
        if left > 1 { return String(localized: "\(Fmt.int(left)) days left") }
        if left == 1 { return String(localized: "last day") }
        return Calendar.current.startOfDay(for: now) > end ? String(localized: "finished") : String(localized: "not started")
    }
}

/// Home card: medicines whose course covers today.
struct CurrentMedicinesCard: View {
    let person: Person

    var body: some View {
        let drugs = person.currentDrugs(on: .now)
        if !drugs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label("Taking now", systemImage: "pills.fill").font(.headline)
                ForEach(drugs) { drug in
                    if let prescription = drug.prescription {
                        NavigationLink {
                            PrescriptionDetailView(prescription: prescription)
                        } label: {
                            HStack {
                                DrugCourseRow(drug: drug)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
        }
    }
}

struct PrescriptionListRow: View {
    let prescription: Prescription

    var body: some View {
        let drugs = prescription.sortedDrugs
        VStack(alignment: .leading, spacing: 2) {
            Text(drugs.map(\.name).joined(separator: ", "))
                .font(.body.weight(.semibold))
                .lineLimit(2)
            Text(periodText).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var periodText: String {
        let start = Fmt.day(prescription.issuedAt)
        let who = prescription.person?.name ?? ""
        guard prescription.courseDays > 0 else { return "\(who) · \(start)" }
        return "\(who) · \(start) – \(Fmt.day(prescription.endDate))"
    }
}

struct PrescriptionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let prescription: Prescription
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        List {
            if let photo = prescription.photo, let image = UIImage(data: photo) {
                Section {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Photo of the medicine bag")
                }
            }
            Section {
                LabeledContent("First day", value: prescription.issuedAt.formatted(date: .abbreviated, time: .omitted))
                if prescription.courseDays > 0 {
                    LabeledContent("Last day", value: prescription.endDate.formatted(date: .abbreviated, time: .omitted))
                }
                if !prescription.pharmacy.isEmpty {
                    LabeledContent("Pharmacy", value: prescription.pharmacy)
                }
            }
            Section("Medicines") {
                ForEach(prescription.sortedDrugs) { DrugCourseRow(drug: $0) }
            }
            Section {
                Button("Edit") { editing = true }
                Button("Delete prescription", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(prescription.person.map { "\($0.emoji) \($0.name)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editing) {
            if let person = prescription.person {
                PrescriptionEditor(person: person, draft: prescription.draft, existing: prescription)
            }
        }
        .confirmationDialog("Delete this prescription?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let target = prescription
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    LogService.delete(target, context: context)
                }
            }
        }
    }
}
