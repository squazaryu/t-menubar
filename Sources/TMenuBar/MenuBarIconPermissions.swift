import AppKit
import ApplicationServices
import Combine
import Darwin

enum MenuBarIconPermission: Equatable {
    case accessibility
    case screenRecording

    var title: String {
        switch self {
        case .accessibility: "Распознавание значков"
        case .screenRecording: "Запись экрана"
        }
    }

    var settingsURL: URL {
        switch self {
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .screenRecording:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        }
    }

    @MainActor
    func openSettings() {
        if !NSWorkspace.shared.open(settingsURL) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }
}

@MainActor
enum MenuBarAccessibility {
    private static let target = "com.apple.MenuBarAgent"
    private static let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    // Xcode 27.2 does not declare this key. Use the system's exported
    // value when present, and avoid an all-app prompt on the new system.
    private static let targetKey: String? = {
        guard #available(macOS 27.3, *), let handle = dlopen(
            "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY
        ) else { return nil }
        defer { dlclose(handle) }
        guard let pointer = dlsym(handle, "kAXTrustedCheckOptionTargetBundleIdentifier"),
              let value = pointer.assumingMemoryBound(to: Optional<Unmanaged<CFString>>.self).pointee
        else { return nil }
        return value.takeUnretainedValue() as String
    }()

    static var isAuthorized: Bool {
        if AXIsProcessTrusted() { return true }
        guard let key = targetKey else { return false }
        return AXIsProcessTrustedWithOptions([key: target, promptKey: false] as CFDictionary)
    }

    static func request() {
        if #available(macOS 27.3, *) {
            if let key = targetKey {
                _ = AXIsProcessTrustedWithOptions([key: target, promptKey: true] as CFDictionary)
            }
            // Fresh installs may only appear in “Recently Requested”.
            MenuBarIconPermission.accessibility.openSettings()
        } else {
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        }
    }
}

struct MenuBarIconPermissionStatus: Equatable {
    var accessibility: Bool
    var screenRecording: Bool

    var missing: MenuBarIconPermission? {
        if !accessibility { return .accessibility }
        return screenRecording ? nil : .screenRecording
    }
}

@MainActor
final class MenuBarIconPermissionSetup: ObservableObject {
    @Published private(set) var status = MenuBarIconPermissionStatus(accessibility: false, screenRecording: false)
    @Published var isPresented = false
    @Published private(set) var requested: MenuBarIconPermission?
    private let readStatus: () -> MenuBarIconPermissionStatus
    private let request: (MenuBarIconPermission) -> Void

    convenience init() {
        self.init(readStatus: {
            MenuBarIconPermissionStatus(accessibility: MenuBarAccessibility.isAuthorized,
                                       screenRecording: CGPreflightScreenCaptureAccess())
        }, request: { permission in
            switch permission {
            case .accessibility: MenuBarAccessibility.request()
            case .screenRecording: _ = CGRequestScreenCaptureAccess()
            }
        })
    }

    init(readStatus: @escaping () -> MenuBarIconPermissionStatus,
         request: @escaping (MenuBarIconPermission) -> Void) {
        self.readStatus = readStatus
        self.request = request
    }

    /// Called by a user action, never by opening the page with a saved mode.
    @discardableResult
    func offer() -> Bool {
        refresh()
        requested = nil
        isPresented = status.missing != nil
        return !isPresented
    }

    func refresh() {
        let current = readStatus()
        if current != status { status = current }
    }

    func continueToSystem() {
        guard isPresented else { return }
        refresh()
        guard let next = status.missing else { return }
        requested = next
        request(next)
        refresh()
    }
}
