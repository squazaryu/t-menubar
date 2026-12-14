import Foundation
import ServiceManagement
@testable import TMenuBar
import XCTest

final class LoginItemRegistrationTests: XCTestCase {
    @MainActor
    func testMissingRecordAllowsFirstRegistrationAndCanBeTurnedOffAgain() {
        let service = TestLoginItemService(status: .notFound)
        let registration = LoginItemRegistration(isInstalled: true, service: service)
        registration.refresh()
        XCTAssertEqual(registration.status, .notFound)
        XCTAssertFalse(registration.isRegistered)
        XCTAssertNil(registration.message)

        registration.setEnabled(true)
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertTrue(registration.isRegistered)
        XCTAssertEqual(registration.status, .enabled)
        XCTAssertNil(registration.message)

        registration.setEnabled(false)
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertFalse(registration.isRegistered)
        XCTAssertEqual(registration.status, .notFound)
        XCTAssertNil(registration.message)
    }

    @MainActor
    func testWaitingForApprovalDoesNotAttemptToRegisterTwice() {
        let service = TestLoginItemService(status: .notRegistered)
        service.statusAfterRegistration = .requiresApproval
        let registration = LoginItemRegistration(isInstalled: true, service: service)
        registration.setEnabled(true)
        XCTAssertTrue(registration.isRegistered)
        XCTAssertEqual(registration.status, .requiresApproval)
        XCTAssertNil(registration.message)

        registration.setEnabled(true)
        XCTAssertEqual(service.registerCalls, 1)
        service.status = .enabled
        registration.refresh()
        XCTAssertEqual(registration.status, .enabled)
    }

    @MainActor
    func testFailedRegistrationReportsErrorAndRecheckingDoesNotHideIt() {
        let service = TestLoginItemService(status: .notFound)
        service.error = CocoaError(.fileWriteNoPermission)
        let registration = LoginItemRegistration(isInstalled: true, service: service)
        registration.setEnabled(true)
        XCTAssertFalse(registration.isRegistered)
        XCTAssertNotNil(registration.message)
        registration.refresh()
        XCTAssertNotNil(registration.message)

        service.error = nil
        registration.setEnabled(true)
        XCTAssertTrue(registration.isRegistered)
        XCTAssertNil(registration.message)
    }

    @MainActor
    func testARegistrationThatDoesNotChangeSystemStatusIsReported() {
        let service = TestLoginItemService(status: .notFound)
        service.statusAfterRegistration = .notFound
        let registration = LoginItemRegistration(isInstalled: true, service: service)
        registration.setEnabled(true)
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertFalse(registration.isRegistered)
        XCTAssertNotNil(registration.message)
    }

    @MainActor
    func testPreviewCopyCannotRegister() {
        let service = TestLoginItemService(status: .notFound)
        let registration = LoginItemRegistration(isInstalled: false, service: service)
        registration.refresh()
        registration.setEnabled(true)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertEqual(registration.status, .notRegistered)
    }
}

@MainActor
private final class TestLoginItemService: LoginItemService {
    var status: SMAppService.Status
    var statusAfterRegistration: SMAppService.Status = .enabled
    var error: Error?
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0

    init(status: SMAppService.Status) { self.status = status }

    func register() throws {
        registerCalls += 1
        if let error { throw error }
        status = statusAfterRegistration
    }

    func unregister() throws {
        unregisterCalls += 1
        if let error { throw error }
        status = .notFound
    }
}
