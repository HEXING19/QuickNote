import AppKit
import QuickNoteCore

extension AppDelegate {
    func captureSettingsPreview() {
        showSettings()
        guard let controller = settingsController, let root = controller.window?.contentView?.superview, let directory = store?.directory else { return }
        for (index, name) in ["general", "paper", "data", "about"].enumerated() {
            controller.showPage(index)
            controller.window?.displayIfNeeded()
            guard let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { continue }
            root.cacheDisplay(in: root.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("settings-\(name).png"))
        }
        controller.showPage(1)
        if CommandLine.arguments.contains("--data-dir") { NSApp.terminate(nil) }
    }
    /// Deterministic native rendering and focus/persistence smoke test in an isolated directory.
    func capturePaperPreview() {
        guard CommandLine.arguments.contains("--data-dir"), let directory = store?.directory else { return }
        func capture(_ view: NSView, _ name: String) {
            view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name + ".png"))
        }
        _ = hidePanel(restoreFocus: false)
        capture(handleView, "paper-idle")
        _ = drawerInteraction.update(insideHandle: false, buttonDown: false, now: 0)
        let action = drawerInteraction.update(insideHandle: true, buttonDown: false, now: 1)
        showPanel(asPreview: true)
        capture(panel.contentView!, "paper-hover")
        let hoverPassed = action == .expandHandle && panel.isVisible && !panel.isKeyWindow && !editor.isEditable
        handleView.clicked?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let focusPassed = self.panel.firstResponder === self.editor && self.editor.isEditable
            self.editor.selectAll(nil)
            self.editor.insertText("这是用来验证自动换行的连续长句，文字超过便签宽度时应该自动换到下一行，最开始的文字始终保留在纸面内。ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", replacementRange: self.editor.selectedRange())
            self.editor.setSelectedRange(NSRange(location: 0, length: 7))
            let enlargeEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: self.panel.windowNumber, context: nil, characters: "+", charactersIgnoringModifiers: "+", isARepeat: false, keyCode: 24)!
            NSApp.sendEvent(enlargeEvent)
            let selectionEnlarged = self.editor.savedFontSizes == [.init(location: 0, length: 7, size: 17)]
            let caret = NSRange(location: 0, length: 0)
            self.editor.setSelectedRange(caret)
            let shrinkEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: self.panel.windowNumber, context: nil, characters: "-", charactersIgnoringModifiers: "-", isARepeat: false, keyCode: 27)!
            NSApp.sendEvent(shrinkEvent)
            let fontSizesSaved = selectionEnlarged && self.editor.selectedRange() == caret && self.editor.savedFontSizes == [.init(location: 7, length: (self.editor.string as NSString).length - 7, size: 13)] && self.store?.fontSizes == self.editor.savedFontSizes && (try? NoteStore(directory: directory).fontSizes) == self.editor.savedFontSizes
            self.editor.layoutManager?.ensureLayout(for: self.editor.textContainer!)
            capture(self.panel.contentView!, "paper-editor")
            let scroll = self.editor.enclosingScrollView!
            let manager = self.editor.layoutManager!
            let glyphs = manager.glyphRange(for: self.editor.textContainer!)
            var lines = 0
            manager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in lines += 1 }
            let wrapped = lines >= 4 && abs(self.editor.frame.width-scroll.contentSize.width) < 1 && abs(scroll.contentView.bounds.minX) < 0.5
            let saved = self.store?.text == self.editor.string && !self.dirty
            _ = self.hidePanel(restoreFocus: false)
            self.showPanel()
            let restored = self.editor.string == self.store?.text && self.panel.firstResponder === self.editor
            let imageChecks = self.checkImageWorkflow(directory: directory, capture: capture)
            let paperChecks = self.checkSheetWorkflow(capture: capture)
            let result = "hoverPreviewNoFocus=\(hoverPassed)\nclickFocus=\(focusPassed)\nsaved=\(saved)\nwrapped=\(wrapped)\nreopen=\(restored)\nfontSizesSaved=\(fontSizesSaved)\n" + imageChecks + paperChecks
            try? result.write(to: directory.appendingPathComponent("paper-smoke.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
    private func checkImageWorkflow(directory: URL, capture: (NSView, String) -> Void) -> String {
        let image = NSImage(size: NSSize(width: 1800, height: 1000), flipped: false) { rect in
            NSColor.systemBlue.setFill(); rect.fill(); return true
        }
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        guard clipboard.writeObjects([image]), let manager = editor.layoutManager, let container = editor.textContainer else { return "imagePasted=false\n" }
        let undo = editor.undoManager
        undo?.beginUndoGrouping()
        editor.setSelectedRange(NSRange(location: 6, length: 0))
        let pasted = editor.pasteImage(from: clipboard)
        undo?.endUndoGrouping()
        guard let attachment = editor.savedImages.first else { return "imagePasted=false\n" }
        let persisted = pasted && (try? NoteStore(directory: directory).images) == [attachment]
        undo?.undo()
        let undone = editor.savedImages.isEmpty && store?.images.isEmpty == true
        undo?.redo()
        let redone = editor.savedImages == [attachment] && store?.images == [attachment]
        if let root = panel.contentView { capture(root, "paper-with-image") }
        manager.ensureLayout(for: container)
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: attachment.location, length: 1), actualCharacterRange: nil)
        let bounds = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let point = NSPoint(x: bounds.midX + editor.textContainerOrigin.x, y: bounds.midY + editor.textContainerOrigin.y)
        let position = editor.convert(point, to: nil)
        let thumbnailFits = bounds.width > 100 && bounds.width <= container.size.width && editor.imageIndex(at: point) == attachment.location
        if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: position, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { editor.mouseDown(with: click) }
        let selection = editor.selectedRange()
        let opened = imagePreview?.window?.isVisible == true
        if let view = imagePreview?.window?.contentView { capture(view.superview ?? view, "image-viewer") }
        imagePreview?.close()
        let closed = imagePreview?.window?.isVisible != true && panel.isVisible && editor.selectedRange() == selection
        if let click = NSEvent.mouseEvent(with: .rightMouseDown, location: position, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
           let menu = editor.menu(for: click), let item = menu.items.last, let action = item.action {
            undo?.beginUndoGrouping(); _ = NSApp.sendAction(action, to: item.target, from: item); undo?.endUndoGrouping()
        }
        let deleted = editor.savedImages.isEmpty && store?.images.isEmpty == true
        undo?.undo()
        let restored = editor.savedImages == [attachment] && store?.images == [attachment]
        return "imagePasted=\(persisted)\nimageUndo=\(undone)\nimageRedo=\(redone)\nthumbnailFits=\(thumbnailFits)\nsingleClickOpensViewer=\(opened)\ncloseReturnsToEditor=\(closed)\nimageDeleted=\(deleted)\nimageDeleteUndo=\(restored)\n"
    }
    private func checkSheetWorkflow(capture: (NSView, String) -> Void) -> String {
        guard let store else { return "store=false\n" }
        var checks: [(String, Bool)] = []
        setPreference(.dockLeft, true)
        checks.append(("leftDock", abs(handle.frame.minX-currentScreen.visibleFrame.minX) < 0.5 && abs(panel.frame.minX-handle.frame.minX) < 0.5 && abs(panel.frame.width-320) < 0.5 && abs(panel.frame.height-310) < 0.5))
        setPreference(.dockLeft, false)
        checks.append(("rightDock", abs(panel.frame.maxX-currentScreen.visibleFrame.maxX) < 0.5 && abs(panel.frame.width-320) < 0.5 && abs(panel.frame.height-310) < 0.5 && abs(handle.frame.width-29.4) < 1.0 && abs(handle.frame.height-50.4) < 1.0))
        pinButton.performClick(nil)
        clickedOutside(); editor.cancelOperation(nil)
        checks.append(("pinned", pinned && panel.isVisible))
        toggle(); checks.append(("pinResets", !pinned && !panel.isVisible))
        showPanel()
        setPreference(.ruled, true)
        editor.selectAll(nil); editor.insertText("1、第一项", replacementRange: editor.selectedRange())
        editor.insertNewline(nil)
        checks.append(("numberedReturn", editor.string == "1、第一项\n2、"))
        editor.insertNewline(nil)
        checks.append(("emptyItemExits", editor.string == "1、第一项\n"))
        let atEnd = editor.selectedRange()
        editor.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0), replacementRange: atEnd)
        checks.append(("markedTextIsTransient", editor.hasMarkedText() && !store.text.contains("zhong")))
        editor.insertText("中文", replacementRange: editor.markedRange())
        checks.append(("imeCommit", !editor.hasMarkedText() && store.text == "1、第一项\n中文"))
        if let lm = editor.layoutManager, let tc = editor.textContainer {
            lm.ensureLayout(for: tc)
            let r = lm.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: tc)
            let point = editor.convert(.init(x: r.midX+editor.textContainerOrigin.x, y: r.midY+editor.textContainerOrigin.y), to: nil)
            if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { editor.mouseDown(with: click) }
        }
        checks.append(("crossedItem", store.crossedItems == [0] && store.text == editor.string))
        let original = store.text
        capture(panel.contentView!, "ruled-list")
        tearButton.performClick(nil)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.16))
        capture(panel.contentView!, "paper-tearing")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.60))
        checks.append(("tearCompleted", !tearing && store.text.isEmpty && editor.string.isEmpty && editor.isEditable && !archiveLink.isHidden))
        editor.insertText("需要保护的新草稿", replacementRange: editor.selectedRange())
        archiveLink.performClick(nil)
        if let root = archiveController?.window?.contentView {
            capture(root.superview ?? root, "archive")
            func findButton(_ v: NSView) -> PaperButton? {
                if let b = v as? PaperButton, b.title == "放回当前纸面" { return b }
                return v.subviews.lazy.compactMap(findButton).first
            }
            findButton(root)?.performClick(nil)
        }
        checks.append(("putBack", store.text == original && store.crossedItems == [0] && panel.isVisible))
        checks.append(("newSheetProtected", (try? store.archiveEntries().contains { $0.isTear && $0.title == "需要保护的新草稿" }) == true))
        return checks.map { "\($0.0)=\($0.1)\n" }.joined()
    }
    func capturePreview() {
        guard let root = panel.contentView, let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: bitmap)
        let path = store!.directory.appendingPathComponent("preview.png")
        try? bitmap.representation(using: .png, properties: [:])?.write(to: path)
    }
}
