import AppKit
import SwiftUI

struct SoftwareUpdatesView: View {
    @ObservedObject private var updates = SoftwareUpdates.shared
    @State private var confirmsInstallation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Установлено", value: updates.installedVersion.fullTitle)
                if updates.checking {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Проверяем обновления…")
                    }
                } else {
                    Text(statusMessage).foregroundStyle(.secondary)
                }
                if let checked = updates.lastCheck {
                    LabeledContent("Последняя успешная проверка", value: checked.formatted(date: .abbreviated, time: .shortened))
                }
                Divider()
                Toggle("Проверять обновления раз в неделю", isOn: $updates.automaticChecks)
                    .toggleStyle(.switch)
                HStack(spacing: 12) {
                    Button("Проверить сейчас") { Task { await updates.check(manual: true) } }
                        .disabled(updates.checking || updates.openingInstaller)
                    if case .available = updates.status, SoftwareUpdateInstaller.isInstalledCopy,
                       SoftwareUpdateInstaller.hasHomebrew {
                        Button("Обновить через Homebrew…") { confirmsInstallation = true }
                            .disabled(updates.checking || updates.openingInstaller)
                    }
                }
                if case .available = updates.status {
                    if !SoftwareUpdateInstaller.isInstalledCopy {
                        Text("Для обновления откройте T‑MenuBar из папки «Программы».")
                            .foregroundStyle(.secondary)
                    } else if !SoftwareUpdateInstaller.hasHomebrew {
                        Link("Установить Homebrew", destination: URL(string: "https://brew.sh/")!)
                    }
                    if let message = updates.installMessage {
                        Text(message).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .alert("Обновить T‑MenuBar через Homebrew?", isPresented: $confirmsInstallation) {
            Button("Отмена", role: .cancel) {}
            Button("Открыть Терминал") { Task { await updates.install() } }
        } message: {
            Text("Терминал проверит пакет \(SoftwareUpdates.cask), завершит T‑MenuBar и запустит его снова после установки.")
        }
        .accessibilityIdentifier("software-updates-settings")
    }

    private var statusMessage: String {
        switch updates.status {
        case .unchecked: "Проверка ещё не выполнялась."
        case .noPublishedRelease: "В Homebrew пока нет опубликованного релиза T‑MenuBar."
        case .upToDate: "Новая версия не найдена."
        case let .available(release): "Доступна версия \(release.displayVersion)."
        case .failed: "Не удалось проверить обновления. Повторите попытку позже."
        }
    }
}
