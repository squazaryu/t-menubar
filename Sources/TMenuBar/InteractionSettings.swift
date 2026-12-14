import Foundation

enum VisibilityDelay: Int, CaseIterable {
    case manual = 0
    case five = 5
    case ten = 10
    case twenty = 20
    case thirty = 30
    case minute = 60

    var title: String { self == .manual ? "Вручную" : "\(rawValue) с" }
}

enum MenuBarShortcut: String, CaseIterable {
    case off
    case controlCommandM
    case controlShiftM
    case controlOptionM
    case optionCommandM

    var title: String {
        switch self {
        case .off: "Выключено"
        case .controlCommandM: "⌃⌘M"
        case .controlShiftM: "⌃⇧M"
        case .controlOptionM: "⌃⌥M"
        case .optionCommandM: "⌥⌘M"
        }
    }
}

enum MenuBarCommand: UInt32, CaseIterable {
    case toggleGroup = 1
    case showAll
    case quickAccess

    var title: String {
        switch self {
        case .toggleGroup: "Переключить группу"
        case .showAll: "Показать всё"
        case .quickAccess: "Быстрый доступ"
        }
    }
}

struct InteractionSettings: Equatable {
    var groupDelay: VisibilityDelay = .manual
    var appDelay: VisibilityDelay = .manual
    var quickAccessShortcut: MenuBarShortcut = .off
    var toggleShortcut: MenuBarShortcut = .off
    var showAllShortcut: MenuBarShortcut = .off
    var revealOnHover = false

    var shortcuts: [MenuBarCommand: MenuBarShortcut] {
        [.toggleGroup: toggleShortcut, .showAll: showAllShortcut, .quickAccess: quickAccessShortcut]
    }
}

struct InteractionSettingsStore {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> InteractionSettings {
        InteractionSettings(
            groupDelay: VisibilityDelay(rawValue: defaults.integer(forKey: "groupRevealDelay")) ?? .manual,
            appDelay: VisibilityDelay(rawValue: defaults.integer(forKey: "appRevealDelay")) ?? .manual,
            quickAccessShortcut: defaults.string(forKey: "quickAccessShortcut")
                .flatMap(MenuBarShortcut.init(rawValue:)) ?? .off,
            toggleShortcut: defaults.string(forKey: "toggleGroupShortcut")
                .flatMap(MenuBarShortcut.init(rawValue:)) ?? .off,
            showAllShortcut: defaults.string(forKey: "showAllShortcut")
                .flatMap(MenuBarShortcut.init(rawValue:)) ?? .off,
            revealOnHover: defaults.bool(forKey: "revealOnStatusItemHover")
        )
    }

    func save(_ settings: InteractionSettings) {
        defaults.set(settings.groupDelay.rawValue, forKey: "groupRevealDelay")
        defaults.set(settings.appDelay.rawValue, forKey: "appRevealDelay")
        defaults.set(settings.quickAccessShortcut.rawValue, forKey: "quickAccessShortcut")
        defaults.set(settings.toggleShortcut.rawValue, forKey: "toggleGroupShortcut")
        defaults.set(settings.showAllShortcut.rawValue, forKey: "showAllShortcut")
        defaults.set(settings.revealOnHover, forKey: "revealOnStatusItemHover")
    }
}
