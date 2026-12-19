import AppKit
import QuickNoteCore

private final class FeedbackPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
    }
}

/// The extra area needed by the glow and shadow is always click-through.
/// Only the 244pt receipt and the existing handle participate in hit testing.
private final class FeedbackCanvas: NSView {
    let state: AppendState
    let handle: NSRect
    let left: Bool
    var time: CGFloat = 0
    var card: NSRect = .zero
    var opacity: CGFloat = 0

    init(frame: NSRect, state: AppendState, handle: NSRect, left: Bool) {
        self.state = state
        self.handle = handle.offsetBy(dx: -frame.minX, dy: -frame.minY)
        self.left = left
        super.init(frame: .init(origin: .zero, size: frame.size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = .init(width: 0, height: -12)
        shadow.shadowBlurRadius = 30
        shadow.shadowColor = NSColor(hex: 0x0C0A08).withAlphaComponent(0.42)
        shadow.set()
        NSColor(hex: 0x0C0A08).withAlphaComponent(opacity).setFill()
        NSBezierPath(roundedRect: card.insetBy(dx: 8, dy: 8), xRadius: 4, yRadius: 4).fill()
        NSGraphicsContext.restoreGraphicsState()
        EdgePaper.draw(in: handle, left: left, state: state, time: time)
    }
}

final class AppendFeedback {
    let receipt: NSPanel
    private let overlay: NSPanel
    private let canvas: FeedbackCanvas
    private let target: NSRect
    private weak var app: AppDelegate?
    private let started = ProcessInfo.processInfo.systemUptime
    private var timer: Timer?
    private let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    init(state: AppendState, app: AppDelegate) {
        self.app = app
        let left = app.enabled(.dockLeft)
        let handle = app.handle.frame
        let area = app.currentScreen.visibleFrame
        target = ReceiptLayout.frame(handle: handle, left: left, visible: area, success: state.isSuccess)
        let frame = target.insetBy(dx: -40, dy: -52).union(handle.insetBy(dx: -22, dy: -18)).intersection(area).integral
        overlay = FeedbackPanel(frame: frame)
        overlay.ignoresMouseEvents = true
        canvas = FeedbackCanvas(frame: frame, state: state, handle: handle, left: left)
        overlay.contentView = canvas
        receipt = FeedbackPanel(frame: target)
        receipt.ignoresMouseEvents = !state.isSuccess
        receipt.contentView = Self.card(state, size: target.size, app: app)
        render(time: reduced ? 1 : 0)
        bringForward()
        let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let elapsed = ProcessInfo.processInfo.systemUptime - self.started
            if elapsed >= state.duration {
                self.app?.dismissFeedback()
            } else if self.reduced {
                timer.fireDate = Date(timeIntervalSinceNow: state.duration - elapsed)
            } else {
                self.render(time: elapsed)
                // Sleep between the entrance and exit animations.
                if elapsed >= 0.72, elapsed < state.duration - 0.26 {
                    timer.fireDate = Date(timeIntervalSinceNow: state.duration - 0.26 - elapsed)
                }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func bringForward() {
        overlay.orderFrontRegardless()
        receipt.orderFrontRegardless()
    }

    func close() {
        timer?.invalidate()
        overlay.orderOut(nil)
        receipt.orderOut(nil)
    }

    func render(time: CGFloat) {
        let t = min(1, max(0, min(time, canvas.state.duration-time)/0.22))
        let offset = (canvas.left ? -1.0 : 1.0) * 10 * pow(1-t, 3)
        receipt.setFrameOrigin(.init(x: target.minX + offset, y: target.minY))
        receipt.alphaValue = t
        canvas.time = time
        canvas.opacity = t
        canvas.card = receipt.frame.offsetBy(dx: -overlay.frame.minX, dy: -overlay.frame.minY)
        canvas.needsDisplay = true
    }

    private static func card(_ state: AppendState, size: NSSize, app: AppDelegate) -> NSView {
        let title: String, detail: String, fill: NSColor, border: NSColor
        var titleColor = ink, detailColor = muted
        switch state {
        case .success(let edit):
            title = "已追加至末尾"
            detail = "“" + String(edit.text.prefix(160)).components(separatedBy: .newlines).joined(separator: " ") + "”"
            fill = PaperIdentity.paper
            border = state.accent.withAlphaComponent(0.45)
            detailColor = NSColor(hex: 0x6E665B)
        case .duplicate:
            title = "剪贴板无新内容"
            detail = "与上一条追加内容相同，已自动防重"
            fill = NSColor(hex: 0xF5F1E8)
            border = NSColor(hex: 0xD8CFC0)
        case .error(let reason):
            title = "未能追加"
            detail = reason
            fill = NSColor(hex: 0xFAF4F2)
            border = state.accent.withAlphaComponent(0.35)
            titleColor = NSColor(hex: 0x8C362B)
            detailColor = NSColor(hex: 0x8C5B53)
        }
        let card = PaperSurface(fill, frame: NSRect(origin: .zero, size: size), radius: 12)
        card.layer?.borderWidth = 1
        card.layer?.borderColor = border.cgColor
        let icon = NSImageView(frame: .init(x: 10, y: 12, width: 18, height: 18))
        icon.image = NSImage(size: icon.frame.size, flipped: false) { state.drawBadge(in: $0); return true }
        card.addSubview(icon)
        paperLabel(title, .init(x: 35, y: 10, width: 128, height: 19), in: card,
                   size: 12.5, color: titleColor, weight: .semibold)
        let preview = paperLabel(detail, .init(x: 35, y: 31, width: 201, height: 17), in: card,
                                 size: state.isSuccess ? 11.5 : 11, color: detailColor)
        preview.maximumNumberOfLines = 1
        if case .success(let edit) = state {
            paperLabel("+\(edit.text.count)字", .init(x: 150, y: 12, width: 85, height: 17), in: card,
                       size: 10.5, color: PaperIdentity.deepAmber, mono: true).alignment = .right
            card.addSubview(PaperSurface(NSColor(hex: 0xEAE2D4), frame: .init(x: 37, y: 54, width: 196, height: 1)))
            let undo = PaperButton("撤销", icon: "arrow.uturn.backward", style: .quiet) { [weak app] in
                app?.applyAppend(edit, removing: true)
            }
            undo.frame = .init(x: 30, y: 57, width: 49, height: 25)
            undo.iconSize = 10
            undo.font = .systemFont(ofSize: 11)
            undo.contentTintColor = muted
            let open = PaperButton("展开查看 ↗", style: .quiet) { [weak app] in app?.revealAppend() }
            open.frame = .init(x: 170, y: 57, width: 69, height: 25)
            open.font = .systemFont(ofSize: 11, weight: .medium)
            open.contentTintColor = PaperIdentity.deepAmber
            for button in [undo, open] {
                button.refusesFirstResponder = true
                card.addSubview(button)
            }
        }
        return card
    }
}
