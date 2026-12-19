import AppKit

/// Keep the native field editor alive while refreshing the results around it.
final class PaperSearchBar: PaperSurface, NSTextFieldDelegate {
    let field = SearchInput()
    private let archive: Bool
    private let counter = NSTextField(labelWithString: "")
    private var navigation: [PaperButton] = []
    private var clearButton: PaperButton!
    var changed: ((String) -> Void)?
    var navigate: ((Int) -> Void)?
    var close: (() -> Void)?

    init(frame: NSRect, archive: Bool = false) {
        self.archive = archive
        super.init(.clear, frame: frame, radius: archive ? 7 : 0)
        let pad: CGFloat = archive ? 8 : 14
        let icon = NSImageView(frame: .init(x: pad, y: bounds.midY-6, width: 12, height: 12))
        icon.image = symbol("magnifyingglass"); icon.contentTintColor = NSColor(hex: 0x91897D)
        addSubview(icon)
        field.frame = .init(x: pad+18, y: floor(bounds.midY-8), width: bounds.width-pad-18-(archive ? 30 : 147), height: 17)
        field.autoresizingMask = [.width]
        field.font = .systemFont(ofSize: 12)
        field.textColor = ink
        field.isBezeled = false; field.drawsBackground = false; field.focusRingType = .none
        field.usesSingleLineMode = true
        field.placeholderAttributedString = NSAttributedString(string: archive ? "搜索标题或正文…" : "查找内容…（Enter 下一处，Esc 关闭）",
            attributes: [.foregroundColor: NSColor(hex: 0xABA396), .font: field.font!])
        field.setAccessibilityLabel(archive ? "搜索标题或正文" : "查找内容")
        field.delegate = self
        field.focusChanged = { [weak self] in self?.updateFocus($0) }
        addSubview(field)
        func button(_ name: String, _ icon: String, _ offset: CGFloat, _ action: @escaping () -> Void) -> PaperButton {
            let b = PaperButton(name, icon: icon, style: .icon, action: action)
            b.frame = .init(x: bounds.width-pad-21-offset, y: bounds.midY-10.5, width: 21, height: 21)
            b.autoresizingMask = [.minXMargin]
            b.radius = 5; b.iconSize = 11; b.contentTintColor = muted; b.toolTip = name
            addSubview(b)
            return b
        }
        clearButton = button(archive ? "清除搜索条件" : "关闭查找", "xmark", 0) { [weak self] in self?.cancel() }
        if archive {
            clearButton.isHidden = true
        } else {
            addSubview(PaperSurface(NSColor(hex: 0xE5DDD0), frame: .init(x: 0, y: 33, width: bounds.width, height: 1)))
            counter.frame = .init(x: bounds.width-pad-81-58, y: 9, width: 58, height: 16)
            counter.autoresizingMask = [.minXMargin]
            counter.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            counter.alignment = .right; counter.textColor = NSColor(hex: 0x8E867A)
            addSubview(counter)
            navigation = [
                button("上一处", "chevron.up", 54) { [weak self] in self?.navigate?(-1) },
                button("下一处", "chevron.down", 27) { [weak self] in self?.navigate?(1) }
            ]
            updateCount(0, total: 0)
        }
        updateFocus(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func updateFocus(_ focused: Bool) {
        if archive {
            layer?.borderWidth = 1
            layer?.borderColor = (focused ? PaperIdentity.accent.withAlphaComponent(0.65) : NSColor.black.withAlphaComponent(0.06)).cgColor
            layer?.backgroundColor = (focused ? chrome : NSColor(hex: 0xE5DFD4).withAlphaComponent(0.8)).cgColor
        } else {
            layer?.backgroundColor = NSColor(hex: 0xF5F1E8).withAlphaComponent(0.95).cgColor
        }
    }

    func updateCount(_ index: Int, total: Int) {
        counter.stringValue = field.stringValue.isEmpty ? "" : total == 0 ? "无匹配" : "\(index+1)/\(total)"
        navigation.forEach {
            $0.isEnabled = total > 0
            $0.alphaValue = total > 0 ? 1 : 0.46
        }
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        (field.currentEditor() as? NSTextView)?.insertionPointColor = ink
        updateFocus(true)
    }
    func controlTextDidEndEditing(_ obj: Notification) { updateFocus(false) }
    func controlTextDidChange(_ obj: Notification) {
        if archive { clearButton.isHidden = field.stringValue.isEmpty }
        changed?(field.stringValue)
    }
    func cancel() {
        field.stringValue = ""
        if archive {
            clearButton.isHidden = true
            changed?("")
        } else { close?() }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if command == #selector(NSResponder.cancelOperation(_:)) { cancel(); return true }
        if command == #selector(NSResponder.insertNewline(_:)) || command == #selector(NSResponder.insertLineBreak(_:)) {
            navigate?(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1)
            return true
        }
        return false
    }
}

final class SearchInput: NSTextField {
    var focusChanged: ((Bool) -> Void)?
    override func becomeFirstResponder() -> Bool {
        let focused = super.becomeFirstResponder()
        if focused {
            (currentEditor() as? NSTextView)?.insertionPointColor = ink
            focusChanged?(true)
        }
        return focused
    }
}
