import AppKit
import Combine
import CoreGraphics

enum MenuBarMirrorTarget: Equatable {
    case windowNotVisible
    case menuBarNotVisible
    case display(MenuBarCaptureRegion, name: String)

    @MainActor
    static func current(in window: NSWindow?) -> Self {
        guard let window, window.isVisible, !window.isMiniaturized, window.isOnActiveSpace,
              window.occlusionState.contains(.visible), let screen = window.screen else {
            return .windowNotVisible
        }
        return target(for: screen)
    }

    @MainActor
    private static func target(for screen: NSScreen) -> Self {
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let region = MenuBarCaptureRegion(displayID: displayID.uint32Value,
                                                screen: screen.frame, visible: screen.visibleFrame,
                                                menuBarThickness: NSStatusBar.system.thickness,
                                                safeTop: screen.safeAreaInsets.top, scale: screen.backingScaleFactor) else {
            return .menuBarNotVisible
        }
        return .display(region, name: screen.localizedName)
    }
}

@MainActor
final class MenuBarMirrorSession: ObservableObject {
    enum Status: Equatable {
        case off
        case needsPermission
        case waitingForWindow
        case menuBarNotVisible
        case loading
        case live
        case failed
    }

    struct Frame {
        let image: CGImage
        let region: MenuBarCaptureRegion
        let displayName: String
    }

    typealias TargetReader = @MainActor () -> MenuBarMirrorTarget
    typealias Capture = @MainActor (MenuBarCaptureRegion) async throws -> CGImage

    @Published private(set) var status: Status = .off
    @Published private(set) var frame: Frame?
    @Published private(set) var isActive = false
    @Published private(set) var iconImages: [String: CapturedMenuBarIcons] = [:]
    @Published private(set) var liveIconIDs: Set<String> = []
    @Published private(set) var hasIconAccess = false
    @Published private(set) var presence: MenuBarPresence?
    @Published private(set) var canReadPresence = false
    private var task: Task<Void, Never>?
    private weak var window: NSWindow?
    private let canCapture: () -> Bool
    private let requestPermission: () -> Bool
    private let capture: Capture
    private let captureGlyphLayer: Capture?
    private let sleep: VisibilityTimers.Sleep
    private let testTarget: TargetReader?
    private let canLocate: () -> Bool
    private let locate: () -> [NativeStatusItem]
    private let boundsForDisplay: (CGDirectDisplayID) -> CGRect
    private let readPresence: (CGRect) -> [NativeStatusItem]?
    private var showsNativeIcons = false
    private var cachedRegion: MenuBarCaptureRegion?
    private var presenceDisplayID: CGDirectDisplayID?
    private var previouslySeen: Set<String> = []

    convenience init() {
        let source = ScreenCaptureMenuBar()
        self.init(canCapture: CGPreflightScreenCaptureAccess, requestPermission: CGRequestScreenCaptureAccess,
                  capture: { try await source.image(for: $0) },
                  captureGlyphLayer: { try await source.image(for: $0, content: .glyphLayer) },
                  canLocate: { NativeStatusItemLocator.hasAccess }, locate: { NativeStatusItemLocator.items() },
                  readPresence: { NativeStatusItemLocator.snapshot(in: $0) })
    }

    init(canCapture: @escaping () -> Bool, requestPermission: @escaping () -> Bool,
         capture: @escaping Capture, captureGlyphLayer: Capture? = nil, target: TargetReader? = nil,
         sleep: @escaping VisibilityTimers.Sleep = { try await Task.sleep(for: $0) },
         canLocate: @escaping () -> Bool = { false }, locate: @escaping () -> [NativeStatusItem] = { [] },
         boundsForDisplay: @escaping (CGDirectDisplayID) -> CGRect = CGDisplayBounds,
         readPresence: @escaping (CGRect) -> [NativeStatusItem]? = { _ in nil }) {
        self.canCapture = canCapture
        self.requestPermission = requestPermission
        self.capture = capture
        self.captureGlyphLayer = captureGlyphLayer
        self.testTarget = target
        self.sleep = sleep
        self.canLocate = canLocate
        self.locate = locate
        self.boundsForDisplay = boundsForDisplay
        self.readPresence = readPresence
    }

    deinit { task?.cancel() }

    func attach(_ window: NSWindow?) {
        self.window = window
        if window == nil, testTarget == nil {
            stop()
            clearPresence()
        }
    }

    func windowWillClose(_ closingWindow: NSWindow) {
        if window === closingWindow {
            stop()
            clearPresence()
        }
    }

    func windowChangedScreen(_ changedWindow: NSWindow) {
        if window === changedWindow {
            clearPresence()
            if isActive {
                clearIcons()
                clear(.loading)
            }
        }
    }

    func monitorPresence() async {
        while !Task.isCancelled {
            refreshPresence()
            do { try await sleep(.seconds(1)) } catch { break }
        }
        clearPresence()
    }

