import AppKit
import Foundation
import MenuBarCore
import OSLog

@MainActor
final class SystemMenuBarBackend: SettingsBackend {
    static let bundleID = "local.tumowuh.TMenuBar"

    private let logger = Logger(subsystem: bundleID, category: "Visibility")
    private let storage: ControlCenterSwitches
    private let session: MenuBarSwitchSession
    private let folderAccess: MenuBarFolderAccess

    init() {
        let storage = ControlCenterSwitches()
        self.storage = storage
        session = MenuBarSwitchSession(storage: storage, journal: MenuBarSwitchJournalFile())
        folderAccess = MenuBarFolderAccess()
    }

    static var installed: Bool {
        isInstalledBundle(at: Bundle.main.bundleURL, identifier: Bundle.main.bundleIdentifier)
    }

    static func isInstalledBundle(at url: URL, identifier: String?) -> Bool {
        identifier == bundleID && url.pathExtension == "app"
            && url.resolvingSymlinksInPath().path.hasPrefix("/Applications/")
    }

    var blockers: [String] {
        guard #available(macOS 27.0, *) else {
            return ["Управление строкой меню поддерживается с macOS 27."]
        }
        guard Self.installed else {
            return ["Для скрытия откройте T‑MenuBar из /Applications."]
        }
        do {
            _ = try session.states()
            return []
        } catch {
            return [error.localizedDescription]
        }
    }

    var offersMenuBarFolderAccess: Bool {
        guard Self.installed, storage.isSupported else { return false }
        do {
            _ = try storage.read()
            return false
        } catch ControlCenterSwitches.Failure.noAccess {
            return true
        } catch {
            return false
        }
    }

    func requestMenuBarFolderAccess() throws {
        try folderAccess.request()
    }

    func inventory() async -> [MenuBarOwner] {
        guard Self.installed, let document = try? session.document() else { return [] }
        let states = document.states
        let managed = (try? session.managedBundleIDs()) ?? []
        let running = runningApps()
        var apps: [String: MenuBarOwner] = [:]
        for (id, instances) in running {
            guard let isAllowed = states[id] else { continue }
            apps[id] = MenuBarOwner(
                id: id, name: instances.first?.localizedName ?? id, isAllowed: isAllowed,
                isManaged: managed.contains(id),
                referencesDifferentCopy: Self.referencesDifferentCopy(instances, id: id, in: document)
            )
        }
        return apps.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func hide(_ selectedBundleIDs: Set<String>) async throws {
        if let blocker = blockers.first { throw VisibilityFailure(blocker) }
        guard selectedBundleIDs.allSatisfy(Self.canManage) else {
            throw VisibilityFailure("Уберите системное приложение или T‑MenuBar из группы.")
        }
        // The persisted executable can be stale even though MenuBarAgent now
        // responds to this app's bundle switch. It is diagnostic, not a veto.
        try session.hide(selectedBundleIDs)
        logger.notice("Applied per-app menu bar switches")
    }

    func setRevealed(_ id: String, revealed: Bool) throws {
        try session.setRevealed(id, revealed: revealed)
    }

    func setCollapsedMembership(_ bundleID: String, included: Bool) throws {
        guard Self.canManage(bundleID) else {
            throw VisibilityFailure("Изменять состав группы можно только для сторонних приложений.")
        }
        try session.setCollapsedMembership(bundleID, included: included)
    }

    func switchCollapsedGroup(to selectedBundleIDs: Set<String>) throws -> Bool {
        if let blocker = blockers.first { throw VisibilityFailure(blocker) }
        guard selectedBundleIDs.allSatisfy(Self.canManage) else {
            throw VisibilityFailure("В профиль можно включить только сторонние приложения.")
        }
        return try session.switchCollapsedGroup(to: selectedBundleIDs)
    }

    func showAll() throws {
        try session.restore()
    }

    func recoverIfNeeded() throws {
        if try session.hasPendingChanges() {
            try showAll()
            logger.notice("Restored menu bar switches from journal")
        }
    }

    private static func canManage(_ id: String) -> Bool {
        id != bundleID && !id.hasPrefix("com.apple.")
    }

    private func runningApps() -> [String: [NSRunningApplication]] {
        let running = NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier else { return false }
            return Self.canManage(id) && !app.isTerminated && app.bundleURL?.path.hasPrefix("/System/") != true
        }
        return Dictionary(grouping: running, by: { $0.bundleIdentifier ?? "" })
    }

    private static func referencesDifferentCopy(
        _ instances: [NSRunningApplication], id: String, in document: MenuBarPreferenceDocument
    ) -> Bool {
        !instances.isEmpty && instances.allSatisfy { app in
            guard let executable = app.executableURL else { return false }
            return document.referencesDifferentExecutable(for: id, runningAt: executable)
        }
    }
}
