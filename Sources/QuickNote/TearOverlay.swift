import AppKit

/// A frozen copy of the old sheet. Storage commits before the first animation frame.
final class TearOverlay: NSView {
    private let sheet: NSImage
    private var fresh: NSImage?
    private var progress: CGFloat = 0
    private var timer: Timer?
    override var isFlipped: Bool { true }

    init?(capturing scroll: NSScrollView) {
        scroll.displayIfNeeded()
        guard let bitmap = scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds) else { return nil }
        scroll.cacheDisplay(in: scroll.bounds, to: bitmap)
        sheet = NSImage(size: scroll.bounds.size)
        sheet.addRepresentation(bitmap)
        super.init(frame: scroll.frame)
    }
    required init?(coder: NSCoder) { fatalError() }
    func cancel() {
        timer?.invalidate()
        removeFromSuperview()
    }
    func start(completion: @escaping () -> Void) {
        if let root = superview, let bitmap = root.bitmapImageRepForCachingDisplay(in: frame) {
            isHidden = true
            root.cacheDisplay(in: frame, to: bitmap)
            fresh = NSImage(size: bounds.size)
            fresh?.addRepresentation(bitmap)
            isHidden = false
        }
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.progress = min(1, (ProcessInfo.processInfo.systemUptime-start)/0.62)
            self.needsDisplay = true
            if self.progress >= 1 {
                timer.invalidate(); self.removeFromSuperview(); completion()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    override func draw(_ dirtyRect: NSRect) {
        let reveal = min(1, max(0, (progress-0.62)/0.38))
        PaperIdentity.canvas.setFill(); bounds.fill()
        let rising = bounds.offsetBy(dx: 0, dy: 8*pow(1-reveal, 2))
        fresh?.draw(in: rising, from: .zero, operation: .sourceOver, fraction: 0.6+0.4*reveal, respectFlipped: true, hints: nil)
        let drop = min(1, max(0, (progress-0.30)/0.62))
        guard drop < 1 else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.translateX(by: 4*drop, yBy: bounds.height*0.78*drop*drop)
        transform.rotate(byDegrees: 5*drop); transform.concat()
        let cut = min(1, progress/0.34)*bounds.width
        let edge = NSBezierPath()
        edge.move(to: .init(x: 0, y: 2))
        var x: CGFloat = 0
        while x < cut {
            edge.line(to: .init(x: min(x+4, cut), y: 5)); edge.line(to: .init(x: min(x+8, cut), y: 2))
            x += 8
        }
        let outline = edge.copy() as! NSBezierPath
        outline.line(to: .init(x: bounds.width, y: 0)); outline.line(to: .init(x: bounds.width, y: bounds.height))
        outline.line(to: .init(x: 0, y: bounds.height)); outline.close(); outline.addClip()
        PaperIdentity.paper.withAlphaComponent(1-drop).setFill(); bounds.fill()
        sheet.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1-drop, respectFlipped: true, hints: nil)
        NSColor(hex: 0xB8AFA2).withAlphaComponent(0.8*(1-drop)).setStroke()
        edge.lineWidth = 1.25; edge.setLineDash([3, 2], count: 2, phase: 0); edge.stroke()
    }
}
