import AppKit
import SwiftUI

struct MenuBarMirrorView: View {
    @ObservedObject var mirror: MenuBarMirrorSession
    @State private var fitsWidth = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Label("Живая строка меню", systemImage: "menubar.rectangle")
                    .font(.callout.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if mirror.isActive {
                    Button("Остановить") { mirror.stop() }
                } else {
                    Button(mirror.status == .off ? "Включить" : "Повторить") { mirror.start() }
                }
            }
            .controlSize(.small)

            if let frame = mirror.frame {
                rendered(frame)
                HStack(spacing: 6) {
                    Text(frame.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button(fitsWidth ? "Масштаб 1:1" : "Вся строка") { fitsWidth.toggle() }
                        .controlSize(.small)
                }
            } else {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if mirror.status == .needsPermission {
                    Button("Открыть настройки macOS") { MenuBarIconPermission.screenRecording.openSettings() }
                        .controlSize(.small)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.09))
                .allowsHitTesting(false)
        }
        .background(MirrorWindowReader { mirror.attach($0) })
        .onDisappear { mirror.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if let window = notification.object as? NSWindow { mirror.windowWillClose(window) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { notification in
            if let window = notification.object as? NSWindow { mirror.windowChangedScreen(window) }
        }
        .accessibilityIdentifier("live-menu-bar-mirror")
    }

    private func rendered(_ frame: MenuBarMirrorSession.Frame) -> some View {
        let image = Image(decorative: frame.image, scale: frame.region.scale)
            .resizable()
            .interpolation(.high)
        return Group {
            if fitsWidth {
                image.aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: frame.region.sourceRect.height)
            } else {
                ScrollView(.horizontal) {
                    image.frame(width: frame.region.sourceRect.width, height: frame.region.sourceRect.height)
                }
                .defaultScrollAnchor(.trailing)
                .scrollIndicators(.automatic)
            }
        }
        .frame(height: frame.region.sourceRect.height)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Снимок текущей строки меню дисплея \(frame.displayName)")
    }

    private var statusText: String {
        switch mirror.status {
        case .off:
            "Показывает реальную строку этого дисплея. Нужен доступ к записи экрана."
        case .needsPermission:
            "Разрешите T‑MenuBar запись экрана в macOS, затем включите предпросмотр снова. Система может попросить перезапустить приложение."
        case .waitingForWindow:
            "Захват приостановлен, пока окно настроек не видно."
        case .menuBarNotVisible:
            "Строка меню сейчас скрыта. Покажите её, чтобы продолжить."
        case .loading, .live:
            "Получаю снимок строки меню…"
        case .failed:
            "Не удалось получить снимок строки меню на этом дисплее."
        }
    }

}

private struct MirrorWindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void

    func makeNSView(context: Context) -> WindowView {
        let view = WindowView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: WindowView, context: Context) {
        view.onWindow = onWindow
    }

    final class WindowView: NSView {
        var onWindow: (@MainActor (NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onWindow?(self.window)
            }
        }
    }
}
