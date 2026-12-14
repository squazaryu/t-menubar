import AppKit
import CoreTransferable
import MenuBarCore
import SwiftUI
import UniformTypeIdentifiers

struct GroupLayoutDrag: Codable, Transferable {
    let session: UUID
    let id: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.tumowuh.tmenubar.group-order-row"))
            .visibility(.ownProcess)
    }

    static func placement(at x: CGFloat, width: CGFloat) -> GroupProfile.Placement {
        x < width / 2 ? .before : .after
    }
}

struct GroupLayoutPreview: View {
    typealias Lane = GroupProfile.Lane
    @ObservedObject var model: SettingsModel
    let profile: GroupProfile
    @ObservedObject var mirror: MenuBarMirrorSession
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("groupLayoutIconSource") private var iconSource: IconSource = .application
    @State private var dragSession = UUID()
    @State private var dropTarget: String?
    @StateObject private var permissionSetup = MenuBarIconPermissionSetup()

    private let tileWidth: CGFloat = 35

    private enum IconSource: String, CaseIterable {
        case application, menuBar

        var title: String {
            switch self {
            case .application: "Иконки приложений"
            case .menuBar: "Значки строки меню"
            }
        }
    }

    var body: some View {
        let rows = GroupLayoutRows(profile: profile, owners: model.owners, presence: mirror.presence)
        let names = Dictionary(model.owners.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Раскладка значков").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Перетаскивайте иконки между полосами и внутри них.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("Изображения значков", selection: iconSourceBinding) {
                ForEach(IconSource.allCases, id: \.self) { source in
                    Text(source.title).tag(source)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityIdentifier("group-layout-icon-source")
            if mirror.presence == nil { presenceStatus }
            if iconSource == .menuBar, mirror.presence != nil { nativeIconStatus }
            ForEach(Lane.allCases, id: \.self) { lane in
                strip(lane, ids: rows.ids(in: lane), names: names, visibleIDs: rows.visible)
            }
            if !rows.savedUnconfirmed.isEmpty {
                savedApps(rows.savedUnconfirmed, names: names, visibleIDs: rows.visible)
            }
            if model.hasAlwaysHidden {
                Text("«Показать всё» временно раскрывает и постоянно скрытые значки.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Порядок в предпросмотре сохраняется в профиле. Позиции в системной строке задаются в macOS.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: iconSource, initial: true) {
            mirror.showNativeIcons(iconSource == .menuBar)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            mirror.updateIconAccess()
        }
        .sheet(isPresented: $permissionSetup.isPresented) {
            MenuBarIconPermissionView(setup: permissionSetup, onReady: finishPermissionSetup)
        }
        .accessibilityIdentifier("group-layout-preview")
    }

    private var presenceStatus: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !mirror.canReadPresence {
                Text("Для проверки видимых значков нужен доступ к системной строке.")
                if #available(macOS 27.0, *) {
                    Button("Разрешить проверку…") {
                        if iconSource == .menuBar {
                            offerPermissionSetup()
                        } else {
                            MenuBarAccessibility.request()
                            mirror.refreshPresence()
                        }
                    }
                    .controlSize(.small)
                }
            } else {
                Text("Пока не удалось проверить строку на этом дисплее.")
                Button("Проверить снова") { mirror.refreshPresence() }
                    .controlSize(.small)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var iconSourceBinding: Binding<IconSource> {
        Binding(get: { iconSource }, set: { next in
            guard iconSource != next else { return }
            iconSource = next
            mirror.showNativeIcons(next == .menuBar)
            if next == .menuBar, #available(macOS 27.0, *) { offerPermissionSetup() }
        })
    }

    private func offerPermissionSetup() {
        if permissionSetup.offer() { finishPermissionSetup() }
    }

    private func finishPermissionSetup() {
        permissionSetup.isPresented = false
        guard iconSource == .menuBar else { return }
        mirror.updateIconAccess()
        mirror.startIfAuthorized()
    }

    @ViewBuilder
    private var nativeIconStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            if #available(macOS 27.0, *) {
                if !mirror.hasIconAccess || !mirror.isActive {
                    Text("Включите запись экрана и разрешите распознавание, чтобы увидеть системные значки.")
                    Button("Настроить доступ…", action: offerPermissionSetup)
                    .controlSize(.small)
                } else if mirror.status == .live, mirror.iconImages.isEmpty {
                    Text("Пока не найдено совпадений со значками. Убедитесь, что они видны в строке и у T‑MenuBar есть доступ к их владельцам.")
                    Button("Проверить разрешение в macOS") { MenuBarIconPermission.accessibility.openSettings() }
                        .controlSize(.small)
                } else {
                    Text("Для снимков скрытых значков нажмите «Показать всё». Пока снимка нет, видны название и статус.")
                }
            } else {
                Text("Сопоставление системных значков доступно на macOS 27.")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func savedApps(_ ids: [String], names: [String: String], visibleIDs: [String]) -> some View {
        DisclosureGroup("В профиле, значок не подтверждён · \(ids.count)") {
            VStack(alignment: .leading, spacing: 3) {
                Text("Приложения остаются в профиле. Их можно перенести или убрать.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(ids, id: \.self) { id in
                    let name = profile.selection[id] ?? names[id] ?? id
                    let lane = profile.lane(for: id)
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.callout).lineLimit(1)
                            Text("\(lane.title) · \(names[id] == nil ? "Сейчас недоступно" : "Не подтверждено на экране")")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    } icon: {
                        appIcon(id: id, name: name)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .modifier(SavedLayoutDrag(enabled: model.canEditSelection,
                                              item: GroupLayoutDrag(session: dragSession, id: id)))
                    .contextMenu {
                        ForEach(Lane.allCases.filter { $0 != lane }, id: \.self) { destination in
                            Button(destination == .visible ? "Убрать из скрытия" : destination.title) {
                                move(id, to: destination, relativeTo: nil, placement: .after, visibleIDs: visibleIDs)
                            }
                            .disabled(!model.canEditSelection)
                        }
                    }
                }
            }
            .padding(.top, 5)
        }
        .font(.callout)
        .accessibilityIdentifier("group-layout.saved-unconfirmed")
    }

    private func strip(_ lane: Lane, ids: [String], names: [String: String], visibleIDs: [String]) -> some View {
        let laneTarget = "lane.\(lane.rawValue)"
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: lane.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(lane.title).font(.callout.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if lane != .visible || mirror.presence != nil {
                    Text(ids.count, format: .number).font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if lane == .alwaysHidden, model.isAlwaysHiddenPaused {
                    Text("Показаны временно").font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 0) {
                if ids.isEmpty {
                    Text(lane == .visible && mirror.presence == nil ? "Строка не проверена" : "Перетащите иконку сюда")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.leading, 9)
                        .contentShape(Rectangle())
                        .dropDestination(for: GroupLayoutDrag.self) { items, _ in
                            accept(items, in: lane, relativeTo: nil, placement: .after, visibleIDs: visibleIDs)
                        } isTargeted: { setTarget(laneTarget, active: $0) }
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 0) {
                            Color.clear
                                .frame(minWidth: 8, maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .dropDestination(for: GroupLayoutDrag.self) { items, _ in
                                    accept(items, in: lane, relativeTo: ids.first,
                                           placement: .before, visibleIDs: visibleIDs)
                                } isTargeted: { setTarget(laneTarget, active: $0) }
                            ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                                tile(id: id, name: profile.selection[id] ?? names[id] ?? id, lane: lane,
                                     previous: index > 0 ? ids[index - 1] : nil,
                                     next: index + 1 < ids.count ? ids[index + 1] : nil,
                                     visibleIDs: visibleIDs)
                            }
                        }
                        .padding(.trailing, 3)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            max(width, ids.reduce(11) { $0 + widthForTile($1) })
                        }
                    }
                    .scrollIndicators(.automatic)
                }
            }
            .frame(height: 36)
            .background(dropTarget == laneTarget ? InterfaceStyle.accent.opacity(0.15) : InterfaceStyle.surface,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12), style: StrokeStyle(
                    lineWidth: 1, dash: ids.isEmpty ? [3, 3] : []
                ))
                .allowsHitTesting(false)
            }
            .accessibilityIdentifier("group-layout.\(lane.rawValue)")
        }
    }

    @ViewBuilder
    private func tile(id: String, name: String, lane: Lane, previous: String?, next: String?,
                      visibleIDs: [String]) -> some View {
        let width = widthForTile(id)
        let icon = tileIcon(id: id, name: name)
            .frame(width: width, height: 33)
            .background(dropTarget == id ? InterfaceStyle.accent.opacity(0.17) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityName(for: id, name: name))
            .accessibilityIdentifier("group-layout-icon.\(id)")
            .help("\(accessibilityName(for: id, name: name)) · \(lane.title)")

        if model.canEditSelection {
            icon
                .draggable(GroupLayoutDrag(session: dragSession, id: id))
                .dropDestination(for: GroupLayoutDrag.self) { items, point in
                    accept(items, in: lane, relativeTo: id,
                           placement: GroupLayoutDrag.placement(at: point.x, width: width),
                           visibleIDs: visibleIDs)
                } isTargeted: { setTarget(id, active: $0) }
                .contextMenu {
                    Menu("Переместить в") {
                        ForEach(Lane.allCases.filter { $0 != lane }, id: \.self) { destination in
                            Button(destination.title) {
                                move(id, to: destination, relativeTo: nil, placement: .after, visibleIDs: visibleIDs)
                            }
                        }
                    }
                    Divider()
                    Button("Сдвинуть влево") {
                        if let previous { move(id, to: lane, relativeTo: previous, placement: .before, visibleIDs: visibleIDs) }
                    }
                    .disabled(previous == nil)
                    Button("Сдвинуть вправо") {
                        if let next { move(id, to: lane, relativeTo: next, placement: .after, visibleIDs: visibleIDs) }
                    }
                    .disabled(next == nil)
                }
                .accessibilityActions {
                    ForEach(Lane.allCases.filter { $0 != lane }, id: \.self) { destination in
                        Button("Переместить в «\(destination.title)»") {
                            move(id, to: destination, relativeTo: nil, placement: .after, visibleIDs: visibleIDs)
                        }
                    }
                    if let previous {
                        Button("Сдвинуть влево") {
                            move(id, to: lane, relativeTo: previous, placement: .before, visibleIDs: visibleIDs)
                        }
                    }
                    if let next {
                        Button("Сдвинуть вправо") {
                            move(id, to: lane, relativeTo: next, placement: .after, visibleIDs: visibleIDs)
                        }
                    }
                }
        } else {
            icon
        }
    }

    private func setTarget(_ id: String, active: Bool) {
        if active, model.canEditSelection { dropTarget = id }
        else if dropTarget == id { dropTarget = nil }
    }

    private func accept(_ items: [GroupLayoutDrag], in lane: Lane, relativeTo destination: String?,
                        placement: GroupProfile.Placement, visibleIDs: [String]) -> Bool {
        dropTarget = nil
        guard items.count == 1, let item = items.first, item.session == dragSession else { return false }
        return model.placeGroupApp(id: item.id, in: lane, relativeTo: destination,
                                   placement: placement, profileID: profile.id, visibleIDs: visibleIDs)
    }

    private func move(_ id: String, to lane: Lane, relativeTo destination: String?,
                      placement: GroupProfile.Placement, visibleIDs: [String]) {
        model.placeGroupApp(id: id, in: lane, relativeTo: destination, placement: placement,
                            profileID: profile.id, visibleIDs: visibleIDs)
    }

    private func appIcon(id: String, name: String) -> some View {
        let image = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.icon
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
        return Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Text(String(name.prefix(2)).uppercased())
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            }
        }
        .frame(width: 22, height: 22)
    }

    @ViewBuilder
    private func tileIcon(id: String, name: String) -> some View {
        if iconSource == .application {
            appIcon(id: id, name: name)
        } else if let captured = mirror.iconImages[id] {
            HStack(spacing: 2) {
                ForEach(Array(captured.glyphs.enumerated()), id: \.offset) { _, glyph in
                    Image(decorative: glyph.image, scale: captured.scale)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 27, maxHeight: 20)
                        .padding(3)
                        .background(glyphBackdrop(darkInk: glyph.darkInk),
                                    in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .overlay(alignment: .topTrailing) {
                if captured.count > captured.glyphs.count {
                    Text("+\(captured.count - captured.glyphs.count)")
                        .font(.system(size: 8, weight: .semibold))
                        .padding(2)
                        .background(.regularMaterial, in: Capsule())
                }
            }
            .opacity(mirror.liveIconIDs.contains(id) ? 1 : 0.8)
        } else {
            VStack(spacing: 1) {
                Text(name).font(.caption.weight(.medium)).lineLimit(1)
                Text("Нет снимка").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, maxHeight: 29)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private func glyphBackdrop(darkInk: Bool) -> Color {
        guard darkInk == (colorScheme == .dark) else { return .clear }
        return darkInk ? .white.opacity(0.88) : .black.opacity(0.78)
    }

    private func widthForTile(_ id: String) -> CGFloat {
        guard iconSource == .menuBar else { return tileWidth }
        guard let glyphs = mirror.iconImages[id]?.glyphs else { return 86 }
        return tileWidth * CGFloat(max(1, glyphs.count))
    }

    private func accessibilityName(for id: String, name: String) -> String {
        guard iconSource == .menuBar else { return name }
        guard let captured = mirror.iconImages[id] else { return "\(name) · нет снимка значка" }
        let status = mirror.liveIconIDs.contains(id) ? "снимок значка" : "последний снимок значка"
        return captured.count > 1
            ? "\(name) · \(status) · значков \(captured.count)"
            : "\(name) · \(status)"
    }
}

private struct SavedLayoutDrag: ViewModifier {
    let enabled: Bool
    let item: GroupLayoutDrag

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled { content.draggable(item) }
        else { content }
    }
}

private extension GroupProfile.Lane {
    var title: String {
        switch self {
        case .visible: "Видимые"
        case .hidden: "Скрытые"
        case .alwaysHidden: "Всегда скрытые"
        }
    }

    var symbol: String {
        switch self {
        case .visible: "eye"
        case .hidden: "eye.slash"
        case .alwaysHidden: "lock"
        }
    }
}
