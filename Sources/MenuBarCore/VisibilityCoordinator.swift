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
    public var selection: [String: String] { groups.profile(for: activeProfileID)?.selection ?? [:] }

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
        if isHidden {
            try backend.setCollapsedMembership(id, included: included)
        }
        if let index = groups.profiles.firstIndex(where: { $0.id == activeProfileID }) {
            groups.profiles[index].selection[id] = included ? name : nil
            store.save(groups)
        }
    }

    public func createProfile(name: String, copyCurrent: Bool) throws {
        try requireIdle()
        let validated = try groups.validatedName(name)
        let newProfile = GroupProfile(name: validated, selection: copyCurrent ? selection : [:])
        var updated = groups
        updated.profiles.append(newProfile)
        updated.manualID = newProfile.id
        try apply(updated, activeID: newProfile.id)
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
        if activeID != activeProfileID, isHidden {
            isHidden = try backend.switchCollapsedGroup(to: Set(next.selection.keys))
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
            try await backend.hide(Set(selection.keys))
        } catch {
            guard request == requestID else { throw CancellationError() }
            throw error
        }
        guard request == requestID else { throw CancellationError() }
        isHidden = true
    }

    public func showAll() throws {
        request = nil
        try backend.showAll()
        isHidden = false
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
