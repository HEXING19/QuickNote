import AppKit
import QuickNoteCore

/// Transient controls live in document coordinates. Nothing here modifies the
/// text storage, undo stack or selected ranges.
final class PaperTools {
    private unowned let view: PaperView
    private var blocks: [PaperText.Block] = []
    private var links: [NSRange] = []
    private var block: NSRange?
    private var stripe = NSRect.zero
    private var hoveredLink: NSRange?
    private var dismiss: Timer?
    private var copyBar: PaperSurface?
    private var linkBar: PaperSurface?
    private var hits: [NSRange] = []
    private var current = 0
    private var query = ""
    private var archive = false
    var countChanged: ((Int, Int) -> Void)?
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var pasteboard: NSPasteboard = .general

    init(_ view: PaperView) { self.view = view }

    func refresh(dividers: [NSRange]) {
        links = PaperText.links(in: view.string)
        for link in links { tint(link, active: false) }
        if view.window is NotePanel {
            blocks = PaperText.blocks(in: view.string, dividers: dividers, completed: IndexSet(view.savedCrossedItems))
        }
        if !query.isEmpty { search(query, archive: archive, reveal: false) }
    }

    func search(_ text: String, archive: Bool = false, reveal: Bool = true) {
        self.archive = archive
        query = text
        hits = PaperText.matches(query, in: view.string)
        current = 0
        if archive, let manager = view.layoutManager {
            for hit in hits { manager.addTemporaryAttribute(.foregroundColor, value: ink, forCharacterRange: hit) }
        }
        countChanged?(current, hits.count)
        view.needsDisplay = true
        if reveal { revealHit() }
    }

    func step(_ direction: Int) {
        guard !hits.isEmpty else { return }
        current = (current + direction + hits.count) % hits.count
        countChanged?(current, hits.count)
        view.needsDisplay = true
        revealHit()
    }

