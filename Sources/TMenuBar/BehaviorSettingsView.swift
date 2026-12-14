import AppKit
import SwiftUI

struct BehaviorSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var copiedCommand: MenuBarCommand?
    @State private var showsAdvanced = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("Раскрытие группы") {
                    Toggle("Раскрывать при наведении на значок T‑MenuBar", isOn: binding(\.revealOnHover))
                        .toggleStyle(.switch)
                        .accessibilityIdentifier("reveal-on-hover")
                    Divider()
                    Picker("Сворачивать группу через", selection: binding(\.groupDelay)) { delayChoices }
                    caption("Таймер общий для щелчка и наведения. Отсчёт начинается, когда указатель покидает строку меню.")
                    Divider()
                    Picker("Скрывать отдельный значок через", selection: binding(\.appDelay)) { delayChoices }
                    caption("«Показать всё» отменяет автосворачивание.")
                }
                section("Запуск") {
                    LoginAtLaunchRow()
                        .toggleStyle(.switch)
                }
                section("Расширенные настройки") {
                    DisclosureGroup("Горячие клавиши и автоматизация", isExpanded: $showsAdvanced) {
                        advancedSettings
                            .padding(.top, 12)
                    }
                    .accessibilityIdentifier("advanced-behavior-settings")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .accessibilityIdentifier("behavior-settings")
    }

    private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(.primary.opacity(0.08))
                        .allowsHitTesting(false)
                }
        }
    }

    private var advancedSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Горячие клавиши").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            shortcutPicker(.toggleGroup, keyPath: \.toggleShortcut)
            shortcutPicker(.showAll, keyPath: \.showAllShortcut)
            shortcutPicker(.quickAccess, keyPath: \.quickAccessShortcut)
            if let message = model.shortcutMessage {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            caption("Сочетания работают из любого приложения.")
            Divider()
            Text("Автоматизация").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            caption("В «Командах» добавьте действие «Открыть URL». В Терминале используйте open с этой ссылкой.")
            ForEach(MenuBarCommand.allCases, id: \.self) { command in
                HStack {
                    Text(command.title)
                    Spacer(minLength: 8)
                    Button(copiedCommand == command ? "Скопировано" : "Копировать URL",
                           systemImage: copiedCommand == command ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        if NSPasteboard.general.setString(AutomationURL.address(for: command), forType: .string) {
                            copiedCommand = command
                        }
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Копировать URL для «\(command.title)»")
                    .accessibilityValue(copiedCommand == command ? "Скопировано" : "")
                    .help(AutomationURL.address(for: command))
                }
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var delayChoices: some View {
        ForEach(VisibilityDelay.allCases, id: \.self) { delay in Text(delay.title).tag(delay) }
    }

    private func shortcutPicker(
        _ command: MenuBarCommand, keyPath: WritableKeyPath<InteractionSettings, MenuBarShortcut>
    ) -> some View {
        Picker(command.title, selection: binding(keyPath)) {
            ForEach(MenuBarShortcut.allCases, id: \.self) { shortcut in
                Text(shortcut.title)
                    .tag(shortcut)
                    .disabled(shortcut != .off && model.interactionSettings.shortcuts.contains {
                        $0.key != command && $0.value == shortcut
                    })
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<InteractionSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.interactionSettings[keyPath: keyPath] },
            set: { value in
                var settings = model.interactionSettings
                settings[keyPath: keyPath] = value
                model.updateInteractionSettings(settings)
            }
        )
    }
}
