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
    // Explicit alternative for headless runs. Normal --paper-preview still uses
    // the application's event routing and verifies key-window behavior.
    private var directInput: Bool { CommandLine.arguments.contains("--direct-input") }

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
            if self.directInput { _ = self.editor.handleFontSizeShortcut(enlargeEvent) } else { NSApp.sendEvent(enlargeEvent) }
            let selectionEnlarged = self.editor.savedFontSizes == [.init(location: 0, length: 7, size: 17)]
            let caret = NSRange(location: 0, length: 0)
            self.editor.setSelectedRange(caret)
            let shrinkEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: self.panel.windowNumber, context: nil, characters: "-", charactersIgnoringModifiers: "-", isARepeat: false, keyCode: 27)!
            if self.directInput { _ = self.editor.handleFontSizeShortcut(shrinkEvent) } else { NSApp.sendEvent(shrinkEvent) }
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
            let appendChecks = self.checkClipboardWorkflow()
            let paperChecks = self.checkSheetWorkflow(capture: capture)
            let result = "hoverPreviewNoFocus=\(hoverPassed)\nclickFocus=\(focusPassed)\nsaved=\(saved)\nwrapped=\(wrapped)\nreopen=\(restored)\nfontSizesSaved=\(fontSizesSaved)\n" + imageChecks + appendChecks + paperChecks
            try? result.write(to: directory.appendingPathComponent("paper-smoke.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
    private func checkClipboardWorkflow() -> String {
        guard let store else { return "appendStore=false\n" }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let text = "  完整换行\r\n\n📝  "
        let original = editor.string
        let images = editor.savedImages
        let fonts = editor.savedFontSizes
        let selection = NSRange(location: 1, length: 2)
        editor.setSelectedRange(selection)
        _ = hidePanel(restoreFocus: false)
        board.setString(text, forType: .string)
        appendClipboard(from: board)
        let saved = (try? NoteStore(directory: store.directory).text) == original + "\n" + text
            && store.images == images && store.fontSizes == fonts && editor.selectedRange() == selection
        let quiet = feedback?.receipt.canBecomeKey == false && !panel.isVisible
        func press(_ title: String) {
            feedback?.receipt.contentView?.subviews.compactMap { $0 as? PaperButton }
                .first { $0.title == title }?.performClick(nil)
        }
        press("撤销")
        let undone = feedback == nil && editor.string == original && store.text == original
            && store.images == images && editor.savedImages == images && lastAppend == nil
        appendClipboard(from: board)
        appendClipboard(from: board)
        let duplicate = store.text == original + "\n" + text && feedback?.receipt.ignoresMouseEvents == true
        board.clearContents()
        board.setString("下一条", forType: .string)
        appendClipboard(from: board)
        press("展开查看 ↗")
        let revealed = panel.isVisible && feedback == nil && editor.selectedRange().location == store.text.utf16.count
        return "appendSaved=\(saved)\nappendQuiet=\(quiet)\nappendUndo=\(undone)\nappendDuplicate=\(duplicate)\nappendReveal=\(revealed)\n"
    }

    private func checkImageWorkflow(directory: URL, capture: (NSView, String) -> Void) -> String {
        let image = NSImage(size: NSSize(width: 1920, height: 1080), flipped: false) { rect in
            NSGradient(starting: .systemTeal, ending: .systemIndigo)?.draw(in: rect, angle: 30)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 700, dy: 280)).fill()
            return true
        }
        let before = "1、确认 QuickNote 左右贴边与置顶常驻交互\n2、讨论项目进展与排期\n（产品线、研究院）"
        let after = "---\n3、核对会议记录，跟进待办事项"
        editor.selectAll(nil)
        editor.insertText(before + "\n" + after, replacementRange: editor.selectedRange())
        setPreference(.mediumImages, true)
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        guard clipboard.writeObjects([image]), let manager = editor.layoutManager, let container = editor.textContainer else { return "imagePasted=false\n" }
        let undo = editor.undoManager
        undo?.beginUndoGrouping()
        editor.setSelectedRange(NSRange(location: before.utf16.count, length: 0))
        let pasted = editor.pasteImage(from: clipboard)
        undo?.endUndoGrouping()
        guard let attachment = editor.savedImages.first else { return "imagePasted=false\n" }
        let persisted = pasted && (try? NoteStore(directory: directory).images) == [attachment]
        undo?.undo()
        let undone = editor.savedImages.isEmpty && store?.images.isEmpty == true
        undo?.redo()
        let redone = editor.savedImages == [attachment] && store?.images == [attachment]
        let exported = NoteStore.plainText(editor.string, images: editor.savedImages) == before + "\n[图片]\n" + after
        let paper = editor.textStorage?.attribute(.attachment, at: attachment.location, effectiveRange: nil) as? PaperImage
        let resolution = paper?.resolution == "1920 × 1080"
        editor.stopInk()
        editor.scrollToBeginningOfDocument(nil)
        if let root = panel.contentView { capture(root, "paper-with-image") }
        manager.ensureLayout(for: container)
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: attachment.location, length: 1), actualCharacterRange: nil)
        let bounds = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let point = NSPoint(x: bounds.midX + editor.textContainerOrigin.x, y: bounds.midY + editor.textContainerOrigin.y)
        let top = bounds.minY + editor.textContainerOrigin.y + 12
        let caption = NSPoint(x: bounds.maxX + editor.textContainerOrigin.x - 4, y: top + 178)
        let position = editor.convert(caption, to: nil)
        let thumbnailFits = abs(bounds.width-372) < 0.5 && editor.imageIndex(at: point) == attachment.location
        let marginExcluded = editor.imageIndex(at: NSPoint(x: point.x, y: top - 6)) == nil
            && editor.imageIndex(at: NSPoint(x: point.x, y: top + 204)) == nil
        editor.updateImageHover(at: caption)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.24))
        if let root = panel.contentView { capture(root, "paper-image-hover") }
        editor.updateImageHover(at: nil)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.24))
        setPreference(.mediumImages, false)
        manager.ensureLayout(for: container)
        if let root = panel.contentView { capture(root, "paper-image-compact") }
        let compact = manager.attachmentSize(forGlyphAt: glyphs.location).height == 82
            && editor.imageIndex(at: caption) == nil && editor.savedImages == [attachment]
        let originalOpen = editor.openPreviewFile
        var previewURL: URL?
        editor.openPreviewFile = { url, complete in
            previewURL = url
            complete(nil)
        }
        defer { editor.openPreviewFile = originalOpen }
        func click(_ point: NSPoint) {
            if let event = NSEvent.mouseEvent(with: .leftMouseDown, location: editor.convert(point, to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1) { editor.mouseDown(with: event) }
        }
        func edit(_ name: String, cancel: Bool = false) {
            guard let fieldEditor = editor.nameEditor?.field.currentEditor() as? NSTextView else { return }
            fieldEditor.selectAll(nil)
            fieldEditor.insertText(name, replacementRange: fieldEditor.selectedRange())
            let key = cancel ? "\u{1b}" : "\r"
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: cancel ? 53 : 36) { panel.sendEvent(event) }
        }
        let compactName = NSPoint(x: bounds.minX + editor.textContainerOrigin.x + 102, y: top + 20)
        click(compactName)
        let compactEdit = editor.nameEditor?.field.currentEditor() != nil && previewURL == nil
        edit("取消改名", cancel: true)
        let cancelled = editor.nameEditor == nil && editor.savedImages == [attachment]
        setPreference(.mediumImages, true)
        manager.ensureLayout(for: container)
        let name = NSPoint(x: bounds.minX + editor.textContainerOrigin.x + 18, y: top + 174)
        editor.updateImageHover(at: name)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.24))
        if let root = panel.contentView { capture(root, "image-name-hover") }
        click(name)
        let editing = editor.nameEditor?.field.currentEditor() != nil && previewURL == nil
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.24))
        if let root = panel.contentView { capture(root, "image-name-edit") }
        undo?.beginUndoGrouping()
        edit("  产品周会备忘  ")
        undo?.endUndoGrouping()
        let renamed = NoteStore.ImageRun(location: attachment.location, id: attachment.id, filename: "产品周会备忘")
        let nameSaved = editor.nameEditor == nil && (try? NoteStore(directory: directory).images) == [renamed]
        if let root = panel.contentView { capture(root, "image-renamed") }
        undo?.undo()
        let nameUndo = editor.savedImages == [attachment] && store?.images == [attachment]
        undo?.redo()
        let nameRedo = editor.savedImages == [renamed] && store?.images == [renamed]
        click(point)
        let opened = previewURL.flatMap { try? Data(contentsOf: $0) } == store?.imageData(for: attachment.id)
            && previewURL?.deletingPathExtension().lastPathComponent == renamed.filename && previewURL?.pathExtension.isEmpty == false
        if let previewURL { try? FileManager.default.removeItem(at: previewURL.deletingLastPathComponent()) }
        click(name)
        if let fieldEditor = editor.nameEditor?.field.currentEditor() as? NSTextView {
            fieldEditor.selectAll(nil)
            fieldEditor.insertText("项目排期", replacementRange: fieldEditor.selectedRange())
            panel.makeFirstResponder(editor)
        }
        let blurSaved = editor.nameEditor == nil && store?.images.first?.filename == "项目排期"
        click(name)
        edit("产品周会备忘")
        if let click = NSEvent.mouseEvent(with: .rightMouseDown, location: position, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
           let menu = editor.menu(for: click), let item = menu.items.last, let action = item.action {
            undo?.beginUndoGrouping(); _ = NSApp.sendAction(action, to: item.target, from: item); undo?.endUndoGrouping()
        }
        let deleted = editor.savedImages.isEmpty && store?.images.isEmpty == true
        undo?.undo()
        let restored = editor.savedImages == [renamed] && store?.images == [renamed]
        return "imageExport=\(exported)\nimageResolution=\(resolution)\nimageMargin=\(marginExcluded)\nimageCompact=\(compact)\nimagePasted=\(persisted)\nimageUndo=\(undone)\nimageRedo=\(redone)\nthumbnailFits=\(thumbnailFits)\npreviewCopy=\(opened)\nimageCompactRename=\(compactEdit)\nimageCancelRename=\(cancelled)\nimageNameEdit=\(editing)\nimageNameSaved=\(nameSaved)\nimageNameUndo=\(nameUndo)\nimageNameRedo=\(nameRedo)\nimageNameBlur=\(blurSaved)\nimageDeleted=\(deleted)\nimageDeleteUndo=\(restored)\n"
    }
    private func checkListWorkflow(capture: (NSView, String) -> Void) -> [(String, Bool)] {
        guard let store, let manager = editor.layoutManager, let container = editor.textContainer,
              let root = panel.contentView else { return [("lists", false)] }
        var checks: [(String, Bool)] = []
        func replace(_ text: String) {
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
            editor.stopInk()
        }
        func point(_ index: Int) -> NSPoint {
            manager.ensureLayout(for: container)
            let glyph = manager.glyphIndexForCharacter(at: index)
            let rect = manager.boundingRect(forGlyphRange: .init(location: glyph, length: 1), in: container)
            return .init(x: rect.midX + editor.textContainerOrigin.x, y: rect.midY + editor.textContainerOrigin.y)
        }
        func hover(_ p: NSPoint) {
            guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: editor.convert(p, to: nil),
                    modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 0, pressure: 0) else { return }
            editor.mouseMoved(with: event)
        }
        func click(_ p: NSPoint) {
            guard editor.lists.hit(at: p, in: editor) != nil,
                  let event = NSEvent.mouseEvent(with: .leftMouseDown, location: editor.convert(p, to: nil),
                    modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            editor.mouseDown(with: event)
        }
        func color(_ index: Int) -> NSColor? {
            manager.temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
        }
        defaults.removeObject(forKey: "hasClickedListMarker")
        setPreference(.lists, false)
        checks.append(("listHintDisabled", !statusLabel.stringValue.contains("点 1、")))
        setPreference(.lists, true)
        for (name, prefix, next) in [("period", "009. ", "010. "), ("dash", "- ", "- "), ("bullet", "• ", "• ")] {
            replace(prefix + "待办")
            editor.insertNewline(nil)
            let continued = editor.string == prefix + "待办\n" + next
            editor.insertNewline(nil)
            checks.append((name + "Return", continued && editor.string == prefix + "待办\n"))
        }
        let sample = """
        1、确认 QuickNote 左右贴边与置顶常驻交互
        2. 整理会议记录
        ---
        3、核对各项需求和排期，确认后将测试结果同步给产品和研发团队
        -  检查图片预览
        • 更新使用说明
        """
        replace(sample)
        let start = (sample as NSString).range(of: "3、").location
        let dash = (sample as NSString).range(of: "-  ").location
        let p = point(start+1)
        checks.append(("listHint", statusLabel.stringValue.contains("· 点 1、可划掉")))
        checks.append(("listHotspot", editor.lists.hit(at: point(dash), in: editor) != nil
            && editor.lists.hit(at: point(dash+1), in: editor) == nil && editor.lists.hit(at: point(start+2), in: editor) == nil))
        checks.append(("markerColor", color(start) == NSColor(hex: 0x6E665B) && color(dash+1) == nil))
        capture(root, "list-idle")
        hover(point(0))
        capture(root, "list-first")
        hover(p)
        checks.append(("listHover", color(start) == NSColor(hex: 0xA66B20) && color(0) == NSColor(hex: 0x6E665B)
            && store.crossedItems.isEmpty && store.text == sample))
        checks.append(("markerCursor", NSCursor.current == NSCursor.pointingHand))
        capture(root, "list-hover")
        hover(point(start+2))
        checks.append(("markerExit", NSCursor.current == NSCursor.iBeam && color(start) == NSColor(hex: 0x6E665B)))
        hover(p)
        click(p)
        checks.append(("listHintDismissed", defaults.bool(forKey: "hasClickedListMarker") && !statusLabel.stringValue.contains("点 1、")))
        checks.append(("listCompleted", color(start) == NSColor(hex: 0xB4ACA0) && store.crossedItems == [start]
            && NoteStore.plainText(store.text, images: store.images) == sample))
        capture(root, "list-completed")
        loadSheet()
        hover(p)
        checks.append(("listRestorePreview", color(start) == NSColor(hex: 0xA66B20) && color(start+2) == nil
            && store.crossedItems == [start]))
        capture(root, "list-restore")
        setPreference(.lists, false)
        checks.append(("listDisabled", color(start) == nil && editor.lists.hit(at: p, in: editor) == nil))
        editor.setSelectedRange(.init(location: sample.utf16.count, length: 0))
        editor.insertNewline(nil)
        checks.append(("listDisabledReturn", editor.string == sample + "\n" && store.crossedItems == [start]))
        setPreference(.lists, true)
        checks.append(("listReenabled", color(start) == NSColor(hex: 0xB4ACA0) && !statusLabel.stringValue.contains("点 1、")))
        click(p)
        checks.append(("listRestored", store.crossedItems.isEmpty && color(start) == NSColor(hex: 0x6E665B)))
        return checks
    }
    private func checkSheetWorkflow(capture: (NSView, String) -> Void) -> String {
        guard let store else { return "store=false\n" }
        var checks: [(String, Bool)] = []
        func compactHandle() -> Bool {
            abs(handle.frame.width-29.4) < 1 && abs(handle.frame.height-50.4) < 1
        }
        setPreference(.dockLeft, true)
        checks.append(("leftDock", compactHandle() && abs(handle.frame.minX-currentScreen.visibleFrame.minX) < 0.5 && abs(panel.frame.minX-handle.frame.minX) < 0.5 && abs(panel.frame.width-412) < 0.5 && abs(panel.frame.height-520) < 0.5))
        setPreference(.dockLeft, false)
        checks.append(("rightDock", abs(panel.frame.maxX-currentScreen.visibleFrame.maxX) < 0.5 && abs(panel.frame.width-412) < 0.5 && abs(panel.frame.height-520) < 0.5 && abs(handle.frame.maxX-currentScreen.visibleFrame.maxX) < 0.5 && compactHandle()))
        pinButton.performClick(nil)
        clickedOutside()
        checks.append(("pinned", pinned && panel.isVisible))
        toggle(); checks.append(("pinResets", !pinned && !panel.isVisible))
        showPanel()
        checks += checkListWorkflow(capture: capture)
        setPreference(.ruled, true)
        editor.selectAll(nil); editor.insertText("1、第一项", replacementRange: editor.selectedRange())
        editor.insertNewline(nil)
        checks.append(("numberedReturn", editor.string == "1、第一项\n2、"))
        editor.insertNewline(nil)
        checks.append(("emptyItemExits", editor.string == "1、第一项\n"))
        let atEnd = editor.selectedRange()
        editor.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0), replacementRange: atEnd)
        checks.append(("markedTextIsTransient", editor.hasMarkedText() && !store.text.contains("zhong")))
        checks.append(("noMarkerDuringComposition", editor.lists.hit(at: .init(x: 23, y: 26), in: editor) == nil))
        editor.insertText("中文", replacementRange: editor.markedRange())
        checks.append(("imeCommit", !editor.hasMarkedText() && store.text == "1、第一项\n中文"))
        if let lm = editor.layoutManager, let tc = editor.textContainer {
            lm.ensureLayout(for: tc)
            let r = lm.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: tc)
            let point = editor.convert(.init(x: r.midX+editor.textContainerOrigin.x, y: r.midY+editor.textContainerOrigin.y), to: nil)
            if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { editor.mouseDown(with: click) }
        }
        checks.append(("crossedItem", store.crossedItems == [0] && store.text == editor.string))
        capture(panel.contentView!, "ruled-list")
        setPreference(.ruled, false)
        // Reopen the saved sheet so the synthetic inputs above are outside the button's undo history.
        loadSheet()
        dividerButton.performClick(nil)
        checks.append(("dividerAtStart", store.text == "---\n1、第一项\n中文" && store.crossedItems == [4] && editor.selectedRange().location == 4))
        editor.undoManager?.undo()
        checks.append(("dividerUndo", store.text == "1、第一项\n中文" && store.crossedItems == [0]))
        editor.undoManager?.redo()
        checks.append(("dividerRedo", store.text == "---\n1、第一项\n中文" && store.crossedItems == [4]))
        editor.setSelectedRange(.init(location: 3, length: 0))
        editor.insertNewline(nil)
        checks.append(("dividerReturn", store.text == "---\n\n1、第一项\n中文" && store.crossedItems == [5] && editor.selectedRange().location == 4))
        dividerButton.performClick(nil)
        checks.append(("dividerEmptyLine", store.text == "---\n---\n\n1、第一项\n中文" && store.crossedItems == [9] && editor.selectedRange().location == 8))
        editor.setSelectedRange(.init(location: 0, length: 9))
        editor.insertText("计划\n", replacementRange: editor.selectedRange())
        editor.setSelectedRange(.init(location: 2, length: 0))
        dividerButton.performClick(nil)
        let original = store.text
        checks.append(("dividerAfterText", original == "计划\n---\n\n1、第一项\n中文" && store.crossedItems == [8] && editor.selectedRange().location == 7))
        checks.append(("dividerExport", NoteStore.plainText(original, images: editor.savedImages) == original))
        editor.setSelectedRange(.init(location: 6, length: 0))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        capture(panel.contentView!, "divider-focus")
        editor.setSelectedRange(.init(location: original.utf16.count, length: 0))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        capture(panel.contentView!, "divider-normal")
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
        checks.append(("putBack", store.text == original && store.crossedItems == [8] && panel.isVisible))
        checks.append(("newSheetProtected", (try? store.archiveEntries().contains { $0.isTear && $0.title == "需要保护的新草稿" }) == true))
        checks += checkPaperLayout(capture: capture)
        checks += checkTools(capture: capture)
        return checks.map { "\($0.0)=\($0.1)\n" }.joined()
    }
    private func checkPaperLayout(capture: (NSView, String) -> Void) -> [(String, Bool)] {
        var checks: [(String, Bool)] = []
        editor.selectAll(nil)
        let sample = "命令输出的内容就不包含敏感信息\n\n脱敏方案\n\n自建机房方案（订阅）\n\n成本"
        editor.insertText(sample, replacementRange: editor.selectedRange())
        editor.stopInk()
        capture(panel.contentView!, "caret-chinese")
        setPreference(.inkMotion, false)
        capture(panel.contentView!, "caret-no-motion")
        setPreference(.inkMotion, true)
        if let manager = editor.layoutManager, let container = editor.textContainer {
            func row(_ index: Int) -> NSRect {
                manager.ensureLayout(for: container)
                return manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: index), effectiveRange: nil)
            }
            let last = sample.utf16.count-1
            let baseline = manager.location(forGlyphAt: manager.glyphIndexForCharacter(at: last)).y
            checks.append(("centeredCaret", abs(baseline-6-row(last).height/2) < 1 && row(last).minY == 6*28))
            editor.selectAll(nil)
            let long = "  " + String(repeating: "-", count: 100) + "\t"
            editor.insertText(long + "\n段落", replacementRange: editor.selectedRange())
            checks.append(("singleDividerRow", row(0).height == 28 && row(long.utf16.count+1).minY == 28))
            editor.setSelectedRange(.init(location: 0, length: 0))
            editor.insertText("文", replacementRange: editor.selectedRange())
            checks.append(("wrappingRestored", row(long.utf16.count+2).minY > 28))
            editor.selectAll(nil)
            editor.insertText("", replacementRange: editor.selectedRange())
            for _ in 0..<3 { editor.insertText("-", replacementRange: editor.selectedRange()) }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
            func hiddenMarker() -> Bool {
                (manager.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor) == .clear
            }
            checks.append(("typedDivider", editor.string == "---" && hiddenMarker()))
            editor.deleteBackward(nil)
            checks.append(("dividerBackspace", editor.string == "--" && !hiddenMarker()))
            editor.selectAll(nil)
            editor.insertText("前📝后", replacementRange: editor.selectedRange())
            editor.setSelectedRange(.init(location: 3, length: 0))
            dividerButton.performClick(nil)
            checks.append(("dividerMiddle", editor.string == "前📝\n---\n后" && editor.selectedRange().location == 8))
            editor.setSelectedRange(.init(location: 9, length: 0))
            dividerButton.performClick(nil)
            checks.append(("dividerEnd", editor.string == "前📝\n---\n后\n---\n" && editor.selectedRange().location == 14))
            editor.insertText("下一行", replacementRange: editor.selectedRange())
            checks.append(("dividerFollowingLine", row(14).minY == 112 && row(14).height == 28 && editor.selectedRange().location == 17))
            editor.stopInk()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            capture(panel.contentView!, "divider-multiple")
        }
        return checks
    }
    func capturePreview() {
        guard let root = panel.contentView, let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: bitmap)
        let path = store!.directory.appendingPathComponent("preview.png")
        try? bitmap.representation(using: .png, properties: [:])?.write(to: path)
    }
}

