import StoreKit
import StoreKitTest
import SwiftUI
import Testing
import UIKit
@testable import Mend

@MainActor
@Suite(.serialized) struct PaywallTests {
    /// Both plans load with the prices set in App Store Connect, and buying one unlocks Pro.
    @Test func plansLoadAndPurchaseUnlocksPro() async throws {
        let session = try makeSession()
        let pro = ProStore()
        pro.debugUnlock = false
        await pro.start()
        #expect(pro.products.map(\.id) == ProStore.productIDs)
        // The price people read. StoreKit's test server reports `price` for KRW in thousands.
        #expect(pro.products.map { $0.displayPrice.filter(\.isNumber) } == ["14000", "9900"])
        #expect(!pro.isPro)

        try saveScreenshotIfRequested(pro)

        _ = try await session.buyProduct(identifier: "com.leeo.mend.pro.lifetime")
        await pro.refresh()
        #expect(pro.isPro)
        session.clearTransactions()
    }

    private func makeSession() throws -> SKTestSession {
        let session = try SKTestSession(configurationFileNamed: "Mend")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        session.storefront = "KOR"
        session.locale = Locale(identifier: "ko_KR")
        return session
    }

    /// `TEST_RUNNER_PAYWALL_SHOT=/path.png xcodebuild test ...` writes the App Review screenshot of the paywall.
    private func saveScreenshotIfRequested(_ pro: ProStore) throws {
        guard let path = ProcessInfo.processInfo.environment["PAYWALL_SHOT"] else { return }
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PaywallView().environment(pro))
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        // Both plans sit below the feature list, so show the end of the page.
        let list = try #require(firstScrollView(in: window))
        list.setContentOffset(CGPoint(x: 0, y: list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height), animated: false)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(image.pngData()).write(to: URL(fileURLWithPath: path))
        window.isHidden = true
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap { firstScrollView(in: $0) }.first
    }
}
