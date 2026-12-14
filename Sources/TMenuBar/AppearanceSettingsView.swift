import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AppearanceSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var choosingImage = false
    @State private var importingImage = false
    @State private var importMessage: String?

    private let accent = InterfaceStyle.accent
    private let columns = [GridItem(.adaptive(minimum: 94), spacing: 6)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                iconSettings
                panelSettings
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .accessibilityIdentifier("appearance-settings")
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.png, .jpeg], onCompletion: importImage)
    }

    private var iconSettings: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Значок в строке меню").font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    preview(.expanded, title: "Группа раскрыта", dark: false)
                    preview(.collapsed, title: "Группа свёрнута", dark: true)
                }
                Divider()
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(MenuBarIconStyle.allCases, id: \.self, content: iconChoice)
                }
                Divider()
                if model.appearanceSettings.iconStyle == .text {
                    TextField("Текст значка", text: binding(\.labelText), prompt: Text("TM"))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityHint("До 8 символов")
                }
                if model.appearanceSettings.iconStyle == .image { imageControls }
                Picker("Размер значка", selection: binding(\.iconSize)) {
                    ForEach(MenuBarIconSize.allCases, id: \.self) { size in
                        Text(size.title).tag(size)
                    }
                }
                Toggle("Отмечать свёрнутую группу", isOn: binding(\.showsCollapsedState))
            }
            .appearancePanel()
        }
    }

    private func preview(_ state: StatusIconState, title: String, dark: Bool) -> some View {
        let image = StatusIconRenderer.image(for: model.appearanceSettings, state: state)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Spacer(minLength: 0)
                Image(nsImage: image)
                    .renderingMode(image.isTemplate ? .template : .original)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                Image(systemName: "wifi")
                    .font(.system(size: 10, weight: .semibold))
                Image(systemName: "switch.2")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(dark ? Color.white.opacity(0.92) : Color.black.opacity(0.83))
            .padding(.horizontal, 8)
            .frame(height: 28)
            .frame(maxWidth: .infinity)
            .background(dark ? Color(red: 0.14, green: 0.15, blue: 0.20) : Color(red: 0.90, green: 0.92, blue: 0.96),
                        in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func iconChoice(_ style: MenuBarIconStyle) -> some View {
        let selected = style == model.appearanceSettings.iconStyle
        return Button {
            var settings = model.appearanceSettings
            settings.iconStyle = style
            model.updateAppearanceSettings(settings)
        } label: {
            VStack(spacing: 5) {
                iconChoiceImage(style)
                    .frame(height: 17)
                    .accessibilityHidden(true)
                Text(style.title).font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(selected ? accent : .primary)
            .background(selected ? accent.opacity(0.12) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? accent.opacity(0.56) : Color.primary.opacity(0.075))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func iconChoiceImage(_ style: MenuBarIconStyle) -> some View {
        if style == .brand {
            Image(nsImage: StatusIconRenderer.image(
                for: AppearanceSettings(iconStyle: .brand, iconSize: .small), state: .expanded
            ))
            .renderingMode(.template)
        } else {
            Image(systemName: style.pickerSymbol)
                .font(.system(size: 15, weight: .medium))
        }
    }

    private var imageControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(model.appearanceSettings.imageData == nil ? "Выбрать PNG или JPEG…" : "Заменить изображение…") {
                    choosingImage = true
                }
                .disabled(importingImage)
                if importingImage { ProgressView().controlSize(.small) }
            }
            Toggle("Адаптировать цвет к строке меню", isOn: binding(\.usesTemplateImage))
            if let importMessage {
                Label(importMessage, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var panelSettings: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Панель быстрого доступа").font(.headline)
                .accessibilityAddTraits(.isHeader)
            Picker("Оформление панели", selection: binding(\.panelTheme)) {
                ForEach(QuickPanelTheme.allCases, id: \.self) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            .appearancePanel()
            Button("Вернуть стандартный вид") {
                var settings = AppearanceSettings()
                settings.labelText = model.appearanceSettings.labelText
                settings.imageData = model.appearanceSettings.imageData
                model.updateAppearanceSettings(settings)
                importMessage = nil
            }
            .disabled(importingImage)
        }
    }

    private func binding<Value>(_ key: WritableKeyPath<AppearanceSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.appearanceSettings[keyPath: key] },
            set: { value in
                var settings = model.appearanceSettings
                settings[keyPath: key] = value
                model.updateAppearanceSettings(settings)
            }
        )
    }

    private func importImage(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError { importMessage = error.localizedDescription }
        case .success(let url):
            importingImage = true
            importMessage = nil
            Task {
                defer { importingImage = false }
                do {
                    let data = try await Task.detached {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        return try StatusIconImport.read(url)
                    }.value
                    var settings = model.appearanceSettings
                    settings.imageData = data
                    model.updateAppearanceSettings(settings)
                } catch {
                    importMessage = error.localizedDescription
                }
            }
        }
    }
}

private extension View {
    func appearancePanel() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08))
                    .allowsHitTesting(false)
            }
    }
}
