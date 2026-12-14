import AppKit
import SwiftUI

struct MenuBarIconPermissionView: View {
    @ObservedObject var setup: MenuBarIconPermissionSetup
    let onReady: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Доступ к значкам строки меню", systemImage: "lock.shield")
                .font(.title3.weight(.semibold))
            Text("macOS просит два разрешения. Мы читаем, какому приложению принадлежит значок, и берём его изображение из верхней полосы. Кадры остаются в памяти.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                row(.accessibility, granted: setup.status.accessibility)
                row(.screenRecording, granted: setup.status.screenRecording)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 8))

            if let missing = setup.status.missing {
                Text(instructions(for: missing))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if setup.requested == missing, needsSeparateSettingsButton(for: missing) {
                    Button("Открыть нужный раздел macOS") { missing.openSettings() }
                        .font(.callout)
                }
            }

            HStack(spacing: 8) {
                Button("Отмена", role: .cancel) { setup.isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Проверить доступ") { setup.refresh() }
                Button(buttonTitle) {
                    if setup.status.missing == nil { finishIfReady() }
                    else { setup.continueToSystem() }
                }
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.small)
        }
        .padding(18)
        .frame(minWidth: 310, idealWidth: 425, maxWidth: 445)
        .task {
            while !Task.isCancelled {
                setup.refresh()
                if setup.status.missing == nil { break }
                do { try await Task.sleep(for: .seconds(1)) }
                catch { break }
            }
        }
        .onChange(of: setup.status, initial: true) {
            finishIfReady()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            setup.refresh()
            finishIfReady()
        }
        .accessibilityIdentifier("native-icon-permissions-sheet")
    }

    private var buttonTitle: String {
        if setup.status.missing == nil { return "Готово" }
        if setup.status.missing == .screenRecording { return "Запросить запись экрана" }
        if #available(macOS 27.3, *) { return "Открыть настройки" }
        return "Запросить доступ"
    }

    private func finishIfReady() {
        if NSApp.isActive, setup.isPresented, setup.status.missing == nil { onReady() }
    }

    private func needsSeparateSettingsButton(for permission: MenuBarIconPermission) -> Bool {
        if #available(macOS 27.3, *) { return permission == .screenRecording }
        return true
    }

    private func row(_ permission: MenuBarIconPermission, granted: Bool) -> some View {
        HStack {
            Label(permission.title, systemImage: granted ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(granted ? Color.primary : .secondary)
            Spacer(minLength: 4)
            Text(granted ? "Разрешено" : "Нужен доступ")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private func instructions(for missing: MenuBarIconPermission) -> String {
        switch missing {
        case .accessibility:
            if #available(macOS 27.3, *) {
                return "В разделе «Конфиденциальность и безопасность → Обход защиты системы и приложений» найдите T‑MenuBar. Если приложения нет, нажмите «+» и выберите его в «Недавно запрошено» или в «Программах». Если доступен выбор приложений, укажите MenuBarAgent и владельцев нужных значков."
            }
            return "В разделе «Конфиденциальность и безопасность → Универсальный доступ» разрешите T‑MenuBar. Если его нет, добавьте T‑MenuBar из папки «Программы»."
        case .screenRecording:
            return "В разделе «Конфиденциальность и безопасность → Запись экрана и системного аудио» разрешите T‑MenuBar. Если macOS попросит перезапустить приложение, после перезапуска откройте настройки и включите предпросмотр снова."
        }
    }
}
