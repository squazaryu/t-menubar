import Combine
import Foundation

struct SoftwareUpdateRelease: Codable, Equatable, Sendable {
    let schema: Int
    let version: String
    let build: Int
    let sha256: String

    static let maximumManifestBytes = 4096
    var displayVersion: String { "\(version) · сборка \(build)" }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumManifestBytes else { throw SoftwareUpdateError.invalidManifest }
        let release = try JSONDecoder().decode(Self.self, from: data)
        guard release.schema == 1, release.build > 0, versionParts(release.version) != nil,
              release.sha256.utf8.count == 64,
              release.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw SoftwareUpdateError.invalidManifest
        }
        return release
    }

    func isNewer(than installed: AppVersion) -> Bool {
        guard let version = installed.version, let parts = Self.versionParts(version),
              let buildText = installed.build, let installedBuild = Int(buildText), installedBuild > 0,
              let candidate = Self.versionParts(self.version) else { return false }
        return candidate == parts ? build > installedBuild : parts.lexicographicallyPrecedes(candidate)
    }

    static func versionParts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let values = parts.compactMap { part -> Int? in
            guard let value = Int(part), value >= 0, String(value) == part else { return nil }
            return value
        }
        return values.count == 3 ? values : nil
    }
}

enum SoftwareUpdateError: Error {
    case invalidManifest, invalidResponse, invalidInstallRequest
}

struct SoftwareUpdateClient {
    static let manifestURL = URL(string: "https://raw.githubusercontent.com/squazaryu/homebrew-tap/main/updates/t-menubar.json")!

    func fetch() async throws -> SoftwareUpdateRelease? {
        var request = URLRequest(url: Self.manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.url == Self.manifestURL else {
            throw SoftwareUpdateError.invalidResponse
        }
        switch response.statusCode {
        case 404: return nil
        case 200:
            var data = Data()
            for try await byte in bytes {
                guard data.count < SoftwareUpdateRelease.maximumManifestBytes else { throw SoftwareUpdateError.invalidManifest }
                data.append(byte)
            }
            return try SoftwareUpdateRelease.decode(data)
        default: throw SoftwareUpdateError.invalidResponse
        }
    }
}

enum SoftwareUpdateStatus: Equatable {
    case unchecked, noPublishedRelease, upToDate, available(SoftwareUpdateRelease), failed
}

@MainActor
final class SoftwareUpdates: ObservableObject {
    static let shared = SoftwareUpdates()
    static let cask = "squazaryu/tap/t-menubar"

    @Published private(set) var status: SoftwareUpdateStatus = .unchecked
    @Published private(set) var checking = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var installMessage: String?
    @Published private(set) var openingInstaller = false
    @Published var automaticChecks: Bool {
        didSet { defaults.set(automaticChecks, forKey: Key.automatic) }
    }

    let installedVersion: AppVersion
    var isGroupCollapsed = { false }
    private let defaults: UserDefaults
    private let fetch: () async throws -> SoftwareUpdateRelease?
    private let now: () -> Date
    private var timer: Timer?

    private enum Key {
        static let automatic = "softwareUpdates.automatic"
        static let lastCheck = "softwareUpdates.lastCheck"
        static let lastAttempt = "softwareUpdates.lastAttempt"
        static let release = "softwareUpdates.release"
        static let noPublishedRelease = "softwareUpdates.noPublishedRelease"
    }

    init(defaults: UserDefaults = .standard, installedVersion: AppVersion = .current,
         fetch: @escaping () async throws -> SoftwareUpdateRelease? = { try await SoftwareUpdateClient().fetch() },
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.installedVersion = installedVersion
        self.fetch = fetch
        self.now = now
        automaticChecks = defaults.object(forKey: Key.automatic) as? Bool ?? true
        lastCheck = defaults.object(forKey: Key.lastCheck) as? Date
        if let data = defaults.data(forKey: Key.release), let release = try? SoftwareUpdateRelease.decode(data) {
            status = release.isNewer(than: installedVersion) ? .available(release) : .upToDate
        } else if defaults.bool(forKey: Key.noPublishedRelease) {
            status = .noPublishedRelease
        }
    }

    func startBackgroundChecks() {
        guard timer == nil, SoftwareUpdateInstaller.isInstalledCopy else { return }
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task { await check() }
    }

    func check(manual: Bool = false) async {
        guard !checking else { return }
        let started = now()
        let attempt = defaults.object(forKey: Key.lastAttempt) as? Date
        guard manual || (automaticChecks && Self.isDue(now: started, lastCheck: lastCheck, lastAttempt: attempt)) else { return }
        checking = true
        installMessage = nil
        defaults.set(started, forKey: Key.lastAttempt)
        defer { checking = false }

        do {
            let release = try await fetch()
            let data = try release.map { try JSONEncoder().encode($0) }
            defaults.set(data, forKey: Key.release)
            defaults.set(release == nil, forKey: Key.noPublishedRelease)
            let checked = now()
            defaults.set(checked, forKey: Key.lastCheck)
            lastCheck = checked
            if let release {
                status = release.isNewer(than: installedVersion) ? .available(release) : .upToDate
            } else {
                status = .noPublishedRelease
            }
        } catch {
            status = .failed
        }
    }

    static func isDue(now: Date, lastCheck: Date?, lastAttempt: Date?) -> Bool {
        func elapsed(_ date: Date?, delay: TimeInterval) -> Bool {
            guard let date, date <= now else { return true }
            return now.timeIntervalSince(date) >= delay
        }
        return elapsed(lastCheck, delay: 7 * 24 * 3600) && elapsed(lastAttempt, delay: 6 * 3600)
    }

    func install() async {
        guard case let .available(release) = status, !openingInstaller, !checking else { return }
        openingInstaller = true
        defer { openingInstaller = false }
        do {
            try await SoftwareUpdateInstaller.openTerminal(for: release, installed: installedVersion,
                                                           restoreCollapsedGroup: isGroupCollapsed())
            installMessage = "Ход обновления отображается в Терминале."
        } catch {
            installMessage = "Не удалось открыть установщик. Повторите попытку или обновите T‑MenuBar в Терминале."
        }
    }
}
