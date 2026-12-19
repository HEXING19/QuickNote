import AppKit
import QuickNoteCore

class CottonTextView: FontSizingTextView, NSLayoutManagerDelegate {
    let dividers = PaperDividers()

    func loadPaperText(_ text: String) {
        stopInk()
        layoutManager?.delegate = self
        defaultParagraphStyle = PaperDividers.body
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: bodyFontSize), .foregroundColor: ink, .paragraphStyle: PaperDividers.body
        ]
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        typingAttributes = attributes
    }

    // TextKit places extra minimum-line-height space above the glyphs. Distribute
    // it on both sides so the baseline, native hit area and caret share a center.
    func layoutManager(_ manager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard rect.pointee.height == PaperDividers.height, glyphRange.length > 0, let storage = manager.textStorage else { return false }
        let characters = manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        var offset: CGFloat = 0
        storage.enumerateAttribute(.font, in: characters) { value, _, _ in
            guard let font = value as? NSFont else { return }
            offset = max(offset, (font.ascender + font.descender)/2)
        }
        baselineOffset.pointee = (rect.pointee.height/2 + offset).rounded()
        return true
    }

    func insertDivider() {
        guard isEditable, !isComposing else { return }
        window?.makeFirstResponder(self)
        let selection = selectedRange()
        let start = (string as NSString).lineRange(for: NSRange(location: selection.location, length: 0)).location
        breakUndoCoalescing()
        insertText(selection.location == start ? "---\n" : "\n---\n", replacementRange: selection)
        breakUndoCoalescing()
        undoManager?.setActionName("插入分割线")
        scrollRangeToVisible(selectedRange())
    }

    override var bodyFontSize: CGFloat { 15 }
    var preference: (PaperPreference) -> Bool = { _ in false }
    private struct Mark {
        let range: NSRange
        let start: TimeInterval
    }
    private var marks: [Mark] = []
    private var inkTimer: Timer?
    let lists = PaperLists()
    var onMarkerClick: (() -> Void)?
    private var composing = false
    var isComposing: Bool { composing || hasMarkedText() }
    private static let fibers: NSColor = {
        let tile = NSImage(size: .init(width: 64, height: 64), flipped: false) { _ in
            var seed: UInt32 = 4823
            func random() -> CGFloat {
                seed = seed &* 1664525 &+ 1013904223
                return CGFloat(seed % 4096)/4096
            }
            for _ in 0..<160 {
                let r = NSRect(x: random()*64, y: random()*64, width: 0.4+random()*2.2, height: 0.4)
                NSColor(hex: 0x635441).withAlphaComponent(0.03).setFill(); r.fill()
            }
            return true
        }
        return NSColor(patternImage: tile)
    }()
    private var motion: Bool { preference(.inkMotion) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard drawsBackground else { return }
        Self.fibers.setFill(); rect.fill()
        lists.drawHighlight(in: self)
        if preference(.ruled) {
            let first = textContainerOrigin.y + 25
            var y = max(first, first + floor((rect.minY-first)/28)*28)
            NSColor(hex: 0xEAE5DC).withAlphaComponent(0.65).setFill()
            while y <= rect.maxY {
                NSRect(x: 20, y: y, width: max(0, bounds.width-40), height: 0.5).fill()
                y += 28
            }
        }
    }
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        guard motion, !hasMarkedText(), !composing else {
            super.drawInsertionPoint(in: rect, color: color, turnedOn: flag); return
        }
        guard flag, isEditable, selectedRange().length == 0 else { return }
        let r = NSRect(x: rect.minX, y: rect.midY-9.5, width: 1.8, height: 19)
        let path = NSBezierPath(roundedRect: r, xRadius: 0.9, yRadius: 0.9)
        NSGradient(starting: ink, ending: PaperIdentity.accent)?.draw(in: path, angle: 90)
    }

    override func insertNewline(_ sender: Any?) {
        guard isEditable, !hasMarkedText(), !composing else { super.insertNewline(sender); return }
        let value = string as NSString
        let selection = selectedRange()
        var start = 0
        value.getLineStart(&start, end: nil, contentsEnd: nil, for: selection)
        if selection.length == 0, let divider = dividers.row(at: selection.location) {
            insertText("\n", replacementRange: NSRange(location: NSMaxRange(divider), length: 0))
            return
        }
        guard preference(.lists), selection.length == 0, let item = lists.item(at: start),
              selection.location >= item.body.location else {
            super.insertNewline(sender); return
        }
        if value.substring(with: item.body).trimmingCharacters(in: .whitespaces).isEmpty {
            insertText("", replacementRange: item.line)
        } else {
            insertText("\n" + item.nextPrefix(in: value), replacementRange: selection)
        }
    }

    override func setMarkedText(_ value: Any, selectedRange: NSRange, replacementRange: NSRange) {
        lists.updateHover(at: nil, in: self)
        composing = true
        stopInk()
        super.setMarkedText(value, selectedRange: selectedRange, replacementRange: replacementRange)
        composing = hasMarkedText()
    }
    override func unmarkText() {
        let range = markedRange()
        super.unmarkText(); composing = false
        if range.location != NSNotFound {
            didChangeText()
            recordInk(range)
        }
    }
    override func insertText(_ value: Any, replacementRange: NSRange) {
        let text = (value as? NSAttributedString)?.string ?? value as? String ?? ""
        let ns = text as NSString
        let end = selectedRange().location
        if marks.contains(where: { NSMaxRange($0.range) > end }) || selectedRange().length > 0 || replacementRange.location != NSNotFound && replacementRange.location < end { stopInk() }
        composing = false
        typingAttributes.removeValue(forKey: PaperLists.crossedMarker)
        if (typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.lineBreakMode == .byClipping {
            typingAttributes[.paragraphStyle] = PaperDividers.body
        }
        super.insertText(value, replacementRange: replacementRange)
        guard isEditable, !hasMarkedText(), !text.isEmpty, !text.contains("\n"), value is String else { return }
        let location = selectedRange().location - ns.length
        guard location >= 0 else { return }
        recordInk(.init(location: location, length: ns.length))
    }

    func hasLinkInk(at index: Int) -> Bool { false }
    private func recordInk(_ range: NSRange) {
        guard range.length > 0, NSMaxRange(range) <= (string as NSString).length, dividers.row(at: range.location) == nil else { return }
        guard motion else { return }
        var offset = range.location
        let time = ProcessInfo.processInfo.systemUptime
        for (i, c) in (string as NSString).substring(with: range).prefix(12).enumerated() {
            let length = String(c).utf16.count
            if !lists.hasCustomInk(at: offset) && !hasLinkInk(at: offset) {
                marks.append(.init(range: .init(location: offset, length: length), start: time + 0.024*Double(i)))
            }
            offset += length
        }
        guard !marks.isEmpty else { return }
        tickInk()
        if inkTimer == nil {
            let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] _ in self?.tickInk() }
            RunLoop.main.add(timer, forMode: .common); inkTimer = timer
        }
    }
    func stopInk() {
        inkTimer?.invalidate(); inkTimer = nil
        for mark in marks where NSMaxRange(mark.range) <= (textStorage?.length ?? 0) {
            layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: mark.range)
        }
        marks.removeAll()
        needsDisplay = true
    }
    private func tickInk() {
        guard motion, !hasMarkedText() else { stopInk(); return }
        let time = ProcessInfo.processInfo.systemUptime
        marks.removeAll { mark in
            guard NSMaxRange(mark.range) <= (textStorage?.length ?? 0) else { return true }
            let age = max(0, time-mark.start)
            if age >= 0.34 {
                layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: mark.range)
                return true
            }
            let fraction = 1-pow(1-min(1, age/0.31), 2)
            let color = NSColor(hex: 0x6B533B).blended(withFraction: fraction, of: ink) ?? ink
            layoutManager?.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: mark.range)
            return false
        }
        needsDisplay = true
        if marks.isEmpty { inkTimer?.invalidate(); inkTimer = nil }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        dividers.draw(in: self, dirtyRect: dirtyRect)
        guard !hasMarkedText(), let lm = layoutManager, let container = textContainer else { return }
        let origin = textContainerOrigin
        lists.draw(in: self, dirtyRect: dirtyRect)
        for mark in marks where NSMaxRange(mark.range) <= (textStorage?.length ?? 0) {
            let age = ProcessInfo.processInfo.systemUptime-mark.start
            guard (0..<0.34).contains(age) else { continue }
            let g = lm.glyphRange(forCharacterRange: mark.range, actualCharacterRange: nil)
            guard g.length > 0 else { continue }
            let r = lm.boundingRect(forGlyphRange: g, in: container).offsetBy(dx: origin.x, dy: origin.y)
            let baseline = origin.y + lm.lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil).minY + lm.location(forGlyphAt: g.location).y
            let t = age/0.34
            NSColor(hex: 0x876644).withAlphaComponent(0.38*(1-t)).setFill()
            NSBezierPath(roundedRect: .init(x: r.minX, y: baseline+1, width: r.width*min(1, t*5), height: 1.25), xRadius: 0.6, yRadius: 0.6).fill()
            if age < 0.24 {
                NSColor(hex: 0xA66B20).withAlphaComponent(0.10*(1-age/0.24)).setFill()
                NSBezierPath(ovalIn: .init(x: r.maxX-2-age*7, y: baseline+1, width: 3+age*12, height: 1+age*3)).fill()
            }
        }
    }
    var savedCrossedItems: [Int] { lists.savedLocations }
    func loadCrossedItems(_ locations: [Int]) {
        guard let storage = textStorage else { return }
        for location in locations where location >= 0 && location < storage.length {
            storage.addAttribute(PaperLists.crossedMarker, value: true, range: .init(location: location, length: 1))
        }
        refreshPaper()
    }
    func refreshPaper() {
        guard !isComposing else { return }
        guard let storage = textStorage, let lm = layoutManager else { return }
        let all = NSRange(location: 0, length: storage.length)
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        dividers.refresh(storage, manager: lm)
        lists.refresh(in: self, storage: storage, manager: lm)
        marks.removeAll { dividers.row(at: $0.range.location) != nil || lists.hasCustomInk(at: $0.range.location) || hasLinkInk(at: $0.range.location) }
        needsDisplay = true
    }
    override func didChangeText() {
        refreshPaper()
        super.didChangeText()
    }
    override func mouseDown(with event: NSEvent) {
        if isEditable, !isComposing, event.modifierFlags.intersection([.shift, .command, .control, .option]).isEmpty,
           let item = lists.hit(at: convert(event.locationInWindow, from: nil), in: self) {
            onMarkerClick?()
            toggleCrossing(at: item.marker.location)
            lists.clicked(item.marker.location)
            return
        }
        super.mouseDown(with: event)
    }
    private func toggleCrossing(at start: Int) {
        guard let storage = textStorage, start < storage.length else { return }
        let marker = NSRange(location: start, length: 1)
        let crossed = storage.attribute(PaperLists.crossedMarker, at: start, effectiveRange: nil) != nil
        breakUndoCoalescing()
        undoManager?.registerUndo(withTarget: self) { $0.toggleCrossing(at: start) }
        if crossed { storage.removeAttribute(PaperLists.crossedMarker, range: marker) }
        else { storage.addAttribute(PaperLists.crossedMarker, value: true, range: marker) }
        didChangeText()
    }
}
