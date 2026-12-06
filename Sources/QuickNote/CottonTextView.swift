import AppKit
import QuickNoteCore

private let crossedMarker = NSAttributedString.Key("QuickNoteCrossedMarker")

class CottonTextView: FontSizingTextView {
    override var bodyFontSize: CGFloat { 15 }
    var preference: (PaperPreference) -> Bool = { _ in false }
    private struct Mark {
        let range: NSRange
        let start: TimeInterval
    }
    private var marks: [Mark] = []
    private var inkTimer: Timer?
    private var crossedRanges: [NSRange] = []
    private var composing = false
    var isComposing: Bool { composing || hasMarkedText() }
    private static let prefix = try! NSRegularExpression(pattern: #"^([0-9]+)([、.])([ \t]*)|^([-•])([ \t]+)"#)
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

    private func prefix(in line: NSRange) -> NSTextCheckingResult? {
        let text = (string as NSString).substring(with: line)
        return Self.prefix.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
    override func insertNewline(_ sender: Any?) {
        guard isEditable, !hasMarkedText(), !composing else { super.insertNewline(sender); return }
        let value = string as NSString
        let selection = selectedRange()
        var start = 0, end = 0
        value.getLineStart(&start, end: nil, contentsEnd: &end, for: selection)
        let line = NSRange(location: start, length: end-start)
        guard preference(.lists), selection.length == 0, selection.location == end, let match = prefix(in: line) else {
            super.insertNewline(sender)
            play(.newline); return
        }
        let text = value.substring(with: line) as NSString
        if text.substring(from: match.range.length).trimmingCharacters(in: .whitespaces).isEmpty {
            insertText("", replacementRange: line)
        } else {
            var next = text.substring(with: match.range)
            if match.range(at: 1).location != NSNotFound {
                let digits = text.substring(with: match.range(at: 1))
                // Increment the decimal string, including arbitrarily long padded numbers.
                var bytes = Array(digits.utf8)
                var carry = true
                for i in bytes.indices.reversed() where carry {
                    carry = bytes[i] == 57; bytes[i] = carry ? 48 : bytes[i]+1
                }
                if carry { bytes.insert(49, at: 0) }
                next = String(decoding: bytes, as: UTF8.self) + text.substring(with: NSRange(location: digits.utf8.count, length: match.range.length-digits.utf8.count))
            }
            insertText("\n" + next, replacementRange: selection)
        }
        play(.newline)
    }

    private func play(_ kind: PaperSound.Kind) { if preference(.sound) { PaperSound.shared.play(kind) } }
    override func deleteBackward(_ sender: Any?) {
        let audible = !hasMarkedText() && (selectedRange().location > 0 || selectedRange().length > 0)
        super.deleteBackward(sender)
        if audible && isEditable { play(.erase) }
    }
    override func setMarkedText(_ value: Any, selectedRange: NSRange, replacementRange: NSRange) {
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
        typingAttributes.removeValue(forKey: crossedMarker)
        super.insertText(value, replacementRange: replacementRange)
        guard isEditable, !hasMarkedText(), !text.isEmpty, !text.contains("\n"), value is String else { return }
        let location = selectedRange().location - ns.length
        guard location >= 0 else { return }
        recordInk(.init(location: location, length: ns.length))
    }

    private func recordInk(_ range: NSRange) {
        guard range.length > 0, NSMaxRange(range) <= (string as NSString).length else { return }
        play(.write)
        guard motion else { return }
        var offset = range.location
        let time = ProcessInfo.processInfo.systemUptime
        for (i, c) in (string as NSString).substring(with: range).prefix(12).enumerated() {
            let length = String(c).utf16.count
            marks.append(.init(range: .init(location: offset, length: length), start: time + 0.024*Double(i)))
            offset += length
        }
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
        for range in crossedRanges where NSMaxRange(range) <= (textStorage?.length ?? 0) {
            layoutManager?.addTemporaryAttribute(.foregroundColor, value: NSColor(hex: 0xA8A196), forCharacterRange: range)
        }
        needsDisplay = true
    }
    private func tickInk() {
        guard motion, !hasMarkedText() else { stopInk(); return }
        let time = ProcessInfo.processInfo.systemUptime
        marks.removeAll { mark in
            guard NSMaxRange(mark.range) <= (textStorage?.length ?? 0) else { return true }
            let age = max(0, time-mark.start)
            let crossed = crossedRanges.contains { NSLocationInRange(mark.range.location, $0) }
            let final = crossed ? NSColor(hex: 0xA8A196) : ink
            if age >= 0.34 {
                layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: mark.range)
                if crossed { layoutManager?.addTemporaryAttribute(.foregroundColor, value: final, forCharacterRange: mark.range) }
                return true
            }
            let fraction = 1-pow(1-min(1, age/0.31), 2)
            let color = NSColor(hex: 0x6B533B).blended(withFraction: fraction, of: final) ?? final
            layoutManager?.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: mark.range)
            return false
        }
        needsDisplay = true
        if marks.isEmpty { inkTimer?.invalidate(); inkTimer = nil }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !hasMarkedText(), let lm = layoutManager, let container = textContainer else { return }
        let origin = textContainerOrigin
        for range in crossedRanges where NSMaxRange(range) <= (textStorage?.length ?? 0) {
            let glyphs = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            lm.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, run, _ in
                let r = lm.boundingRect(forGlyphRange: NSIntersectionRange(run, glyphs), in: container).offsetBy(dx: origin.x, dy: origin.y)
                NSColor(hex: 0xB8AFA2).setFill()
                NSRect(x: r.minX, y: r.midY, width: r.width, height: 1.25).fill()
            }
        }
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
    var savedCrossedItems: [Int] { crossedRanges.map(\.location) }
    func loadCrossedItems(_ locations: [Int]) {
        guard let storage = textStorage else { return }
        for location in locations where location >= 0 && location < storage.length {
            storage.addAttribute(crossedMarker, value: true, range: .init(location: location, length: 1))
        }
        refreshCrossings()
    }
    private func refreshCrossings() {
        guard let storage = textStorage, let lm = layoutManager else { return }
        let all = NSRange(location: 0, length: storage.length)
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        crossedRanges.removeAll()
        let text = storage.string as NSString
        storage.enumerateAttribute(crossedMarker, in: all) { value, range, _ in
            guard value != nil else { return }
            var start = 0, end = 0
            text.getLineStart(&start, end: nil, contentsEnd: &end, for: .init(location: range.location, length: 0))
            let line = NSRange(location: start, length: end-start)
            guard start == range.location, prefix(in: line) != nil else { return }
            crossedRanges.append(line)
            lm.addTemporaryAttribute(.foregroundColor, value: NSColor(hex: 0xA8A196), forCharacterRange: line)
        }
        needsDisplay = true
    }
    override func didChangeText() {
        if !composing && !hasMarkedText() { refreshCrossings() }
        super.didChangeText()
    }
    override func mouseDown(with event: NSEvent) {
        if isEditable, preference(.lists), !hasMarkedText(), event.modifierFlags.intersection([.shift, .command, .control, .option]).isEmpty,
           let lm = layoutManager, let tc = textContainer {
            let p = convert(event.locationInWindow, from: nil)
            let pt = NSPoint(x: p.x-textContainerOrigin.x, y: p.y-textContainerOrigin.y)
            let glyph = lm.glyphIndex(for: pt, in: tc)
            if glyph < lm.numberOfGlyphs {
                let loc = lm.characterIndexForGlyph(at: glyph)
                let line = (string as NSString).lineRange(for: .init(location: loc, length: 0))
                if let match = prefix(in: line) {
                    let range = NSRange(location: line.location, length: match.range.length)
                    let box = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: tc)
                    if box.contains(pt) { toggleCrossing(at: line.location); return }
                }
            }
        }
        super.mouseDown(with: event)
    }
    private func toggleCrossing(at start: Int) {
        guard let storage = textStorage, start < storage.length else { return }
        let marker = NSRange(location: start, length: 1)
        let crossed = storage.attribute(crossedMarker, at: start, effectiveRange: nil) != nil
        breakUndoCoalescing()
        undoManager?.registerUndo(withTarget: self) { $0.toggleCrossing(at: start) }
        if crossed { storage.removeAttribute(crossedMarker, range: marker) }
        else { storage.addAttribute(crossedMarker, value: true, range: marker) }
        didChangeText()
    }
}
