import AppKit
import ServiceManagement
import SwiftUI

struct LoginAtLaunchRow: View {
    @StateObject private var registration = LoginItemRegistration(
        isInstalled: SystemMenuBarBackend.installed, service: SMAppService.mainApp
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Запускать при входе", isOn: Binding(
                get: { registration.isRegistered }, set: { registration.setEnabled($0) }
            ))
            .disabled(!registration.isInstalled)
            .accessibilityIdentifier("launch-at-login")
            if !registration.isInstalled {
                Text("Доступно после установки приложения в /Applications.").font(.caption).foregroundStyle(.secondary)
            } else if registration.status == .requiresApproval {
                Text("macOS ждёт подтверждения запуска при входе.").font(.caption).foregroundStyle(.secondary)
                Button("Подтвердить в системных настройках") { SMAppService.openSystemSettingsLoginItems() }
                    .font(.caption)
            }
            if let message = registration.message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear(perform: registration.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            registration.refresh()
        }
    }
}
