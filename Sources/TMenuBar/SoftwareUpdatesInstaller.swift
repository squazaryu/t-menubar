import AppKit

enum SoftwareUpdateInstaller {
    private static let installedApp = URL(fileURLWithPath: "/Applications/T-MenuBar.app", isDirectory: true)

    static var isInstalledCopy: Bool {
        Bundle.main.bundleURL.resolvingSymlinksInPath() == installedApp.resolvingSymlinksInPath()
    }

    static var hasHomebrew: Bool {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private struct InstallRequest: Encodable {
        let release: SoftwareUpdateRelease
        let installedVersion: String
        let installedBuild: Int
        let restoreCollapsedGroup: Bool
    }

    @MainActor
    static func openTerminal(for release: SoftwareUpdateRelease, installed: AppVersion,
                             restoreCollapsedGroup: Bool) async throws {
        guard isInstalledCopy, hasHomebrew, release.isNewer(than: installed), let version = installed.version,
              let build = installed.build.flatMap(Int.init),
              let resource = Bundle.main.url(forResource: "UpdateWithHomebrew", withExtension: "command") else {
            throw SoftwareUpdateError.invalidInstallRequest
        }
        let request = InstallRequest(release: release, installedVersion: version, installedBuild: build,
                                     restoreCollapsedGroup: restoreCollapsedGroup)
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("T-MenuBar-Update-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let script = folder.appendingPathComponent(resource.lastPathComponent)
            try files.copyItem(at: resource, to: script)
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            try JSONEncoder().encode(request).write(to: folder.appendingPathComponent("request.json"), options: .atomic)
            let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app", isDirectory: true)
            _ = try await NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: .init())
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }
}
