import AppKit

final class ImageNameEditor: PaperSurface {
    let field = NSTextField()
    let index: Int

    init(image: PaperImage, card: NSRect, index: Int) {
        self.index = index
        super.init(PaperIdentity.paper, frame: image.nameFrame(in: card).insetBy(dx: -4, dy: 0), radius: 4)
        layer?.borderColor = PaperIdentity.accent.withAlphaComponent(0.7).cgColor
        layer?.borderWidth = 1
        field.font = PaperImage.captionFont
        field.textColor = ink
        field.stringValue = image.caption
        field.isAutomaticTextCompletionEnabled = false
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.focusRingType = .none
        field.isBezeled = false
        field.drawsBackground = false
        field.setAccessibilityLabel("图片名称")
        let height = ceil(field.intrinsicContentSize.height)
        field.frame = .init(x: 2, y: floor(bounds.midY-height/2), width: bounds.width-4, height: height)
        addSubview(field)
    }

    required init?(coder: NSCoder) { fatalError() }
}

extension PaperView: NSTextFieldDelegate {
    func openInPreview(_ image: PaperImage) {
        guard let data = store?.imageData(for: image.id) else {
            imageError?("无法打开图片", "原图缺失或损坏。")
            return
        }
        do {
            let url: URL
            if let existing = image.previewURL, (try? Data(contentsOf: existing)) == data {
                url = existing
            } else {
                url = try SystemPreview.makeCopy(data: data, name: image.caption)
                image.previewURL = url
            }
            openPreviewFile(url) { [weak self] error in
                if let error { self?.imageError?("无法用「预览」打开图片", error.localizedDescription) }
            }
        } catch {
            imageError?("无法打开图片", error.localizedDescription)
        }
    }

    func beginImageRename(at index: Int) {
        guard isEditable, !isComposing, let (image, card) = imageCard(at: index), let window else { return }
        window.makeFirstResponder(self)
        updateImageHover(at: nil)
        let editor = ImageNameEditor(image: image, card: card, index: index)
        editor.field.delegate = self
        nameEditor = editor
        addSubview(editor)
        scrollToVisible(editor.frame)
        editor.field.selectText(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard control === nameEditor?.field, !textView.hasMarkedText(),
              command == #selector(insertNewline(_:)) || command == #selector(cancelOperation(_:)) else { return false }
        finishImageRename(cancel: command == #selector(cancelOperation(_:)))
        window?.makeFirstResponder(self)
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if notification.object as? NSTextField === nameEditor?.field { finishImageRename() }
    }

    func finishImageRename(cancel: Bool = false) {
        guard let editor = nameEditor else { return }
        nameEditor = nil
        let field = editor.field
        let text = field.currentEditor()?.string ?? field.stringValue
        field.delegate = nil
        editor.removeFromSuperview()
        let name = text.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cancel, !name.isEmpty, let (image, _) = imageCard(at: editor.index), name != image.caption else { return }
        renameImage(at: editor.index, to: name)
    }

    private func renameImage(at index: Int, to name: String?) {
        guard let (image, _) = imageCard(at: index) else { return }
        let previous = image.filename
        breakUndoCoalescing()
        undoManager?.registerUndo(withTarget: self) { $0.renameImage(at: index, to: previous) }
        undoManager?.setActionName("重命名图片")
        image.filename = name
        image.previewURL = nil
        didChangeText()
    }
}
