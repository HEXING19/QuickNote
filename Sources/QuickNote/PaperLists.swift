import AppKit
import QuickNoteCore

/// The marker attribute follows edits and undo. Only its line offset is saved.
final class PaperLists {
    static let crossedMarker = NSAttributedString.Key("QuickNoteCrossedMarker")
    private var items: [ListItem] = []
    private var completed = IndexSet()
    private var hovered: ListItem?
    private var justClicked: Int?
    private var interactive = false
    private var enabled = false

    var savedLocations: [Int] { Array(completed) }

    func refresh(in view: CottonTextView, storage: NSTextStorage, manager: NSLayoutManager) {
        hovered = nil
        justClicked = nil
        enabled = view.preference(.lists)
        interactive = enabled && (view.isEditable || view.onMarkerClick != nil)
        items = ListItem.parse(storage.string)
        completed.removeAll()
        for item in items {
            let start = item.marker.location
            if storage.attribute(Self.crossedMarker, at: start, effectiveRange: nil) != nil {
                completed.insert(start)
            }
            if enabled { style(item, manager: manager, preview: false) }
        }
    }

    // Items are ordered by paragraph. Pointer movements should not scan the whole note.
    private func firstItem(endingAfter index: Int) -> Int {
        var lower = 0, upper = items.count
        while lower < upper {
            let mid = lower + (upper-lower)/2
            if NSMaxRange(items[mid].line) <= index { lower = mid+1 }
            else { upper = mid }
        }
        return lower
    }

    func item(at index: Int) -> ListItem? {
        let i = firstItem(endingAfter: index)
        guard i < items.count, items[i].marker.location <= index else { return nil }
        return items[i]
    }

    func hasCustomInk(at index: Int) -> Bool {
        guard enabled, let item = item(at: index) else { return false }
        return (interactive && NSLocationInRange(index, item.marker)) || completed.contains(item.marker.location)
    }

    private func style(_ item: ListItem, manager: NSLayoutManager, preview: Bool) {
        let done = completed.contains(item.marker.location)
        if interactive || done {
            let color = NSColor(hex: preview ? 0xA66B20 : (done ? 0xB4ACA0 : 0x6E665B))
            manager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: item.marker)
        }
        if done && item.body.length > 0 {
            if preview {
                manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: item.body)
            } else {
                manager.addTemporaryAttribute(.foregroundColor, value: NSColor(hex: 0xA8A196), forCharacterRange: item.body)
            }
        }
    }

    func hit(at point: NSPoint, in view: CottonTextView) -> ListItem? {
        guard interactive, !view.isComposing, !items.isEmpty, view.visibleRect.contains(point),
              let manager = view.layoutManager, let container = view.textContainer else { return nil }
        let origin = view.textContainerOrigin
        let local = NSPoint(x: point.x-origin.x, y: point.y-origin.y)
        let glyph = manager.glyphIndex(for: local, in: container)
        guard glyph < manager.numberOfGlyphs else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard let item = item(at: index), NSLocationInRange(index, item.marker),
              manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(local)
        else { return nil }
        return item
    }

    func clicked(_ start: Int) {
        // Show the result of a click until the pointer leaves this marker.
        justClicked = start
    }

    func updateHover(at point: NSPoint?, in view: CottonTextView) {
        let target = point.flatMap { hit(at: $0, in: view) }
        if target != nil { NSCursor.pointingHand.set() }
        else if point != nil && (hovered != nil || justClicked != nil) { NSCursor.iBeam.set() }
        if let justClicked, target?.marker.location == justClicked { return }
        justClicked = nil
        guard target?.marker != hovered?.marker, let manager = view.layoutManager else { return }
        if let hovered {
            style(hovered, manager: manager, preview: false)
            (view as? PaperView)?.tools.restoreLinkColors(in: hovered.line)
        }
        hovered = target
        if let target {
            style(target, manager: manager, preview: true)
            (view as? PaperView)?.tools.restoreLinkColors(in: target.line)
        }
        view.needsDisplay = true
    }

    func draw(in view: CottonTextView, dirtyRect: NSRect) {
        guard enabled, !items.isEmpty, !view.isComposing, let manager = view.layoutManager,
              let container = view.textContainer else { return }
        let origin = view.textContainerOrigin
        let visible = view.visibleRect
        let glyphs = manager.glyphRange(forBoundingRect: visible.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        let range = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        func fragments(_ characters: NSRange, draw: @escaping (NSRect, CGFloat) -> Void) {
            let glyphs = manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
            manager.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, run, _ in
                let part = NSIntersectionRange(run, glyphs)
                let rect = manager.boundingRect(forGlyphRange: part, in: container).offsetBy(dx: origin.x, dy: origin.y)
                draw(rect, origin.y + line.minY + manager.location(forGlyphAt: part.location).y)
            }
        }

        var tip: NSRect?
        for item in items.dropFirst(firstItem(endingAfter: range.location)) {
            if item.marker.location >= NSMaxRange(range) { break }
            let done = completed.contains(item.marker.location)
            let preview = hovered?.marker == item.marker
            if interactive && (!done || preview) {
                fragments(item.marker) { rect, baseline in
                    if preview && tip == nil && rect.intersects(visible) { tip = rect }
                    guard rect.intersects(dirtyRect) else { return }
                    let underline = NSRect(x: rect.minX, y: baseline+4, width: rect.width, height: 1.25)
                    if preview {
                        PaperIdentity.accent.setFill()
                        underline.fill()
                    } else {
                        NSColor(hex: 0xC8BCAE).setFill()
                        for x in stride(from: rect.minX, through: rect.maxX-1.25, by: 2.75) {
                            NSBezierPath(ovalIn: NSRect(x: x, y: underline.minY, width: 1.25, height: 1.25)).fill()
                        }
                    }
                }
            }
            // Hover temporarily inverts the saved strike without modifying the note.
            if done != preview && item.body.length > 0 {
                fragments(item.body) { rect, _ in
                    guard rect.intersects(dirtyRect) else { return }
                    let color = preview ? PaperIdentity.accent.withAlphaComponent(0.4) : NSColor(hex: 0xB8AFA2)
                    color.setFill()
                    NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: 1.25).fill()
                }
            }
        }
        if let tip, let hovered {
            drawTip(completed.contains(hovered.marker.location) ? "点击恢复" : "点击划掉", at: tip, visible: visible)
        }
    }

    func drawHighlight(in view: CottonTextView) {
        guard let hovered, !view.isComposing, let manager = view.layoutManager, let container = view.textContainer else { return }
        let glyphs = manager.glyphRange(forCharacterRange: hovered.marker, actualCharacterRange: nil)
        let origin = view.textContainerOrigin
        manager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, run, _ in
            let rect = manager.boundingRect(forGlyphRange: NSIntersectionRange(glyphs, run), in: container)
                .offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -3, dy: 1)
            PaperIdentity.accent.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        }
    }

    private func drawTip(_ text: NSString, at rect: NSRect, visible: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: PaperIdentity.paper
        ]
        let size = text.size(withAttributes: attributes)
        let width = ceil(size.width)+16, height = ceil(size.height)+5
        let x = min(max(visible.minX+2, rect.minX), visible.maxX-width-2)
        let above = rect.minY-height-3
        let y = above >= visible.minY+2 ? above : rect.maxY+3
        let box = NSRect(x: x, y: y, width: width, height: height)
        ink.withAlphaComponent(0.92).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        text.draw(at: .init(x: box.midX-size.width/2, y: box.midY-size.height/2), withAttributes: attributes)
    }
}
