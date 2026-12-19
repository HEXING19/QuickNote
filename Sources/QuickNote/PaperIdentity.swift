import AppKit

/// Shared vector master for the edge tab, menu bar, editor and packaged app icon.
enum PaperIdentity {
    static let paper = NSColor(hex: 0xFAF7F1)
    static let canvas = NSColor(hex: 0xF8F5EE)
    static let sidebar = NSColor(hex: 0xEFECE4)
    static let selected = NSColor(hex: 0xE3DACB)
    static let card = NSColor(hex: 0xFCFBF8)
    static let muted = NSColor(hex: 0x867F75)
    static let quiet = NSColor(hex: 0x948D82)
    static let rule = NSColor(hex: 0xEAE5DC)
    static let ink = NSColor(hex: 0x2C2A27)
    static let accent = NSColor(hex: 0xC48838)
    static let deepAmber = NSColor(hex: 0xA66B20)
    static let match = NSColor(hex: 0xE9C46A)
    static let border = NSColor(hex: 0x483E30).withAlphaComponent(0.09)

    static func drawMark(in rect: NSRect, monochrome: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scaleX(by: rect.width / 32, yBy: rect.height / 32)
        transform.concat()
        let outline = NSBezierPath()
        outline.move(to: NSPoint(x: 18, y: 3))
        outline.line(to: NSPoint(x: 10, y: 3))
        outline.curve(to: NSPoint(x: 3, y: 10), controlPoint1: NSPoint(x: 5, y: 3), controlPoint2: NSPoint(x: 3, y: 5))
        outline.line(to: NSPoint(x: 3, y: 22))
        outline.curve(to: NSPoint(x: 10, y: 29), controlPoint1: NSPoint(x: 3, y: 27), controlPoint2: NSPoint(x: 5, y: 29))
        outline.line(to: NSPoint(x: 22, y: 29))
        outline.curve(to: NSPoint(x: 29, y: 22), controlPoint1: NSPoint(x: 27, y: 29), controlPoint2: NSPoint(x: 29, y: 27))
        outline.line(to: NSPoint(x: 29, y: 14))
        outline.lineWidth = 2.6; outline.lineCapStyle = .round; outline.lineJoinStyle = .round
        (monochrome ? NSColor.black : ink).setStroke(); outline.stroke()
        let stroke = NSBezierPath()
        stroke.move(to: NSPoint(x: 10, y: 14))
        stroke.curve(to: NSPoint(x: 21, y: 21), controlPoint1: NSPoint(x: 14, y: 15), controlPoint2: NSPoint(x: 18, y: 17))
        stroke.lineWidth = 2.8; stroke.lineCapStyle = .round; stroke.stroke()
        let fold = NSBezierPath()
        fold.move(to: NSPoint(x: 20, y: 2))
        fold.line(to: NSPoint(x: 20, y: 9))
        fold.curve(to: NSPoint(x: 24, y: 13), controlPoint1: NSPoint(x: 20, y: 12), controlPoint2: NSPoint(x: 21, y: 13))
        fold.line(to: NSPoint(x: 31, y: 13)); fold.close()
        (monochrome ? NSColor.black : accent).setFill(); fold.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    static func image(size: CGFloat, template: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            drawMark(in: rect, monochrome: template)
            return true
        }
        image.isTemplate = template
        image.accessibilityDescription = "QuickNote折角纸条"
        return image
    }
}

extension NSColor {
    convenience init(hex: UInt32) { self.init(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1) }
}
