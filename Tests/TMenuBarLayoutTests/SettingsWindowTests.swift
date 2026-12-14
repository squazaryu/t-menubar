import AppKit
import MenuBarCore
import SwiftUI
@testable import TMenuBar
import XCTest

final class SettingsWindowTests: XCTestCase {
    @MainActor
    func testQuickAccessKeepsGroupHiddenWhileRevealingOneApp() async throws {
        _ = NSApplication.shared
        let suite = "TMenuBarLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HiddenGroupStore(defaults: defaults)
        store.apps = [
            "test.studio": "Example Studio", "test.finetune": "FineTune",
            "test.tgpro": "TG Pro", "test.missing": "MacWhisper"
        ]
        let backend = LayoutBackend()
        backend.blockers = []
        backend.owners = [
            MenuBarOwner(id: "test.studio", name: "Example Studio", isAllowed: true, referencesDifferentCopy: true),
            MenuBarOwner(id: "test.finetune", name: "FineTune", isAllowed: true),
            MenuBarOwner(id: "test.tgpro", name: "TG Pro", isAllowed: true),
            MenuBarOwner(id: "test.cotypist", name: "Cotypist", isAllowed: true),
            MenuBarOwner(id: "test.disabled", name: "HazeOver", isAllowed: false)
        ]
        let model = SettingsModel(backend: backend, coordinator: VisibilityCoordinator(backend: backend, store: store),
                                  interactionStore: InteractionSettingsStore(defaults: defaults),
                                  appearanceStore: AppearanceSettingsStore(defaults: defaults))
        let hidden = await model.hideGroup()
        XCTAssertTrue(hidden)
        model.focusSearch()
        XCTAssertEqual(model.filter, .group)
        XCTAssertEqual(Set(model.quickAccessApps.map(\.id)), ["test.studio", "test.finetune", "test.tgpro"])

        let studio = try XCTUnwrap(model.quickAccessApps.first { $0.id == "test.studio" })
        await model.setRevealed(studio)
        XCTAssertEqual(model.state, .hidden)
        let revealedStudio = try XCTUnwrap(model.quickAccessApps.first(where: { $0.id == studio.id }))
        XCTAssertTrue(revealedStudio.isAllowed)
        XCTAssertEqual(model.owners.first(where: { $0.id == "test.tgpro" })?.isAllowed, false)
        XCTAssertEqual(model.selection, store.apps)
        await model.setRevealed(revealedStudio)
        XCTAssertEqual(model.quickAccessApps.first(where: { $0.id == studio.id })?.isAllowed, false)
        XCTAssertTrue(model.placeGroupApp(id: "test.tgpro", in: .hidden, relativeTo: studio.id,
                                          placement: .before, profileID: model.activeProfileID, visibleIDs: []))
        XCTAssertEqual(model.quickAccessApps.map(\.id), ["test.tgpro", "test.studio", "test.finetune"])
        XCTAssertEqual(model.state, .hidden)
        XCTAssertEqual(model.selection, store.apps)

        if let output = ProcessInfo.processInfo.environment["TMENUBAR_LAYOUT_REVIEW"] {
            try makePreview(QuickAccessView(model: model, close: {}, openSettings: {}),
                            size: NSSize(width: 408, height: 342), appearance: .darkAqua,
                            file: "quick-access.png", directory: output)
            let version = AppVersion(info: ["CFBundleShortVersionString": "0.7.3", "CFBundleVersion": "28"])
            let appIcon = ProcessInfo.processInfo.environment["TMENUBAR_APP_ICON"].flatMap { NSImage(contentsOfFile: $0) }
            let permission = MenuBarIconPermissionSetup(
                readStatus: { MenuBarIconPermissionStatus(accessibility: false, screenRecording: false) },
                request: { _ in }
            )
            permission.offer()
            try makePreview(
                MenuBarIconPermissionView(setup: permission, onReady: {})
                    .background(Color(nsColor: .windowBackgroundColor)),
                size: NSSize(width: 420, height: 312), appearance: .aqua,
                file: "native-icon-permissions.png", directory: output
            )
            func settings(_ section: SettingsView.Section) -> SettingsView {
                SettingsView(model: model, section: section, version: version, appIcon: appIcon)
            }
            model.filter = .all
            try makePreview(settings(.apps), appearance: .darkAqua,
                            file: "applications-dark.png", directory: output)
            try makePreview(settings(.apps), appearance: .aqua,
                            file: "applications-light.png", directory: output)
            try makePreview(settings(.apps), size: NSSize(width: 346, height: 430), appearance: .aqua,
                            file: "applications-compact.png", directory: output)
            XCTAssertTrue(model.placeGroupApp(id: "test.studio", in: .alwaysHidden, relativeTo: nil,
                                              placement: .after, profileID: model.activeProfileID, visibleIDs: []))
            try makePreview(settings(.apps), appearance: .darkAqua,
                            file: "applications-three-lanes.png", directory: output)
            let region = try XCTUnwrap(MenuBarCaptureRegion(displayID: 1,
                screen: CGRect(x: 0, y: 0, width: 640, height: 480),
                visible: CGRect(x: 0, y: 0, width: 640, height: 456),
                menuBarThickness: 24, safeTop: 0, scale: 1))
            let layoutMirror = MenuBarMirrorSession(canCapture: { false }, requestPermission: { false },
                capture: { _ in throw CancellationError() }, target: { .display(region, name: "Display") },
                canLocate: { true }, boundsForDisplay: { _ in CGRect(x: 0, y: 0, width: 640, height: 480) },
                readPresence: { _ in
                    ["test.cotypist", "test.tgpro", "test.studio"].enumerated().map { index, id in
                        NativeStatusItem(bundleID: id, bounds: CGRect(x: 400 + index * 30, y: 1, width: 24, height: 22))
                    }
                })
            layoutMirror.refreshPresence()
            let layout = GroupLayoutPreview(model: model, profile: try XCTUnwrap(model.activeProfile),
                                            mirror: layoutMirror)
            try makePreview(layout.padding(16).background(Color(nsColor: .windowBackgroundColor)),
                            size: NSSize(width: 530, height: 380), appearance: .darkAqua,
                            file: "layout-confirmed.png", directory: output)
            try makePreview(settings(.behavior), appearance: .aqua,
                            file: "behavior-settings.png", directory: output)
            try makePreview(settings(.updates), appearance: .aqua,
                            file: "updates-settings.png", directory: output)
            model.updateAppearanceSettings(AppearanceSettings(iconStyle: .brand))
            try makePreview(settings(.appearance), size: NSSize(width: 736, height: 562), appearance: .aqua,
                            file: "appearance-light.png", directory: output)
            model.updateAppearanceSettings(AppearanceSettings(iconStyle: .text, labelText: "Focus"))
            try makePreview(settings(.appearance), size: NSSize(width: 430, height: 650), appearance: .darkAqua,
                            file: "appearance-dark.png", directory: output)
            XCTAssertTrue(model.createProfile(name: "Внешний дисплей", copyCurrent: false))
            model.select(id: "test.studio", name: "Example Studio", included: true)
            model.select(id: "test.finetune", name: "FineTune", included: true)
            model.useProfile(id: GroupProfile.baseID)
            model.observeDisplaySetup(DisplaySetup(displayIDs: [UUID(), UUID()]))
            try makePreview(settings(.profiles), appearance: .aqua,
                            file: "profiles-light.png", directory: output)
            model.setDisplayProfile(id: model.profiles.profiles.last?.id)
            try makePreview(settings(.profiles),
                            size: NSSize(width: 366, height: 418), appearance: .darkAqua,
                            file: "profiles-compact-dark.png", directory: output)
            try makePreview(settings(.behavior),
                            size: NSSize(width: 396, height: 520), appearance: .darkAqua,
                            file: "behavior-compact-dark.png", directory: output)
        }
    }

