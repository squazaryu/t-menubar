import Combine
import Foundation
import MenuBarCore

@MainActor
protocol SettingsBackend: MenuBarBackend {
    var offersMenuBarFolderAccess: Bool { get }
    func requestMenuBarFolderAccess() throws
    func inventory() async -> [MenuBarOwner]
    func recoverIfNeeded() throws
    func setRevealed(_ id: String, revealed: Bool) throws
}

enum GroupState: Equatable {
    case shown
    case hiding
    case hidden
    case releaseFailed
}

enum ApplicationFilter: String, CaseIterable {
    case all = "Все"
    case group = "В группе"
    case unavailable = "Недоступны"
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published private(set) var state = GroupState.shown
    @Published private(set) var selection: [String: String]
    @Published private(set) var owners: [MenuBarOwner] = []
    @Published private(set) var blockers: [String] = []
    @Published private(set) var scanning = false
    @Published private(set) var message: String?
    @Published var filter = ApplicationFilter.all
    @Published private(set) var searchRequest: UUID?
    @Published private(set) var interactionSettings: InteractionSettings
    @Published private(set) var shortcutMessage: String?
    @Published private(set) var appearanceSettings: AppearanceSettings
    @Published private(set) var profiles: GroupProfiles
    @Published private(set) var activeProfileID: UUID
    @Published private(set) var displaySetup: DisplaySetup?

    private let backend: any SettingsBackend
    private let coordinator: VisibilityCoordinator
    private let interactionStore: InteractionSettingsStore
    private let appearanceStore: AppearanceSettingsStore
    private let timers: VisibilityTimers
    private var pendingDisplaySetup: DisplaySetup?
    private var refreshQueued = false
    var shouldDeferAutoHide: @MainActor () -> Bool = { false }

    init(
        backend: any SettingsBackend, coordinator: VisibilityCoordinator,
        interactionStore: InteractionSettingsStore = InteractionSettingsStore(),
        appearanceStore: AppearanceSettingsStore = AppearanceSettingsStore(),
        sleep: @escaping VisibilityTimers.Sleep = { try await Task.sleep(for: $0) },
        now: @escaping VisibilityTimers.Now = { ContinuousClock.now }
    ) {
        self.backend = backend
        self.coordinator = coordinator
        selection = coordinator.selection
        profiles = coordinator.groups
        activeProfileID = coordinator.activeProfileID
        displaySetup = coordinator.displaySetup
        blockers = coordinator.blockers
        self.interactionStore = interactionStore
        interactionSettings = interactionStore.load()
        self.appearanceStore = appearanceStore
        appearanceSettings = appearanceStore.load()
        timers = VisibilityTimers(sleep: sleep, now: now)
    }

    var offersMenuBarFolderAccess: Bool { backend.offersMenuBarFolderAccess }

    var canHide: Bool { state == .shown && blockers.isEmpty && !selection.isEmpty }
    var canEditSelection: Bool { state == .shown || state == .hidden }
    var activeProfile: GroupProfile? { profiles.profile(for: activeProfileID) }

    var quickAccessApps: [MenuBarOwner] {
        guard state == .hidden else { return [] }
        return owners.filter { $0.isManaged && selection[$0.id] != nil }
    }

    func focusSearch() {
        filter = state == .hidden ? .group : .all
        searchRequest = UUID()
    }

    var missingSelections: [String] {
        let observed = Set(owners.map(\.id))
        return selection.keys.filter { !observed.contains($0) }.sorted()
    }

    func select(id: String, name: String, included: Bool) {
        guard canEditSelection else { return }
        do {
            try coordinator.select(id: id, name: name, included: included)
            timers.cancel(.group)
            cancelPendingHoverReveal()
            if !included { timers.cancel(.application(id)) }
            selection = coordinator.selection
            profiles = coordinator.groups
            message = nil
        } catch {
            if error is VisibilityReleaseFailure {
                timers.cancelAll()
                state = .releaseFailed
            }
            message = error.localizedDescription
        }
        if state != .shown { Task { await refresh() } }
    }

    func createProfile(name: String, copyCurrent: Bool) -> Bool {
        changeProfile { try coordinator.createProfile(name: name, copyCurrent: copyCurrent) }
    }

    func renameProfile(id: UUID, name: String) -> Bool {
        changeProfile { try coordinator.renameProfile(id: id, name: name) }
    }

    func removeProfile(id: UUID) {
        _ = changeProfile { try coordinator.removeProfile(id: id) }
    }

    func useProfile(id: UUID) {
        _ = changeProfile { try coordinator.useProfile(id: id) }
    }

    func setDisplayProfile(id: UUID?) {
        _ = changeProfile { try coordinator.setDisplayProfile(id: id) }
    }

    func observeDisplaySetup(_ setup: DisplaySetup?) {
        guard let setup, setup != displaySetup else {
            if setup != nil { pendingDisplaySetup = nil }
            return
        }
        if canEditSelection {
            pendingDisplaySetup = nil
            _ = changeProfile { try coordinator.observeDisplaySetup(setup) }
        } else {
            pendingDisplaySetup = setup
        }
    }

