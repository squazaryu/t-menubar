import CoreGraphics
import MenuBarCore
@testable import TMenuBar
import XCTest

final class GroupLayoutRowsTests: XCTestCase {
    private let strip = CGRect(x: -100, y: 30, width: 100, height: 24)

    func testAppAllowedByMacOSIsNotShownUnlessObservedOnThisDisplay() {
        let owners = [
            MenuBarOwner(id: "registered-only", name: "Registered only", isAllowed: true),
            MenuBarOwner(id: "observed", name: "Observed", isAllowed: true),
            MenuBarOwner(id: "other-display", name: "Other", isAllowed: true)
        ]
        let presence = MenuBarPresence(items: [
            NativeStatusItem(bundleID: "observed", bounds: CGRect(x: -50, y: 30, width: 18, height: 24)),
            NativeStatusItem(bundleID: "other-display", bounds: CGRect(x: 15, y: 30, width: 18, height: 24))
        ], strip: strip)
        let profile = GroupProfile(name: "Profile")
        XCTAssertEqual(GroupLayoutRows(profile: profile, owners: owners, presence: presence).visible, ["observed"])
        XCTAssertTrue(GroupLayoutRows(profile: profile, owners: owners, presence: nil).visible.isEmpty)
    }

    func testOnlyObservedManagedItemsRemainInHiddenLanesAndUnconfirmedSelectionsStaySaved() {
        let profile = GroupProfile(name: "Profile", selection: [
            "hidden": "Hidden", "never-seen": "Never seen", "ended": "Ended", "closed": "Closed"
        ])
        let owners = [
            MenuBarOwner(id: "hidden", name: "Hidden", isAllowed: false, isManaged: true),
            MenuBarOwner(id: "never-seen", name: "Never seen", isAllowed: false, isManaged: true),
            MenuBarOwner(id: "ended", name: "Ended", isAllowed: true)
        ]
        let presence = MenuBarPresence(items: [], strip: strip, previouslySeen: ["hidden", "ended", "closed"])
        let layout = GroupLayoutRows(profile: profile, owners: owners, presence: presence)
        XCTAssertEqual(layout.hidden, ["hidden"])
        XCTAssertEqual(Set(layout.savedUnconfirmed), ["never-seen", "ended", "closed"])
        XCTAssertEqual(profile.selection.count, 4)
    }

    func testObservedOrderUsesPositionAndDeduplicatesPerApp() {
        let presence = MenuBarPresence(items: [
            NativeStatusItem(bundleID: "app.b", bounds: CGRect(x: -20, y: 30, width: 12, height: 24)),
            NativeStatusItem(bundleID: "app.a", bounds: CGRect(x: -87, y: 30, width: 12, height: 24)),
            NativeStatusItem(bundleID: "app.a", bounds: CGRect(x: -55, y: 30, width: 12, height: 24))
        ], strip: strip, previouslySeen: ["previous"])
        XCTAssertEqual(presence.visibleIDs, ["app.a", "app.b"])
        XCTAssertEqual(presence.seenIDs, ["app.a", "app.b", "previous"])
    }
}
