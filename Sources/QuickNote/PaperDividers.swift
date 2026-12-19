import AppKit
import QuickNoteCore

/// The text remains editable. Only the paragraph layout and drawing change.
final class PaperDividers {
    static let height: CGFloat = 28
    static let body: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = height
        style.lineBreakMode = .byCharWrapping
        return style
    }()
    private static let singleRow: NSParagraphStyle = {
        let style = body.mutableCopy() as! NSMutableParagraphStyle
        style.maximumLineHeight = height
        style.lineBreakMode = .byClipping
        return style
    }()
    private(set) var ranges: [NSRange] = []
    private var focused: Int?
    private var previous: Int?
    private var changedAt: TimeInterval = 0
    private var framePending = false

    func row(at caret: Int) -> NSRange? {
        ranges.first { $0.location <= caret && caret <= NSMaxRange($0) }
    }

    func refresh(_ storage: NSTextStorage, manager: NSLayoutManager) {
        let all = NSRange(location: 0, length: storage.length)
        let text = storage.string as NSString
        ranges = PaperText.dividers(in: storage.string)
        // Restore wrapping when a marker is edited or a newline inherits its style.
        var rows = IndexSet()
        for range in ranges {
            let line = text.lineRange(for: range)
            rows.insert(integersIn: line.location..<NSMaxRange(line))
        }
        var styled = IndexSet()
        storage.enumerateAttribute(.paragraphStyle, in: all) { value, range, _ in
            if value as? NSParagraphStyle == Self.singleRow {
                styled.insert(integersIn: range.location..<NSMaxRange(range))
            }
        }
        if styled != rows {
            storage.beginEditing()
            for run in styled.subtracting(rows).rangeView {
                storage.addAttribute(.paragraphStyle, value: Self.body, range: NSRange(run))
            }
            for run in rows.subtracting(styled).rangeView {
                storage.addAttribute(.paragraphStyle, value: Self.singleRow, range: NSRange(run))
            }
            storage.endEditing()
        }
        if ranges.isEmpty { focused = nil; previous = nil }
        for range in ranges {
            manager.addTemporaryAttribute(.foregroundColor, value: NSColor.clear, forCharacterRange: range)
        }
    }

    func draw(in view: CottonTextView, dirtyRect: NSRect) {
        guard let manager = view.layoutManager, let storage = view.textStorage, !ranges.isEmpty else { return }
        let selection = view.selectedRange()
        let active = view.isEditable && view.window?.isKeyWindow == true && view.window?.firstResponder === view
            && selection.length == 0 && !view.isComposing
        let target = active ? row(at: selection.location)?.location : nil
        let now = ProcessInfo.processInfo.systemUptime
        if target != focused {
            previous = focused
            focused = target
            changedAt = now
        }
        let t = min(1, (now - changedAt) / 0.15)
        if t < 1 && !framePending {
            framePending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0/60) { [weak self, weak view] in
                self?.framePending = false
                view?.needsDisplay = true
            }
        }
        let origin = view.textContainerOrigin
        // Marked IME input shifts later rows before the committed text refreshes.
        let visibleRows = view.isComposing
            ? PaperText.dividers(in: storage.string)
            : ranges
        for range in visibleRows where NSMaxRange(range) <= storage.length {
            let glyph = manager.glyphIndexForCharacter(at: range.location)
            let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
            guard rect.intersects(dirtyRect) else { continue }
            let focus = range.location == focused ? t : (range.location == previous ? 1-t : 0)
            drawRow(rect, focus: focus)
        }
    }

    private func drawRow(_ rect: NSRect, focus: CGFloat) {
        let accent = PaperIdentity.accent
        if focus > 0 {
            accent.withAlphaComponent(0.06 * focus).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        }
        let dot = NSColor(hex: 0xB4A792)
        let edge = NSColor(hex: 0xD8CFC0)
        let dotColor = dot.blended(withFraction: focus, of: accent.withAlphaComponent(0.8)) ?? dot
        let lineColor = edge.blended(withFraction: focus, of: accent.withAlphaComponent(0.4)) ?? edge
        let diameter: CGFloat = 3.5
        let pitch = diameter + 9
        dotColor.setFill()
        for x in [rect.midX-pitch, rect.midX, rect.midX+pitch] {
            NSBezierPath(ovalIn: .init(x: x-diameter/2, y: rect.midY-diameter/2, width: diameter, height: diameter)).fill()
        }
        let gap = pitch + diameter/2 + 12
        let width = min(72, rect.width/2-gap)
        guard width > 0 else { return }
        let gradient = NSGradient(starting: lineColor.withAlphaComponent(0), ending: lineColor)
        gradient?.draw(in: .init(x: rect.midX-gap-width, y: rect.midY-0.5, width: width, height: 1), angle: 0)
        gradient?.draw(in: .init(x: rect.midX+gap, y: rect.midY-0.5, width: width, height: 1), angle: 180)
    }
}
