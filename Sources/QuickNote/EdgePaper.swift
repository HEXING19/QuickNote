import AppKit
import QuickNoteCore

enum AppendState {
    case success(ClipboardAppend), duplicate, error(String)

    var isSuccess: Bool { if case .success = self { return true }; return false }
    var duration: TimeInterval {
        switch self {
        case .success: return 3.4
        case .duplicate: return 2.8
        case .error: return 3.2
        }
    }
    var accent: NSColor {
        switch self {
        case .success: return PaperIdentity.accent
        case .duplicate: return NSColor(hex: 0x9C8662)
        case .error: return NSColor(hex: 0x9E4235)
        }
    }

    // Both the paper and the small receipt use this same unflipped vector icon.
    func drawBadge(in rect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width/32, y: rect.height/32)
        let color: NSColor
        let path = NSBezierPath()
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        var opacity: CGFloat = 0.14
        switch self {
        case .success:
            color = PaperIdentity.deepAmber
            path.lineWidth = 2.5
            path.move(to: .init(x: 9.5, y: 16))
            path.line(to: .init(x: 14, y: 11.5))
            path.line(to: .init(x: 22.5, y: 20))
        case .duplicate:
            color = NSColor(hex: 0x7C6A4E)
            path.lineWidth = 1.6
            path.appendRoundedRect(.init(x: 12.5, y: 9, width: 10.5, height: 10.5), xRadius: 1.6, yRadius: 1.6)
            path.move(to: .init(x: 9, y: 13))
            path.line(to: .init(x: 9, y: 21.5))
            path.curve(to: .init(x: 10.5, y: 23), controlPoint1: .init(x: 9, y: 22.5), controlPoint2: .init(x: 9.5, y: 23))
            path.line(to: .init(x: 18.5, y: 23))
        case .error:
            color = accent
            opacity = 0.11
            path.lineWidth = 1.7
            path.appendOval(in: .init(x: 7.9, y: 7.9, width: 16.2, height: 16.2))
            path.move(to: .init(x: 16, y: 19.5))
            path.line(to: .init(x: 16, y: 15.5))
            path.move(to: .init(x: 16, y: 12.5))
            path.line(to: .init(x: 16, y: 12.6))
        }
        accent.withAlphaComponent(opacity).setFill()
        NSBezierPath(ovalIn: .init(x: 0, y: 0, width: 32, height: 32)).fill()
        color.setStroke()
        path.stroke()
    }
}

enum EdgePaper {
    private static func interpolate(_ t: CGFloat, _ values: [CGFloat]) -> CGFloat {
        let step = min(1, max(0, t)) * CGFloat(values.count - 1)
        let index = min(Int(step), values.count - 2)
        let mix = (1 - cos(.pi * (step - CGFloat(index))))/2
        return values[index] + mix * (values[index+1] - values[index])
    }

    static func draw(in rect: NSRect, left: Bool, state: AppendState? = nil, time: CGFloat = 0) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let direction: CGFloat = left ? 1 : -1
        var dx: CGFloat = 0, dy: CGFloat = 0, scale: CGFloat = 1
        var fold = NSColor(hex: 0xDFD6C5)
        var outline: CGFloat = 0, strokeAlpha: CGFloat = 0, barAlpha: CGFloat = 1
        switch state {
        case .success:
            let bounce = interpolate(time/0.42, [0, 1, -0.16, 0.06, 0])
            dx = direction * 7 * bounce
            scale += 0.045 * bounce
            fold = NSColor(hex: 0xE7C88E)
        case .duplicate:
            dy = interpolate(time/0.32, [0, 2.5, -2.5, 0])
            outline = 1; strokeAlpha = 0.48; barAlpha = 0.7
        case .error:
            dx = direction * interpolate(time/0.36, [0, 4.5, -4.5, 3, -3, 2.5, 0])
            fold = NSColor(hex: 0xE4C3BD)
            outline = 1.5; strokeAlpha = 0.52
        case nil: break
        }
        context.translateBy(x: rect.midX + dx, y: rect.midY + dy)
        context.scaleBy(x: scale, y: scale)
        // Mirror the paper geometry only. A check mark must always read left to right.
        context.saveGState()
        if left { context.scaleBy(x: -1, y: 1) }
        context.translateBy(x: -rect.width/2, y: -rect.height/2)
        // Extend the rounded edge past the screen so the docked side stays square.
        let radius: CGFloat = 11.2
        let paper = NSBezierPath(roundedRect: .init(x: 0, y: 0, width: rect.width + radius, height: rect.height),
                                 xRadius: radius, yRadius: radius)
        context.clip(to: CGRect(x: -24, y: -20, width: rect.width + 24, height: rect.height + 40))
        if case .success = state, time < 0.72 {
            let t = time/0.72
            let spread = t <= 0.5 ? 16*t : 8 + 12*(t-0.5)
            let alpha = t <= 0.5 ? 0.55 - 0.82*t : 0.28*(1-t)
            PaperIdentity.accent.withAlphaComponent(alpha).setStroke()
            paper.lineWidth = 2*spread + 1
            paper.stroke()
        }
        PaperIdentity.paper.setFill()
        paper.fill()
        paper.addClip()
        fold.setFill()
        NSBezierPath(roundedRect: .init(x: -2, y: -2, width: 11.8, height: 11.8), xRadius: 2, yRadius: 2).fill()
        if let state {
            state.accent.withAlphaComponent(barAlpha).setFill()
            NSRect(x: 0, y: rect.height - 1.5, width: rect.width, height: 1.5).fill()
            if outline > 0 {
                state.accent.withAlphaComponent(strokeAlpha).setStroke()
                paper.lineWidth = 2*outline
                paper.stroke()
            }
        }
        context.restoreGState()
        let remaining = (state?.duration ?? 0) - time
        let progress = min(1, max(0, min(time, remaining)/0.26))
        if progress < 0.5 {
            context.saveGState()
            context.setAlpha(1 - 2*progress)
            let size = 16.1 * (1 - 0.6 * progress)
            PaperIdentity.drawMark(in: .init(x: -size/2, y: -size/2, width: size, height: size))
            context.restoreGState()
        }
        if let state {
            let size = 18 * interpolate(progress, [0.55, 0.94, 1.08, 1])
            context.setAlpha(min(1, max(0, (progress-0.15)*2.5)))
            state.drawBadge(in: .init(x: -size/2, y: -size/2, width: size, height: size))
        }
    }
}