    func refreshPresence() {
        guard case let .display(region, _) = target() else {
            setPresence(nil)
            return
        }
        let allowed = canLocate()
        if canReadPresence != allowed { canReadPresence = allowed }
        guard allowed else {
            clearPresence()
            return
        }
        if presenceDisplayID != region.displayID {
            clearPresence()
            presenceDisplayID = region.displayID
        }
        let display = boundsForDisplay(region.displayID)
        guard !display.isEmpty, abs(display.width - region.sourceRect.width) <= 1,
              display.height >= region.sourceRect.height else {
            setPresence(nil)
            return
        }
        let strip = region.sourceRect.offsetBy(dx: display.minX, dy: display.minY)
        guard let items = readPresence(strip) else {
            setPresence(nil)
            return
        }
        let current = MenuBarPresence(items: items, strip: strip, previouslySeen: previouslySeen)
        previouslySeen = current.seenIDs
        setPresence(current)
    }

    private func clearPresence() {
        presenceDisplayID = nil
        previouslySeen.removeAll()
        setPresence(nil)
    }

    private func setPresence(_ value: MenuBarPresence?) {
        if presence != value { presence = value }
    }

    func showNativeIcons(_ enabled: Bool) {
        showsNativeIcons = enabled
        updateIconAccess()
        if !enabled { clearIcons() }
    }

    func updateIconAccess() {
        let allowed = showsNativeIcons && canLocate()
        if hasIconAccess != allowed { hasIconAccess = allowed }
        if !allowed { clearIcons() }
    }

    func start() {
        guard !isActive else { return }
        if !canCapture(), !requestPermission() {
            clear(.needsPermission)
            return
        }
        beginCapture()
    }

    func startIfAuthorized() {
        guard !isActive else { return }
        guard canCapture() else {
            clear(.needsPermission)
            return
        }
        beginCapture()
    }

    private func beginCapture() {
        clear(.loading)
        isActive = true
        task = Task { [weak self, sleep] in
            while !Task.isCancelled {
                guard let keepRunning = await self?.sample(), keepRunning else { return }
                do { try await sleep(.milliseconds(600)) }
                catch { return }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isActive = false
        clearIcons()
        clear(.off)
    }

    private func target() -> MenuBarMirrorTarget {
        testTarget?() ?? .current(in: window)
    }

    private func sample() async -> Bool {
        guard !Task.isCancelled, isActive else { return false }
        if showsNativeIcons { updateIconAccess() }
        let before = target()
        switch before {
        case .windowNotVisible:
            if !liveIconIDs.isEmpty { liveIconIDs = [] }
            clear(.waitingForWindow)
        case .menuBarNotVisible:
            if !liveIconIDs.isEmpty { liveIconIDs = [] }
            clear(.menuBarNotVisible)
        case let .display(region, name):
            guard canCapture() else { return finish(.needsPermission) }
            if frame?.region != region || frame?.displayName != name {
                clear(.loading)
            }
            if cachedRegion != region {
                clearIcons()
                cachedRegion = region
            }
            do {
                let image = try await capture(region)
                guard !Task.isCancelled, isActive else { return false }
                guard target() == before else {
                    clearIcons()
                    clear(.loading)
                    return true
                }
                frame = Frame(image: image, region: region, displayName: name)
                setStatus(.live)
                await sampleIcons(region: region, target: before)
            } catch {
                guard !Task.isCancelled, isActive else { return false }
                if target() != before {
                    clear(.loading)
                    return true
                }
                return finish(canCapture() ? .failed : .needsPermission)
            }
        }
        return true
    }

    private func sampleIcons(region: MenuBarCaptureRegion, target currentTarget: MenuBarMirrorTarget) async {
        guard let captureGlyphLayer, hasIconAccess, canLocate() else {
            updateIconAccess()
            return
        }
        let itemsBefore = locate()
        guard !itemsBefore.isEmpty else {
            if !liveIconIDs.isEmpty { liveIconIDs = [] }
            return
        }
        let layer = try? await captureGlyphLayer(region)
        guard !Task.isCancelled, isActive, hasIconAccess, canCapture(), canLocate(),
              target() == currentTarget else { return }
        let thumbnails = layer.map {
            MenuBarIconCropper.capture($0, region: region, displayBounds: boundsForDisplay(region.displayID),
                                       before: itemsBefore, after: locate())
        } ?? [:]
        if !thumbnails.isEmpty {
            // Preserve a last-known image for an item hidden during this session.
            var cache = iconImages
            for (id, glyph) in thumbnails where cache.count < 128 || cache[id] != nil { cache[id] = glyph }
            iconImages = cache
        }
        let live = Set(thumbnails.keys)
        if liveIconIDs != live { liveIconIDs = live }
    }

    private func finish(_ status: Status) -> Bool {
        isActive = false
        task = nil
        clearIcons()
        clear(status)
        return false
    }

    private func clearIcons() {
        cachedRegion = nil
        if !iconImages.isEmpty { iconImages = [:] }
        if !liveIconIDs.isEmpty { liveIconIDs = [] }
    }

    private func clear(_ status: Status) {
        if frame != nil { frame = nil }
        setStatus(status)
    }

    private func setStatus(_ value: Status) {
        if status != value { status = value }
    }
}
