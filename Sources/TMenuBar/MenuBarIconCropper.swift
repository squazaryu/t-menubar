import CoreGraphics
import Foundation

struct CapturedMenuBarIcons {
    let glyphs: [CapturedMenuBarGlyph]
    let scale: CGFloat
    let count: Int
}

struct CapturedMenuBarGlyph {
    let image: CGImage
    let darkInk: Bool
}

/// Assigns pixels only when the same display, bundle and complete set of slots
/// were observed on both sides of the frame capture.
enum MenuBarIconCropper {
    static func capture(_ image: CGImage, region: MenuBarCaptureRegion, displayBounds: CGRect,
                        before: [NativeStatusItem], after: [NativeStatusItem]) -> [String: CapturedMenuBarIcons] {
        guard region.matches(image),
              abs(displayBounds.width - region.sourceRect.width) <= 1,
              displayBounds.height >= region.sourceRect.height,
              displayBounds.minX.isFinite, displayBounds.minY.isFinite else { return [:] }
        let global = region.sourceRect.offsetBy(dx: displayBounds.minX, dy: displayBounds.minY)
        let first = placements(before, inside: global)
        let last = placements(after, inside: global)
        var result: [String: CapturedMenuBarIcons] = [:]
        for id in first.keys.sorted().prefix(128) {
            guard let bounds = first[id], bounds == last[id] else { continue }
            let glyphs = bounds.prefix(3).compactMap { rect -> CapturedMenuBarGlyph? in
                let left = ceil((rect.minX - global.minX) * region.scale)
                let top = ceil((rect.minY - global.minY) * region.scale)
                let right = floor((rect.maxX - global.minX) * region.scale)
                let bottom = floor((rect.maxY - global.minY) * region.scale)
                let pixels = CGRect(x: left, y: top, width: right - left, height: bottom - top)
                guard pixels.width >= 4, pixels.height >= 4, pixels.width <= 384,
                      let crop = image.cropping(to: pixels) else { return nil }
                return transparentGlyph(from: crop)
            }
            if !glyphs.isEmpty {
                result[id] = CapturedMenuBarIcons(glyphs: glyphs, scale: region.scale, count: bounds.count)
            }
        }
        return result
    }

    private static func placements(_ items: [NativeStatusItem], inside strip: CGRect) -> [String: [CGRect]] {
        let intersecting = items.filter {
            !$0.bounds.isNull && !$0.bounds.isInfinite && !$0.bounds.isEmpty && $0.bounds.intersects(strip)
        }
        var mapped: [String: [CGRect]] = [:]
        for (index, item) in intersecting.enumerated() {
            guard !item.bundleID.isEmpty, strip.contains(item.bounds),
                  !intersecting.enumerated().contains(where: { other, comparison in
                      let overlap = item.bounds.intersection(comparison.bounds)
                      return index != other && !overlap.isNull && !overlap.isEmpty
                  }) else { continue }
            mapped[item.bundleID, default: []].append(item.bounds)
        }
        for key in mapped.keys {
            mapped[key]?.sort { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        }
        return mapped
    }

    static func transparentGlyph(from image: CGImage) -> CapturedMenuBarGlyph? {
        let rgba = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: rgba),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var left = image.width, top = image.height, right = -1, bottom = -1
        var ink = 0, transparent = 0, alphaSum = 0, luma = 0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let i = y * context.bytesPerRow + x * 4
                let alpha = Int(bytes[i + 3])
                if alpha <= 3 { transparent += 1 }
                guard alpha > 18 else { continue }
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                ink += 1
                alphaSum += alpha
                luma += 54 * Int(bytes[i]) + 183 * Int(bytes[i + 1]) + 19 * Int(bytes[i + 2])
            }
        }
        // A wallpaper patch fills the whole slot. An adjacent pill or clipped
        // glyph tends to meet a slot edge. Neither belongs on an icon tile.
        guard ink >= 6, right >= left + 1, bottom >= top + 1,
              transparent * 5 >= image.width * image.height,
              left > 0, top > 0, right < image.width - 1, bottom < image.height - 1,
              let isolated = context.makeImage() else { return nil }
        let rect = CGRect(x: left - 1, y: top - 1, width: right - left + 3, height: bottom - top + 3)
        guard let trimmed = isolated.cropping(to: rect),
              let output = CGContext(data: nil, width: trimmed.width, height: trimmed.height,
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: rgba) else { return nil }
        // Copy the result into its own surface. A crop can retain its source image.
        output.draw(trimmed, in: CGRect(x: 0, y: 0, width: trimmed.width, height: trimmed.height))
        guard let glyph = output.makeImage() else { return nil }
        return CapturedMenuBarGlyph(image: glyph, darkInk: luma < 128 * alphaSum)
    }
}
