import AppKit
import MenuBarCore
import ServiceManagement

@main
enum TMenuBarApp {
    @MainActor
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--check-native" {
            let storage = ControlCenterSwitches()
            let document = try? MenuBarPreferenceDocument(data: storage.read())
            let selection = Set(HiddenGroupStore().apps.keys)
            print("per_app_preferences_api=\(storage.isSupported)")
            print("tracked_app_switches=\(document?.states.count.description ?? "unavailable")")
            print("selected_apps_with_switches=\(document.map { selection.intersection($0.states.keys).count.description } ?? "unavailable")")
            print("selected_apps=\(selection.count)")
            print("bundle_in_applications=\(SystemMenuBarBackend.installed)")
            let loginStatus = SystemMenuBarBackend.installed
                ? LoginItemRegistration.diagnosticName(for: SMAppService.mainApp.status) : "outside_applications"
            print("login_item_status=\(loginStatus)")
            exit(document != nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}
