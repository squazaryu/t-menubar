import AppKit
import CoreFoundation
import Darwin
import MenuBarCore

@MainActor
struct ControlCenterSwitches: MenuBarSwitchStorage {
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter", isDirectory: true)

    private static let key = "trackedApplications" as CFString

    private let container: CFString
    private let suite: CFString

    init() {
        self.init(containerURL: Self.folder, suiteName: "group.com.apple.controlcenter")
    }

    init(containerURL: URL, suiteName: String) {
        container = containerURL.path as CFString
        suite = suiteName as CFString
    }

    var isSupported: Bool { Self.functions != nil }

    func read() throws -> Data {
        guard let api = Self.functions else { throw Failure.unavailable }
        guard api.synchronize(suite, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container),
              let value = api.copy(Self.key, suite, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)?
                .takeRetainedValue() as? Data else {
            throw Failure.noAccess
        }
        return value
    }

    func write(_ data: Data) throws {
        guard let api = Self.functions else { throw Failure.unavailable }
        api.set(Self.key, data as CFData, suite, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
        guard api.synchronize(suite, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container) else {
            throw Failure.notSaved
        }
    }

    enum Failure: LocalizedError {
        case unavailable
        case noAccess
        case notSaved

        var errorDescription: String? {
            switch self {
            case .unavailable: "Системные переключатели строки меню недоступны в этой версии macOS."
            case .noAccess: "Разрешите T‑MenuBar доступ к папке настроек строки меню."
            case .notSaved: "macOS не сохранила изменения в настройках строки меню."
            }
        }
    }

    private struct Functions {
        typealias Copy = @convention(c) (CFString, CFString, CFString, CFString, CFString) -> Unmanaged<CFPropertyList>?
        typealias SetValue = @convention(c) (CFString, CFPropertyList, CFString, CFString, CFString, CFString) -> Void
        typealias Sync = @convention(c) (CFString, CFString, CFString, CFString) -> Bool

        let copy: Copy
        let set: SetValue
        let synchronize: Sync
    }

    // There is no public per-app visibility setter. Resolve the container-specific
    // preference functions at runtime and let macOS enforce the folder's access.
    private static let functions: Functions? = {
        guard let library = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_NOW | RTLD_LOCAL) else {
            return nil
        }
        guard let copy = dlsym(library, "_CFPreferencesCopyValueWithContainer"),
              let set = dlsym(library, "_CFPreferencesSetValueWithContainer"),
              let synchronize = dlsym(library, "_CFPreferencesSynchronizeWithContainer") else {
            dlclose(library)
            return nil
        }
        return Functions(
            copy: unsafeBitCast(copy, to: Functions.Copy.self),
            set: unsafeBitCast(set, to: Functions.SetValue.self),
            synchronize: unsafeBitCast(synchronize, to: Functions.Sync.self)
        )
    }()
}

@MainActor
final class MenuBarFolderAccess {
    private let defaults = UserDefaults.standard
    private let bookmarkKey = "menuBarSettingsFolderBookmark"
    private var accessedURL: URL?

    init() {
        guard let data = defaults.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              isSettingsFolder(url) else { return }
        startAccessing(url)
        if stale, let refreshed = try? url.bookmarkData(options: .withSecurityScope) {
            defaults.set(refreshed, forKey: bookmarkKey)
        }
    }

    deinit {
        accessedURL?.stopAccessingSecurityScopedResource()
    }

    func request() throws {
        let panel = NSOpenPanel()
        panel.title = "Доступ к настройкам строки меню"
        panel.message = "Выберите папку group.com.apple.controlcenter, чтобы T‑MenuBar мог переключать видимость выбранных приложений."
        panel.prompt = "Разрешить"
        panel.directoryURL = ControlCenterSwitches.folder
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard isSettingsFolder(url) else {
            throw VisibilityFailure("Выберите папку group.com.apple.controlcenter.")
        }
        let bookmark = try url.bookmarkData(options: .withSecurityScope)
        startAccessing(url)
        defaults.set(bookmark, forKey: bookmarkKey)
    }

    private func isSettingsFolder(_ url: URL) -> Bool {
        url.standardizedFileURL.path == ControlCenterSwitches.folder.standardizedFileURL.path
    }

    private func startAccessing(_ url: URL) {
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = url.startAccessingSecurityScopedResource() ? url : nil
    }
}

@MainActor
struct MenuBarSwitchJournalFile: MenuBarSwitchJournal {
    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("T-MenuBar", isDirectory: true)
        .appendingPathComponent("menu-bar-recovery.json")

    func readOwnedSwitches() throws -> Set<String> {
        do {
            return Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: url)))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func saveOwnedSwitches(_ owners: Set<String>) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(owners.sorted()).write(to: url, options: .atomic)
    }
}
