@testable import TMenuBar
import XCTest

final class MenuBarIconPermissionTests: XCTestCase {
    @MainActor
    func testSelectingModeOffersSetupButDoesNotRequestWithoutConfirmation() {
        var requests: [MenuBarIconPermission] = []
        let setup = MenuBarIconPermissionSetup(readStatus: {
            MenuBarIconPermissionStatus(accessibility: false, screenRecording: false)
        }, request: { requests.append($0) })

        XCTAssertFalse(setup.offer())
        XCTAssertTrue(setup.isPresented)
        XCTAssertEqual(setup.status.missing, .accessibility)
        XCTAssertTrue(requests.isEmpty)
        setup.continueToSystem()
        XCTAssertEqual(requests, [.accessibility])
        XCTAssertEqual(setup.requested, .accessibility)
    }

    @MainActor
    func testStepsAreRecheckedAndRequestOnlyPermissionsThatAreStillMissing() {
        var current = MenuBarIconPermissionStatus(accessibility: false, screenRecording: false)
        var requests: [MenuBarIconPermission] = []
        let setup = MenuBarIconPermissionSetup(readStatus: { current }, request: { requests.append($0) })

        XCTAssertFalse(setup.offer())
        setup.continueToSystem()
        current.accessibility = true
        setup.refresh()
        XCTAssertEqual(setup.status.missing, .screenRecording)
        XCTAssertEqual(requests, [.accessibility])
        setup.continueToSystem()
        XCTAssertEqual(requests, [.accessibility, .screenRecording])
        current.screenRecording = true
        setup.refresh()
        XCTAssertNil(setup.status.missing)
        setup.continueToSystem()
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(setup.offer())
        XCTAssertFalse(setup.isPresented)
    }

    @MainActor
    func testCanceledSetupNeverRequestsOrLaunchesFromSavedMode() {
        var requests = 0
        let setup = MenuBarIconPermissionSetup(readStatus: {
            MenuBarIconPermissionStatus(accessibility: true, screenRecording: false)
        }, request: { _ in requests += 1 })
        XCTAssertFalse(setup.offer())
        setup.isPresented = false
        setup.refresh()
        setup.continueToSystem()
        XCTAssertEqual(requests, 0)
    }

    @MainActor
    func testAutomaticMirrorStartNeverRequestsPermissionAgain() {
        var requests = 0
        let mirror = MenuBarMirrorSession(canCapture: { false }, requestPermission: {
            requests += 1
            return false
        }, capture: { _ in throw CancellationError() })
        mirror.startIfAuthorized()
        XCTAssertFalse(mirror.isActive)
        XCTAssertEqual(mirror.status, .needsPermission)
        XCTAssertEqual(requests, 0)
    }
}
