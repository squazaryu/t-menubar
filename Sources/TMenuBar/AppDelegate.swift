import AppKit
import Combine
import MenuBarCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindow?
    private var quickAccessPanel: QuickAccessPanel?
    private var appearanceObserver: AnyCancellable?
    private var shortcutObserver: AnyCancellable?
    private var hoverObserver: AnyCancellable?
    private var workspaceObservers: [AnyCancellable] = []
    private var workspaceRefresh: Task<Void, Never>?
    private var displayRefresh: Task<Void, Never>?
    private var reloadingMenuBar = false
    private var menuIsOpen = false
    private let version = AppVersion.current
    private let model: SettingsModel
    private lazy var hotKeys = GlobalHotKeys { [weak self] command in self?.perform(command) }
    private lazy var hoverTracking = StatusButtonTracking(
        onEnter: { [weak self] in
            guard let self, !self.menuIsOpen, !self.reloadingMenuBar,
                  NSEvent.pressedMouseButtons == 0 else { return }
            self.model.statusButtonEntered()
        },
        onExit: { [weak self] in self?.model.cancelPendingHoverReveal() }
    )

    override init() {
        let backend = SystemMenuBarBackend()
        let coordinator = VisibilityCoordinator(backend: backend, store: HiddenGroupStore())
        model = SettingsModel(backend: backend, coordinator: coordinator)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model.recoverOnLaunch()
        model.observeDisplaySetup(ConnectedDisplaySetup.current())
        model.applyAlwaysHiddenOnLaunch()
        model.shouldDeferAutoHide = { [weak self] in self?.isUsingMenuBar ?? false }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        item.autosaveName = "TMenuBarControl"
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        appearanceObserver = model.$state.combineLatest(model.$appearanceSettings)
            .sink { [weak self] state, appearance in
                self?.updateStatusButton(state, appearance: appearance)
                self?.quickAccessPanel?.appearance = appearance.panelTheme.appearance
            }
        hoverObserver = model.$interactionSettings.map(\.revealOnHover).removeDuplicates()
            .sink { [weak self] enabled in
                self?.hoverTracking.attach(to: enabled ? self?.statusItem?.button : nil)
            }
        shortcutObserver = model.$interactionSettings
            .map(\.shortcuts)
            .removeDuplicates()
            .sink { [weak self] shortcut in
                guard let self else { return }
                self.model.setShortcutMessage(self.hotKeys.update(shortcut))
            }
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            .map { name in workspace.publisher(for: name).receive(on: RunLoop.main).sink { [weak self] _ in
                self?.refreshAfterApplicationChange()
            } }
        SoftwareUpdates.shared.isGroupCollapsed = { [weak self] in self?.model.state == .hidden }
        SoftwareUpdates.shared.startBackgroundChecks()

        if SoftwareUpdateInstaller.isInstalledCopy,
           ProcessInfo.processInfo.arguments.contains("--restore-collapsed-group"),
           model.canHide {
            Task { await model.hideGroup() }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if settingsWindow?.isVisible == true {
            Task { await model.refresh() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // One command per open event prevents accidental double toggles from a batch.
        if let command = urls.lazy.compactMap(AutomationURL.command(for:)).first {
            if command == .quickAccess { presentQuickAccess(focusExisting: true) }
            else { perform(command) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.showAll() else {
            showSettings()
            let alert = NSAlert()
            alert.messageText = "Часть значков может остаться скрытой"
            alert.informativeText = "T‑MenuBar попробует восстановить свои изменения при следующем запуске."
            alert.addButton(withTitle: "Остаться")
            alert.addButton(withTitle: "Завершить")
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        hoverTracking.attach(to: nil)
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        hoverTracking.suppressAtCurrentPointer()
        model.cancelPendingHoverReveal()
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            quickAccessPanel?.close()
            menuIsOpen = true
            defer { menuIsOpen = false }
            let menu = makeMenu()
            let y = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: button)
            return
        }
        toggleGroup()
    }

    private func perform(_ command: MenuBarCommand) {
        switch command {
        case .toggleGroup: toggleGroup()
        case .showAll: showAll()
        case .quickAccess: showQuickAccess()
        }
    }

    @objc private func toggleGroup() {
        quickAccessPanel?.close()
        if model.state == .hidden {
            if !model.revealGroup() { showSettings() }
            return
        }
        if model.state != .shown {
            showAll()
            return
        }
        model.updateBlockers()
        guard model.canHide else {
            showSettings()
            return
        }
        hoverTracking.suppressAtCurrentPointer()
        Task {
            if await !model.hideGroup() {
                showSettings()
            }
        }
    }

    private func updateStatusButton(_ state: GroupState, appearance: AppearanceSettings) {
        let iconState: StatusIconState
        let label: String
        switch state {
        case .shown:
            iconState = .expanded
            label = "T‑MenuBar · Скрыть группу"
        case .hiding:
            iconState = .busy
            label = "T‑MenuBar · Скрытие…"
        case .hidden:
            iconState = .collapsed
            label = "T‑MenuBar · Показать группу"
        case .releaseFailed:
            iconState = .attention
            label = "T‑MenuBar · Показать всё"
        }
        guard let statusItem, let button = statusItem.button else { return }
        let image = StatusIconRenderer.image(for: appearance, state: iconState)
        image.accessibilityDescription = label
        button.image = image
        button.imagePosition = .imageOnly
        let width = StatusIconRenderer.width(for: appearance, minimum: NSStatusBar.system.thickness)
        if statusItem.length != width { statusItem.length = width }
        button.setAccessibilityLabel(label)
        button.toolTip = label
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        var items = [
            NSMenuItem(title: "Быстрый доступ…", action: #selector(showQuickAccess), keyEquivalent: "f"),
            NSMenuItem(title: groupMenuTitle, action: #selector(toggleGroup), keyEquivalent: ""),
            NSMenuItem(title: "Показать всё", action: #selector(showAll), keyEquivalent: ""),
            NSMenuItem(title: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        ]
        if model.profiles.profiles.count > 1 {
            items.insert(makeProfilesMenu(), at: 3)
        }
        if #available(macOS 27.0, *) {
            items.append(NSMenuItem(title: "Перезапустить строку меню…", action: #selector(reloadMenuBar), keyEquivalent: ""))
        }
        items.append(contentsOf: [
            NSMenuItem.separator(),
            NSMenuItem(title: aboutMenuTitle, action: #selector(showAbout), keyEquivalent: ""),
            NSMenuItem(title: "Завершить T‑MenuBar", action: #selector(quit), keyEquivalent: "q")
        ])
        items.forEach {
            $0.target = self
            menu.addItem($0)
        }
        return menu
    }

    private var groupMenuTitle: String {
        model.state == .hidden ? "Показать группу" : "Скрыть группу"
    }

    private func makeProfilesMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Профили", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for profile in model.profiles.profiles {
            let choice = NSMenuItem(title: profile.name, action: #selector(useProfile(_:)), keyEquivalent: "")
            choice.target = self
            choice.representedObject = profile.id
            choice.state = profile.id == model.activeProfileID ? .on : .off
            submenu.addItem(choice)
        }
        item.submenu = submenu
        return item
    }

    @objc private func useProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        model.useProfile(id: id)
        if model.message != nil { showSettings() }
    }

    private var aboutMenuTitle: String {
        version.version.map { "О T‑MenuBar \($0)…" } ?? "О T‑MenuBar…"
    }

    @objc private func showAbout() {
        quickAccessPanel?.close()
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "T‑MenuBar"
        alert.informativeText = version.fullTitle
        alert.addButton(withTitle: "Закрыть")
        if version.version != nil || version.build != nil {
            alert.addButton(withTitle: "Копировать версию")
        }
        if alert.runModal() == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(version.fullTitle, forType: .string)
        }
    }

    @objc private func reloadMenuBar() {
        guard !reloadingMenuBar else { return }
        reloadingMenuBar = true
        let alert = NSAlert()
        alert.messageText = "Перезапустить строку меню?"
        alert.informativeText = "Если значки перестали реагировать, macOS заново применит сохранённую видимость. Строка меню ненадолго исчезнет."
        alert.addButton(withTitle: "Перезапустить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else {
            reloadingMenuBar = false
            return
        }

        Task {
            defer { reloadingMenuBar = false }
            do {
                try await MenuBarReload.run()
                await model.refresh()
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    @objc private func showQuickAccess() {
        presentQuickAccess(focusExisting: false)
    }

    private func presentQuickAccess(focusExisting: Bool) {
        model.cancelPendingHoverReveal()
        if let panel = quickAccessPanel, panel.isVisible {
            if focusExisting {
                NSApp.activate()
                panel.makeKeyAndOrderFront(nil)
            } else {
                panel.close()
            }
            return
        }
        model.updateBlockers()
        let button = statusItem?.button
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? button?.window?.screen ?? NSScreen.main
        guard let screen else {
            showSettings()
            model.focusSearch()
            return
        }
        var anchor: NSRect?
        if let button, let window = button.window {
            let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
            if !rect.isEmpty, screen.frame.intersects(rect) { anchor = rect }
        }
        let panel = quickAccessPanel ?? QuickAccessPanel()
        quickAccessPanel = panel
        panel.appearance = model.appearanceSettings.panelTheme.appearance
        panel.show(
            rootView: QuickAccessView(model: model, close: { [weak panel] in panel?.close() },
                                      openSettings: { [weak self] in self?.showSettings() }),
            near: anchor, on: screen
        )
        Task { await model.refresh() }
    }

    @objc private func showAll() {
        model.showAll()
        if model.message != nil { showSettings() }
    }

    @objc private func showSettings() {
        quickAccessPanel?.close()
        model.updateBlockers()
        let window: SettingsWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            window = SettingsWindow(
                rootView: SettingsView(model: model, version: version),
                compact: !model.blockers.isEmpty
            )
            window.delegate = self
            settingsWindow = window
        }

        if window.isVisible {
            fitVisibleSettingsWindow()
        } else {
            let pointer = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
            if let screen { window.fit(in: screen.visibleFrame, center: true) }
        }

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        Task { await model.refresh() }
    }

    func windowDidChangeScreen(_ notification: Notification) {
        fitVisibleSettingsWindow()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        model.cancelPendingHoverReveal()
        quickAccessPanel?.close()
        fitVisibleSettingsWindow()
        displayRefresh?.cancel()
        displayRefresh = Task {
            // Docking can deliver several intermediate screen lists.
            do {
                try await Task.sleep(for: .milliseconds(450))
                if let setup = ConnectedDisplaySetup.current() {
                    model.observeDisplaySetup(setup)
                } else {
                    try await Task.sleep(for: .milliseconds(600))
                    model.observeDisplaySetup(ConnectedDisplaySetup.current())
                }
            } catch { return }
        }
    }

    private func refreshAfterApplicationChange() {
        guard settingsWindow?.isVisible == true || quickAccessPanel?.isVisible == true
                || model.activeProfile?.alwaysHiddenIDs.isEmpty == false else { return }
        workspaceRefresh?.cancel()
        workspaceRefresh = Task {
            do { try await Task.sleep(for: .milliseconds(850)) }
            catch { return }
            await model.refresh()
        }
    }

    private var isUsingMenuBar: Bool {
        if menuIsOpen || quickAccessPanel?.isKeyWindow == true || settingsWindow?.isKeyWindow == true {
            return true
        }
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let height = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top) + 2
            return screen.frame.contains(pointer) && pointer.y >= screen.frame.maxY - height
        }
    }

    private func fitVisibleSettingsWindow() {
        guard let window = settingsWindow, window.isVisible,
              let screen = window.screen ?? NSScreen.main else { return }
        window.fit(in: screen.visibleFrame, center: false)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
