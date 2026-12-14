import Foundation
import MenuBarCore
@testable import TMenuBar
import XCTest

final class ControlCenterSwitchesTests: XCTestCase {
    @MainActor
    func testInstalledGateRequiresTheApplicationBundleAndItsIdentity() {
        let id = SystemMenuBarBackend.bundleID
        XCTAssertTrue(SystemMenuBarBackend.isInstalledBundle(
            at: URL(fileURLWithPath: "/Applications/T-MenuBar.app"), identifier: id
        ))
        XCTAssertFalse(SystemMenuBarBackend.isInstalledBundle(
            at: URL(fileURLWithPath: "/Applications/Xcode.app"), identifier: "com.apple.dt.Xcode"
        ))
        XCTAssertFalse(SystemMenuBarBackend.isInstalledBundle(
            at: URL(fileURLWithPath: "/private/tmp/T-MenuBar.app"), identifier: id
        ))
    }

    @MainActor
    func testCollapsedEditsThroughContainerPreserveLiveActivitySettings() async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("TMenuBar-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let preferenceFolder = folder.appendingPathComponent("Library/Preferences", isDirectory: true)
        try fm.createDirectory(at: preferenceFolder, withIntermediateDirectories: true)
        let suite = "local.tmenubar.isolated.\(UUID().uuidString)"
        let file = preferenceFolder.appendingPathComponent("\(suite).plist")
        let rows: [Any] = [
            ["bundle": ["_0": "example.existing"]], ["isAllowed": true],
            ["bundle": ["_0": "example.macwhisper"]], ["isAllowed": true],
            ["bundle": ["_0": "example.unmanaged"]], ["isAllowed": false]
        ]
        let tracked = try PropertyListSerialization.data(fromPropertyList: rows, format: .binary, options: 0)
        let activityData = Data([0x01, 0x03, 0x05])
        let original: [String: Any] = ["trackedApplications": tracked, "presentedLocalLiveActivityApplications": activityData]
        try PropertyListSerialization.data(fromPropertyList: original, format: .binary, options: 0).write(to: file)

        let storage = ControlCenterSwitches(containerURL: folder, suiteName: suite)
        let journal = IntegrationJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.existing"])
        try session.setCollapsedMembership("example.macwhisper", included: true)
        XCTAssertEqual(try session.states(), [
            "example.existing": false, "example.macwhisper": false, "example.unmanaged": false
        ])
        XCTAssertEqual(journal.owned, ["example.existing", "example.macwhisper"])

        try session.setCollapsedMembership("example.existing", included: false)
        XCTAssertEqual(try session.states(), [
            "example.existing": true, "example.macwhisper": false, "example.unmanaged": false
        ])
        XCTAssertTrue(try session.switchCollapsedGroup(to: ["example.existing", "example.unmanaged"]))
        XCTAssertEqual(try session.states(), [
            "example.existing": false, "example.macwhisper": true, "example.unmanaged": false
        ])
        let collapsed = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        XCTAssertEqual(collapsed["presentedLocalLiveActivityApplications"] as? Data, activityData)
        try session.restore()
        XCTAssertEqual(try session.states(), [
            "example.existing": true, "example.macwhisper": true, "example.unmanaged": false
        ])
        let changed = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        XCTAssertEqual(changed["presentedLocalLiveActivityApplications"] as? Data, activityData)
    }
}

@MainActor
private final class IntegrationJournal: MenuBarSwitchJournal {
    var owned: Set<String> = []

    func readOwnedSwitches() throws -> Set<String> { owned }
    func saveOwnedSwitches(_ owners: Set<String>) throws { owned = owners }
}
