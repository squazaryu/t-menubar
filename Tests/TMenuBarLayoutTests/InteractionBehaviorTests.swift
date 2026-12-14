import Foundation
import MenuBarCore
@testable import TMenuBar
import XCTest

final class InteractionBehaviorTests: XCTestCase {
    @MainActor
    func testHoverIsOptInAndLeavingBeforeTheDwellKeepsGroupHidden() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        let model = fixture.model
        _ = await model.hideGroup()

        model.statusButtonEntered()
        await Task.yield()
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.hoverDwell))
        XCTAssertEqual(model.state, .hidden)

        model.updateInteractionSettings(InteractionSettings(revealOnHover: true))
        model.statusButtonEntered()
        try await fixture.clock.waitForTimer(VisibilityTimers.hoverDwell)
        model.cancelPendingHoverReveal()
        try await fixture.clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(model.state, .hidden)
        XCTAssertEqual(fixture.backend.hideCount, 1)
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.groupCheckInterval))
    }

    @MainActor
    func testHoverUsesSelectedTenSecondsAwayFromMenuBarAndReturningResetsIt() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        let model = fixture.model
        let clock = fixture.clock
        var onMenuBar = true
        model.shouldDeferAutoHide = { onMenuBar }
        model.updateInteractionSettings(InteractionSettings(groupDelay: .ten, revealOnHover: true))
        _ = await model.hideGroup()
        model.statusButtonEntered()
        try await clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(model.state, .shown)
        XCTAssertEqual(fixture.backend.allowed, ["test.alpha", "test.beta", "test.macwhisper"])

        model.cancelPendingHoverReveal() // Pointer moved from the button to a revealed item.
        try await clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .seconds(12))
        XCTAssertEqual(model.state, .shown)

        onMenuBar = false
        try await clock.advance(VisibilityTimers.groupCheckInterval)
        try await clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .seconds(9))
        XCTAssertEqual(model.state, .shown)

        onMenuBar = true
        model.statusButtonEntered()
        try await clock.advance(VisibilityTimers.groupCheckInterval)
        XCTAssertFalse(clock.hasWaiter(VisibilityTimers.hoverDwell))
        onMenuBar = false
        try await clock.advance(VisibilityTimers.groupCheckInterval)
        try await clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .milliseconds(9_875))
        XCTAssertEqual(model.state, .shown)
        try await clock.advance(VisibilityTimers.groupCheckInterval)
        try await until { model.state == .hidden }
        XCTAssertEqual(fixture.backend.hideCount, 2)
        XCTAssertEqual(fixture.backend.allowed, ["test.macwhisper"])
        XCTAssertFalse(clock.hasWaiter(VisibilityTimers.groupCheckInterval))
    }

    @MainActor
    func testShowAllCancelsHoverDismissal() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .five, revealOnHover: true))
        _ = await fixture.model.hideGroup()
        fixture.model.statusButtonEntered()
        try await fixture.clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(fixture.model.state, .shown)

        try await fixture.clock.waitForTimer(VisibilityTimers.groupCheckInterval)
        XCTAssertTrue(fixture.model.showAll())
        try await fixture.clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .seconds(6))
        XCTAssertEqual(fixture.model.state, .shown)
        XCTAssertEqual(fixture.backend.hideCount, 1)
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.groupCheckInterval))
    }

    @MainActor
    func testDisablingHoverBlocksNewHoverRevealsButKeepsTheSharedTimer() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .five, revealOnHover: true))
        _ = await fixture.model.hideGroup()
        fixture.model.statusButtonEntered()
        try await fixture.clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(fixture.model.state, .shown)

        try await fixture.clock.waitForTimer(VisibilityTimers.groupCheckInterval)
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .five))
        try await fixture.clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .seconds(5))
        try await until { fixture.model.state == .hidden }
        fixture.model.statusButtonEntered()
        await Task.yield()
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.hoverDwell))
    }

    @MainActor
    func testHoverDoesNotReplaceAnExplicitRevealAndItsTimer() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .twenty, revealOnHover: true))
        _ = await fixture.model.hideGroup()
        fixture.model.statusButtonEntered()
        try await fixture.clock.waitForTimer(VisibilityTimers.hoverDwell)
        XCTAssertTrue(fixture.model.revealGroup())
        try await fixture.clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(fixture.model.state, .shown)
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.hoverDwell))
        try await fixture.clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .seconds(20))
        try await until { fixture.model.state == .hidden }
        XCTAssertEqual(fixture.backend.hideCount, 2)
    }

    @MainActor
    func testHoverDoesNotScheduleAHideAfterFailedRestoration() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .ten, revealOnHover: true))
        _ = await fixture.model.hideGroup()
        fixture.backend.refusesRelease = true
        fixture.model.statusButtonEntered()
        try await fixture.clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(fixture.model.state, .releaseFailed)
        XCTAssertNotNil(fixture.model.message)
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.groupCheckInterval))
        XCTAssertEqual(fixture.backend.allowed, ["test.macwhisper"])

        fixture.backend.refusesRelease = false
        XCTAssertTrue(fixture.model.showAll())
    }

    @MainActor
    func testManualGroupDelayKeepsClickAndHoverRevealsOpen() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        let model = fixture.model
        model.updateInteractionSettings(InteractionSettings(revealOnHover: true))
        _ = await model.hideGroup()
        XCTAssertTrue(model.revealGroup())
        await Task.yield()
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.groupCheckInterval))

        _ = await model.hideGroup()
        model.statusButtonEntered()
        try await fixture.clock.advance(VisibilityTimers.hoverDwell)
        XCTAssertEqual(model.state, .shown)
        XCTAssertFalse(fixture.clock.hasWaiter(VisibilityTimers.groupCheckInterval))
    }

    @MainActor
    func testEditingTheSharedDelayReschedulesTheCurrentReveal() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        let model = fixture.model
        let interval = VisibilityTimers.groupCheckInterval
        model.updateInteractionSettings(InteractionSettings(groupDelay: .twenty))
        _ = await model.hideGroup()
        XCTAssertTrue(model.revealGroup())
        try await fixture.clock.waitForTimer(interval)
        model.updateInteractionSettings(InteractionSettings(groupDelay: .five))
        try await fixture.clock.advance(interval) // Discard the cancelled waiter.
        try await fixture.clock.advance(interval, elapsed: .seconds(5))
        try await until { model.state == .hidden }
        XCTAssertEqual(fixture.backend.hideCount, 2)
    }

    @MainActor
    func testSwitchingProfileCancelsARevealTimerFromTheOldGroup() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(appDelay: .ten))
        XCTAssertTrue(fixture.model.createProfile(name: "Другая группа", copyCurrent: false))
        let other = fixture.model.activeProfileID
        fixture.model.select(id: "test.macwhisper", name: "MacWhisper", included: true)
        fixture.model.useProfile(id: GroupProfile.baseID)
        _ = await fixture.model.hideGroup()
        let alpha = try XCTUnwrap(fixture.model.quickAccessApps.first { $0.id == "test.alpha" })
        _ = await fixture.model.setRevealed(alpha)
        try await fixture.clock.waitForTimer(.seconds(10))

        fixture.model.useProfile(id: other)
        try await fixture.clock.advance(.seconds(10))
        XCTAssertEqual(fixture.model.state, .hidden)
        XCTAssertEqual(fixture.model.activeProfileID, other)
        XCTAssertEqual(fixture.backend.allowed, ["test.alpha", "test.beta"])
        XCTAssertEqual(fixture.backend.revealChanges, ["test.alpha=true"])
    }

    @MainActor
    func testEditingCollapsedGroupUpdatesOnlyTheToggledApp() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }

        _ = await fixture.model.hideGroup()
        XCTAssertTrue(fixture.model.canEditSelection)
        XCTAssertEqual(fixture.backend.allowed, ["test.macwhisper"])

        fixture.model.select(id: "test.macwhisper", name: "MacWhisper", included: true)
        XCTAssertEqual(fixture.model.selection["test.macwhisper"], "MacWhisper")
        XCTAssertEqual(fixture.backend.allowed, [])
        XCTAssertEqual(fixture.model.state, .hidden)

        fixture.model.select(id: "test.alpha", name: "Alpha", included: false)
        XCTAssertNil(fixture.model.selection["test.alpha"])
        XCTAssertEqual(fixture.backend.allowed, ["test.alpha"])
        XCTAssertEqual(fixture.model.state, .hidden)
        XCTAssertEqual(fixture.backend.hideCount, 1)
        XCTAssertEqual(HiddenGroupStore(defaults: fixture.defaults).apps, fixture.model.selection)
    }

    @MainActor
    func testRemovingTemporarilyShownAppCancelsItsTimer() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(appDelay: .ten))
        _ = await fixture.model.hideGroup()
        let alpha = try XCTUnwrap(fixture.model.quickAccessApps.first { $0.id == "test.alpha" })
        _ = await fixture.model.setRevealed(alpha)
        try await fixture.clock.waitForTimer(.seconds(10))

        fixture.model.select(id: alpha.id, name: alpha.name, included: false)
        try await fixture.clock.advance(.seconds(10))
        XCTAssertEqual(fixture.backend.allowed, ["test.alpha", "test.macwhisper"])
        XCTAssertEqual(fixture.backend.revealChanges, ["test.alpha=true"])
        XCTAssertFalse(fixture.model.quickAccessApps.contains { $0.id == alpha.id })
    }

    @MainActor
    func testClickUsesSelectedTenSecondsAfterLeavingTheMenuBar() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .ten))
        var usingMenuBar = true
        fixture.model.shouldDeferAutoHide = { usingMenuBar }

        let hidden = await fixture.model.hideGroup()
        XCTAssertTrue(hidden)
        XCTAssertTrue(fixture.model.revealGroup())
        let interval = VisibilityTimers.groupCheckInterval
        try await fixture.clock.advance(interval, elapsed: .seconds(12))
        XCTAssertEqual(fixture.model.state, .shown)
        XCTAssertEqual(fixture.backend.hideCount, 1)

        usingMenuBar = false
        try await fixture.clock.advance(interval)
        try await fixture.clock.advance(interval, elapsed: .milliseconds(9_875))
        XCTAssertEqual(fixture.model.state, .shown)
        try await fixture.clock.advance(interval)
        try await until { fixture.model.state == .hidden }
        XCTAssertEqual(fixture.backend.hideCount, 2)
        XCTAssertEqual(Set(fixture.model.selection.keys), ["test.alpha", "test.beta"])
    }

    @MainActor
    func testShowAllCancelsAGroupTimerEvenIfItWasAboutToFire() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(groupDelay: .five))
        _ = await fixture.model.hideGroup()
        XCTAssertTrue(fixture.model.revealGroup())
        try await fixture.clock.waitForTimer(VisibilityTimers.groupCheckInterval)
        XCTAssertTrue(fixture.model.showAll())
        try await fixture.clock.advance(VisibilityTimers.groupCheckInterval, elapsed: .seconds(6))
        XCTAssertEqual(fixture.model.state, .shown)
        XCTAssertEqual(fixture.backend.hideCount, 1)
    }

    @MainActor
    func testSingleAppTimerRestoresThatAppAndKeepsTheGroupCollapsed() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(appDelay: .twenty))
        _ = await fixture.model.hideGroup()

        let alpha = try XCTUnwrap(fixture.model.quickAccessApps.first { $0.id == "test.alpha" })
        let revealed = await fixture.model.setRevealed(alpha)
        XCTAssertTrue(revealed)
        XCTAssertEqual(fixture.backend.allowed, ["test.alpha", "test.macwhisper"])
        try await fixture.clock.advance(.seconds(20))
        try await until { fixture.backend.allowed == ["test.macwhisper"] }

        XCTAssertEqual(fixture.model.state, .hidden)
        XCTAssertEqual(fixture.backend.revealChanges, ["test.alpha=true", "test.alpha=false"])
    }

    @MainActor
    func testSettingManualCancelsTemporaryVisibilityTimers() async throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        fixture.model.updateInteractionSettings(InteractionSettings(appDelay: .ten))
        _ = await fixture.model.hideGroup()
        let alpha = try XCTUnwrap(fixture.model.quickAccessApps.first { $0.id == "test.alpha" })
        _ = await fixture.model.setRevealed(alpha)
        try await fixture.clock.waitForTimer(.seconds(10))

        fixture.model.updateInteractionSettings(InteractionSettings())
        try await fixture.clock.advance(.seconds(10))
        XCTAssertEqual(fixture.backend.allowed, ["test.alpha", "test.macwhisper"])
        XCTAssertEqual(fixture.backend.revealChanges, ["test.alpha=true"])
    }

    @MainActor
    func testTimingAndShortcutPreferencesPersistWithManualDefaults() throws {
        let fixture = try TestFixture()
        defer { fixture.finish() }
        let initial = fixture.model.interactionSettings
        XCTAssertEqual(initial, InteractionSettings())
        let next = InteractionSettings(
            groupDelay: .ten, appDelay: .thirty, quickAccessShortcut: .controlCommandM,
            toggleShortcut: .controlShiftM, showAllShortcut: .controlOptionM, revealOnHover: true
        )
        fixture.model.updateInteractionSettings(next)
        XCTAssertEqual(InteractionSettingsStore(defaults: fixture.defaults).load(), next)
        fixture.defaults.set(-8, forKey: "groupRevealDelay")
        fixture.defaults.set("obsolete", forKey: "quickAccessShortcut")
        let recovered = InteractionSettingsStore(defaults: fixture.defaults).load()
        XCTAssertEqual(recovered.groupDelay, .manual)
        XCTAssertEqual(recovered.appDelay, .thirty)
        XCTAssertEqual(recovered.quickAccessShortcut, .off)
        XCTAssertEqual(recovered.toggleShortcut, .controlShiftM)
        XCTAssertEqual(recovered.showAllShortcut, .controlOptionM)
        XCTAssertTrue(recovered.revealOnHover)
    }

    @MainActor
    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { await Task.yield() }
        guard condition() else { throw TestError.timerNotObserved }
    }
}