    private func revealHit() {
        guard !hits.isEmpty, let manager = view.layoutManager, let container = view.textContainer,
              let scroll = view.enclosingScrollView else { return }
        manager.ensureLayout(for: container)
        let row = line(at: hits[current].location)
        let visible = view.visibleRect
        guard row.minY < visible.minY || row.maxY > visible.maxY else { return }
        let y = max(0, min(view.bounds.height-visible.height, row.minY-visible.height*0.35))
        let destination = NSPoint(x: 0, y: y)
        // A hidden window has no display updates to advance an animator.
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || view.window?.isKeyWindow != true {
            scroll.contentView.scroll(to: destination)
            scroll.reflectScrolledClipView(scroll.contentView)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                scroll.contentView.animator().setBoundsOrigin(destination)
            }
        }
    }

    private func line(at index: Int) -> NSRect {
        guard let manager = view.layoutManager, index < (view.textStorage?.length ?? 0) else { return .zero }
        let glyph = manager.glyphIndexForCharacter(at: index)
        return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).offsetBy(dx: 0, dy: view.textContainerOrigin.y)
    }

    private func fragments(_ range: NSRange, _ draw: @escaping (NSRect, CGFloat) -> Void) {
        guard let manager = view.layoutManager, let container = view.textContainer,
              NSMaxRange(range) <= (view.textStorage?.length ?? 0) else { return }
        let origin = view.textContainerOrigin
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        manager.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, run, _ in
            let part = NSIntersectionRange(run, glyphs)
            guard part.length > 0 else { return }
            let rect = manager.boundingRect(forGlyphRange: part, in: container).offsetBy(dx: origin.x, dy: origin.y)
            draw(rect, line.minY + origin.y + manager.location(forGlyphAt: part.location).y)
        }
    }

    private func visibleCharacters(_ dirty: NSRect) -> NSRange {
        guard let manager = view.layoutManager, let container = view.textContainer else { return .init() }
        let local = dirty.offsetBy(dx: -view.textContainerOrigin.x, dy: -view.textContainerOrigin.y)
        return manager.characterRange(forGlyphRange: manager.glyphRange(forBoundingRect: local, in: container), actualGlyphRange: nil)
    }

    func drawBackground(_ dirty: NSRect) {
        guard !view.isComposing else { return }
        if !stripe.isEmpty {
            PaperIdentity.accent.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: stripe, xRadius: 1, yRadius: 1).fill()
        }
        guard !hits.isEmpty else { return }
        let visible = visibleCharacters(dirty)
        for (index, hit) in hits.enumerated() where NSIntersectionRange(hit, visible).length > 0 {
            let focused = !archive && current == index
            let fill = focused ? PaperIdentity.accent.withAlphaComponent(0.38) : PaperIdentity.match.withAlphaComponent(archive ? 0.45 : 0.35)
            fragments(hit) { rect, _ in
                let box = rect.insetBy(dx: 0, dy: max(0, (rect.height-20)/2))
                let path = NSBezierPath(roundedRect: box, xRadius: 2, yRadius: 2)
                fill.setFill(); path.fill()
                if focused { PaperIdentity.accent.withAlphaComponent(0.65).setStroke(); path.stroke() }
            }
        }
    }

    func drawLinks(_ dirty: NSRect) {
        guard !view.isComposing, !links.isEmpty else { return }
        let visible = visibleCharacters(dirty)
        for link in links where NSIntersectionRange(link, visible).length > 0 {
            PaperIdentity.accent.withAlphaComponent(link == hoveredLink ? 1 : 0.45).setFill()
            fragments(link) { rect, baseline in
                NSRect(x: rect.minX, y: baseline+3, width: rect.width, height: 1).fill()
            }
        }
    }

    func isLink(_ index: Int) -> Bool { links.contains { NSLocationInRange(index, $0) } }

    func restoreLinkColors(in line: NSRange) {
        for range in links where NSIntersectionRange(line, range).length > 0 {
            tint(range, active: range == hoveredLink)
        }
    }

    private func tint(_ range: NSRange, active: Bool) {
        let color = active ? PaperIdentity.deepAmber : NSColor(hex: 0x8C6126)
        view.layoutManager?.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range)
        if archive {
            for hit in hits where NSIntersectionRange(hit, range).length > 0 {
                view.layoutManager?.addTemporaryAttribute(.foregroundColor, value: ink, forCharacterRange: hit)
            }
        }
    }

    private func index(at point: NSPoint) -> Int? {
        guard view.visibleRect.contains(point), let manager = view.layoutManager, let container = view.textContainer else { return nil }
        let local = NSPoint(x: point.x-view.textContainerOrigin.x, y: point.y-view.textContainerOrigin.y)
        let glyph = manager.glyphIndex(for: local, in: container)
        guard glyph < manager.numberOfGlyphs else { return nil }
        return manager.characterIndexForGlyph(at: glyph)
    }

    private func link(at point: NSPoint) -> (NSRange, NSRect)? {
        guard !links.isEmpty, let i = index(at: point), let range = links.first(where: { NSLocationInRange(i, $0) }) else { return nil }
        var hit: NSRect?
        fragments(range) { rect, _ in if rect.contains(point) { hit = rect } }
        return hit.map { (range, $0) }
    }

    private func open(_ text: String) {
        guard let url = URL(string: text), ["http","https"].contains(url.scheme), url.host != nil else { return }
        openURL(url)
    }

    func openLink(with event: NSEvent) -> Bool {
        guard !view.isComposing, view.nameEditor == nil, !event.modifierFlags.intersection([.command, .control]).isEmpty,
              let (range, _) = link(at: view.convert(event.locationInWindow, from: nil)) else { return false }
        open((view.string as NSString).substring(with: range))
        return true
    }

    func overControl(_ point: NSPoint) -> Bool {
        copyBar?.frame.contains(point) == true || linkBar?.frame.contains(point) == true
    }

    func clearHover() {
        hideBlock()
        hideLink()
    }

    func hover(_ point: NSPoint?) {
        guard !view.isComposing, view.nameEditor == nil else { clearHover(); return }
        let point = point.flatMap { view.visibleRect.contains($0) ? $0 : nil }
        if let point, linkBar?.frame.contains(point) == true {
            dismiss?.invalidate(); dismiss = nil
            NSCursor.pointingHand.set()
            return
        }
        if let point, copyBar?.frame.contains(point) == true {
            NSCursor.pointingHand.set()
        } else if let point, !blocks.isEmpty, let i = index(at: point),
                  let target = blocks.first(where: { NSLocationInRange(i, $0.range) }) {
            showBlock(target, at: point)
        } else { hideBlock() }

        if let point, copyBar?.frame.contains(point) != true, let (range, rect) = link(at: point) {
            dismiss?.invalidate(); dismiss = nil
            showLink(range, at: rect)
        } else if hoveredLink != nil, dismiss == nil {
            let timer = Timer(timeInterval: 0.15, repeats: false) { [weak self] _ in self?.hideLink() }
            dismiss = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func hideLink() {
        dismiss?.invalidate(); dismiss = nil
        if let range = hoveredLink, NSMaxRange(range) <= (view.textStorage?.length ?? 0) {
            tint(range, active: false)
            view.needsDisplay = true
        }
        hoveredLink = nil
        linkBar?.removeFromSuperview(); linkBar = nil
    }

    private func hideBlock() {
        guard block != nil else { return }
        copyBar?.removeFromSuperview(); copyBar = nil
        block = nil; stripe = .zero; view.needsDisplay = true
    }

    private func capsule(width: CGFloat, dark: Bool) -> PaperSurface {
        let bar = PaperSurface(.clear, frame: .init(x: 0, y: 0, width: width, height: 23), radius: 6)
        bar.layer?.masksToBounds = false
        let shadow = NSShadow()
        shadow.shadowBlurRadius = dark ? 10 : 5
        shadow.shadowOffset = .init(width: 0, height: dark ? -3 : -1)
        shadow.shadowColor = NSColor(hex: dark ? 0x18140E : 0x282016).withAlphaComponent(dark ? 0.22 : 0.09)
        bar.shadow = shadow
        if dark {
            bar.layer?.backgroundColor = ink.withAlphaComponent(0.94).cgColor
        } else {
            let blur = NSVisualEffectView(frame: bar.bounds)
            blur.material = .underWindowBackground; blur.blendingMode = .withinWindow
            blur.state = .active; blur.wantsLayer = true
            blur.layer?.cornerRadius = 6; blur.layer?.masksToBounds = true
            bar.addSubview(blur)
            let face = PaperSurface(NSColor(hex: 0xF7F3EB).withAlphaComponent(0.94), frame: bar.bounds, radius: 6)
            face.layer?.borderWidth = 1; face.layer?.borderColor = NSColor(hex: 0xE2D9C9).cgColor
            bar.addSubview(face)
        }
        if !dark, let linkBar {
            view.addSubview(bar, positioned: .below, relativeTo: linkBar)
        } else { view.addSubview(bar) }
        return bar
    }

    private func action(_ title: String, icon: String? = nil, in bar: PaperSurface, x: CGFloat, width: CGFloat,
                        text: @escaping (PaperView) -> String, dark: Bool = false, opens: Bool = false) {
        let button = PaperButton(title, icon: icon, style: .quiet) {}
        button.refusesFirstResponder = true
        button.frame = .init(x: x, y: 1, width: width, height: 21)
        button.font = .systemFont(ofSize: 10.5); button.iconSize = 10; button.radius = 5
        let amber = NSColor(hex: 0xE6C08A)
        let secondary = x > 1
        button.contentTintColor = dark ? chrome : NSColor(hex: secondary ? 0x8C6126 : 0x6E665B)
        button.hoverTint = dark ? .white : secondary ? NSColor(hex: 0x6E4713) : ink
        button.hoverFill = dark ? NSColor.white.withAlphaComponent(0.1) :
            secondary ? PaperIdentity.accent.withAlphaComponent(0.1) : NSColor.black.withAlphaComponent(0.04)
        if opens { button.iconTint = amber }
        if secondary {
            bar.addSubview(PaperSurface(dark ? NSColor.white.withAlphaComponent(0.15) : NSColor(hex: 0xDFD6C7),
                                        frame: .init(x: x-1, y: 5.5, width: 1, height: 12)))
        }
        let color = button.contentTintColor, hover = button.hoverTint, image = button.image
        var reset: Timer?
        button.invoke = { [weak self, weak button] in
            guard let self, let button else { return }
            guard button.window != nil else { return }
            let value = text(self.view)
            if opens { self.open(value); return }
            self.pasteboard.clearContents()
            guard self.pasteboard.setString(value, forType: .string) else { return }
            reset?.invalidate()
            button.title = "已复制"; button.image = dark ? nil : symbol("checkmark")
            button.font = .systemFont(ofSize: 10.5, weight: .medium)
            button.contentTintColor = dark ? amber : PaperIdentity.deepAmber
            button.hoverTint = button.contentTintColor; button.needsDisplay = true
            let task = Timer(timeInterval: dark ? 1.4 : 1.5, repeats: false) { [weak button] _ in
                button?.title = title; button?.image = image
                button?.font = .systemFont(ofSize: 10.5)
                button?.contentTintColor = color; button?.hoverTint = hover; button?.needsDisplay = true
            }
            reset = task
            RunLoop.main.add(task, forMode: .common)
        }
        bar.addSubview(button)
    }

    private func showBlock(_ target: PaperText.Block, at point: NSPoint) {
        let visible = view.visibleRect
        let top = line(at: target.range.location).minY
        let bottom = line(at: NSMaxRange(target.range)-1).maxY
        guard point.y >= top && point.y < bottom else { hideBlock(); return }
        let rect = NSRect(x: 7, y: top+4, width: 2, height: bottom-top-8).intersection(visible)
        if rect != stripe { stripe = rect; view.needsDisplay = true }
        if block != target.range {
            copyBar?.removeFromSuperview()
            block = target.range
            let mixed = target.hasUnfinished && view.preference(.lists)
            let bar = capsule(width: mixed ? 133 : 74, dark: false)
            action(blocks.count == 1 ? "复制全文" : "复制本段", icon: "doc.on.doc", in: bar, x: 1, width: 72,
                   text: { target.copy(from: $0.string, unfinishedOnly: false) })
            if mixed {
                action("仅未完成", in: bar, x: 74, width: 58, text: { target.copy(from: $0.string, unfinishedOnly: true) })
            }
            copyBar = bar
        }
        if let bar = copyBar {
            bar.setFrameOrigin(.init(x: visible.maxX-10-bar.frame.width, y: max(top+1, visible.minY+6)))
        }
    }

    private func showLink(_ range: NSRange, at rect: NSRect) {
        if hoveredLink != range {
            hideLink()
            hoveredLink = range; tint(range, active: true); view.needsDisplay = true
            let text = (view.string as NSString).substring(with: range)
            let bar = capsule(width: 119, dark: true)
            action("打开链接", icon: "arrow.up.right.square", in: bar, x: 1, width: 70, text: { _ in text }, dark: true, opens: true)
            action("复制", in: bar, x: 72, width: 46, text: { _ in text }, dark: true)
            linkBar = bar
        }
        let visible = view.visibleRect
        let y = rect.minY-visible.minY < 30 ? rect.maxY+4 : rect.minY-27
        linkBar?.setFrameOrigin(.init(x: min(rect.minX, visible.maxX-125), y: y))
    }
}
