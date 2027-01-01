import Foundation
import LeeoKit

/// LeeoKit 계약. 의견 · 리뷰 요청 · 사용 통계 · 크래시 진단 · 백업이 여기서 켜진다.
/// 가족, 체온, 증상, 약, 건강 앱에서 읽은 값은 보내지 않는다.
enum MendSpec: LeeoAppSpec {
    static let appName = "Mend"
    static let developerEmail = "leeo@kakao.com"
    static let appGroups = ["group.com.leeo.mend"]
    /// Health records never go to iCloud (App Review Guideline 5.1.3). Backups stay on the device.
    static let vaultUsesICloud = false

    static let feedback = LeeoFeedbackConfig(
        containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
        appIdentifier: "com.leeo.mend"
    )

    private static let isKorean = Bundle.main.preferredLocalizations.first == "ko"
    static let legal = LeeoLegalConfig(
        privacyURL: URL(string: "https://m1zz.github.io/Mend/\(isKorean ? "ko/" : "en/")privacy.html")!,
        supportURL: URL(string: "https://m1zz.github.io/Mend/\(isKorean ? "ko/" : "en/")support.html")!,
        createsAccounts: false
    )

    /// The app's own `ProStore` sells these; LeeoKit only needs to know the model.
    static let monetization = LeeoMonetization.freemiumSubscription(LeeoSubscriptionConfig(
        productIDs: ProStore.productIDs,
        termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
        autoLoad: false
    ))
    static let analytics: any LeeoAnalytics = LeeoUsageAnalytics(spec: MendSpec.self)

    static let capabilities = LeeoCapabilities(
        implemented: [.crashReporting, .analytics, .feedbackChannel, .policyLinks, .supportPage, .backupExport, .darkMode, .automatedTests],
        notApplicable: [.accountDeletion: "계정이 없다."]
    )

    /// 앞으로 만들 기능. id 는 바꾸지 않는다.
    static var roadmap: [LeeoRoadmapItem] {[
        .init(id: "family.sharing", status: .planned,
              title: String(localized: "Care together"),
              detail: String(localized: "Keep one record with the people who look after your family.")),
    ]}
}
