import Combine
import Foundation
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

@MainActor
final class LoginItemRegistration: ObservableObject {
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var message: String?

    let isInstalled: Bool
    private let service: any LoginItemService

    init(isInstalled: Bool, service: any LoginItemService) {
        self.isInstalled = isInstalled
        self.service = service
    }

    var isRegistered: Bool { status == .enabled || status == .requiresApproval }

    func refresh() {
        guard isInstalled else { return }
        let current = service.status
        if status != current { message = nil }
        status = current
    }

    func setEnabled(_ enabled: Bool) {
        guard isInstalled else { return }
        message = nil
        refresh()
        // An unregistered ad-hoc build can report .notFound on macOS 27.
        // An installed copy must still be able to request its first registration.
        guard enabled != isRegistered else { return }
        var failure: Error?
        do {
            if enabled { try service.register() }
            else { try service.unregister() }
        } catch {
            failure = error
        }
        refresh()
        if enabled != isRegistered {
            let detail = failure.map { " \($0.localizedDescription)" } ?? ""
            message = enabled ? "macOS не включила запуск при входе.\(detail)"
                              : "macOS не выключила запуск при входе.\(detail)"
        }
    }

    static func diagnosticName(for status: SMAppService.Status) -> String {
        switch status {
        case .notRegistered: "not_registered"
        case .enabled: "enabled"
        case .requiresApproval: "requires_approval"
        case .notFound: "record_not_found"
        @unknown default: "unknown"
        }
    }
}
