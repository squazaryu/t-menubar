import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var section: Section
    private let version: AppVersion
    private let appIcon: NSImage?

    enum Section: String, CaseIterable {
        case apps = "Строка меню"
        case profiles = "Профили"
        case behavior = "Поведение"
        case appearance = "Внешний вид"
        case updates = "Обновления"

        var symbol: String {
            switch self {
            case .apps: "menubar.rectangle"
            case .profiles: "square.stack"
            case .behavior: "slider.horizontal.3"
            case .appearance: "paintbrush"
            case .updates: "arrow.down.circle"
            }
        }

        var subtitle: String {
            switch self {
            case .apps: "Управляйте видимостью приложений в строке меню."
            case .profiles: "Сохраняйте группы для разных задач и дисплеев."
            case .behavior: "Настройте наведение, временный показ и запуск."
            case .appearance: "Выберите значок и оформление быстрого доступа."
            case .updates: "Проверяйте версии и обновляйте через Homebrew."
            }
        }
    }

    init(
        model: SettingsModel, section: Section = .apps, version: AppVersion = .current,
        appIcon: NSImage? = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            .flatMap { NSImage(contentsOf: $0) }
    ) {
        self.model = model
        self.version = version
        self.appIcon = appIcon
        _section = State(initialValue: section)
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 636
            HStack(spacing: 0) {
                if wide {
                    sidebar
                    Divider()
                }
                VStack(spacing: 0) {
                    if wide {
                        pageTitle
                            .padding(.horizontal, 24)
                            .padding(.top, 19)
                            .padding(.bottom, 11)
                    } else {
                        compactHeader(showSubtitle: geometry.size.height > 380)
                        Divider()
                    }
                    sectionContent
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        // A hosted AppKit settings window needs its semantic base color
        // behind the detail, including when it is rendered offscreen.
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(InterfaceStyle.accent)
        .onChange(of: model.searchRequest) { section = .apps }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                brandIcon(size: 47)
                VStack(alignment: .leading, spacing: 2) {
                    Text("T‑MenuBar").font(.system(size: 15, weight: .semibold))
                    Text("Настройки").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 15)

            VStack(spacing: 3) {
                ForEach(Section.allCases, id: \.self) { item in
                    Button {
                        section = item
                    } label: {
                        let selected = section == item
                        HStack(spacing: 10) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 14, weight: .medium))
                                .frame(width: 19)
                                .foregroundStyle(selected ? InterfaceStyle.accent : .secondary)
                                .accessibilityHidden(true)
                            Text(item.rawValue)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(selected ? InterfaceStyle.accent.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            Spacer(minLength: 8)
            versionLabel
                .padding(.horizontal, 10)
                .padding(.bottom, 15)
        }
        .padding(.horizontal, 10)
        .frame(width: 184)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(section.rawValue)
                .font(.system(size: 27, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(section.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func compactHeader(showSubtitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                brandIcon(size: 34)
                Picker("Раздел настроек", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { item in
                        Label(item.rawValue, systemImage: item.symbol).tag(item)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .font(.callout.weight(.semibold))
                Spacer(minLength: 3)
                if let versionText = version.version {
                    Text(version.build.map { "\(versionText) (\($0))" } ?? versionText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityLabel(version.fullTitle)
                }
            }
            if showSubtitle {
                Text(section.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.leading, 5)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.bar)
    }

    @ViewBuilder
    private var versionLabel: some View {
        if version.version != nil || version.build != nil {
            Text(version.fullTitle)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func brandIcon(size: CGFloat) -> some View {
        Group {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: StatusIconRenderer.image(for: AppearanceSettings(iconStyle: .brand), state: .expanded))
                    .renderingMode(.template)
                    .foregroundStyle(InterfaceStyle.accent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .accessibilityIdentifier("settings-app-icon")
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .apps: IconManagementView(model: model, openProfiles: { section = .profiles })
        case .appearance: AppearanceSettingsView(model: model)
        case .profiles: ProfilesSettingsView(model: model)
        case .behavior: BehaviorSettingsView(model: model)
        case .updates: SoftwareUpdatesView()
        }
    }
}