    @MainActor
    func testLayoutDropChoosesSideAndMovesAcrossLanes() async throws {
        _ = NSApplication.shared
        let suite = "TMenuBarLayoutTests.Lanes.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let backend = LayoutBackend()
        backend.blockers = []
        backend.owners = [
            MenuBarOwner(id: "test.alpha", name: "Alpha", isAllowed: true),
            MenuBarOwner(id: "test.beta", name: "Beta", isAllowed: true),
            MenuBarOwner(id: "test.c", name: "Gamma", isAllowed: true)
        ]
        let store = HiddenGroupStore(defaults: defaults)
        let model = SettingsModel(backend: backend, coordinator: VisibilityCoordinator(backend: backend, store: store),
                                  interactionStore: InteractionSettingsStore(defaults: defaults),
                                  appearanceStore: AppearanceSettingsStore(defaults: defaults))
        await model.refresh()
        let id = model.activeProfileID
        let visible = backend.owners.map(\.id)
        XCTAssertEqual(GroupLayoutDrag.placement(at: 16, width: 35), .before)
        XCTAssertEqual(GroupLayoutDrag.placement(at: 19, width: 35), .after)
        XCTAssertTrue(model.placeGroupApp(id: "test.alpha", in: .hidden, relativeTo: nil, placement: .after,
                                          profileID: id, visibleIDs: visible))
        XCTAssertEqual(model.activeProfile?.orderedIDs(in: .hidden), ["test.alpha"])
        XCTAssertTrue(model.placeGroupApp(id: "test.beta", in: .alwaysHidden, relativeTo: nil, placement: .after,
                                          profileID: id, visibleIDs: visible))
        XCTAssertFalse(try XCTUnwrap(backend.owners.first { $0.id == "test.beta" }).isAllowed)
        XCTAssertEqual(model.activeProfile?.orderedIDs(in: .alwaysHidden), ["test.beta"])
        XCTAssertFalse(model.placeGroupApp(id: "test.c", in: .hidden, relativeTo: nil, placement: .after,
                                           profileID: UUID(), visibleIDs: visible))
        XCTAssertTrue(model.placeGroupApp(id: "test.c", in: .hidden, relativeTo: "test.alpha",
                                          placement: GroupLayoutDrag.placement(at: 16, width: 35),
                                          profileID: id, visibleIDs: visible))
        XCTAssertEqual(model.activeProfile?.orderedIDs(in: .hidden), ["test.c", "test.alpha"])
        XCTAssertTrue(model.placeGroupApp(id: "test.beta", in: .visible, relativeTo: nil, placement: .after,
                                          profileID: id, visibleIDs: []))
        XCTAssertTrue(try XCTUnwrap(backend.owners.first { $0.id == "test.beta" }).isAllowed)
    }

