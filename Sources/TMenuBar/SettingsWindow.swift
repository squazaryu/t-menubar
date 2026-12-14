import AppKit
import SwiftUI

@MainActor
final class SettingsWindow: NSWindow {
    private static let style: NSWindow.StyleMask = [.titled, .closable, .resizable]

    init<Content: View>(rootView: Content, compact: Bool = false) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 736, height: compact ? 360 : 562),
            styleMask: Self.style,
            backing: .buffered,
            defer: false
        )
        title = "Настройки T‑MenuBar"
        isReleasedWhenClosed = false
        isRestorable = false

        let hostingView = NSHostingView(rootView: rootView)
        // The window owns its size. A scrolling view's ideal size must never resize it.
        hostingView.sizingOptions = []
        contentView = hostingView
    }

    func fit(in visibleFrame: NSRect, center: Bool) {
        let bounds = visibleFrame.insetBy(
            dx: min(12, visibleFrame.width * 0.03),
            dy: min(12, visibleFrame.height * 0.03)
        )
        guard bounds.width > 0, bounds.height > 0 else { return }

        let allowableContent = contentRect(forFrameRect: bounds).size
        guard allowableContent.width > 0, allowableContent.height > 0 else { return }
        let maximum = NSSize(width: min(800, allowableContent.width), height: min(720, allowableContent.height))
        let minimum = NSSize(width: min(386, maximum.width), height: min(286, maximum.height))
        contentMinSize = .zero
        contentMaxSize = maximum
        contentMinSize = minimum

        let oldContent = contentRect(forFrameRect: frame).size
        let content = NSSize(
            width: max(minimum.width, min(maximum.width, oldContent.width)),
            height: max(minimum.height, min(maximum.height, oldContent.height))
        )
        let size = frameRect(forContentRect: NSRect(origin: .zero, size: content)).size
        let origin = NSPoint(
            x: center ? bounds.midX - size.width / 2 : frame.minX,
            y: center ? bounds.midY - size.height / 2 : frame.maxY - size.height
        )
        let fitted = NSRect(
            x: max(bounds.minX, min(bounds.maxX - size.width, origin.x)),
            y: max(bounds.minY, min(bounds.maxY - size.height, origin.y)),
            width: size.width, height: size.height
        )
        if fitted != frame { setFrame(fitted, display: isVisible) }
    }
}
