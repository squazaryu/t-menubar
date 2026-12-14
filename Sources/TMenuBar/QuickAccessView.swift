import AppKit
import MenuBarCore
import SwiftUI

struct QuickAccessView: View {
    @ObservedObject var model: SettingsModel
    var close: () -> Void
    var openSettings: () -> Void

    @State private var query = ""
    @State private var selectedID: String?
    @FocusState private var searchFocused: Bool
    private let accent = InterfaceStyle.accent

    var body: some View {
        VStack(spacing: 0) {
            header
            if let blocker = model.blockers.first {
                ContentUnavailableView {
                    Label("Доступ к строке меню", systemImage: "lock")
                } description: {
                    Text(blocker)
                } actions: {
                    Button("Открыть настройки", action: openSettings)
                }
            } else {
                listContent
            }
            if let message = model.message {
                Label(message, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 9)
            }
            Divider()
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
        .onExitCommand(perform: close)
        .task { searchFocused = true }
        .onChange(of: rows.map(\.id), initial: true) {
            if !rows.contains(where: { $0.id == selectedID }) {
                selectedID = rows.first?.id
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Быстрый доступ").font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if model.state == .hidden {
                    Text("\(model.quickAccessApps.filter { !$0.isAllowed }.count) скрыто")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.12), in: Capsule())
                }
                if model.profiles.profiles.count > 1 {
                    Menu {
                        ForEach(model.profiles.profiles) { profile in
                            Button {
                                model.useProfile(id: profile.id)
                            } label: {
                                if profile.id == model.activeProfileID { Label(profile.name, systemImage: "checkmark") }
                                else { Text(profile.name) }
                            }
                            .disabled(!model.canEditSelection || profile.id == model.activeProfileID)
                        }
                    } label: {
                        Image(systemName: "square.stack")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Активный профиль: \(model.activeProfile?.name ?? "")")
                    .help("Сменить профиль")
                }
            }
            if model.blockers.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Найти приложение", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit(activateSelection)
                        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { key in
                            guard !rows.isEmpty else { return .ignored }
                            moveSelection(by: key.key == .upArrow ? -1 : 1)
                            return .handled
                        }
                    if !query.isEmpty {
                        Button("Очистить", systemImage: "xmark.circle.fill") {
                            query = ""
                            searchFocused = true
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
                .menuBarSearchSurface(focused: searchFocused)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var listContent: some View {
        if rows.isEmpty {
            ContentUnavailableView {
                Label(emptyTitle, systemImage: "square.stack")
            } description: {
                if query.isEmpty, model.selection.isEmpty {
                    Text("Добавьте приложения в группу через настройки.")
                }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows) { owner in
                            if model.state == .hidden {
                                Button {
                                    activate(owner)
                                } label: {
                                    row(owner)
                                }
                                .buttonStyle(.plain)
                                .id(owner.id)
                                .accessibilityLabel(actionLabel(owner))
                                .accessibilityAddTraits(owner.id == selectedID ? .isSelected : [])
                            } else {
                                row(owner)
                                    .id(owner.id)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .onChange(of: selectedID) {
                    if let selectedID { proxy.scrollTo(selectedID) }
                }
            }
        }
    }

    private func row(_ owner: MenuBarOwner) -> some View {
        HStack(spacing: 10) {
            if let icon = NSRunningApplication.runningApplications(withBundleIdentifier: owner.id).first?.icon {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "app")
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            }
            Text(owner.name).font(.body.weight(.medium)).lineLimit(1)
            Spacer(minLength: 0)
            if model.state == .hidden {
                if owner.id == selectedID {
                    Image(systemName: "return")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                Text(owner.isAllowed ? "Скрыть" : "Показать")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(owner.id == selectedID ? accent : .secondary)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(model.state == .hidden && owner.id == selectedID ? accent.opacity(0.15) : .clear,
                    in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }

    private var footer: some View {
        HStack {
            Button("Настройки", systemImage: "gearshape", action: openSettings)
                .labelStyle(.iconOnly)
                .help("Настройки T‑MenuBar")
            if model.state == .hidden, !rows.isEmpty {
                Text("↑ ↓  Выбор   ↵  Действие")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.state == .hidden {
                Button("Показать группу") {
                    if model.revealGroup() { close() }
                }
                .primaryMenuBarAction()
            } else if model.state == .releaseFailed {
                Button("Показать всё") { model.showAll() }
                    .primaryMenuBarAction()
            } else {
                Button("Скрыть группу") {
                    Task { if await model.hideGroup() { close() } }
                }
                .primaryMenuBarAction()
                .disabled(!model.canHide)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var rows: [MenuBarOwner] {
        let group = model.state == .hidden ? model.quickAccessApps
            : model.owners.filter { model.selection[$0.id] != nil }
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else { return group }
        return group.filter { $0.name.localizedStandardContains(search) || $0.id.localizedStandardContains(search) }
    }

    private var emptyTitle: String {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Ничего не найдено" }
        if model.scanning { return "Обновляю список…" }
        return model.selection.isEmpty ? "Группа пуста" : "Значки группы недоступны"
    }

    private func actionLabel(_ owner: MenuBarOwner) -> String {
        return owner.isAllowed ? "Скрыть \(owner.name)" : "Показать \(owner.name)"
    }

    private func moveSelection(by direction: Int) {
        let items = rows
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[min(items.count - 1, max(0, current + direction))].id
    }

    private func activateSelection() {
        if let owner = rows.first(where: { $0.id == selectedID }) { activate(owner) }
    }

    private func activate(_ owner: MenuBarOwner) {
        guard model.state == .hidden else { return }
        Task {
            let wasHidden = !owner.isAllowed
            if await model.setRevealed(owner), wasHidden { close() }
        }
    }
}
