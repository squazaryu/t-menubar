import Foundation
import MenuBarCore
import XCTest

final class MenuBarSwitchSessionTests: XCTestCase {
    @MainActor
    func testCollapsedProfileReplacesOnlyOwnedSwitchesInOneWrite() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])
        XCTAssertTrue(try session.switchCollapsedGroup(to: ["example.keep", "example.pre-disabled", "example.missing"]))
        XCTAssertEqual(storage.writes, 2)
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.keep": false, "example.pre-disabled": false
        ])
        XCTAssertEqual(journal.owned, ["example.keep"])
        XCTAssertFalse(try session.switchCollapsedGroup(to: []))
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.keep": true, "example.pre-disabled": false
        ])
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testProfileWriteFailureRestoresPriorVisibilityAndJournal() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])
        storage.failNextWriteAfterSaving = true

        XCTAssertThrowsError(try session.switchCollapsedGroup(to: ["example.keep"]))
        XCTAssertEqual(try session.states(), [
            "example.target": false, "example.keep": true, "example.pre-disabled": false
        ])
        XCTAssertEqual(journal.owned, ["example.target"])
    }

    @MainActor
    func testInterruptedProfileSwitchCanRecoverBothGroups() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])
        var staged: Set<String>?
        journal.afterSave = { if $0.count == 2 { staged = $0 } }
        XCTAssertTrue(try session.switchCollapsedGroup(to: ["example.keep"]))
        journal.owned = try XCTUnwrap(staged)
        // A new process may see the staged union before the journal's final write.
        try MenuBarSwitchSession(storage: storage, journal: journal).restore()
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.keep": true, "example.pre-disabled": false
        ])
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testCollapsedEditsPreserveOtherSwitchesAndOriginalRecoveryState() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])

        try session.setCollapsedMembership("example.keep", included: true)
        XCTAssertEqual(try session.states(), [
            "example.target": false, "example.keep": false, "example.pre-disabled": false
        ])
        XCTAssertEqual(journal.owned, ["example.target", "example.keep"])

        try session.setCollapsedMembership("example.target", included: false)
        try session.setCollapsedMembership("example.pre-disabled", included: true)
        try session.setCollapsedMembership("example.pre-disabled", included: false)
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.keep": false, "example.pre-disabled": false
        ])
        XCTAssertEqual(journal.owned, ["example.keep"])
        try session.restore()
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.keep": true, "example.pre-disabled": false
        ])
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testCollapsedAddFailureRollsBackOnlyTheEditedSwitch() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])
        storage.failNextWriteAfterSaving = true

        XCTAssertThrowsError(try session.setCollapsedMembership("example.keep", included: true))
        XCTAssertEqual(try session.states()["example.target"], false)
        XCTAssertEqual(try session.states()["example.keep"], true)
        XCTAssertEqual(journal.owned, ["example.target"])
    }

    @MainActor
    func testCollapsedRemoveFailureRestoresTheHiddenSwitchAndKeepsOwnership() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target", "example.keep"])
        journal.failNextSave = true

        XCTAssertThrowsError(try session.setCollapsedMembership("example.target", included: false))
        XCTAssertEqual(try session.states()["example.target"], false)
        XCTAssertEqual(try session.states()["example.keep"], false)
        XCTAssertEqual(journal.owned, ["example.target", "example.keep"])
    }

    @MainActor
    func testCollapsedAddDetectsConcurrentWriteWithoutClaimingIt() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])
        let independentlyHidden = try MenuBarPreferenceDocument(data: storage.data)
            .settingAllowed(["example.keep": false])
        journal.afterSave = { owners in
            if owners.contains("example.keep") { storage.data = independentlyHidden }
        }

        XCTAssertThrowsError(try session.setCollapsedMembership("example.keep", included: true))
        XCTAssertEqual(storage.writes, 1)
        XCTAssertEqual(journal.owned, ["example.target"])
        XCTAssertEqual(try session.states()["example.keep"], false)
    }

    @MainActor
    func testQuickRevealOwnsOnlyTheGroupAndPreservesRecovery() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target", "example.keep", "example.pre-disabled"])

        XCTAssertThrowsError(try session.setRevealed("example.pre-disabled", revealed: true))
        try session.setRevealed("example.target", revealed: true)
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.pre-disabled": false, "example.keep": false
        ])
        XCTAssertEqual(journal.owned, ["example.target", "example.keep"])

        try session.setRevealed("example.target", revealed: false)
        XCTAssertEqual(try session.states()["example.target"], false)
        try session.setRevealed("example.target", revealed: true)
        try session.restore()
        XCTAssertEqual(try session.states(), [
            "example.target": true, "example.pre-disabled": false, "example.keep": true
        ])
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testShowAllRestoresOnlyTheSwitchesChangedByHideAcrossSessions() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)

        try session.hide(["example.target", "example.pre-disabled"])
        XCTAssertEqual(journal.owned, ["example.target"])
        XCTAssertEqual(try session.states(), [
            "example.target": false, "example.pre-disabled": false, "example.keep": true
        ])

        storage.data = try MenuBarPreferenceDocument(data: storage.data).settingAllowed(["example.keep": false])
        let restarted = MenuBarSwitchSession(storage: storage, journal: journal)
        try restarted.restore()

        XCTAssertEqual(try restarted.states(), [
            "example.target": true, "example.pre-disabled": false, "example.keep": false
        ])
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testOnlyUnknownAppsFailBeforeWriting() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)

        XCTAssertThrowsError(try session.hide(["example.unknown"]))
        XCTAssertEqual(try session.states()["example.target"], true)
        XCTAssertEqual(storage.writes, 0)
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testUnknownAppDoesNotBlockOtherAppsInTheProfile() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)

        try session.hide(["example.target", "example.unknown"])
        XCTAssertEqual(try session.states()["example.target"], false)
        XCTAssertEqual(journal.owned, ["example.target"])
    }

    @MainActor
    func testErrorAfterPartialWriteRestoresOwnedSwitch() throws {
        let storage = try fixture(visible: true)
        storage.failNextWriteAfterSaving = true
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)

        XCTAssertThrowsError(try session.hide(["example.target"]))
        XCTAssertEqual(try session.states()["example.target"], true)
        XCTAssertTrue(journal.owned.isEmpty)
    }

    @MainActor
    func testRestoreFailureKeepsJournalForRetry() throws {
        let storage = try fixture(visible: true)
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        try session.hide(["example.target"])

        storage.failReads = true
        XCTAssertThrowsError(try session.restore())
        XCTAssertEqual(journal.owned, ["example.target"])

        storage.failReads = false
        try session.restore()
        XCTAssertEqual(try session.states()["example.target"], true)
    }

    @MainActor
    func testConcurrentSnapshotChangePreventsHideWithoutClaimingTheSwitch() throws {
        let storage = try fixture(visible: true)
        let changed = try MenuBarPreferenceDocument(data: storage.data).settingAllowed(["example.target": false])
        let journal = FakeSwitchJournal()
        let session = MenuBarSwitchSession(storage: storage, journal: journal)
        journal.afterSave = { if !$0.isEmpty { storage.data = changed } }

        XCTAssertThrowsError(try session.hide(["example.target"]))
        XCTAssertTrue(journal.owned.isEmpty)
        XCTAssertEqual(storage.writes, 0)
        XCTAssertEqual(try session.states()["example.target"], false)
    }

    @MainActor
    private func fixture(visible: Bool) throws -> FakeSwitchStorage {
        let fields: [Any] = [
            ["bundle": ["_0": "example.target"]], ["isAllowed": visible],
            ["bundle": ["_0": "example.pre-disabled"]], ["isAllowed": false],
            ["bundle": ["_0": "example.keep"]], ["isAllowed": true]
        ]
        return FakeSwitchStorage(data: try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0))
    }
}

@MainActor
private final class FakeSwitchStorage: MenuBarSwitchStorage {
    var data: Data
    var writes = 0
    var failNextWriteAfterSaving = false
    var failReads = false

    init(data: Data) { self.data = data }

    func read() throws -> Data {
        if failReads { throw CocoaError(.fileReadNoPermission) }
        return data
    }

    func write(_ data: Data) throws {
        writes += 1
        self.data = data
        if failNextWriteAfterSaving {
            failNextWriteAfterSaving = false
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

@MainActor
private final class FakeSwitchJournal: MenuBarSwitchJournal {
    var owned: Set<String> = []
    var afterSave: ((Set<String>) -> Void)?
    var failNextSave = false

    func readOwnedSwitches() -> Set<String> { owned }

    func saveOwnedSwitches(_ owners: Set<String>) throws {
        if failNextSave {
            failNextSave = false
            throw CocoaError(.fileWriteUnknown)
        }
        owned = owners
        afterSave?(owners)
    }
}
