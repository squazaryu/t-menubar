import Foundation

@MainActor
public protocol MenuBarBackend: AnyObject {
    var blockers: [String] { get }
    func hide(_ selectedBundleIDs: Set<String>) async throws
    func setCollapsedMembership(_ bundleID: String, included: Bool) throws
    func switchCollapsedGroup(to selectedBundleIDs: Set<String>) throws -> Bool
    func showAll() throws
}

@MainActor
public final class HiddenGroupStore {
    private let defaults: UserDefaults
    private let key = "selectedMenuBarApps"
    private let profilesKey = "menuBarGroupProfilesV1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var apps: [String: String] {
        get { defaults.dictionary(forKey: key) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: key) }
    }

    public func loadProfiles() -> GroupProfiles {
        if let data = defaults.data(forKey: profilesKey),
           let saved = try? JSONDecoder().decode(GroupProfiles.self, from: data), saved.isValid {
            return saved
        }
        return GroupProfiles(legacySelection: apps)
    }

    func save(_ groups: GroupProfiles) {
        guard let data = try? JSONEncoder().encode(groups) else { return }
        defaults.set(data, forKey: profilesKey)
        apps = groups.profile(for: groups.manualID)?.selection ?? [:]
    }
}

@MainActor
public final class VisibilityCoordinator {
    private let backend: any MenuBarBackend
    private let store: HiddenGroupStore
    private var request: UUID?

    public private(set) var isHidden = false
    public private(set) var groups: GroupProfiles
    public private(set) var activeProfileID: UUID
    public private(set) var displaySetup: DisplaySetup?
    private var alwaysHiddenSuspended = false
    public var selection: [String: String] { groups.profile(for: activeProfileID)?.selection ?? [:] }
    public var alwaysHiddenIDs: Set<String> { groups.profile(for: activeProfileID)?.alwaysHiddenIDs ?? [] }
    public var hiddenGroupIDs: Set<String> { groups.profile(for: activeProfileID)?.hiddenGroupIDs ?? [] }
    public var canResumeAlwaysHidden: Bool { alwaysHiddenSuspended && !alwaysHiddenIDs.isEmpty }

    public var blockers: [String] { backend.blockers }

    public init(backend: any MenuBarBackend, store: HiddenGroupStore) {
        self.backend = backend
        self.store = store
        let groups = store.loadProfiles()
        self.groups = groups
        activeProfileID = groups.manualID
    }

    public func select(id: String, name: String, included: Bool) throws {
        guard request == nil, (selection[id] != nil) != included else { return }
        _ = try placeSelection(id: id, name: name, in: included ? .hidden : .visible,
                               relativeTo: nil, placement: .after, profileID: activeProfileID, visibleIDs: [])
    }

    public func createProfile(name: String, copyCurrent: Bool) throws {
        try requireIdle()
        let validated = try groups.validatedName(name)
        let current = copyCurrent ? groups.profile(for: activeProfileID) : nil
        let newProfile = current?.duplicate(named: validated) ?? GroupProfile(name: validated)
        var updated = groups
        updated.profiles.append(newProfile)
        updated.manualID = newProfile.id
        try apply(updated, activeID: newProfile.id)
    }

    @discardableResult
    public func placeSelection(
        id: String, name: String, in lane: GroupProfile.Lane, relativeTo destination: String?,
        placement: GroupProfile.Placement, profileID: UUID, visibleIDs: [String]
    ) throws -> Bool {
        guard request == nil, profileID == activeProfileID,
              let index = groups.profiles.firstIndex(where: { $0.id == profileID }) else { return false }
        let current = groups.profiles[index]
        var next = current
        guard next.place(id: id, name: name, in: lane, relativeTo: destination,
                         placement: placement, visibleIDs: visibleIDs), next != current else { return false }
        let wasPaused = canResumeAlwaysHidden
        func concealed(_ lane: GroupProfile.Lane, alwaysPaused: Bool) -> Bool {
            switch lane {
            case .visible: return false
            case .hidden: return isHidden
            case .alwaysHidden: return !alwaysPaused
            }
        }
        let before = concealed(current.lane(for: id), alwaysPaused: wasPaused)
        let after = concealed(lane, alwaysPaused: wasPaused)
        if before != after || (current.lane(for: id) != lane && lane == .alwaysHidden && after) {
            try backend.setCollapsedMembership(id, included: after)
        }
        groups.profiles[index] = next
        alwaysHiddenSuspended = wasPaused && !next.alwaysHiddenIDs.isEmpty
        if next.hiddenGroupIDs.isEmpty { isHidden = false }
        store.save(groups)
        return true
    }

