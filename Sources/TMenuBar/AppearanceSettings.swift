import Foundation

enum MenuBarIconStyle: String, Codable, CaseIterable {
    case brand, lines, chevrons, dots, layers, grid, switches, text, image

    var title: String {
        switch self {
        case .brand: "Фирменный"
        case .lines: "Полосы"
        case .chevrons: "Стрелка"
        case .dots: "Точки"
        case .layers: "Слои"
        case .grid: "Сетка"
        case .switches: "Ползунки"
        case .text: "Текст"
        case .image: "Изображение"
        }
    }

    var pickerSymbol: String {
        switch self {
        case .brand: "menubar.rectangle"
        case .lines: "line.3.horizontal.decrease"
        case .chevrons: "chevron.right"
        case .dots: "ellipsis"
        case .layers: "square.stack"
        case .grid: "square.grid.2x2"
        case .switches: "slider.horizontal.3"
        case .text: "textformat"
        case .image: "photo"
        }
    }

    var collapsedSymbol: String? {
        switch self {
        case .lines: "line.3.horizontal.decrease.circle.fill"
        case .chevrons: "chevron.left"
        case .dots: "ellipsis.circle.fill"
        case .layers: "square.stack.fill"
        case .grid: "square.grid.2x2.fill"
        case .brand, .switches, .text, .image: nil
        }
    }
}

enum MenuBarIconSize: String, Codable, CaseIterable {
    case small, standard, large

    var title: String {
        switch self {
        case .small: "Компактный"
        case .standard: "Стандартный"
        case .large: "Крупный"
        }
    }

    var points: Double {
        switch self {
        case .small: 13
        case .standard: 16
        case .large: 18
        }
    }
}

enum QuickPanelTheme: String, Codable, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "Как в системе"
        case .light: "Светлая"
        case .dark: "Тёмная"
        }
    }
}

struct AppearanceSettings: Codable, Equatable {
    static let textLimit = 8
    static let storedImageLimit = 128 * 1024

    var iconStyle: MenuBarIconStyle = .lines
    var iconSize: MenuBarIconSize = .standard
    var labelText = "TM"
    var imageData: Data?
    var usesTemplateImage = false
    var showsCollapsedState = true
    var panelTheme: QuickPanelTheme = .system

    var menuBarText: String {
        let text = labelText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "TM" : text
    }

    func normalized() -> Self {
        var settings = self
        let oneLine = labelText.components(separatedBy: .newlines).joined(separator: " ")
        let bounded = String(String.UnicodeScalarView(oneLine.unicodeScalars.prefix(64).filter {
            !CharacterSet.controlCharacters.contains($0)
        }))
        settings.labelText = String(bounded.prefix(Self.textLimit))
        if let image = imageData, image.isEmpty || image.count > Self.storedImageLimit {
            settings.imageData = nil
        }
        return settings
    }
}

struct AppearanceSettingsStore {
    private let defaults: UserDefaults
    private let key = "appearanceSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppearanceSettings {
        guard let data = defaults.data(forKey: key), data.count <= 2 * AppearanceSettings.storedImageLimit,
              let settings = try? PropertyListDecoder().decode(AppearanceSettings.self, from: data) else {
            return AppearanceSettings()
        }
        return settings.normalized()
    }

    func save(_ settings: AppearanceSettings) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(settings.normalized()) {
            defaults.set(data, forKey: key)
        }
    }
}