private enum TestError: Error { case timerNotObserved }

@MainActor
private struct TestFixture {
    let suite = "TMenuBarTests.Interaction.\(UUID().uuidString)"
    let defaults: UserDefaults
    let backend = TestBackend()
    let clock = ManualDelayClock()
    let model: SettingsModel

    init() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        self.defaults = defaults
        let store = HiddenGroupStore(defaults: defaults)
        store.apps = ["test.alpha": "Alpha", "test.beta": "Beta"]
        model = SettingsModel(
            backend: backend,
            coordinator: VisibilityCoordinator(backend: backend, store: store),
            interactionStore: InteractionSettingsStore(defaults: defaults),
            sleep: { [clock] delay in try await clock.sleep(delay) },
            now: { [clock] in clock.now }
        )
    }

    func finish() {
        model.showAll()
        clock.finish()
        defaults.removePersistentDomain(forName: suite)
    }
}

@MainActor
private final class ManualDelayClock {
    private var waiters: [(Duration, CheckedContinuation<Void, Error>)] = []
    private(set) var now = ContinuousClock.now

    func sleep(_ duration: Duration) async throws {
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { waiters.append((duration, $0)) }
    }

    func waitForTimer(_ duration: Duration) async throws {
        for _ in 0..<100 where !hasWaiter(duration) { await Task.yield() }
        guard hasWaiter(duration) else { throw TestError.timerNotObserved }
    }

