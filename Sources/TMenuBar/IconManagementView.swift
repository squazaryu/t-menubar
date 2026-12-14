import AppKit
import MenuBarCore
import SwiftUI

struct IconManagementView: View {
    @ObservedObject var model: SettingsModel
    let openProfiles: () -> Void

    @State private var search = ""
    @State private var showDetails = false
    @StateObject private var mirror = MenuBarMirrorSession()
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MenuBarMirrorView(mirror: mirror)
                    if let blocker = model.blockers.first {
                        accessPanel(blocker)
                    } else {
                        groupOverview
                        if let profile = model.activeProfile {
                            GroupLayoutPreview(model: model, profile: profile, mirror: mirror)
                                .id(profile.id)
                        }
                        DisclosureGroup("Поиск и состояние значков", isExpanded: $showDetails) {
                            VStack(spacing: 10) {
                                searchAndFilter
                                iconLists
                            }
                            .padding(.top, 8)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if model.blockers.isEmpty || model.state != .shown {
                Divider()
                actionBar
            }
        }
        .onChange(of: model.searchRequest, initial: true) {
            if model.searchRequest != nil {
                showDetails = true
                search = ""
                searchFocused = true
            }
        }
        .task { await mirror.monitorPresence() }
        .onChange(of: mirror.presence?.visibleIDs) {
            if let ids = mirror.presence?.visibleIDs,
               !Set(ids).isSubset(of: Set(model.owners.map(\.id))) {
                Task { await model.refresh() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            mirror.refreshPresence()
        }
        .accessibilityIdentifier("menu-bar-settings")
    }

    private var groupOverview: some View {
        HStack(spacing: 8) {
            groupIdentity
            Spacer(minLength: 2)
            profileMenu
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(InterfaceStyle.accent.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(InterfaceStyle.accent.opacity(0.20))
                .allowsHitTesting(false)
        }
    }

    private var groupIdentity: some View {
        HStack(spacing: 10) {
            Image(systemName: stateSymbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(InterfaceStyle.accent)
                .frame(width: 32, height: 32)
                .background(InterfaceStyle.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(stateTitle)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text("Скрытые · \(model.activeProfile?.hiddenGroupIDs.count ?? 0)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var stateTitle: String {
        switch model.state {
        case .shown: "Группа раскрыта"
        case .hidden: "Группа скрыта"
        case .hiding: "Сворачиваю группу…"
        case .releaseFailed: "Нужно вернуть значки"
        }
    }

    private var stateSymbol: String {
        switch model.state {
        case .shown: "eye"
        case .hidden: "eye.slash"
        case .hiding: "hourglass"
        case .releaseFailed: "exclamationmark.circle"
        }
    }

    @ViewBuilder
    private var profileMenu: some View {
        if let profile = model.activeProfile {
            Menu {
                ForEach(model.profiles.profiles) { choice in
                    Button {
                        model.useProfile(id: choice.id)
                    } label: {
                        if choice.id == profile.id {
                            Label(choice.name, systemImage: "checkmark")
                        } else {
                            Text(choice.name)
                        }
                    }
                    .disabled(choice.id == profile.id || !model.canEditSelection)
                }
                Divider()
                Button("Управлять профилями…", action: openProfiles)
            } label: {
                Label {
                    Text(profile.name).lineLimit(1)
                } icon: {
                    Image(systemName: "square.stack")
                }
                .frame(maxWidth: 98, alignment: .leading)
            }
            .menuStyle(.borderedButton)
            .accessibilityLabel("Активный профиль \(profile.name)")
            .help(profile.name)
        }
    }

    private var searchAndFilter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                searchField.frame(minWidth: 141)
                filterPicker.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                searchField
                filterPicker
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Найти приложение", text: $search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !search.isEmpty {
                Button("Очистить поиск", systemImage: "xmark.circle.fill") {
                    search = ""
                    searchFocused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .menuBarSearchSurface(focused: searchFocused)
    }

    private var filterPicker: some View {
        Picker("Фильтр значков", selection: $model.filter) {
            ForEach(ApplicationFilter.allCases, id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
    }

    private var iconLists: some View {
        let inventory = IconInventory(owners: model.owners, selection: model.selection, state: model.state,
                                      groupOrder: model.activeProfile?.orderedBundleIDs ?? [],
                                      alwaysHidden: model.activeProfile?.alwaysHiddenIDs ?? [])
        let sections = IconInventory.Section.allCases.compactMap { section -> (IconInventory.Section, [IconInventory.Row])? in
            let rows = inventory.entries(in: section, filter: model.filter, search: search)
            return rows.isEmpty ? nil : (section, rows)
        }
        return VStack(spacing: 13) {
            if sections.isEmpty {
                emptyState
            }
            ForEach(sections, id: \.0) { section, rows in
                rowsPanel(section, rows: rows)
            }
        }
    }

    private func rowsPanel(_ section: IconInventory.Section, rows: [IconInventory.Row]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(section.rawValue).font(.callout.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(rows.count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("Группа")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.028))
            Divider().opacity(0.75)
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    inventoryRow(row)
                    if row.id != rows.last?.id {
                        Divider().padding(.leading, 43).opacity(0.65)
                    }
                }
            }
        }
        .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08))
                .allowsHitTesting(false)
        }
    }

    private func inventoryRow(_ row: IconInventory.Row) -> some View {
        HStack(spacing: 9) {
            appIcon(row)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.callout.weight(.medium)).lineLimit(1)
                if let state = row.status.title {
                    Text(state).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if row.owner?.referencesDifferentCopy == true {
                    Label("Другая копия в реестре macOS", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let owner = row.owner, model.state == .hidden, owner.isManaged, !row.alwaysHidden {
                Button {
                    Task { await model.setRevealed(owner) }
                } label: {
                    Image(systemName: owner.isAllowed ? "eye.slash" : "eye")
                        .frame(width: 16)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(owner.isAllowed ? "Снова скрыть \(row.name)" : "Временно показать \(row.name)")
                .help(owner.isAllowed ? "Снова скрыть" : "Временно показать")
            }
            Toggle("Скрывать \(row.name) вместе с группой", isOn: Binding(
                get: { row.included },
                set: { model.select(id: row.id, name: row.name, included: $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!model.canEditSelection || !row.canEdit)
            .help(row.included ? "Убрать из группы" : "Добавить в группу")
            .frame(width: 32)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 42)
        .help(row.id)
    }

    private func appIcon(_ row: IconInventory.Row) -> some View {
        Group {
            if let icon = row.owner.flatMap({ NSRunningApplication.runningApplications(withBundleIdentifier: $0.id).first?.icon }) {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: row.status == .notRunning ? "questionmark.app" : "app")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 25, height: 25)
                    .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(width: 25, height: 25)
        .accessibilityHidden(true)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(emptyTitle, systemImage: search.isEmpty ? "menubar.rectangle" : "magnifyingglass")
        } description: {
            if search.isEmpty && model.filter == .group {
                Text("Отметьте приложения, которые хотите скрывать вместе.")
            }
        } actions: {
            if model.filter != .all {
                Button("Показать все приложения") { model.filter = .all }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private var emptyTitle: String {
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Ничего не найдено" }
        if model.scanning { return "Обновляю список…" }
        switch model.filter {
        case .all: return "Приложения не найдены"
        case .group: return "Группа пуста"
        case .unavailable: return "Все значки доступны"
        }
    }

    private func accessPanel(_ blocker: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(model.offersMenuBarFolderAccess ? "Доступ к настройкам строки" : "Управление недоступно",
                  systemImage: "folder")
                .font(.headline)
            Text(blocker)
                .font(.callout)
                .foregroundStyle(.secondary)
            if model.offersMenuBarFolderAccess {
                Button("Выбрать папку…", action: model.requestMenuBarFolderAccess)
                    .primaryMenuBarAction()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let message = model.message {
                Label(message, systemImage: "info.circle")
                    .font(.caption)
                    .lineLimit(3)
                    .help(message)
            }
            HStack(spacing: 8) {
                Button("Обновить список", systemImage: "arrow.clockwise") {
                    Task { await model.refresh() }
                }
                .labelStyle(.iconOnly)
                .help("Обновить список приложений")
                .disabled(model.scanning || model.state == .hiding)

                if model.scanning {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Обновляю список")
                }
                Spacer(minLength: 0)
                if model.state == .shown {
                    if model.hasAlwaysHidden && !model.isAlwaysHiddenPaused {
                        Button("Показать всё", systemImage: "eye") { model.showAll() }
                            .help("Временно показать и постоянно скрытые значки")
                    }
                    Button(model.isAlwaysHiddenPaused ? "Возобновить скрытие" : "Скрыть группу",
                           systemImage: "eye.slash") { Task { await model.hideGroup() } }
                        .primaryMenuBarAction().disabled(!model.canHide)
                } else {
                    Button("Показать всё", systemImage: "eye") { model.showAll() }
                        .primaryMenuBarAction()
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
