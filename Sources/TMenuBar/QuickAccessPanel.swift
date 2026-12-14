import AppKit
import SwiftUI

@MainActor
final class QuickAccessPanel: NSPanel, NSWindowDelegate {
    private static let preferredSize = NSSize(width: 408, height: 342)

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.preferredSize),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered, defer: false
        )
        title = "Быстрый доступ"
        isReleasedWhenClosed = false
        isRestorable = false
        isFloatingPanel = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        delegate = self
    }

    func show<Content: View>(rootView: Content, near anchor: NSRect?, on screen: NSScreen) {
        let safeFrame = screen.visibleFrame
        let proposedFrame = frameRect(forContentRect: NSRect(origin: .zero, size: Self.preferredSize))
        let fittedFrame = Self.position(size: proposedFrame.size, near: anchor, in: safeFrame)
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        contentView = hosting
        setFrame(fittedFrame, display: false)
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if isVisible { close() }
    }

    static func position(size: NSSize, near anchor: NSRect?, in visible: NSRect) -> NSRect {
        let safe = visible.insetBy(dx: min(10, visible.width * 0.04), dy: min(8, visible.height * 0.04))
        let width = min(size.width, safe.width)
        let height = min(size.height, safe.height)
        let x = (anchor?.midX ?? safe.midX) - width / 2
        let y = anchor.map { $0.minY - 4 - height } ?? safe.maxY - height
        return NSRect(
            x: max(safe.minX, min(safe.maxX - width, x)),
            y: max(safe.minY, min(safe.maxY - height, y)),
            width: width, height: height
        )
    }
}