    func hasWaiter(_ duration: Duration) -> Bool {
        waiters.contains { $0.0 == duration }
    }

    func advance(_ duration: Duration, elapsed: Duration? = nil) async throws {
        try await waitForTimer(duration)
        let index = try XCTUnwrap(waiters.firstIndex { $0.0 == duration })
        now = now.advanced(by: elapsed ?? duration)
        waiters.remove(at: index).1.resume()
        for _ in 0..<20 { await Task.yield() }
    }

    func finish() {
        for (_, waiter) in waiters { waiter.resume(throwing: CancellationError()) }
        waiters.removeAll()
    }
}

@MainActor
private final class TestBackend: SettingsBackend {
    let blockers: [String] = []
    let offersMenuBarFolderAccess = false
    private let registered: Set<String> = ["test.alpha", "test.beta", "test.macwhisper"]
    private var managed: Set<String> = []
    private(set) var allowed: Set<String> = ["test.alpha", "test.beta", "test.macwhisper"]
    private(set) var hideCount = 0
    private(set) var revealChanges: [String] = []
    var refusesRelease = false

    func hide(_ selectedBundleIDs: Set<String>) async throws {
        managed = selectedBundleIDs
        allowed.subtract(selectedBundleIDs)
        hideCount += 1
    }

    func showAll() throws {
        if refusesRelease { throw VisibilityReleaseFailure() }
        allowed = registered
        managed = []
    }

    func switchCollapsedGroup(to ids: Set<String>) throws -> Bool {
        try showAll()
        managed = registered.intersection(ids)
        allowed.subtract(managed)
        return !managed.isEmpty
    }

    func inventory() async -> [MenuBarOwner] {
        registered.sorted().map {
            MenuBarOwner(id: $0, name: $0, isAllowed: allowed.contains($0), isManaged: managed.contains($0))
        }
    }

    func setRevealed(_ id: String, revealed: Bool) throws {
        if revealed { allowed.insert(id) } else { allowed.remove(id) }
        revealChanges.append("\(id)=\(revealed)")
    }

    func setCollapsedMembership(_ id: String, included: Bool) throws {
        if included {
            managed.insert(id)
            allowed.remove(id)
        } else if managed.remove(id) != nil {
            allowed.insert(id)
        }
    }

    func requestMenuBarFolderAccess() throws {}
    func recoverIfNeeded() throws {}
}
