import StoreKit
import SwiftData
import SwiftUI

enum AppLinks {
    static var privacy: URL {
        let lang = Locale.current.language.languageCode == .korean ? "ko" : "en"
        return URL(string: "https://m1zz.github.io/Mend/\(lang)/privacy.html")!
    }
}

struct PaywallView: View {
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @State private var purchasing = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Mend Pro").font(.largeTitle.bold())
                        Text("Logging, family profiles, timers and backups are free forever. Pro is for the moments you need more.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                Section {
                    Feature(icon: "doc.richtext", title: "Doctor report (PDF)",
                            detail: "Temperature curve, doses and symptoms on one page per episode.")
                    Feature(icon: "heart.text.square", title: "Apple Health signals",
                            detail: "See how your resting heart rate and HRV changed in the days before you got sick.")
                    Feature(icon: "calendar.badge.clock", title: "Range reports",
                            detail: "One report for the last 30, 90 or 365 days.")
                }
                Section {
                    if pro.products.isEmpty {
                        Text("Products are not available right now.").foregroundStyle(.secondary)
                    }
                    ForEach(pro.products, id: \.id) { product in
                        Button {
                            Task {
                                purchasing = true
                                defer { purchasing = false }
                                do {
                                    try await pro.purchase(product)
                                    if pro.isPro { dismiss() }
                                } catch {
                                    errorText = error.localizedDescription
                                }
                            }
                        } label: {
                            HStack {
                                Text(product.displayName)
                                Spacer()
                                Text(product.displayPrice).bold()
                            }
                        }
                        .disabled(purchasing)
                    }
                    Button("Restore purchases") { Task { await pro.restore(); if pro.isPro { dismiss() } } }
                    if let errorText { Text(errorText).font(.body).foregroundStyle(.red) }
                } footer: {
                    Text("The yearly plan renews automatically until you cancel it in your Apple Account settings.").font(.body)
                }
                Section {
                    Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link("Privacy Policy", destination: AppLinks.privacy)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private struct Feature: View {
        let icon: String
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).font(.title3).foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.body).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Pro: one PDF covering a person's episodes over a time range.
struct ReportSheet: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    let person: Person

    @State private var days = 90
    @State private var url: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Range", selection: $days) {
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: days) { url = nil }
                }
                Section {
                    let episodes = selectedEpisodes
                    if episodes.isEmpty {
                        Text("No episodes in this range.").foregroundStyle(.secondary)
                    } else if let url {
                        ShareLink(item: url) { Label("Share PDF", systemImage: "square.and.arrow.up") }
                    } else {
                        Button {
                            url = ReportRenderer.render(episodes: episodes, unit: settings.unit, thresholdC: settings.feverThresholdC)
                        } label: {
                            Label("Create report (\(Fmt.int(episodes.count)) episodes)", systemImage: "doc.richtext")
                        }
                    }
                }
            }
            .navigationTitle(Text("\(person.emoji) \(person.name)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private var selectedEpisodes: [Episode] {
        let from = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        return person.sortedEpisodes.filter { ($0.endedAt ?? .now) >= from }
    }
}
