import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import TMenuBar
import XCTest

final class AppearanceSettingsTests: XCTestCase {
    func testArrowPointsRightWhenExpandedAndLeftWhenCollapsed() {
        XCTAssertEqual(MenuBarIconStyle.chevrons.pickerSymbol, "chevron.right")
        XCTAssertEqual(MenuBarIconStyle.chevrons.collapsedSymbol, "chevron.left")
    }

    @MainActor
    func testBothChevronsHaveCenteredInkAtOneAndTwoTimesScale() throws {
        for size in MenuBarIconSize.allCases {
            let settings = AppearanceSettings(iconStyle: .chevrons, iconSize: size)
            for scale in [1, 2] {
                for state in [StatusIconState.expanded, .collapsed] {
                    let image = StatusIconRenderer.image(for: settings, state: state)
                    XCTAssertTrue(image.isTemplate)
                    let ink = try renderedInkBounds(image, scale: scale)
                    XCTAssertEqual(ink.all.midX, 20, accuracy: 0.5 / CGFloat(scale), "\(size) \(state) @\(scale)x")
                    XCTAssertEqual(ink.all.midY, 20, accuracy: 0.5 / CGFloat(scale), "\(size) \(state) @\(scale)x")
                    XCTAssertGreaterThan(ink.all.height, image.size.height * 0.75)
                    XCTAssertLessThan(ink.all.height, image.size.height)
                    if state == .expanded {
                        XCTAssertGreaterThan(ink.centerRows.midX, 20)
                    } else {
                        XCTAssertLessThan(ink.centerRows.midX, 20)
                    }
                }
            }
        }
    }

    @MainActor
    func testBrandMarkHasThreeBarsAndRetainsTheArrowDirectionAndFootprint() throws {
        for size in MenuBarIconSize.allCases {
            var settings = AppearanceSettings(iconStyle: .brand, iconSize: size)
            let open = StatusIconRenderer.image(for: settings, state: .expanded)
            let closed = StatusIconRenderer.image(for: settings, state: .collapsed)
            XCTAssertEqual(open.size, closed.size)
            XCTAssertTrue(open.isTemplate && closed.isTemplate)
            for scale in [1, 2] {
                let bars = try renderedInkBounds(open, scale: scale, columns: 0..<23)
                let lengths = bars.inkCountsByRow.split(separator: 0).compactMap { $0.max() }.sorted()
                XCTAssertEqual(lengths.count, 3)
                if lengths.count == 3 {
                    XCTAssertLessThan(lengths[0], lengths[1])
                    XCTAssertLessThan(lengths[1], lengths[2])
                }
                let openArrow = try renderedInkBounds(open, scale: scale, columns: 23..<40)
                let closedArrow = try renderedInkBounds(closed, scale: scale, columns: 23..<40)
                XCTAssertGreaterThan(openArrow.centerRows.midX, closedArrow.centerRows.midX)
                XCTAssertEqual(bars.all.midY, 20, accuracy: 0.5 / CGFloat(scale))
            }
            settings.showsCollapsedState = false
            let unmarked = StatusIconRenderer.image(for: settings, state: .collapsed)
            XCTAssertEqual(try renderedInkBounds(unmarked, scale: 2, columns: 23..<40).centerRows,
                           try renderedInkBounds(open, scale: 2, columns: 23..<40).centerRows)
        }
    }

    func testBrandSelectionIsStoredAsAnOptIn() throws {
        let suite = "TMenuBarTests.Brand.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppearanceSettingsStore(defaults: defaults)
        XCTAssertEqual(store.load().iconStyle, .lines)
        store.save(AppearanceSettings(iconStyle: .chevrons))
        XCTAssertEqual(store.load().iconStyle, .chevrons)
        store.save(AppearanceSettings(iconStyle: .brand))
        XCTAssertEqual(store.load().iconStyle, .brand)
    }

    func testAboutReadsVersionAndBuildWithoutInventingMissingMetadata() {
        let info = AppVersion(info: ["CFBundleShortVersionString": " 0.2.2 ", "CFBundleVersion": "11"])
        XCTAssertEqual(info.title, "Версия 0.2.2")
        XCTAssertEqual(info.fullTitle, "Версия 0.2.2 · сборка 11")
        XCTAssertEqual(AppVersion(info: ["CFBundleVersion": "11"]).fullTitle, "Сборка 11")
        XCTAssertEqual(AppVersion(info: ["CFBundleShortVersionString": "  "]).fullTitle, "Версия недоступна")
    }

    func testAppearancePersistsWithoutChangingTheGroupOrInteractionPreferences() throws {
        let suite = "TMenuBarTests.Appearance.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppearanceSettingsStore(defaults: defaults)
        XCTAssertEqual(store.load(), AppearanceSettings())

        defaults.set(["example.macwhisper": "MacWhisper"], forKey: "selectedMenuBarApps")
        defaults.set(20, forKey: "groupRevealDelay")
        let appearance = AppearanceSettings(
            iconStyle: .image, iconSize: .small,
            labelText: "Focus", imageData: Data([1, 2, 3]), usesTemplateImage: true,
            showsCollapsedState: false, panelTheme: .dark
        )
        store.save(appearance)
        XCTAssertEqual(AppearanceSettingsStore(defaults: defaults).load(), appearance)
        XCTAssertEqual(defaults.dictionary(forKey: "selectedMenuBarApps") as? [String: String],
                       ["example.macwhisper": "MacWhisper"])
        XCTAssertEqual(defaults.integer(forKey: "groupRevealDelay"), 20)

        defaults.set(Data([0, 255, 0]), forKey: "appearanceSettings")
        XCTAssertEqual(store.load(), AppearanceSettings())
    }

