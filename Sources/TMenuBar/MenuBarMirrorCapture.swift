import CoreGraphics
import Foundation
import ScreenCaptureKit

struct MenuBarCaptureRegion: Equatable {
    let displayID: CGDirectDisplayID
    // ScreenCaptureKit expects display-local points measured from the top left.
    let sourceRect: CGRect
    let scale: CGFloat

    var pixelWidth: Int { Int((sourceRect.width * scale).rounded()) }
    var pixelHeight: Int { Int((sourceRect.height * scale).rounded()) }

    init?(displayID: CGDirectDisplayID, screen: CGRect, visible: CGRect,
          menuBarThickness: CGFloat, safeTop: CGFloat, scale: CGFloat) {
        let reservedTop = (screen.maxY - visible.maxY).rounded(.down)
        let expected = max(menuBarThickness, safeTop).rounded(.up)
        guard displayID != 0, scale.isFinite, (1...4).contains(scale),
              screen.width.isFinite, visible.maxY.isFinite,
              screen.width > 1, screen.width * scale <= 16_384,
              expected.isFinite, (16...96).contains(expected),
              reservedTop.isFinite, reservedTop >= 16, reservedTop <= expected + 4,
              reservedTop <= screen.height else { return nil }

        self.displayID = displayID
        // Never extend the capture into usable desktop space, even during menu bar animation.
        sourceRect = CGRect(x: 0, y: 0, width: screen.width.rounded(.down),
                            height: reservedTop)
        self.scale = scale
    }

    func matches(_ image: CGImage) -> Bool {
        image.width == pixelWidth && image.height == pixelHeight
    }
}

@MainActor
final class ScreenCaptureMenuBar {
    enum Content { case mirror, glyphLayer }

    private var source: (region: MenuBarCaptureRegion, display: SCDisplay)?
    private var filters: [Content: SCContentFilter] = [:]

    func image(for region: MenuBarCaptureRegion, content mode: Content = .mirror) async throws -> CGImage {
        let display: SCDisplay
        if let source, source.region == region {
            display = source.display
        } else {
            let available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            try Task.checkCancellation()
            guard let match = available.displays.first(where: { $0.displayID == region.displayID }),
                  abs(CGFloat(match.width) - region.sourceRect.width) <= 1,
                  CGFloat(match.height) >= region.sourceRect.height else {
                throw CaptureFailure.displayChanged
            }
            display = match
            source = (region, match)
            filters.removeAll()
        }
        let filter: SCContentFilter
        if let cached = filters[mode] {
            filter = cached
        } else {
            switch mode {
            case .mirror:
                filter = SCContentFilter(display: display, excludingWindows: [])
            case .glyphLayer:
                guard #available(macOS 14.2, *) else { throw CaptureFailure.isolationUnavailable }
                // Include no ordinary windows and opt in to the system's menu bar layer.
                filter = SCContentFilter(display: display, including: [SCWindow]())
            }
            if #available(macOS 14.2, *) { filter.includeMenuBar = true }
            filters[mode] = filter
        }
        try Task.checkCancellation()
        let configuration = SCStreamConfiguration()
        configuration.width = region.pixelWidth
        configuration.height = region.pixelHeight
        configuration.sourceRect = region.sourceRect
        configuration.showsCursor = false
        configuration.capturesAudio = false
        if #available(macOS 15.0, *) { configuration.captureMicrophone = false }
        if #available(macOS 15.0, *), mode == .glyphLayer { configuration.shouldBeOpaque = false }
        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            if filters[mode] === filter {
                filters.removeAll()
                source = nil
            }
            throw error
        }
        try Task.checkCancellation()
        guard region.matches(image) else { throw CaptureFailure.unexpectedSize }
        return image
    }

    private enum CaptureFailure: Error {
        case displayChanged
        case unexpectedSize
        case isolationUnavailable
    }
}
