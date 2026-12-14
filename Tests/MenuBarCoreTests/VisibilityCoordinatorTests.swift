import MenuBarCore
import XCTest

final class VisibilityCoordinatorTests: XCTestCase {
    @MainActor
    func testSelectionPersistsAndNewSessionStartsOpen() async throws {
        let suite = "TMenuBarTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = FakeMenuBarBackend()
        let first = VisibilityCoordinator(backend: backend, store: HiddenGroupStore(defaults: defaults))
        try first.select(id: "example.one", name: "One", included: true)
        try await first.hideGroup()
        XCTAssertTrue(first.isHidden)
        XCTAssertEqual(backend.held, ["example.one"])

        let nextBackend = FakeMenuBarBackend()
        let next = VisibilityCoordinator(backend: nextBackend, store: HiddenGroupStore(defaults: defaults))
        XCTAssertEqual(next.selection, ["example.one": "One"])
        XCTAssertFalse(next.isHidden)
        XCTAssertNil(nextBackend.held)
    }

    @MainActor
    func testShowAllReleasesAfterAccessibilityIsRevokedAndPreservesGroup() async throws {
        try await withCoordinator { coordinator, backend in
            try coordinator.select(id: "example.one", name: "One", included: true)
            try await coordinator.hideGroup()
            backend.blockers = ["Permission revoked"]

            try coordinator.showAll()

            XCTAssertNil(backend.held)
            XCTAssertFalse(coordinator.isHidden)
            XCTAssertEqual(coordinator.selection, ["example.one": "One"])
        }
    }

    @MainActor
    func testDeniedBackendIsNeverCalled() async throws {
        try await withCoordinator { coordinator, backend in
            try coordinator.select(id: "example.one", name: "One", included: true)
            backend.blockers = ["Permission denied"]

            do {
                try await coordinator.hideGroup()
                XCTFail("Expected refusal")
            } catch {
                XCTAssertEqual(error.localizedDescription, "Permission denied")
            }
            XCTAssertNil(backend.held)
            XCTAssertFalse(coordinator.isHidden)
        }
    }

    @MainActor
    func testAStaleHideReplyCannotOverrideShowAll() async throws {
        try await withCoordinator { coordinator, backend in
            try coordinator.select(id: "example.one", name: "One", included: true)
            var start: CheckedContinuation<Void, Never>?
            let operation = Task { @MainActor in try await coordinator.hideGroup() }
            await withCheckedContinuation { continuation in
                start = continuation
                backend.onPending = {
                    start?.resume()
                    start = nil
                }
            }

            try coordinator.showAll()
            backend.reply?.resume()
            backend.reply = nil
            do {
                try await operation.value
                XCTFail("Expected cancellation")
            } catch is CancellationError {
                XCTAssertFalse(coordinator.isHidden)
            }
        }
    }

    @MainActor
    func testReleaseFailureKeepsStateUntilRetry() async throws {
        try await withCoordinator { coordinator, backend in
            try coordinator.select(id: "example.one", name: "One", included: true)
            try await coordinator.hideGroup()
            backend.refuseRelease = true

            XCTAssertThrowsError(try coordinator.showAll())
            XCTAssertTrue(coordinator.isHidden)

            backend.refuseRelease = false
            try coordinator.showAll()
            XCTAssertFalse(coordinator.isHidden)
        }
    }

    @MainActor
    func testFailedCollapsedEditKeepsThePreviousMembershipAndCanBeRetried() async throws {
        try await withCoordinator { coordinator, backend in
            try coordinator.select(id: "example.one", name: "One", included: true)
            try await coordinator.hideGroup()
            backend.refuseEdit = true

            XCTAssertThrowsError(try coordinator.select(id: "example.two", name: "Two", included: true))
            XCTAssertEqual(coordinator.selection, ["example.one": "One"])
            XCTAssertEqual(backend.held, ["example.one"])

            backend.refuseEdit = false
            try coordinator.select(id: "example.two", name: "Two", included: true)
            XCTAssertEqual(coordinator.selection, ["example.one": "One", "example.two": "Two"])
            XCTAssertEqual(backend.held, ["example.one", "example.two"])
            XCTAssertTrue(coordinator.isHidden)
        }
    }

    @MainActor
    func testProfilesMigrateExistingGroupAndPersistIndependently() async throws {
        let suite = "TMenuBarTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HiddenGroupStore(defaults: defaults)
        store.apps = ["example.old": "Old"]
        let coordinator = VisibilityCoordinator(backend: FakeMenuBarBackend(), store: store)
        XCTAssertEqual(coordinator.activeProfileID, GroupProfile.baseID)
        XCTAssertEqual(coordinator.selection, ["example.old": "Old"])

        try coordinator.createProfile(name: "  Работа  ", copyCurrent: true)
        let copy = coordinator.activeProfileID
        XCTAssertEqual(coordinator.groups.profile(for: copy)?.name, "Работа")
        try coordinator.select(id: "example.old", name: "Old", included: false)
        try coordinator.select(id: "example.new", name: "New", included: true)
        XCTAssertThrowsError(try coordinator.createProfile(name: "работа", copyCurrent: false))
        XCTAssertThrowsError(try coordinator.renameProfile(id: copy, name: "  "))

        let reloaded = VisibilityCoordinator(backend: FakeMenuBarBackend(), store: store)
        XCTAssertEqual(reloaded.activeProfileID, copy)
        XCTAssertEqual(reloaded.selection, ["example.new": "New"])
        try reloaded.useProfile(id: GroupProfile.baseID)
        XCTAssertEqual(reloaded.selection, ["example.old": "Old"])
    }