    public func renameProfile(id: UUID, name: String) throws {
        try requireIdle()
        guard let index = groups.profiles.firstIndex(where: { $0.id == id }) else { return }
        let validated = try groups.validatedName(name, ignoring: id)
        groups.profiles[index].name = validated
        store.save(groups)
    }

    public func removeProfile(id: UUID) throws {
        try requireIdle()
        guard id != GroupProfile.baseID, groups.profile(for: id) != nil else { return }
        var updated = groups
        updated.profiles.removeAll { $0.id == id }
        updated.displayProfiles = updated.displayProfiles.filter { $0.value != id }
        if updated.manualID == id { updated.manualID = GroupProfile.baseID }
        let next = activeProfileID == id
            ? (updated.assignedProfile(for: displaySetup) ?? updated.manualID)
            : activeProfileID
        try apply(updated, activeID: next)
    }

    public func useProfile(id: UUID) throws {
        try requireIdle()
        var updated = groups
        updated.manualID = id
        try apply(updated, activeID: id)
    }

    public func setDisplayProfile(id: UUID?) throws {
        try requireIdle()
        guard let displaySetup else { return }
        var updated = groups
        updated.displayProfiles[displaySetup.key] = id
        try apply(updated, activeID: id ?? updated.manualID)
    }

    public func observeDisplaySetup(_ setup: DisplaySetup?) throws {
        try requireIdle()
        guard let setup, setup != displaySetup else { return }
        let previous = displaySetup
        displaySetup = setup
        // The first observation without a binding leaves the manual profile intact.
        guard let next = groups.assignedProfile(for: setup) ?? (previous == nil ? nil : groups.manualID)
        else { return }
        try apply(groups, activeID: next)
    }

    private func requireIdle() throws {
        guard request == nil else { throw VisibilityFailure("Дождитесь окончания скрытия группы.") }
    }

    private func apply(_ updated: GroupProfiles, activeID: UUID) throws {
        guard updated.isValid, let next = updated.profile(for: activeID) else {
            throw VisibilityFailure("Профиль недоступен.")
        }
        if activeID != activeProfileID, isHidden || !next.alwaysHiddenIDs.isEmpty || !alwaysHiddenIDs.isEmpty {
            let hidden = isHidden
            let managed = try backend.switchCollapsedGroup(to: hidden ? Set(next.selection.keys) : next.alwaysHiddenIDs)
            isHidden = hidden && managed && !next.hiddenGroupIDs.isEmpty
            alwaysHiddenSuspended = false
        }
        let shouldSave = updated != groups
        groups = updated
        activeProfileID = activeID
        if shouldSave { store.save(groups) }
    }

    public func hideGroup() async throws {
        guard !isHidden, request == nil else { return }
        if let message = blockers.first {
            throw VisibilityFailure(message)
        }
        guard !selection.isEmpty else {
            throw VisibilityFailure("Выберите приложения в настройках.")
        }

        let requestID = UUID()
        request = requestID
        defer {
            if request == requestID { request = nil }
        }
        do {
            if alwaysHiddenIDs.isEmpty {
                try await backend.hide(Set(selection.keys))
            } else {
                guard try backend.switchCollapsedGroup(to: Set(selection.keys)) else {
                    throw VisibilityFailure("В этом профиле нет значков, которые можно скрыть.")
                }
            }
        } catch {
            guard request == requestID else { throw CancellationError() }
            throw error
        }
        guard request == requestID else { throw CancellationError() }
        alwaysHiddenSuspended = false
        isHidden = !hiddenGroupIDs.isEmpty
    }

    public func revealGroup() throws {
        request = nil
        if alwaysHiddenIDs.isEmpty {
            try backend.showAll()
        } else {
            _ = try backend.switchCollapsedGroup(to: alwaysHiddenIDs)
        }
        isHidden = false
    }

    public func applyAlwaysHidden() throws {
        guard request == nil, !alwaysHiddenSuspended, !alwaysHiddenIDs.isEmpty else { return }
        _ = try backend.switchCollapsedGroup(to: isHidden ? Set(selection.keys) : alwaysHiddenIDs)
    }

    public func applyAlwaysHidden(to id: String) throws {
        guard request == nil, !alwaysHiddenSuspended, alwaysHiddenIDs.contains(id) else { return }
        try backend.setCollapsedMembership(id, included: true)
    }

    public func showAll() throws {
        request = nil
        try backend.showAll()
        isHidden = false
        alwaysHiddenSuspended = true
    }
}

public struct VisibilityFailure: LocalizedError {
    public let errorDescription: String?

    public init(_ message: String) {
        errorDescription = message
    }
}

public struct VisibilityReleaseFailure: LocalizedError {
    public init() {}

    public let errorDescription: String? =
        "Не удалось вернуть прежнюю видимость. Восстановите доступ к настройкам строки меню и нажмите «Показать всё»."
}