    @MainActor
    func testPermissionAndLongListFitShortExternalDisplay() async throws {
        _ = NSApplication.shared
        let suite = "TMenuBarLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let backend = LayoutBackend()
        let model = SettingsModel(
            backend: backend,
            coordinator: VisibilityCoordinator(backend: backend, store: HiddenGroupStore(defaults: defaults)),
            interactionStore: InteractionSettingsStore(defaults: defaults),
            appearanceStore: AppearanceSettingsStore(defaults: defaults)
        )
        let view = SettingsView(model: model)
        let window = SettingsWindow(rootView: view, compact: !model.blockers.isEmpty)

        // A display to the left of the primary one, with less vertical room than the default window.
        let visibleFrame = CGRect(x: -820, y: 48, width: 820, height: 310)
        window.fit(in: visibleFrame, center: true)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(visibleFrame.contains(window.frame), "\(window.frame)")
        XCTAssertEqual(window.frame.midX, visibleFrame.midX, accuracy: 1)
        XCTAssertLessThan(window.contentMaxSize.height, visibleFrame.height)
        let permissionFrame = window.frame
        if let output = ProcessInfo.processInfo.environment["TMENUBAR_LAYOUT_REVIEW"] {
            try makePreview(view, appearance: .aqua, file: "access-light.png", directory: output)
        }

        backend.blockers = []
        backend.owners = (1...120).map { index in
            MenuBarOwner(id: "test.\(index)", name: "Приложение \(index)", isAllowed: true)
        }
        await model.refresh()
        model.select(id: "test.1", name: "Приложение 1", included: true)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.owners.count, 120)
        XCTAssertEqual(window.frame, permissionFrame)

