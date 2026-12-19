import AppKit

enum PaperPreference: String {
    case clipboardAppend, sound, dockLeft, collapseOnBlur, inkMotion, ruled, archiveOnTear, lists, mediumImages
    static let initial: [String: Any] = [
        clipboardAppend.rawValue: true, sound.rawValue: false,
        collapseOnBlur.rawValue: true, inkMotion.rawValue: true,
        archiveOnTear.rawValue: true, lists.rawValue: true, mediumImages.rawValue: true, "shortcut": 2
    ]
}

class PaperSurface: NSView {
    override var isFlipped: Bool { true }
    init(_ color: NSColor, frame: NSRect = .zero, radius: CGFloat = 0) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = color.cgColor
        layer?.cornerRadius = radius
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func cardBorder() {
        layer?.borderColor = PaperIdentity.border.cgColor
        layer?.borderWidth = 1
    }
}

func paperWindow(_ title: String, width: CGFloat, height: CGFloat) -> NSWindow {
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: width, height: height),
                          styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.title = title
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.backgroundColor = .clear
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = PaperSurface(PaperIdentity.canvas, radius: 13)
    window.center()
    return window
}

@discardableResult func paperLabel(_ text: String, _ frame: NSRect, in host: NSView, size: CGFloat = 12,
                                   color: NSColor = ink, weight: NSFont.Weight = .regular, mono: Bool = false) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = mono ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.lineBreakMode = .byTruncatingTail
    label.frame = frame
    host.addSubview(label)
    return label
}

final class PaperButton: NSButton {
    enum Style { case secondary, primary, icon, quiet, divider, toggle }
    var style: Style
    var invoke: () -> Void
    var hoverTint: NSColor?
    var hoverFill: NSColor?
    var restingFill: NSColor = .clear
    var iconTint: NSColor?
    var iconSize: CGFloat = 15
    var radius: CGFloat = 7
    var underlined = false
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        super.mouseDown(with: event)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        refusesFirstResponder || super.acceptsFirstMouse(for: event)
    }
    private var hover = false
    private var tracking: NSTrackingArea?
    init(_ title: String, icon: String? = nil, style: Style = .secondary, action: @escaping () -> Void) {
        self.style = style
        self.invoke = action
        super.init(frame: .zero)
        self.title = title
        if let icon { image = symbol(icon)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) }
        target = self
        self.action = #selector(press)
        isBordered = false
        font = style == .divider ? .systemFont(ofSize: 11.5) : .systemFont(ofSize: 12.5, weight: .medium)
        setAccessibilityLabel(title)
        if style == .toggle { setAccessibilityRole(.checkBox) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize {
        guard style == .divider else { return super.intrinsicContentSize }
        let label = (title as NSString).size(withAttributes: [.font: font!])
        return NSSize(width: label.width + 12 + 4 + 2*6, height: label.height + 2*2)
    }
    @objc private func press() { invoke() }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self)
        addTrackingArea(tracking!)
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        let active = isEnabled && (hover || isHighlighted)
        if style == .toggle {
            let on = state == .on
            (on ? PaperIdentity.accent : NSColor(hex: 0xD6CFC2)).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: .init(x: on ? 18 : 2, y: 2, width: 18, height: 18)).fill()
            return
        }
        let bg: NSColor
        switch style {
        case .primary: bg = active ? NSColor(hex: 0xB2792D) : PaperIdentity.accent
        case .secondary: bg = active ? NSColor(hex: 0xE7E2D7) : PaperIdentity.sidebar
        default: bg = active ? (hoverFill ?? NSColor.black.withAlphaComponent(0.045)) : restingFill
        }
        if style == .divider {
            bg.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
            let color = active ? ink : (isEnabled ? muted : PaperIdentity.quiet)
            color.setStroke()
            let stroke = NSBezierPath()
            stroke.lineWidth = 1.9
            stroke.move(to: .init(x: 8, y: bounds.midY))
            stroke.line(to: .init(x: 16, y: bounds.midY))
            stroke.stroke()
            (title as NSString).draw(at: .init(x: 6+12+4, y: 2), withAttributes: [.font: font!, .foregroundColor: color])
            return
        }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius)
        bg.setFill(); path.fill()
        if style == .secondary {
            NSColor(hex: 0x483E30).withAlphaComponent(0.16).setStroke()
            path.lineWidth = 0.5; path.stroke()
        }
        let color = isEnabled ? ((active ? hoverTint : nil) ?? contentTintColor ?? (style == .primary ? .white : ink)) : PaperIdentity.quiet
        var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color, .font: font!]
        if underlined { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        let caption = style == .icon ? "" : title
        let size = (caption as NSString).size(withAttributes: attrs)
        let iconWidth: CGFloat = image == nil ? 0 : (caption.isEmpty ? iconSize : iconSize+4)
        let x = (bounds.width - size.width - iconWidth) / 2
        if let image {
            NSGraphicsContext.saveGraphicsState()
            let rect = NSRect(x: x, y: bounds.midY - iconSize/2, width: iconSize, height: iconSize)
            let tint = iconTint ?? color
            let tinted = NSImage(size: rect.size, flipped: isFlipped) { r in
                image.draw(in: r)
                tint.setFill(); r.fill(using: .sourceAtop)
                return true
            }
            if state == .on && style == .icon && toolTip == "取消置顶" {
                let t = NSAffineTransform()
                t.translateX(by: rect.midX, yBy: rect.midY); t.rotate(byDegrees: -45)
                t.translateX(by: -rect.midX, yBy: -rect.midY); t.concat()
            }
            tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        (caption as NSString).draw(at: .init(x: x + iconWidth, y: (bounds.height - size.height)/2), withAttributes: attrs)
    }
}

final class PaperSegment: NSControl {
    private let labels: [String]
    var second: Bool { didSet { needsDisplay = true } }
    private let changed: (Bool) -> Void
    init(_ labels: [String], second: Bool, changed: @escaping (Bool) -> Void) {
        self.labels = labels; self.second = second; self.changed = changed
        super.init(frame: .zero)
        for (i, title) in labels.enumerated() {
            let b = NSButton(title: title, target: self, action: #selector(selectItem(_:)))
            b.isTransparent = true; b.tag = i
            b.setAccessibilityLabel(title); addSubview(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func selectItem(_ sender: NSButton) { second = sender.tag == 1; changed(second) }
    override func layout() {
        super.layout()
        for (i, v) in subviews.enumerated() { v.frame = .init(x: CGFloat(i)*bounds.midX, y: 0, width: bounds.midX, height: bounds.height) }
    }
    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSColor(hex: 0xEAE5DB).setFill(); track.fill()
        NSColor(hex: 0xE0D9CC).setStroke(); track.stroke()
        for (i, title) in labels.enumerated() {
            let selected = (i == 1) == second
            let r = NSRect(x: CGFloat(i)*bounds.midX, y: 0, width: bounds.midX, height: bounds.height)
            if selected {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow(); shadow.shadowBlurRadius = 2; shadow.shadowOffset = .init(width: 0, height: -1)
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.13); shadow.set()
                PaperIdentity.card.setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: 2, dy: 3), xRadius: 5, yRadius: 5).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: selected ? ink : muted]
            let size = (title as NSString).size(withAttributes: attrs)
            (title as NSString).draw(at: .init(x: r.midX-size.width/2, y: r.midY-size.height/2), withAttributes: attrs)
        }
    }
}
