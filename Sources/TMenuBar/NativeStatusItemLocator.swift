import AppKit
import ApplicationServices
import CoreGraphics

struct NativeStatusItem: Equatable {
    let bundleID: String
    // Global Quartz coordinates in points, with the origin at the top left of the main display.
    let bounds: CGRect
}

@MainActor
enum NativeStatusItemLocator {
    private static let agentBundleID = "com.apple.MenuBarAgent"
    private static let agentPath = "/System/Library/CoreServices/MenuBarAgent.app"
    private static let messagingTimeout: Float = 0.075

    static var hasAccess: Bool {
        guard #available(macOS 27, *) else { return false }
        return MenuBarAccessibility.isAuthorized
    }

    static func items() -> [NativeStatusItem] {
        snapshot(in: visibleMenuBars()) ?? []
    }

    static func snapshot(in strip: CGRect) -> [NativeStatusItem]? {
        snapshot(in: [strip])
    }

    private static func snapshot(in menuBars: [CGRect]) -> [NativeStatusItem]? {
        guard hasAccess, let agent = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID)
            .first(where: { $0.bundleURL?.path == agentPath && !$0.isTerminated }),
              !menuBars.isEmpty else { return nil }

        let deadline = ContinuousClock.now + .milliseconds(180)
        let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(agentElement, messagingTimeout)
        guard let windows = attribute(kAXWindowsAttribute, of: agentElement) as? [AXUIElement] else { return nil }
        var items: [NativeStatusItem] = []
        var foundBar = false

        for window in windows {
            guard ContinuousClock.now < deadline else { return nil }
            guard let frame = bounds(of: window, roles: [kAXWindowRole]),
                  let menuBar = menuBars.first(where: { matches($0, frame) }) else { continue }
            guard let slots = attribute(kAXChildrenAttribute, of: window) as? [AXUIElement] else { continue }
            foundBar = true
            for slot in slots {
                guard ContinuousClock.now < deadline else { return nil }
                // The app-owned button is a direct child of a slot in the macOS 27 hosted bar.
                // System extras, Live Activities and inactive display placeholders have other roles.
                guard attribute(kAXRoleAttribute, of: slot) as? String == kAXGroupRole else { continue }
                for button in children(of: slot) {
                    guard ContinuousClock.now < deadline else { return nil }
                    guard let item = item(for: button, agent: agentElement, agentPID: agent.processIdentifier,
                                          menuBar: menuBar), !items.contains(item) else { continue }
                    items.append(item)
                }
            }
        }
        return foundBar && ContinuousClock.now < deadline ? items : nil
    }

    private static func item(for button: AXUIElement, agent: AXUIElement, agentPID: pid_t,
                             menuBar: CGRect) -> NativeStatusItem? {
        var ownerPID: pid_t = 0
        guard AXUIElementGetPid(button, &ownerPID) == .success, ownerPID > 0, ownerPID != agentPID,
              ownerPID != ProcessInfo.processInfo.processIdentifier,
              let owner = NSRunningApplication(processIdentifier: ownerPID), !owner.isTerminated,
              let bundleID = owner.bundleIdentifier, !bundleID.isEmpty,
              let frame = bounds(of: button, roles: [kAXButtonRole]), menuBar.contains(frame) else { return nil }

        // An AX button can retain its last position after overflow or while the menu bar is hidden.
        // The host's hit test must still report the same bounds and owning process at that point.
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(agent, Float(frame.midX), Float(frame.midY), &hit) == .success,
              let hit else { return nil }
        var hitPID: pid_t = 0
        guard AXUIElementGetPid(hit, &hitPID) == .success, hitPID == ownerPID,
              bounds(of: hit, roles: [kAXMenuBarItemRole, kAXButtonRole]) == frame,
              !owner.isTerminated else { return nil }
        return NativeStatusItem(bundleID: bundleID, bounds: frame)
    }

    private static func visibleMenuBars() -> [CGRect] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let region = MenuBarCaptureRegion(displayID: number.uint32Value, screen: screen.frame,
                                                    visible: screen.visibleFrame,
                                                    menuBarThickness: NSStatusBar.system.thickness,
                                                    safeTop: screen.safeAreaInsets.top,
                                                    scale: screen.backingScaleFactor) else { return nil }
            let display = CGDisplayBounds(region.displayID)
            guard abs(display.width - screen.frame.width) <= 1 else { return nil }
            return region.sourceRect.offsetBy(dx: display.minX, dy: display.minY)
        }
    }

    private static func matches(_ menuBar: CGRect, _ window: CGRect) -> Bool {
        abs(menuBar.minX - window.minX) <= 1 && abs(menuBar.minY - window.minY) <= 1
            && abs(menuBar.width - window.width) <= 1 && abs(menuBar.height - window.height) <= 1
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        _ = AXUIElementSetMessagingTimeout(element, messagingTimeout)
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func bounds(of element: AXUIElement, roles: [String]) -> CGRect? {
        _ = AXUIElementSetMessagingTimeout(element, messagingTimeout)
        let attributes = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute]
        var snapshot: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &snapshot) == .success,
              let values = snapshot as? [CFTypeRef], values.count == attributes.count,
              let role = values[0] as? String, roles.contains(role),
              CFGetTypeID(values[1]) == AXValueGetTypeID(), CFGetTypeID(values[2]) == AXValueGetTypeID() else {
            return nil
        }
        let position = unsafeDowncast(values[1], to: AXValue.self)
        let size = unsafeDowncast(values[2], to: AXValue.self)
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent),
              origin.x.isFinite, origin.y.isFinite, extent.width.isFinite, extent.height.isFinite,
              extent.width > 0, extent.height > 0 else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
