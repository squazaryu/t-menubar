import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

private func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private func gradient(
    _ context: CGContext, inside shape: CGPath, from: CGPoint, to: CGPoint, colors: [CGColor]
) {
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

private func render(edge: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: edge * 4,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let scale = CGFloat(edge) / 1024
    context.scaleBy(x: scale, y: scale)
    context.setAllowsAntialiasing(true)

    let tile = rounded(CGRect(x: 101, y: 101, width: 822, height: 822), radius: 186)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -24 * scale), blur: 42 * scale,
                      color: color(0x130E41, alpha: 0.30))
    context.setFillColor(color(0x34229F))
    context.addPath(tile)
    context.fillPath()
    context.restoreGState()
    gradient(context, inside: tile, from: CGPoint(x: 238, y: 895), to: CGPoint(x: 842, y: 111),
             colors: [color(0x8474F8), color(0x5C47D8), color(0x302375)])
    context.setStrokeColor(color(0xFFFFFF, alpha: 0.19))
    context.setLineWidth(3)
    context.addPath(rounded(CGRect(x: 103, y: 103, width: 818, height: 818), radius: 184))
    context.strokePath()

    let bar = rounded(CGRect(x: 232, y: 345, width: 560, height: 334), radius: 99)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -17 * scale), blur: 36 * scale,
                      color: color(0x160D50, alpha: 0.44))
    context.setFillColor(color(0x36247D))
    context.addPath(bar)
    context.fillPath()
    context.restoreGState()
    gradient(context, inside: bar, from: CGPoint(x: 241, y: 679), to: CGPoint(x: 762, y: 345),
             colors: [color(0x6D56C3), color(0x29215C)])
    context.setStrokeColor(color(0xF3EEFF, alpha: 0.30))
    context.setLineWidth(3)
    context.addPath(rounded(CGRect(x: 234, y: 347, width: 556, height: 330), radius: 97))
    context.strokePath()

    BrandMark.draw(in: context, center: CGPoint(x: 507, y: 513), width: BrandMark.designWidth,
                   pointsLeft: false, palette: .application, emphasizeThinStrokes: edge <= 32)
    return context.makeImage()!
}

@main
struct AppIconRenderer {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 2 else {
            fputs("Usage: render-app-icon path/to/AppIcon.iconset\n", stderr)
            exit(EXIT_FAILURE)
        }
        let output = URL(fileURLWithPath: arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let file = output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
                let png = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(png, render(edge: size * scale), nil)
                guard CGImageDestinationFinalize(png) else { throw CocoaError(.fileWriteUnknown) }
            }
        }
    }
}