    func testLabelNormalizationFitsAShortSingleLineAndHasAVisibleDefault() {
        let actual = AppearanceSettings(iconStyle: .text, labelText: "Меню\n12345678").normalized()
        XCTAssertEqual(actual.labelText, "Меню 123")
        XCTAssertEqual(AppearanceSettings(iconStyle: .text, labelText: "  ").normalized().menuBarText, "TM")
        XCTAssertEqual(AppearanceSettings(iconStyle: .text, labelText: "©é🎙️").normalized().menuBarText, "©é🎙️")
    }

    func testImportTrimsTransparentPaddingAndRejectsCorruptAndInvisibleImages() throws {
        let image = try bitmap(width: 32, height: 48, visibleRect: CGRect(x: 6, y: 11, width: 16, height: 22))
        let cropped = try StatusIconImport.normalizedImage(from: pngData(image))
        let result = try decode(cropped)
        XCTAssertEqual(result.width, 16)
        XCTAssertEqual(result.height, 22)
        XCTAssertLessThan(cropped.count, AppearanceSettings.storedImageLimit)
        XCTAssertThrowsError(try StatusIconImport.normalizedImage(from: Data([1, 2, 3])))
        let invisible = try bitmap(width: 32, height: 32, visibleRect: .zero)
        XCTAssertThrowsError(try StatusIconImport.normalizedImage(from: pngData(invisible)))
    }

    func testJPEGImportPreservesAspectRatioAndRespectsThePixelLimit() throws {
        let image = try bitmap(width: 640, height: 320, visibleRect: CGRect(x: 0, y: 0, width: 640, height: 320))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let result = try decode(StatusIconImport.normalizedImage(from: data as Data))
        XCTAssertEqual(result.width, 128)
        XCTAssertEqual(result.height, 64)
    }

    @MainActor
    func testRendererKeepsEveryStyleVisibleAndStatusItemWidthStable() throws {
        let pixels = try bitmap(width: 32, height: 32, visibleRect: CGRect(x: 0, y: 0, width: 32, height: 32))
        let imageData = try pngData(pixels)
        for style in MenuBarIconStyle.allCases {
            let settings = AppearanceSettings(iconStyle: style, labelText: "T‑MenuBar", imageData: imageData)
            let width = StatusIconRenderer.width(for: settings, minimum: 24)
            if style != .text && style != .image {
                XCTAssertNotNil(NSImage(systemSymbolName: style.pickerSymbol, accessibilityDescription: nil))
                if let alternate = style.collapsedSymbol {
                    XCTAssertNotNil(NSImage(systemSymbolName: alternate, accessibilityDescription: nil))
                }
            }
            for state in StatusIconState.allCases {
                let image = StatusIconRenderer.image(for: settings, state: state)
                XCTAssertGreaterThan(image.size.width, 0)
                XCTAssertGreaterThan(image.size.height, 0)
                XCTAssertLessThanOrEqual(image.size.width + 12, width)
            }
        }
        let unmarked = AppearanceSettings(iconStyle: .image, imageData: imageData, showsCollapsedState: false)
        let marked = AppearanceSettings(iconStyle: .image, imageData: imageData, usesTemplateImage: true)
        XCTAssertFalse(StatusIconRenderer.image(for: unmarked, state: .expanded).isTemplate)
        XCTAssertTrue(StatusIconRenderer.image(for: marked, state: .expanded).isTemplate)
        XCTAssertEqual(StatusIconRenderer.image(for: unmarked, state: .collapsed).size,
                       StatusIconRenderer.image(for: unmarked, state: .expanded).size)
        XCTAssertGreaterThan(StatusIconRenderer.image(for: marked, state: .collapsed).size.width,
                             StatusIconRenderer.image(for: marked, state: .expanded).size.width)
        XCTAssertNil(QuickPanelTheme.system.appearance)
        XCTAssertEqual(QuickPanelTheme.light.appearance?.name, .aqua)
        XCTAssertEqual(QuickPanelTheme.dark.appearance?.name, .darkAqua)
    }

    @MainActor
    private func renderedInkBounds(
        _ image: NSImage, scale: Int, columns: Range<CGFloat> = 0..<40
    ) throws -> (all: CGRect, centerRows: CGRect, inkCountsByRow: [Int]) {
        let dimension = 40 * scale
        let pointsPerPixel = 1 / CGFloat(scale)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: dimension, height: dimension, bitsPerComponent: 8, bytesPerRow: dimension * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        image.draw(in: CGRect(x: 20 - image.size.width / 2, y: 20 - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var bounds = CGRect.null
        var centerRows = CGRect.null
        var inkCountsByRow = [Int](repeating: 0, count: dimension)
        for y in 0..<dimension {
            for x in 0..<dimension where pixels[(y * dimension + x) * 4 + 3] > 127 {
                let rect = CGRect(x: CGFloat(x) * pointsPerPixel, y: CGFloat(y) * pointsPerPixel,
                                  width: pointsPerPixel, height: pointsPerPixel)
                guard columns.contains(rect.midX) else { continue }
                bounds = bounds.union(rect)
                inkCountsByRow[y] += 1
                if abs(rect.midY - 20) < 1 { centerRows = centerRows.union(rect) }
            }
        }
        XCTAssertFalse(bounds.isNull)
        XCTAssertFalse(centerRows.isNull)
        return (bounds, centerRows, inkCountsByRow)
    }

    private func bitmap(width: Int, height: Int, visibleRect: CGRect) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.2, green: 0.3, blue: 0.9, alpha: 1)
        context.fill(visibleRect)
        return try XCTUnwrap(context.makeImage())
    }

    private func pngData(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func decode(_ data: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
}
