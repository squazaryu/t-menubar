import AppKit

/// Uses the existing status button's visible bounds. No overlay, extra
/// status item, or global event monitor participates in opening the group.
@MainActor
final class StatusButtonTracking: NSResponder {
    private weak var view: NSView?
    private var area: NSTrackingArea?
    private var pointerAtLastClick: NSPoint?
    private let onEnter: @MainActor () -> Void
    private let onExit: @MainActor () -> Void

    init(onEnter: @escaping @MainActor () -> Void, onExit: @escaping @MainActor () -> Void) {
        self.onEnter = onEnter
        self.onExit = onExit
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func attach(to view: NSView?) {
        if let area { self.view?.removeTrackingArea(area) }
        self.view = view
        area = nil
        pointerAtLastClick = nil
        guard let view else { return }
        let tracking = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil
        )
        area = tracking
        view.addTrackingArea(tracking)
    }

    func suppressAtCurrentPointer() {
        pointerAtLastClick = NSEvent.mouseLocation
    }

    override func mouseEntered(with event: NSEvent) {
        guard let area, event.trackingArea === area, pointerAtLastClick != NSEvent.mouseLocation else { return }
        pointerAtLastClick = nil
        onEnter()
    }

    override func mouseExited(with event: NSEvent) {
        guard let area, event.trackingArea === area else { return }
        if pointerAtLastClick != NSEvent.mouseLocation { pointerAtLastClick = nil }
        onExit()
    }
}
