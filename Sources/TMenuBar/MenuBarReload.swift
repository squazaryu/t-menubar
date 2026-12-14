import AppKit
import Darwin
import MenuBarCore

@MainActor
enum MenuBarReload {
    private static let bundleID = "com.apple.MenuBarAgent"
    private static let executable = "/System/Library/CoreServices/MenuBarAgent.app/Contents/MacOS/MenuBarAgent"

    static func run() async throws {
        guard let previous = currentAgent() else {
            throw VisibilityFailure("Не удалось найти системный процесс строки меню.")
        }
        guard kill(previous, SIGTERM) == 0 else {
            throw VisibilityFailure("macOS не разрешила перезапустить строку меню.")
        }

        // launchd starts a replacement when the system agent exits.
        for _ in 0..<32 {
            try await Task.sleep(for: .milliseconds(250))
            if let current = currentAgent(), current != previous { return }
        }
        throw VisibilityFailure("Строка меню не появилась после перезапуска.")
    }

    private static func currentAgent() -> pid_t? {
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated && $0.executableURL?.path == executable && $0.processIdentifier > 1 }
        guard matches.count == 1 else { return nil }
        return matches.first?.processIdentifier
    }
}
