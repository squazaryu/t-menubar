import CoreGraphics
@testable import TMenuBar
import XCTest

final class MenuBarMirrorTests: XCTestCase {
    @MainActor
    func testPresenceDoesNotRequestScreenCaptureAndDoesNotReuseOtherDisplay() throws {
        let first = try Self.region(1)
        let second = try Self.region(2)
        var target: MenuBarMirrorTarget = .display(first, name: "First")
        var readAccess = true
        var sampled = true
        let session = MenuBarMirrorSession(canCapture: { false }, requestPermission: {
            XCTFail("Presence must not ask for screen capture")
            return false
        }, capture: { _ in
            XCTFail("Presence must not take a screenshot")
            throw CancellationError()
        }, target: { target }, canLocate: { readAccess }, boundsForDisplay: { id in
            CGRect(x: id == 1 ? 0 : 100, y: 0, width: 100, height: 100)
        }, readPresence: { strip in
            guard sampled else { return nil }
            return [NativeStatusItem(bundleID: strip.minX == 0 ? "first" : "second",
                                     bounds: CGRect(x: strip.minX + 3, y: 3, width: 15, height: 18))]
        })

        session.refreshPresence()
        XCTAssertEqual(session.presence?.visibleIDs, ["first"])
        XCTAssertFalse(session.isActive)
        sampled = false
        session.refreshPresence()
        XCTAssertNil(session.presence)
        sampled = true
        target = .display(second, name: "Second")
        session.refreshPresence()
        XCTAssertEqual(session.presence?.seenIDs, ["second"])
        readAccess = false
        session.refreshPresence()
        XCTAssertNil(session.presence)
        XCTAssertFalse(session.canReadPresence)
    }

    func testUsesDisplayLocalTopStripForScaledAndOffsetDisplays() throws {
        let screen = CGRect(x: -1920, y: 500, width: 1920, height: 1080)
        let ordinary = try XCTUnwrap(MenuBarCaptureRegion(
            displayID: 5, screen: screen,
            visible: CGRect(x: -1850, y: 500, width: 1850, height: 1056),
            menuBarThickness: 24, safeTop: 0, scale: 1
        ))
        XCTAssertEqual(ordinary.displayID, 5)
        XCTAssertEqual(ordinary.sourceRect, CGRect(x: 0, y: 0, width: 1920, height: 24))
        XCTAssertEqual(ordinary.pixelWidth, 1920)
        XCTAssertEqual(ordinary.pixelHeight, 24)

        let laptop = CGRect(x: 0, y: -982, width: 1512, height: 982)
        let notched = try XCTUnwrap(MenuBarCaptureRegion(
            displayID: 3, screen: laptop,
            visible: CGRect(x: 0, y: -922, width: 1512, height: 883),
            menuBarThickness: 24, safeTop: 38, scale: 2
        ))
        XCTAssertEqual(notched.sourceRect, CGRect(x: 0, y: 0, width: 1512, height: 39))
        XCTAssertEqual(notched.pixelWidth, 3024)
        XCTAssertEqual(notched.pixelHeight, 78)
    }

