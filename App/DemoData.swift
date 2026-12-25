#if DEBUG
import SwiftData
import SwiftUI

/// Launch with `-demo YES` to fill an empty store with a sample household (App Store screenshots, UI checks).
/// `-scene prescription` / `-scene episode` opens that screen directly. Debug builds only.
@MainActor
enum DemoData {
    private static var isKorean: Bool { Locale.current.language.languageCode == .korean }
    private static func t(_ ko: String, _ en: String) -> String { isKorean ? ko : en }

    static func seedIfRequested(context: ModelContext) {
        guard UserDefaults.standard.bool(forKey: "demo"), let me = LogService.people(in: context).first,
              (me.episodes ?? []).isEmpty else { return }
        let cal = Calendar.current
        func ago(_ days: Int, _ hour: Int) -> Date {
            cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: -days, to: .now)!)!
        }
        let child = Person(name: t("민아", "Mina"), emoji: "👧", sortIndex: 1, colorIndex: 1)
        let partner = Person(name: t("지훈", "Alex"), emoji: "👨", sortIndex: 2, colorIndex: 3)
        context.insert(child)
        context.insert(partner)

        // Child: a finished flu with a full temperature curve.
        let curve: [(Int, Int, Double)] = [(9, 20, 38.4), (8, 7, 39.1), (8, 13, 38.6), (8, 21, 39.0),
                                           (7, 8, 38.2), (7, 19, 38.4), (6, 8, 37.6), (6, 20, 37.4), (5, 9, 36.8)]
        for (d, h, c) in curve { LogService.logTemperature(c, for: child, at: ago(d, h), context: context) }
        for (d, name) in [(9, "Fatigue"), (8, "Cough"), (8, "Sore throat"), (7, "Cough"), (6, "Cough")] {
            LogService.logSymptom(name, severity: 2, for: child, at: ago(d, 12), context: context)
        }
        if let flu = child.activeEpisode {
            flu.title = t("독감", "Flu")
            LogService.endEpisode(flu, at: ago(4, 9), context: context)
        }
        // Partner caught it next.
        LogService.logTemperature(38.1, for: partner, at: ago(6, 21), context: context)
        LogService.logSymptom("Body aches", severity: 2, for: partner, at: ago(6, 21), context: context)
        if let ep = partner.activeEpisode { LogService.endEpisode(ep, at: ago(3, 9), context: context) }

        // Older illnesses, so the yearly view has something to show.
        for (start, days, symptom) in [(75, 4, "Runny nose"), (140, 3, "Stomachache"), (250, 5, "Cough")] {
            LogService.logSymptom(symptom, severity: 1, for: me, at: ago(start, 10), context: context)
            if let ep = me.activeEpisode { LogService.endEpisode(ep, at: ago(start - days + 1, 20), context: context) }
        }

        // Me: sick now, with a bag from the pharmacy.
        LogService.logTemperature(38.3, for: me, at: ago(1, 9), context: context)
        LogService.logSymptom("Sore throat", severity: 2, for: me, at: ago(1, 9), context: context)
        LogService.logSymptom("Cough", severity: 1, for: me, at: ago(1, 20), context: context)
        LogService.logTemperature(37.2, for: me, at: ago(1, 21), context: context)
        var bag = PrescriptionDraft()
        bag.issuedAt = ago(1, 11)
        bag.pharmacy = t("우리동네약국", "Corner Pharmacy")
        bag.drugs = [
            DrugDraft(name: t("아세트아미노펜정 500mg", "Acetaminophen 500 mg"), amountPerDose: t("1정", "1 tablet"), timesPerDay: 3, days: 3),
            DrugDraft(name: t("암브록솔시럽", "Ambroxol syrup"), amountPerDose: "10ml", timesPerDay: 3, days: 3),
            DrugDraft(name: t("세티리진정 10mg", "Cetirizine 10 mg"), amountPerDose: t("1정", "1 tablet"), timesPerDay: 1, days: 5),
        ]
        bag.photo = bagPhoto(bag).jpegData(compressionQuality: 0.9)
        LogService.savePrescription(bag, for: me, context: context)
    }

    private static func bagPhoto(_ bag: PrescriptionDraft) -> UIImage {
        let size = CGSize(width: 1200, height: 640)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            func draw(_ s: String, _ x: CGFloat, _ y: CGFloat, _ pt: CGFloat = 36, _ w: UIFont.Weight = .medium) {
                (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                    .font: UIFont.systemFont(ofSize: pt, weight: w), .foregroundColor: UIColor.darkGray])
            }
            draw(bag.pharmacy, 60, 40, 54, .bold)
            draw(bag.issuedAt.formatted(.iso8601.year().month().day()), 900, 56)
            for (i, h) in [t("약품명", "Medicine"), t("1회", "Each"), t("하루", "Daily"), t("일수", "Days")].enumerated() {
                draw(h, [60, 660, 880, 1040][i], 160, 34, .bold)
            }
            UIColor.gray.setFill()
            ctx.fill(CGRect(x: 60, y: 220, width: 1080, height: 3))
            for (i, d) in bag.drugs.enumerated() {
                let y = 260 + CGFloat(i) * 110
                draw(d.name, 60, y); draw(d.amountPerDose, 660, y)
                draw("\(d.timesPerDay)", 900, y); draw("\(d.days)", 1060, y)
            }
        }
    }
}

struct DemoScene: View {
    let name: String
    @Query(sort: \Person.sortIndex) private var people: [Person]

    var body: some View {
        NavigationStack {
            if name == "episode", let ep = people.dropFirst().first?.sortedEpisodes.first {
                EpisodeDetailView(episode: ep)
            } else if name == "prescription", let rx = people.first?.sortedPrescriptions.first {
                PrescriptionDetailView(prescription: rx)
            }
        }
    }
}
#endif