        // Moving an already displayed window to very narrow screen geometry must fit, too.
        let narrowFrame = CGRect(x: 80, y: -260, width: 350, height: 460)
        window.fit(in: narrowFrame, center: false)
        XCTAssertTrue(narrowFrame.contains(window.frame), "\(window.frame)")
        XCTAssertLessThanOrEqual(window.contentMinSize.width, window.contentMaxSize.width)

        if let output = ProcessInfo.processInfo.environment["TMENUBAR_LAYOUT_REVIEW"] {
            try makePreview(view, appearance: .darkAqua, file: "group-dark.png", directory: output)
        }
    }

    @MainActor
    func testQuickAccessPanelFitsSmallDisplayAtEitherEdge() {
        let visible = NSRect(x: -320, y: 40, width: 320, height: 248)
        let oversized = NSSize(width: 408, height: 356)
        for x in [visible.minX, visible.midX, visible.maxX] {
            let anchor = NSRect(x: x, y: visible.maxY, width: 30, height: 24)
            let frame = QuickAccessPanel.position(size: oversized, near: anchor, in: visible)
            XCTAssertTrue(visible.contains(frame))
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
        }
        let frame = QuickAccessPanel.position(size: NSSize(width: 200, height: 150), near: nil, in: visible)
        XCTAssertEqual(frame.midX, visible.midX, accuracy: 0.001)
    }

    @MainActor
    private func makePreview<Content: View>(
        _ view: Content, size: NSSize, appearance: NSAppearance.Name, file: String, directory: String
    ) throws {
        let window = SettingsWindow(rootView: view)
        window.setContentSize(size)
        try savePreview(of: window, appearance: appearance, file: file, directory: directory)
    }

    @MainActor
    private func makePreview(
        _ view: SettingsView, appearance: NSAppearance.Name, file: String, directory: String
    ) throws {
        let window = SettingsWindow(rootView: view, compact: !view.model.blockers.isEmpty)
        try savePreview(of: window, appearance: appearance, file: file, directory: directory)
    }

    @MainActor
    private func savePreview(
        of window: NSWindow, appearance: NSAppearance.Name, file: String, directory: String
    ) throws {
        window.appearance = NSAppearance(named: appearance)
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(file))
    }
}

@MainActor
private final class LayoutBackend: SettingsBackend {
    var blockers = ["Нужен доступ к папке настроек строки меню."]
    var owners: [MenuBarOwner] = []
    var offersMenuBarFolderAccess: Bool { !blockers.isEmpty }

    func requestMenuBarFolderAccess() throws {}
    func recoverIfNeeded() throws {}
    func inventory() async -> [MenuBarOwner] { owners }
    func hide(_ selectedBundleIDs: Set<String>) async throws {
        owners = owners.map {
            guard selectedBundleIDs.contains($0.id) else { return $0 }
            return MenuBarOwner(id: $0.id, name: $0.name, isAllowed: false, isManaged: true,
                                referencesDifferentCopy: $0.referencesDifferentCopy)
        }
    }
    func setRevealed(_ id: String, revealed: Bool) throws {
        let index = try XCTUnwrap(owners.firstIndex { $0.id == id && $0.isManaged })
        owners[index] = MenuBarOwner(id: id, name: owners[index].name, isAllowed: revealed, isManaged: true)
    }
    func setCollapsedMembership(_ id: String, included: Bool) throws {
        let index = try XCTUnwrap(owners.firstIndex { $0.id == id })
        let owner = owners[index]
        owners[index] = MenuBarOwner(id: id, name: owner.name, isAllowed: !included, isManaged: included,
                                     referencesDifferentCopy: owner.referencesDifferentCopy)
    }
    func showAll() throws {}
    func switchCollapsedGroup(to ids: Set<String>) throws -> Bool { !ids.isEmpty }
}
