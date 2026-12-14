import Foundation

@MainActor
final class VisibilityTimers {
    typealias Sleep = @MainActor (Duration) async throws -> Void
    typealias Now = @MainActor () -> ContinuousClock.Instant
    typealias Action = @MainActor () async -> Void

    static let hoverDwell: Duration = .milliseconds(250)
    static let groupCheckInterval: Duration = .milliseconds(125)

    enum Scope: Hashable {
        case group
        case application(String)
        case hoverDwell
    }

    private let sleep: Sleep
    private let now: Now
    private var tasks: [Scope: Task<Void, Never>] = [:]

    init(sleep: @escaping Sleep, now: @escaping Now) {
        self.sleep = sleep
        self.now = now
    }

    deinit {
        for task in tasks.values { task.cancel() }
    }

    func scheduleHoverDwell(action: @escaping Action) {
        guard !isScheduled(.hoverDwell) else { return }
        start(.hoverDwell, wait: { [sleep] in try await sleep(Self.hoverDwell) }, action: action)
    }

    func scheduleGroup(
        delay: VisibilityDelay,
        shouldWait: @escaping @MainActor () -> Bool,
        action: @escaping Action
    ) {
        cancel(.group)
        guard delay != .manual else { return }
        let duration = Duration.seconds(delay.rawValue)
        start(.group, wait: { [sleep, now] in
            // Let the user move between items in the menu bar and give the
            // entire selected delay after they leave it.
            var outsideSince: ContinuousClock.Instant?
            while true {
                try Task.checkCancellation()
                let instant = now()
                if shouldWait() {
                    outsideSince = nil
                } else if let start = outsideSince {
                    if start.duration(to: instant) >= duration { return }
                } else {
                    outsideSince = instant
                }
                try await sleep(Self.groupCheckInterval)
            }
        }, action: action)
    }

    func scheduleApplication(
        id: String, delay: VisibilityDelay,
        shouldWait: @escaping @MainActor () -> Bool,
        action: @escaping Action
    ) {
        let scope = Scope.application(id)
        cancel(scope)
        guard delay != .manual else { return }
        start(scope, wait: { [sleep] in
            try await sleep(.seconds(delay.rawValue))
            while !Task.isCancelled, shouldWait() {
                try await sleep(.seconds(1))
            }
        }, action: action)
    }

    func isScheduled(_ scope: Scope) -> Bool {
        tasks[scope] != nil
    }

    private func start(
        _ scope: Scope, wait: @escaping @MainActor () async throws -> Void, action: @escaping Action
    ) {
        tasks[scope] = Task { [weak self] in
            do {
                try await wait()
                try Task.checkCancellation()
                self?.tasks[scope] = nil
                await action()
            } catch {
                // A replacement task, if any, owns the scope now.
                if !Task.isCancelled { self?.tasks[scope] = nil }
            }
        }
    }

    func cancel(_ scope: Scope) {
        tasks.removeValue(forKey: scope)?.cancel()
    }

    func cancelApplicationTimers() {
        for scope in Array(tasks.keys) {
            if case .application = scope { cancel(scope) }
        }
    }

    func cancelAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }
}