    func testNeverSamplesUsableDesktopOrUncertainGeometry() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        for gap in [CGFloat.zero, 5, 42] {
            XCTAssertNil(MenuBarCaptureRegion(displayID: 5, screen: screen,
                visible: CGRect(x: 0, y: 0, width: 1440, height: 900 - gap),
                menuBarThickness: 24, safeTop: 0, scale: 2))
        }
        let partial = try XCTUnwrap(MenuBarCaptureRegion(displayID: 5, screen: screen,
            visible: CGRect(x: 0, y: 0, width: 1440, height: 879.75),
            menuBarThickness: 24, safeTop: 0, scale: 2))
        XCTAssertEqual(partial.sourceRect.height, 20)
    }

    @MainActor
    func testDeniedPermissionDoesNotStartACapture() async {
        var permissionRequests = 0
        var captures = 0
        let session = MenuBarMirrorSession(canCapture: { false }, requestPermission: {
            permissionRequests += 1
            return false
        }, capture: { region in
            captures += 1
            return try Self.image(region)
        }, target: { .windowNotVisible })
        XCTAssertEqual(permissionRequests, 0)
        session.start()
        await Task.yield()
        XCTAssertEqual(permissionRequests, 1)
        XCTAssertEqual(captures, 0)
        XCTAssertEqual(session.status, .needsPermission)
        XCTAssertNil(session.frame)
        XCTAssertFalse(session.isActive)
    }

    @MainActor
    func testInvisibleTargetsDoNotCaptureAndExistingFrameIsCleared() async throws {
        let region = try Self.region(1)
        let clock = MirrorTestClock()
        var target: MenuBarMirrorTarget = .windowNotVisible
        var captures = 0
        let session = MenuBarMirrorSession(canCapture: { true }, requestPermission: {
            XCTFail("The already authorized session must not request permission")
            return false
        }, capture: { region in
            captures += 1
            return try Self.image(region)
        }, target: { target }, sleep: { _ in try await clock.wait() })
        defer { session.stop(); clock.end() }
        session.start()
        try await until { session.status == .waitingForWindow && clock.isWaiting }
        XCTAssertEqual(captures, 0)
        target = .display(region, name: "Built-in")
        clock.tick()
        try await until { session.status == .live && clock.isWaiting }
        XCTAssertEqual(session.frame?.displayName, "Built-in")
        XCTAssertEqual(captures, 1)

        target = .menuBarNotVisible
        clock.tick()
        try await until { session.status == .menuBarNotVisible && clock.isWaiting }
        XCTAssertNil(session.frame)
        XCTAssertEqual(captures, 1)
    }

    @MainActor
    func testResultsFromOldDisplayOrStoppedSessionAreNeverShown() async throws {
        let first = try Self.region(1)
        let second = try Self.region(2)
        let clock = MirrorTestClock()
        let gateway = MirrorTestCapture()
        var target: MenuBarMirrorTarget = .display(first, name: "Old")
        let session = MenuBarMirrorSession(canCapture: { true }, requestPermission: { false },
                                           capture: { try await gateway.capture($0) },
                                           target: { target }, sleep: { _ in try await clock.wait() })
        defer { session.stop(); gateway.end(); clock.end() }
        session.start()
        try await until { gateway.pendingRegion == first }
        target = .display(second, name: "New")
        try gateway.finish()
        try await until { clock.isWaiting }
        XCTAssertNil(session.frame)

        clock.tick()
        try await until { gateway.pendingRegion == second }
        session.stop()
        try gateway.finish()
        for _ in 0..<10 { await Task.yield() }
        XCTAssertNil(session.frame)
        XCTAssertEqual(session.status, .off)
        XCTAssertFalse(session.isActive)
    }

    @MainActor
    func testNativeIconCacheRetainsHiddenItemAndClearsWhenAccessChanges() async throws {
        let region = try Self.region(1)
        let clock = MirrorTestClock()
        let item = NativeStatusItem(bundleID: "app.test", bounds: CGRect(x: 73, y: 2, width: 18, height: 20))
        var items = [item]
        var access = true
        var lookups = 0
        let session = MenuBarMirrorSession(canCapture: { true }, requestPermission: { false },
            capture: { try Self.image($0) }, captureGlyphLayer: { region in
                let bitmap = try XCTUnwrap(CGContext(data: nil, width: region.pixelWidth, height: region.pixelHeight,
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                bitmap.setFillColor(gray: 0.1, alpha: 0.72)
                bitmap.fill(CGRect(x: 76, y: 6, width: 10, height: 11))
                return try XCTUnwrap(bitmap.makeImage())
            }, target: { .display(region, name: "Display") },
            sleep: { _ in try await clock.wait() }, canLocate: { access },
            locate: { lookups += 1; return items },
            boundsForDisplay: { _ in CGRect(x: 0, y: 0, width: 100, height: 100) })
        defer { session.stop(); clock.end() }
        session.start()
        try await until { session.status == .live && clock.isWaiting }
        XCTAssertEqual(lookups, 0)
        XCTAssertTrue(session.iconImages.isEmpty)
        session.showNativeIcons(true)
        clock.tick()
        try await until { session.liveIconIDs.contains(item.bundleID) && clock.isWaiting }
        XCTAssertEqual(lookups, 2)
        XCTAssertNotNil(session.iconImages[item.bundleID])

        items = []
        clock.tick()
        try await until { session.liveIconIDs.isEmpty && clock.isWaiting }
        XCTAssertNotNil(session.iconImages[item.bundleID])

        access = false
        clock.tick()
        try await until { !session.hasIconAccess && clock.isWaiting }
        XCTAssertTrue(session.iconImages.isEmpty)
    }

    static func image(_ region: MenuBarCaptureRegion) throws -> CGImage {
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: region.pixelWidth, height: region.pixelHeight,
            bitsPerComponent: 8, bytesPerRow: region.pixelWidth * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(bitmap.makeImage())
    }

    private static func region(_ id: UInt32) throws -> MenuBarCaptureRegion {
        try XCTUnwrap(MenuBarCaptureRegion(displayID: id, screen: CGRect(x: 0, y: 0, width: 100, height: 100),
            visible: CGRect(x: 0, y: 0, width: 100, height: 76), menuBarThickness: 24, safeTop: 0, scale: 1))
    }

    @MainActor
    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<1000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("The mirror did not reach the expected state")
        throw CancellationError()
    }
}

@MainActor
private final class MirrorTestClock {
    private var waiter: CheckedContinuation<Void, Error>?
    var isWaiting: Bool { waiter != nil }

    func wait() async throws {
        try await withCheckedThrowingContinuation { waiter = $0 }
    }
    func tick() { waiter?.resume(); waiter = nil }
    func end() { waiter?.resume(throwing: CancellationError()); waiter = nil }
}

@MainActor
private final class MirrorTestCapture {
    private var pending: (MenuBarCaptureRegion, CheckedContinuation<CGImage, Error>)?
    var pendingRegion: MenuBarCaptureRegion? { pending?.0 }

    func capture(_ region: MenuBarCaptureRegion) async throws -> CGImage {
        try await withCheckedThrowingContinuation { pending = (region, $0) }
    }
    func finish() throws {
        guard let (region, waiter) = pending else { return }
        let image = try MenuBarMirrorTests.image(region)
        pending = nil
        waiter.resume(returning: image)
    }
    func end() { pending?.1.resume(throwing: CancellationError()); pending = nil }
}