extension AppDelegate {
    private func checkTools(capture: (NSView, String) -> Void) -> [(String, Bool)] {
        guard let store, let root = panel.contentView else { return [("tools", false)] }
        var checks: [(String, Bool)] = []
        func button(_ title: String, in view: NSView) -> PaperButton? {
            if let button = view as? PaperButton, button.title == title { return button }
            return view.subviews.lazy.compactMap { button(title, in: $0) }.first
        }
        func key(_ code: UInt16, _ char: String, _ flags: NSEvent.ModifierFlags = [], window: NSWindow? = nil) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: (window ?? panel).windowNumber, context: nil, characters: char,
                charactersIgnoringModifiers: char, isARepeat: false, keyCode: code)!
            if directInput && window == nil {
                if !handleFindKey(event) { editor.keyDown(with: event) }
            } else { NSApp.sendEvent(event) }
        }
        func pause(_ duration: TimeInterval) { RunLoop.current.run(until: Date(timeIntervalSinceNow: duration)) }
        func replace(_ text: String) {
            editor.selectAll(nil); editor.insertText(text, replacementRange: editor.selectedRange())
            editor.scrollToVisible(.init(x: 0, y: 0, width: 1, height: 1))
            editor.layoutManager?.ensureLayout(for: editor.textContainer!)
        }
        setPreference(.inkMotion, false)
        setPreference(.ruled, false)
        let sample = "1、确认 QuickNote 贴边与置顶交互\n2、Mock 环境支持 API 调用\n---\n- 核对接口超时阈值与压测报告\n- 接口文档 https://api.quicknote.app/v1。"
        replace(sample)
        editor.loadCrossedItems([0]); editor.didChangeText()
        let selection = NSRange(location: 3, length: 9)
        editor.setSelectedRange(selection)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        editor.tools.pasteboard = board
        editor.updatePaperHover(at: .init(x: 88, y: 50))
        capture(root, "block-copy")
        let copy = button("仅未完成", in: editor)
        if let copy {
            let center = copy.convert(NSPoint(x: copy.bounds.midX, y: copy.bounds.midY), to: nil)
            checks.append(("copyHitTest", root.hitTest(center) === copy))
            func mouse(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            if directInput { copy.performClick(nil) }
            else {
                // AppKit tracks the queued mouse-up inside sendEvent. Timestamp the press first.
                let down = mouse(.leftMouseDown)
                NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
                NSApp.sendEvent(down)
                pause(0.05)
            }
        }
        checks.append(("copyMixed", board.string(forType: .string) == "2、Mock 环境支持 API 调用" && copy?.title == "已复制"
                       && panel.firstResponder === editor && editor.selectedRange() == selection))
        capture(root, "block-feedback")
        pause(1.56)
        checks.append(("copyFeedbackReset", copy?.title == "仅未完成"))
        editor.setSelectedRange(.init(location: 0, length: 0))
        let linkPoint = NSPoint(x: 130, y: 138)
        editor.updatePaperHover(at: linkPoint)
        capture(root, "paper-link")
        let linkCopy = button("复制", in: editor)
        if let linkCopy {
            let p = linkCopy.convert(NSPoint(x: linkCopy.bounds.midX, y: linkCopy.bounds.midY), to: editor)
            editor.updatePaperHover(at: .init(x: 130, y: 123))
            pause(0.06)
            editor.updatePaperHover(at: p)
            pause(0.16)
            checks.append(("linkHoverBridge", button("复制", in: editor) === linkCopy))
        }
        linkCopy?.performClick(nil)
        let link = "https://api.quicknote.app/v1"
        checks.append(("linkCopy", board.string(forType: .string) == link && linkCopy?.title == "已复制"))
        var opened = [String]()
        editor.tools.openURL = { opened.append($0.absoluteString) }
        button("打开链接", in: editor)?.performClick(nil)
        for flags: NSEvent.ModifierFlags in [.command, .control] {
            let event = NSEvent.mouseEvent(with: .leftMouseDown, location: editor.convert(linkPoint, to: nil),
                modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            if directInput { editor.mouseDown(with: event) } else { NSApp.sendEvent(event) }
        }
        checks.append(("openLinks", opened == [link, link, link]))
        editor.updatePaperHover(at: nil)
        pause(0.2)
        checks.append(("linkDismiss", button("打开链接", in: editor) == nil))
        key(3, "f", .command)
        pause(0.2)
        capture(root, "paper-find-empty")
        checks.append(("findFocus", !findBar.isHidden && findBar.field.currentEditor() != nil))
        findBar.field.currentEditor()?.insertText("api")
        capture(root, "paper-find")
        func count(_ value: String) -> Bool { findBar.subviews.contains { ($0 as? NSTextField)?.stringValue == value } }
        checks.append(("findMatches", count("1/2")))
        key(36, "\r")
        checks.append(("findNext", count("2/2")))
        key(36, "\r", .shift)
        checks.append(("findPrevious", count("1/2")))
        key(53, "\u{1b}")
        checks.append(("findEscape", findBar.isHidden && findBar.field.stringValue.isEmpty && panel.firstResponder === editor && panel.isVisible))
        key(53, "\u{1b}")
        checks.append(("secondEscape", !panel.isVisible))
        showPanel()
        let before = try? store.archiveEntries().map(\.url)
        tearButton.performClick(nil)
        undoTearButton.performClick(nil)
        pause(0.7)
        checks.append(("tearUndo", !tearing && store.text == sample && editor.savedCrossedItems == [0]
                       && panel.firstResponder === editor && (try? store.archiveEntries().map(\.url)) == before))
        tearButton.performClick(nil)
        pause(0.7)
        capture(root, "tear-notice")
        archiveLink.performClick(nil)
        if let archive = archiveController, let window = archive.window, let content = window.contentView {
            window.makeFirstResponder(archive.search.field)
            let input = archive.search.field.currentEditor()
            input?.insertText("quicknote")
            capture(content, "archive-filter")
            checks.append(("archiveFocus", input != nil && input === archive.search.field.currentEditor()))
            input?.selectAll(nil); input?.insertText("zzzzzzz")
            capture(content, "archive-empty")
            checks.append(("archiveEmpty", button("清除搜索条件", in: content) != nil))
            key(53, "\u{1b}", window: window)
            checks.append(("archiveEscape", archive.search.field.stringValue.isEmpty && window.isVisible))
            archive.close()
        }
        undoTearButton.performClick(nil)
        replace("开头\n" + String(repeating: "测试换行\n", count: 30) + "定位目标\n" + String(repeating: "结尾\n", count: 15))
        key(3, "f", .control)
        findBar.field.currentEditor()?.insertText("目标")
        pause(0.35)
        let offset = 12 + 31*28 - editor.visibleRect.minY
        checks.append(("findScroll", abs(offset - editor.visibleRect.height*0.35) < 3))
        capture(root, "paper-scrolled")
        showFind(false)
        replace("https://example.com")
        editor.updatePaperHover(at: .init(x: 35, y: 22))
        if let open = button("打开链接", in: editor) {
            checks.append(("linkFlipped", open.convert(open.bounds, to: editor).minY >= 44))
        } else { checks.append(("linkFlipped", false)) }
        checks.append(("wholeSheet", button("复制全文", in: editor) != nil && button("仅未完成", in: editor) == nil))
        tearButton.performClick(nil)
        pause(5.1)
        checks.append(("tearExpired", noticeTimer == nil && archiveLink.isHidden && editor.isEditable && store.text.isEmpty))
        return checks
    }
}
