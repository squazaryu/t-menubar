import AppKit
@testable import TMenuBar
import XCTest

final class StatusButtonTrackingTests: XCTestCase {
    @MainActor
    func testTrackingUsesOnlyTheAttachedButtonAndPreservesItsClickAction() throws {
        let button = NSButton(title: "T‑MenuBar", target: nil, action: #selector(NSResponder.cancelOperation(_:)))
        let other = NSButton(title: "Other", target: nil, action: nil)
        let oldButtonAreas = button.trackingAreas.count
        let otherAreas = other.trackingAreas.count
        let clickAction = button.action
        let existingSubviews = button.subviews
        let tracking = StatusButtonTracking(onEnter: {}, onExit: {})

        tracking.attach(to: button)
        let installedArea = try XCTUnwrap(button.trackingAreas.first { $0.owner as AnyObject? === tracking })
        XCTAssertEqual(installedArea.options, [.mouseEnteredAndExited, .activeAlways, .inVisibleRect])
        XCTAssertEqual(button.trackingAreas.count, oldButtonAreas + 1)
        XCTAssertEqual(other.trackingAreas.count, otherAreas)
        XCTAssertEqual(button.action, clickAction)
        XCTAssertEqual(button.subviews, existingSubviews)

        tracking.attach(to: button)
        XCTAssertEqual(button.trackingAreas.count, oldButtonAreas + 1)
        tracking.attach(to: nil)
        XCTAssertEqual(button.trackingAreas.count, oldButtonAreas)
        XCTAssertEqual(button.action, clickAction)
    }
}
