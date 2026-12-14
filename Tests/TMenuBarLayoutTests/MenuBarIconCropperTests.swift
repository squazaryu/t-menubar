import CoreGraphics
@testable import TMenuBar
import XCTest

final class MenuBarIconCropperTests: XCTestCase {
    func testCropsRetinaSlotFromOffsetDisplay() throws {
        let (region, display, image) = try fixture()
        let item = NativeStatusItem(bundleID: "app.a", bounds: CGRect(x: -91, y: 31, width: 8, height: 13))
        let icons = MenuBarIconCropper.capture(image, region: region, displayBounds: display,
                                               before: [item], after: [item])
        let captured = try XCTUnwrap(icons[item.bundleID])
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured.scale, 2)
        let crop = try XCTUnwrap(captured.glyphs.first)
        XCTAssertEqual(crop.image.width, 12)
        XCTAssertEqual(crop.image.height, 12)
        XCTAssertTrue(crop.darkInk)
    }

    func testRejectsMovedOverlappingAndOffStripSlots() throws {
        let (region, display, image) = try fixture()
        let stable = NativeStatusItem(bundleID: "app.a", bounds: CGRect(x: -91, y: 31, width: 8, height: 13))
        let moved = NativeStatusItem(bundleID: "app.a", bounds: stable.bounds.offsetBy(dx: 1, dy: 0))
        let overlap = NativeStatusItem(bundleID: "app.b", bounds: stable.bounds.insetBy(dx: -1, dy: 0))
        let cut = NativeStatusItem(bundleID: "app.c", bounds: CGRect(x: -105, y: 31, width: 7, height: 10))

        for (before, after) in [([stable], [moved]), ([stable, overlap], [stable, overlap]), ([cut], [cut])] {
            XCTAssertTrue(MenuBarIconCropper.capture(image, region: region, displayBounds: display,
                                                       before: before, after: after).isEmpty)
        }
        let wrongDisplay = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertTrue(MenuBarIconCropper.capture(image, region: region, displayBounds: wrongDisplay,
                                                   before: [stable], after: [stable]).isEmpty)
    }

    func testKeepsTouchingSlotsSeparateAndUsesPhysicalOrderForMultipleIcons() throws {
        let (region, display, image) = try fixture()
        let a = NativeStatusItem(bundleID: "app.a", bounds: CGRect(x: -91, y: 31, width: 8, height: 13))
        let b = NativeStatusItem(bundleID: "app.a", bounds: CGRect(x: -83, y: 31, width: 10, height: 13))
        let c = NativeStatusItem(bundleID: "app.b", bounds: CGRect(x: -73, y: 31, width: 12, height: 13))
        let result = MenuBarIconCropper.capture(image, region: region, displayBounds: display,
                                                before: [b, a, c], after: [c, b, a])
        XCTAssertEqual(result["app.a"]?.glyphs.map { $0.image.width }, [12, 16])
        XCTAssertEqual(result["app.b"]?.glyphs.map { $0.image.width }, [20])
        let changedCount = MenuBarIconCropper.capture(image, region: region, displayBounds: display,
                                                      before: [a, b], after: [a])
        XCTAssertTrue(changedCount.isEmpty)
    }

    func testRejectsOpaqueBackgroundEmptySlotAndClippedNeighbor() throws {
        let opaque = try layer(width: 30, height: 30) { context in
            context.setFillColor(gray: 0.85, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 30))
            context.setFillColor(gray: 0.1, alpha: 1)
            context.fill(CGRect(x: 10, y: 10, width: 10, height: 10))
        }
        let clipped = try layer(width: 30, height: 30) { context in
            context.setFillColor(gray: 0.8, alpha: 1)
            context.fillEllipse(in: CGRect(x: -8, y: 4, width: 22, height: 22))
        }
        XCTAssertNil(MenuBarIconCropper.transparentGlyph(from: opaque))
        XCTAssertNil(MenuBarIconCropper.transparentGlyph(from: clipped))
        XCTAssertNil(MenuBarIconCropper.transparentGlyph(from: try layer(width: 30, height: 30) { _ in }))
    }

    func testAcceptsACompletelyTranslucentGlyphAndKeepsItsContrast() throws {
        let source = try layer(width: 30, height: 30) { context in
            context.setFillColor(gray: 1, alpha: 0.46)
            context.fill(CGRect(x: 8, y: 9, width: 12, height: 10))
        }
        let glyph = try XCTUnwrap(MenuBarIconCropper.transparentGlyph(from: source))
        XCTAssertEqual(glyph.image.width, 14)
        XCTAssertEqual(glyph.image.height, 12)
        XCTAssertFalse(glyph.darkInk)
        XCTAssertEqual(glyph.image.alphaInfo, .premultipliedLast)
    }

    private func fixture() throws -> (MenuBarCaptureRegion, CGRect, CGImage) {
        let region = try XCTUnwrap(MenuBarCaptureRegion(displayID: 1, screen: CGRect(x: -100, y: 0, width: 100, height: 100),
                    visible: CGRect(x: -100, y: 0, width: 100, height: 76),
                    menuBarThickness: 24, safeTop: 0, scale: 2))
        let display = CGRect(x: -100, y: 30, width: 100, height: 100)
        let image = try layer(width: region.pixelWidth, height: region.pixelHeight) { context in
            context.setFillColor(gray: 0.14, alpha: 0.78)
            for (x, width) in [(20, 10), (36, 14), (56, 18)] {
                context.fill(CGRect(x: x, y: 29, width: width, height: 10))
            }
        }
        return (region, display, image)
    }

    private func layer(width: Int, height: Int, draw: (CGContext) -> Void) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(context)
        return try XCTUnwrap(context.makeImage())
    }
}
