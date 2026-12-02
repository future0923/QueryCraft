import Foundation
import XCTest
import SwiftUI
import UIKit
import QueryCraftMobileCore
@testable import QueryCraftMobileProof

@MainActor final class MobileCloudPresentationTests: XCTestCase {
    func testSyncControlsAndInboxAtNarrowWidthAndLargeType() async throws {
        let suite = "MobileCloudPresentationTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = URL.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let options = CloudSyncOptions(defaults: defaults), content = CloudPortableContent(url: root.appending(path: "inbox.json"))
        let draft = RecoverableDraft(id: UUID(), workspaceID: UUID(), connectionProfileID: UUID(), defaultDatabase: "business_database_long_name",
            sql: "SELECT account_id, display_name FROM example_accounts WHERE status = 'active'", createdAt: .now, updatedAt: .now)
        try content.collectDrafts([draft], origin: options.deviceID)
        try content.recordHistory("GET /example_index/_search\n{\"query\":{\"match_all\":{}}}", connectionID: draft.connectionProfileID)
        for large in [false, true] {
            let settings = NavigationStack {
                Form { CloudPortableSettingsSection(options: options, content: content) }.navigationTitle("iCloud 同步")
            }.dynamicTypeSize(large ? .accessibility3 : .large)
            try await render(settings, name: "sync-settings-" + (large ? "large" : "normal"), dark: large)
            try await render(CloudSyncScopeView(options: options).dynamicTypeSize(large ? .accessibility3 : .large),
                name: "sync-categories-" + (large ? "large" : "normal"), dark: large)
            try await render(CloudPortableInboxView(content: content).dynamicTypeSize(large ? .accessibility3 : .large),
                name: "sync-inbox-" + (large ? "large" : "normal"), dark: large)
        }
        XCTAssertFalse(options.syncDrafts); XCTAssertFalse(options.syncHistory)
        XCTAssertEqual(content.drafts.count, 1); XCTAssertEqual(content.history.count, 1)
    }
    private func render<V: View>(_ view: V, name: String, dark: Bool) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first(where: \.isKeyWindow), window = UIWindow(windowScene: scene)
        let width: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 500 : 320
        let host = UIHostingController(rootView: view.frame(width: width).frame(maxWidth: .infinity).mobileAppearance())
        window.rootViewController = host; window.overrideUserInterfaceStyle = dark ? .dark : .light; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(200)); host.view.layoutIfNeeded()
        let lists = descendants(host.view).compactMap { $0 as? UIScrollView }.filter { !$0.isHidden && $0.bounds.height > 100 }
        XCTAssertFalse(lists.isEmpty, "Sync content must remain scrollable at large text sizes")
        XCTAssertTrue(lists.allSatisfy { $0.bounds.width <= width + 1 }, "Keep content inside narrow phone / iPad split width")
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
}
