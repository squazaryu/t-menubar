import CoreGraphics

public enum BrandMark {
    public enum Palette {
        case application, menuBar

        fileprivate var colors: [CGColor] {
            switch self {
            case .application:
                return [0xFFFFFF, 0xF1EEFF, 0xD5CAFF].map { (rgb: UInt32) in
                    CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                            green: CGFloat((rgb >> 8) & 255) / 255,
                            blue: CGFloat(rgb & 255) / 255, alpha: 1)
                }
            case .menuBar:
                return [CGColor](repeating: CGColor(gray: 0, alpha: 1), count: 3)
            }
        }
    }

    public static let designWidth: CGFloat = 406

    public static func draw(
        in context: CGContext, center: CGPoint, width: CGFloat, pointsLeft: Bool,
        palette: Palette, emphasizeThinStrokes: Bool = false
    ) {
        let scale = width / designWidth
        let colors = palette.colors
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: scale, y: scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(emphasizeThinStrokes ? 48 : 43)

        for (index, line) in [(CGFloat(68), CGFloat(13)), (0, -25), (-68, -69)].enumerated() {
            context.setStrokeColor(colors[index])
            context.move(to: CGPoint(x: -179, y: line.0))
            context.addLine(to: CGPoint(x: line.1, y: line.0))
            context.strokePath()
        }

        let endpoints = pointsLeft ? (CGFloat(179), CGFloat(106)) : (106, 179)
        context.setStrokeColor(colors[0])
        context.move(to: CGPoint(x: endpoints.0, y: 66))
        context.addLine(to: CGPoint(x: endpoints.1, y: -1))
        context.addLine(to: CGPoint(x: endpoints.0, y: -68))
        context.strokePath()
    }
}