    private func changeProfile(_ change: () throws -> Void) -> Bool {
        guard canEditSelection else { return false }
        defer { displaySetup = coordinator.displaySetup }
        do {
            try change()
            if activeProfileID != coordinator.activeProfileID {
                timers.cancelAll()
                state = coordinator.isHidden ? .hidden : .shown
                activeProfileID = coordinator.activeProfileID
                selection = coordinator.selection
                Task { await refresh() }
            }
            profiles = coordinator.groups
            message = nil
            return true
        } catch {
            if error is VisibilityReleaseFailure {
                timers.cancelAll()
                state = .releaseFailed
            }
            message = error.localizedDescription
            return false
        }
    }

    func updateInteractionSettings(_ settings: InteractionSettings) {
        guard settings != interactionSettings else { return }
        let rescheduleGroup = settings.groupDelay != interactionSettings.groupDelay && timers.isScheduled(.group)
        if settings.appDelay == .manual { timers.cancelApplicationTimers() }
        if !settings.revealOnHover { cancelPendingHoverReveal() }
        interactionSettings = settings
        interactionStore.save(settings)
        if rescheduleGroup { scheduleGroupAutoHide() }
    }

    func setShortcutMessage(_ message: String?) {
        shortcutMessage = message
    }

    func updateAppearanceSettings(_ settings: AppearanceSettings) {
        let normalized = settings.normalized()
        guard normalized != appearanceSettings else { return }
        appearanceSettings = normalized
        appearanceStore.save(normalized)
    }

    func updateBlockers() {
        blockers = coordinator.blockers
    }

    func recoverOnLaunch() {
        do {
            try backend.recoverIfNeeded()
        } catch {
            state = .releaseFailed
            message = VisibilityReleaseFailure().localizedDescription
        }
    }

    func refresh() async {
        if scanning {
            refreshQueued = true
            return
        }
        updateBlockers()
        guard state != .hiding, blockers.isEmpty else { return }
        scanning = true
        defer { scanning = false }
        repeat {
            refreshQueued = false
            let startingState = state
            let startingProfile = activeProfileID
            let current = await backend.inventory()
            if state == startingState, activeProfileID == startingProfile {
                owners = current
            }
        } while refreshQueued && state != .hiding && blockers.isEmpty
    }

    func requestMenuBarFolderAccess() {
        do {
            try backend.requestMenuBarFolderAccess()
            if state == .releaseFailed { showAll() }
        } catch {
            message = error.localizedDescription
        }
        Task { await refresh() }
    }

    @discardableResult
    func hideGroup() async -> Bool {
        guard state == .shown else { return true }
        timers.cancel(.group)
        cancelPendingHoverReveal()
        updateBlockers()
        state = .hiding
        message = nil
        do {
            try await coordinator.hideGroup()
            state = .hidden
            if let pendingDisplaySetup { observeDisplaySetup(pendingDisplaySetup) }
            await refresh()
            return true
        } catch is CancellationError {
            return true
        } catch {
            state = error is VisibilityReleaseFailure ? .releaseFailed : .shown
            message = error.localizedDescription
            updateBlockers()
            return false
        }
    }

    @discardableResult
    func setRevealed(_ owner: MenuBarOwner) async -> Bool {
        guard state == .hidden, let current = quickAccessApps.first(where: { $0.id == owner.id }) else {
            return false
        }
        return await applyReveal(id: current.id, revealed: !current.isAllowed)
    }

    private func applyReveal(id: String, revealed: Bool) async -> Bool {
        guard state == .hidden, selection[id] != nil else { return false }
        let scope = VisibilityTimers.Scope.application(id)
        timers.cancel(scope)
        message = nil
        do {
            try backend.setRevealed(id, revealed: revealed)
            if revealed {
                timers.scheduleApplication(id: id, delay: interactionSettings.appDelay, shouldWait: { [weak self] in
                    self?.shouldDeferAutoHide() ?? false
                }, action: { [weak self] in
                    _ = await self?.applyReveal(id: id, revealed: false)
                })
            }
        } catch {
            message = error.localizedDescription
            await refresh()
            return false
        }
        await refresh()
        return true
    }

    @discardableResult
    func revealGroup() -> Bool {
        let canSchedule = state == .hidden && !selection.isEmpty
        let profile = activeProfileID
        guard showAll() else { return false }
        if canSchedule, activeProfileID == profile { scheduleGroupAutoHide() }
        return true
    }

    private func scheduleGroupAutoHide() {
        timers.scheduleGroup(delay: interactionSettings.groupDelay, shouldWait: { [weak self] in
            self?.shouldDeferAutoHide() ?? false
        }, action: { [weak self] in
            await self?.hideGroup()
        })
    }

    func statusButtonEntered() {
        guard interactionSettings.revealOnHover, state == .hidden else { return }
        timers.scheduleHoverDwell { [weak self] in
            guard let self, self.state == .hidden, self.interactionSettings.revealOnHover,
                  !self.selection.isEmpty else { return }
            self.revealGroup()
        }
    }

    func cancelPendingHoverReveal() {
        timers.cancel(.hoverDwell)
    }

    @discardableResult
    func showAll() -> Bool {
        timers.cancelAll()
        do {
            try coordinator.showAll()
            state = .shown
            message = nil
            updateBlockers()
            if let pendingDisplaySetup { observeDisplaySetup(pendingDisplaySetup) }
            Task { await refresh() }
            return true
        } catch {
            state = .releaseFailed
            message = VisibilityReleaseFailure().localizedDescription
            updateBlockers()
            return false
        }
    }
}