    @MainActor
    func testDisplayBindingChoosesProfileAndRestoresManualSelection() async throws {
        try await withCoordinator { coordinator, _ in
            let builtIn = UUID()
            let external = UUID()
            let laptop = try XCTUnwrap(DisplaySetup(displayIDs: [builtIn]))
            let docked = try XCTUnwrap(DisplaySetup(displayIDs: [external, builtIn]))
            let mirrored = try XCTUnwrap(DisplaySetup(displayIDs: [builtIn, external, external]))
            XCTAssertEqual(docked, mirrored)
            XCTAssertNil(DisplaySetup(displayIDs: []))

            try coordinator.createProfile(name: "Стол", copyCurrent: false)
            let desk = coordinator.activeProfileID
            try coordinator.useProfile(id: GroupProfile.baseID)
            try coordinator.observeDisplaySetup(laptop)
            try coordinator.observeDisplaySetup(docked)
            try coordinator.setDisplayProfile(id: desk)
            XCTAssertEqual(coordinator.groups.manualID, GroupProfile.baseID)
            XCTAssertEqual(coordinator.activeProfileID, desk)
            try coordinator.observeDisplaySetup(laptop)
            XCTAssertEqual(coordinator.activeProfileID, GroupProfile.baseID)
            try coordinator.observeDisplaySetup(mirrored)
            XCTAssertEqual(coordinator.activeProfileID, desk)
            try coordinator.removeProfile(id: desk)
            XCTAssertEqual(coordinator.activeProfileID, GroupProfile.baseID)
            XCTAssertTrue(coordinator.groups.displayProfiles.isEmpty)
        }
    }

    @MainActor
    func testCollapsedProfileSwitchCommitsOnlyWhenBackendSucceeds() async throws {
        try await withCoordinator { coordinator, backend in
            try coordinator.select(id: "example.one", name: "One", included: true)
            try coordinator.createProfile(name: "Другая группа", copyCurrent: false)
            let other = coordinator.activeProfileID
            try coordinator.select(id: "example.two", name: "Two", included: true)
            try await coordinator.hideGroup()
            backend.refuseEdit = true

            XCTAssertThrowsError(try coordinator.useProfile(id: GroupProfile.baseID))
            XCTAssertEqual(coordinator.activeProfileID, other)
            XCTAssertEqual(coordinator.groups.manualID, other)
            XCTAssertEqual(backend.held, ["example.two"])
            XCTAssertTrue(coordinator.isHidden)

            backend.refuseEdit = false
            try coordinator.useProfile(id: GroupProfile.baseID)
            XCTAssertEqual(backend.held, ["example.one"])
            XCTAssertTrue(coordinator.isHidden)
            try coordinator.createProfile(name: "Пустая", copyCurrent: false)
            XCTAssertEqual(backend.held, [])
            XCTAssertFalse(coordinator.isHidden)
        }
    }

    @MainActor
    private func withCoordinator(
        _ check: (VisibilityCoordinator, FakeMenuBarBackend) async throws -> Void
    ) async throws {
        let suite = "TMenuBarTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let backend = FakeMenuBarBackend()
        let coordinator = VisibilityCoordinator(backend: backend, store: HiddenGroupStore(defaults: defaults))
        try await check(coordinator, backend)
    }
}

@MainActor
private final class FakeMenuBarBackend: MenuBarBackend {
    var blockers: [String] = []
    var held: Set<String>?
    var reply: CheckedContinuation<Void, Never>?
    var onPending: (() -> Void)?
    var refuseRelease = false
    var refuseEdit = false

    func hide(_ selectedBundleIDs: Set<String>) async throws {
        held = selectedBundleIDs
        if let onPending {
            await withCheckedContinuation { continuation in
                reply = continuation
                onPending()
            }
        }
    }

    func setCollapsedMembership(_ bundleID: String, included: Bool) throws {
        if refuseEdit { throw VisibilityFailure("Switch unavailable") }
        if included { held?.insert(bundleID) } else { held?.remove(bundleID) }
    }

    func showAll() throws {
        if refuseRelease { throw VisibilityReleaseFailure() }
        held = nil
    }

    func switchCollapsedGroup(to ids: Set<String>) throws -> Bool {
        if refuseEdit { throw VisibilityFailure("Switch unavailable") }
        held = ids
        return !ids.isEmpty
    }
}
