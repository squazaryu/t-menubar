import AppKit
import MenuBarCore

enum StatusIconState: CaseIterable {
    case expanded, collapsed, busy, attention
}

@MainActor
enum StatusIconRenderer {
    static func image(for settings: AppearanceSettings, state: StatusIconState) -> NSImage {
        let height = CGFloat(settings.iconSize.points)
        if state == .busy {
            return symbol("hourglass", size: height - 1)
        }
        if state == .attention {
            return symbol("exclamationmark.circle", size: height)
        }

        let collapsed = state == .collapsed && settings.showsCollapsedState
        switch settings.iconStyle {
        case .brand:
            return brandMark(size: height, pointsLeft: collapsed)
        case .text:
            return renderText(settings.menuBarText, size: height, marked: collapsed)
        case .image:
            if let data = settings.imageData, let image = NSImage(data: data) {
                let fitted = fit(image.size, in: CGSize(width: height * 2, height: height))
                if fitted.width > 0, fitted.height > 0 {
                    return compose(size: fitted, marked: collapsed, isTemplate: settings.usesTemplateImage) {
                        image.draw(in: $0)
                    }
                }
            }
            return preset(.lines, size: height, collapsed: collapsed)
        default:
            return preset(settings.iconStyle, size: height, collapsed: collapsed)
        }
    }

    private static func brandMark(size: CGFloat, pointsLeft: Bool) -> NSImage {
        let glyphWidth = size * 1.55
        let canvas = NSSize(width: ceil(glyphWidth + 2), height: ceil(size))
        let image = NSImage(size: canvas, flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            BrandMark.draw(in: context, center: CGPoint(x: bounds.midX, y: bounds.midY),
                           width: glyphWidth, pointsLeft: pointsLeft, palette: .menuBar)
            return true
        }
        image.isTemplate = true
        return image
    }

    static func width(for settings: AppearanceSettings, minimum: CGFloat) -> CGFloat {
        let widest = StatusIconState.allCases.map { image(for: settings, state: $0).size.width }.max() ?? 0
        return max(minimum, ceil(widest + 12))
    }

    private static func preset(_ style: MenuBarIconStyle, size: CGFloat, collapsed: Bool) -> NSImage {
        if style == .chevrons {
            return chevron(size: size, pointsLeft: collapsed)
        }
        if collapsed, let alternate = style.collapsedSymbol {
            return symbol(alternate, size: size)
        }
        let base = symbol(style.pickerSymbol, size: size)
        guard collapsed else { return base }
        return compose(size: base.size, marked: true, isTemplate: true) { base.draw(in: $0) }
    }

    private static func chevron(size: CGFloat, pointsLeft: Bool) -> NSImage {
        let canvas = NSSize(width: ceil(size * 0.6), height: ceil(size))
        let image = NSImage(size: canvas, flipped: false) { bounds in
            // Draw around the image center without the baseline or padding of a symbol.
            let tipX = bounds.midX + size * (pointsLeft ? -0.19 : 0.19)
            let endX = 2 * bounds.midX - tipX
            let halfHeight = size * 0.37
            let path = NSBezierPath()
            path.move(to: NSPoint(x: endX, y: bounds.midY + halfHeight))
            path.line(to: NSPoint(x: tipX, y: bounds.midY))
            path.line(to: NSPoint(x: endX, y: bounds.midY - halfHeight))
            path.lineWidth = size * 0.11
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func renderText(_ title: String, size: CGFloat, marked: Bool) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuBarFont(ofSize: max(11, size - 2)),
            .foregroundColor: NSColor.black
        ]
        let text = NSAttributedString(string: title, attributes: attributes)
        let measured = text.size()
        guard measured.width > 0, measured.height > 0 else {
            return symbol("line.3.horizontal.decrease", size: size)
        }
        let displayed = fit(measured, in: NSSize(width: min(measured.width, 88), height: min(measured.height, 23)))
        return compose(size: displayed, marked: marked, isTemplate: true) { rect in
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: rect.minX, yBy: rect.minY)
            transform.scaleX(by: rect.width / measured.width, yBy: rect.height / measured.height)
            transform.concat()
            text.draw(at: .zero)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func symbol(_ name: String, size: CGFloat) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
            ?? NSImage(size: NSSize(width: size, height: size))
        image.isTemplate = true
        return image
    }

    private static func fit(_ original: NSSize, in limit: NSSize) -> NSSize {
        guard original.width > 0, original.height > 0 else { return .zero }
        let scale = min(limit.width / original.width, limit.height / original.height)
        return NSSize(width: original.width * scale, height: original.height * scale)
    }

    private static func compose(
        size: NSSize, marked: Bool, isTemplate: Bool, draw: @escaping (CGRect) -> Void
    ) -> NSImage {
        let markerWidth: CGFloat = marked ? 7 : 0
        let canvas = NSSize(width: ceil(size.width + markerWidth), height: ceil(size.height))
        let image = NSImage(size: canvas, flipped: false) { bounds in
            draw(NSRect(x: 0, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
            if marked {
                (isTemplate ? NSColor.black : NSColor.systemOrange).setFill()
                NSBezierPath(ovalIn: NSRect(x: size.width + 3, y: bounds.midY - 2, width: 4, height: 4)).fill()
            }
            return true
        }
        image.isTemplate = isTemplate
        return image
    }
}

extension QuickPanelTheme {
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
