import AppKit

/// Font changes are text edits, so undo and autosave follow the same path as typing.
open class FontSizingTextView: NSTextView {
    open var bodyFontSize: CGFloat { 14 }

    open override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        if hasMarkedText() {
            super.drawInsertionPoint(in: rect, color: color, turnedOn: flag)
            return
        }
        super.drawInsertionPoint(in: visibleInsertionPointRect(rect), color: color, turnedOn: flag)
    }

    package func visibleInsertionPointRect(_ rect: NSRect) -> NSRect {
        let text = string as NSString
        let location = selectedRange().location
        guard location <= text.length else { return rect }

        var lineStart = 0
        var contentEnd = 0
        text.getLineStart(&lineStart, end: nil, contentsEnd: &contentEnd, for: NSRange(location: location, length: 0))
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let caretFont = lineStart == contentEnd ? bodyFont : (typingAttributes[.font] as? NSFont ?? font ?? bodyFont)
        let height = caretFont.pointSize
        let fontInset = max(0, (caretFont.ascender - caretFont.descender - height) / 2)
        let topInset = min(fontInset, max(0, rect.height - height))
        return NSRect(x: rect.minX, y: rect.minY + topInset, width: rect.width, height: height)
    }

    open override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleFontSizeShortcut(event) || super.performKeyEquivalent(with: event)
    }

    public func handleFontSizeShortcut(_ event: NSEvent) -> Bool {
        guard isEditable, !hasMarkedText() else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command || modifiers == [.command, .shift] {
            switch event.charactersIgnoringModifiers {
            case "+", "=": enlargeSelectedText(nil); return true
            case "-": shrinkSelectedText(nil); return true
            default: break
            }
        }
        return false
    }

    @objc public func enlargeSelectedText(_ sender: Any?) { resizeSelection(by: 2) }
    @objc public func shrinkSelectedText(_ sender: Any?) { resizeSelection(by: -2) }

    private func resizeSelection(by delta: CGFloat) {
        guard isEditable, !hasMarkedText(), let storage = textStorage, storage.length > 0 else { return }
        let selections = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        let ranges = selections.isEmpty ? [NSRange(location: 0, length: storage.length)] : selections
        let updated = NSMutableAttributedString(attributedString: storage)
        var changed = false
        for range in ranges {
            storage.enumerateAttribute(.font, in: range) { value, run, _ in
                let font = value as? NSFont ?? NSFont.systemFont(ofSize: bodyFontSize)
                let size = min(96, max(8, font.pointSize + delta))
                guard size != font.pointSize else { return }
                updated.addAttribute(.font, value: NSFontManager.shared.convert(font, toSize: size), range: run)
                changed = true
            }
        }
        guard changed else { return }
        replaceFormatting(with: updated, selections: selectedRanges)
        undoManager?.setActionName(delta > 0 ? "放大字体" : "缩小字体")
    }

    private func replaceFormatting(with value: NSAttributedString, selections: [NSValue]) {
        guard let storage = textStorage,
              shouldChangeText(in: NSRange(location: 0, length: storage.length), replacementString: nil) else { return }
        let previous = NSAttributedString(attributedString: storage)
        let previousSelections = selectedRanges
        undoManager?.registerUndo(withTarget: self) { target in
            target.replaceFormatting(with: previous, selections: previousSelections)
        }
        storage.setAttributedString(value)
        selectedRanges = selections
        didChangeText()
    }

    public var savedFontSizes: [NoteStore.FontSizeRun] {
        guard let storage = textStorage else { return [] }
        var runs: [NoteStore.FontSizeRun] = []
        storage.enumerateAttribute(.font, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            let size = (value as? NSFont)?.pointSize ?? bodyFontSize
            if size != bodyFontSize {
                // Font fallback can split adjacent Chinese and Latin glyphs of the same size.
                if let last = runs.last, last.size == size, last.location + last.length == range.location {
                    runs[runs.count-1] = .init(location: last.location, length: last.length+range.length, size: last.size)
                } else {
                    runs.append(.init(location: range.location, length: range.length, size: Double(size)))
                }
            }
        }
        return runs
    }

    public func loadFontSizes(_ runs: [NoteStore.FontSizeRun]) {
        guard let storage = textStorage else { return }
        storage.beginEditing()
        storage.addAttribute(.font, value: NSFont.systemFont(ofSize: bodyFontSize), range: NSRange(location: 0, length: storage.length))
        for run in runs where run.location >= 0 && run.length > 0 && run.location <= storage.length && run.length <= storage.length - run.location {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: run.size), range: NSRange(location: run.location, length: run.length))
        }
        storage.endEditing()
    }
}
