import AppKit
import Carbon
import ServiceManagement
import QuickNoteCore

let ink = PaperIdentity.ink
let muted = PaperIdentity.muted
let line = PaperIdentity.rule
let chrome = PaperIdentity.paper
func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }

final class NotePanel: NSPanel {
    var acceptsEditingFocus = true
    override var canBecomeKey: Bool { acceptsEditingFocus }
    override var canBecomeMain: Bool { false }
}
/// Keep the document and its wrapping container tied to the visible paper width.
final class PaperScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let text = documentView as? NSTextView, contentSize.width > 0 else { return }
        let width = contentSize.width
        text.minSize.width = width
        text.maxSize.width = width
        if abs(text.frame.width-width) > 0.5 {
            text.setFrameSize(NSSize(width: width, height: text.frame.height))
        }
        text.textContainer?.containerSize = NSSize(width: max(1, width-2*text.textContainerInset.width), height: .greatestFiniteMagnitude)
        // Earlier versions could leave a horizontal offset in the clip view.
        if contentView.bounds.minX != 0 {
            contentView.scroll(to: NSPoint(x: 0, y: contentView.bounds.minY))
            reflectScrolledClipView(contentView)
        }
    }
}
final class PaperView: CottonTextView {
    var escape: (() -> Void)?
    var store: NoteStore?
    var previewImage: ((Int) -> Void)?
    var imagePasteFailed: ((String) -> Void)?
    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() { super.cancelOperation(sender) } else { escape?() }
    }
    override func paste(_ sender: Any?) {
        if !pasteImage(from: .general) { pasteAsPlainText(sender) }
    }
    @discardableResult func pasteImage(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable, let store else { return false }
        let file = pasteboard.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
        let type = pasteboard.availableType(from: PaperImage.pasteboardTypes)
        let fileData = file.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        let original = fileData.flatMap { PaperImage.thumbnail(from: $0) != nil ? $0 : nil }
        guard original != nil || type != nil else { return false }
        guard let data = original ?? type.flatMap({ pasteboard.data(forType: $0) }), let thumbnail = PaperImage.thumbnail(from: data) else {
            if pasteboard.string(forType: .string) != nil { return false }
            imagePasteFailed?("剪贴板中的图片无法读取。"); return true
        }
        do {
            let id = try store.storeImage(data)
            let selection = selectedRange()
            let text = string as NSString
            let breaks = CharacterSet.newlines
            let needsBreak = selection.location > 0 && text.rangeOfCharacter(from: breaks, options: [], range: NSRange(location: selection.location - 1, length: 1)).location == NSNotFound
            let insertion = NSMutableAttributedString(string: needsBreak ? "\n" : "", attributes: typingAttributes)
            insertion.append(NSAttributedString(attachment: PaperImage(id: id, thumbnail: thumbnail, filename: original == nil ? nil : file?.lastPathComponent, medium: preference(.mediumImages))))
            insertion.append(NSAttributedString(string: "\n", attributes: typingAttributes))
            breakUndoCoalescing()
            insertText(insertion, replacementRange: selection)
            breakUndoCoalescing()
            undoManager?.setActionName("粘贴图片")
        } catch { imagePasteFailed?(error.localizedDescription) }
        return true
    }
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), NSPasteboard.general.availableType(from: PaperImage.pasteboardTypes) != nil { return isEditable }
        return super.validateUserInterfaceItem(item)
    }
    var savedImages: [NoteStore.ImageRun] {
        guard let storage = textStorage else { return [] }
        var images: [NoteStore.ImageRun] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let image = value as? PaperImage else { return }
            for location in range.location..<NSMaxRange(range) { images.append(.init(location: location, id: image.id, filename: image.filename)) }
        }
        return images
    }
    func loadImages(_ images: [NoteStore.ImageRun]) {
        guard let storage = textStorage else { return }
        storage.beginEditing()
        for image in images {
            storage.addAttribute(.attachment, value: PaperImage(id: image.id, thumbnail: store?.imageData(for: image.id).flatMap(PaperImage.thumbnail), filename: image.filename, medium: preference(.mediumImages)), range: NSRange(location: image.location, length: 1))
        }
        storage.endEditing()
    }
    func refreshImageDensity() {
        guard let storage = textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        storage.enumerateAttribute(.attachment, in: range) { value, _, _ in
            (value as? PaperImage)?.medium = preference(.mediumImages)
        }
        layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        needsDisplay = true
    }
    func imageIndex(at point: NSPoint) -> Int? {
        guard let manager = layoutManager, let container = textContainer, let storage = textStorage else { return nil }
        manager.ensureLayout(for: container)
        let origin = textContainerOrigin
        let point = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = manager.glyphIndex(for: point, in: container)
        guard glyph < manager.numberOfGlyphs,
              manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point) else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        return storage.attribute(.attachment, at: index, effectiveRange: nil) is PaperImage ? index : nil
    }
    override func mouseDown(with event: NSEvent) {
        if !hasMarkedText(), event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let index = imageIndex(at: convert(event.locationInWindow, from: nil)),
           textStorage?.attribute(.attachment, at: index, effectiveRange: nil) is PaperImage {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: index, length: 1))
            previewImage?(index)
            return
        }
        super.mouseDown(with: event)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let index = imageIndex(at: convert(event.locationInWindow, from: nil)) else { return super.menu(for: event) }
        let menu = NSMenu()
        for (title, action) in [("复制图片", #selector(copyImageFromMenu)), ("删除图片", #selector(deleteImageFromMenu))] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self; item.tag = index
            if action == #selector(deleteImageFromMenu), !isEditable { menu.removeItem(item) }
        }
        return menu
    }
    @objc private func copyImageFromMenu(_ sender: NSMenuItem) { _ = copyImage(at: sender.tag) }
    @objc private func deleteImageFromMenu(_ sender: NSMenuItem) {
        guard isEditable, !hasMarkedText(), let storage = textStorage, sender.tag < storage.length,
              storage.attribute(.attachment, at: sender.tag, effectiveRange: nil) is PaperImage else { return }
        let text = string as NSString
        let startsLine = sender.tag == 0 || text.character(at: sender.tag - 1) == 10
        let endsLine = sender.tag + 1 < text.length && text.character(at: sender.tag + 1) == 10
        breakUndoCoalescing()
        insertText("", replacementRange: NSRange(location: sender.tag, length: startsLine && endsLine ? 2 : 1))
        breakUndoCoalescing()
        undoManager?.setActionName("删除图片")
    }
    private func copyImage(at index: Int) -> Bool {
        guard let storage = textStorage, index < storage.length,
              let image = storage.attribute(.attachment, at: index, effectiveRange: nil) as? PaperImage,
              let data = store?.imageData(for: image.id), let bitmap = NSImage(data: data) else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.writeObjects([bitmap])
    }
    override func copy(_ sender: Any?) {
        let selection = selectedRange()
        let images = savedImages.filter { NSLocationInRange($0.location, selection) }
        guard !images.isEmpty else { super.copy(sender); return }
        if selection.length == 1, copyImage(at: selection.location) { return }
        let text = (string as NSString).substring(with: selection)
        let relative = images.map { NoteStore.ImageRun(location: $0.location - selection.location, id: $0.id) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(NoteStore.plainText(text, images: relative), forType: .string)
    }
    override func cut(_ sender: Any?) {
        let selection = selectedRange()
        guard savedImages.contains(where: { NSLocationInRange($0.location, selection) }) else { super.cut(sender); return }
        guard isEditable, !hasMarkedText() else { return }
        copy(sender)
        breakUndoCoalescing(); insertText("", replacementRange: selection); breakUndoCoalescing()
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) && !event.modifierFlags.contains(.option) && !event.modifierFlags.contains(.control) {
            switch event.charactersIgnoringModifiers {
            case "a": selectAll(nil); return true
            case "c": copy(nil); return true
            case "v": paste(nil); return true
            case "x": cut(nil); return true
            case "z": if event.modifierFlags.contains(.shift) { undoManager?.redo() } else { undoManager?.undo() }; return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
final class HandleView: NSView {
    static let restingWidth: CGFloat = 29.4
    static let expandedWidth: CGFloat = 85.4
    static let paperHeight: CGFloat = 50.4
    var left = false { didSet { needsDisplay = true } }
    var clicked: (() -> Void)?
    var moved: ((CGFloat) -> Void)?
    var finishedDrag: (() -> Void)?
    private var start: NSPoint?
    private var originY: CGFloat = 0
    private var dragging = false
    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "记一下 · 悬停预览，点击落笔，上下拖动"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("记一下，悬停自动展开，点击后编辑，可上下拖动")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool { clicked?(); return true }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize); needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if left {
            let mirror = NSAffineTransform()
            mirror.translateX(by: bounds.width, yBy: 0)
            mirror.scaleX(by: -1, yBy: 1)
            mirror.concat()
        }
        let scale = NSAffineTransform()
        scale.scale(by: 0.7)
        scale.concat()
        let rect = NSRect(x: 0, y: 0, width: bounds.width/0.7, height: bounds.height/0.7)
        let paper = NSBezierPath()
        paper.move(to: NSPoint(x: rect.maxX, y: 0))
        paper.line(to: NSPoint(x: 16, y: 0))
        paper.curve(to: NSPoint(x: 0, y: 16), controlPoint1: NSPoint(x: 5, y: 0), controlPoint2: NSPoint(x: 0, y: 5))
        paper.line(to: NSPoint(x: 0, y: rect.height-16))
        paper.curve(to: NSPoint(x: 16, y: rect.height), controlPoint1: NSPoint(x: 0, y: rect.height-5), controlPoint2: NSPoint(x: 5, y: rect.height))
        paper.line(to: NSPoint(x: rect.maxX, y: rect.height))
        paper.close()
        PaperIdentity.paper.setFill()
        paper.fill()

        let fold = NSBezierPath()
        fold.move(to: NSPoint(x: 1, y: 13))
        fold.line(to: NSPoint(x: 11, y: 13))
        fold.curve(to: NSPoint(x: 14, y: 10), controlPoint1: NSPoint(x: 13, y: 13), controlPoint2: NSPoint(x: 14, y: 12))
        fold.line(to: NSPoint(x: 14, y: 1))
        fold.curve(to: NSPoint(x: 1, y: 13), controlPoint1: NSPoint(x: 6, y: 3), controlPoint2: NSPoint(x: 2, y: 7))
        NSColor(hex: 0xDFD6C5).setFill()
        fold.fill()
        PaperIdentity.drawMark(in: NSRect(x: 11, y: (rect.height-23)/2, width: 23, height: 23))

        let progress = max(0, min(1, (bounds.width-Self.restingWidth)/(Self.expandedWidth-Self.restingWidth)))
        if progress > 0 {
            ("记一下" as NSString).draw(at: NSPoint(x: 45, y: (rect.height-19)/2), withAttributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .medium),
                .foregroundColor: PaperIdentity.ink.withAlphaComponent(progress)
            ])
        }
    }
    override func mouseDown(with event: NSEvent) { start = NSEvent.mouseLocation; originY = window?.frame.minY ?? 0; dragging = false }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let delta = NSEvent.mouseLocation.y - start.y
        if abs(delta) > 4 { dragging = true }
        if dragging { moved?(originY + delta) }
    }
    override func mouseUp(with event: NSEvent) { if dragging { finishedDrag?() } else { clicked?() }; start = nil }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSWindowDelegate, NSMenuDelegate {
    lazy var updater = UpdateController(app: self)
    var settingsController: SettingsWindowController?
    var store: NoteStore?
    let defaults: UserDefaults = {
        if let index = CommandLine.arguments.firstIndex(of: "--data-dir"), index + 1 < CommandLine.arguments.count {
            return UserDefaults(suiteName: "QuickNote.Isolated." + URL(fileURLWithPath: CommandLine.arguments[index + 1]).lastPathComponent)!
        }
        return .standard
    }()
    var panel: NotePanel!
    var handle: NSPanel!
    var handleView: HandleView!
    var pinned = false
    var pinButton: PaperButton!
    var soundButton: PaperButton!
    var tearButton: PaperButton!
    var archiveLink: PaperButton!
    var archiveController: ArchiveWindowController?
    var noticeTimer: Timer?
    var tearing = false
    var editor: PaperView!
    var placeholder: NSTextField!
    var statusLabel: NSTextField!
    var saveIcon: NSImageView!
    var statusItem: NSStatusItem!
    var previousApp: NSRunningApplication?
    var globalMouse: Any?
    var localMouse: Any?
    var localKey: Any?
    var hotKey: EventHotKeyRef?
    var hotHandler: EventHandlerRef?
    var dirty = false
    var inDialog = false
    var imagePreview: ImageWindowController?
    var saveTimer: Timer?
    var drawerInteraction = DrawerInteraction()
    var hoverTimer: Timer?
    var currentScreen: NSScreen { handle?.screen ?? NSScreen.main ?? NSScreen.screens[0] }
    var preview: Bool { CommandLine.arguments.contains("--preview") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !CommandLine.arguments.contains("--data-dir") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.updater.check(automatic: true) }
        }
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .aqua)
        buildApplicationMenu()
        let root: URL
        if let index = CommandLine.arguments.firstIndex(of: "--data-dir"), index + 1 < CommandLine.arguments.count {
            root = URL(fileURLWithPath: CommandLine.arguments[index + 1])
        } else {
            root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("QuickNote", isDirectory: true)
        }
        do { store = try NoteStore(directory: root) } catch { alert("无法打开记录目录", error.localizedDescription) }
        defaults.removeObject(forKey: "pinned")
        defaults.register(defaults: PaperPreference.initial)
        buildPanel(); buildHandle(); buildStatusMenu()
        if !CommandLine.arguments.contains("--settings-preview") && !CommandLine.arguments.contains("--paper-preview") { registerShortcut(defaults.integer(forKey: "shortcut")) }
        if let message = store?.recoveryMessage { statusLabel.stringValue = message; statusLabel.textColor = NSColor(hex: 0x92400e) }
        globalMouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.clickedOutside() }
        }
        localMouse = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            if let self {
                if event.window == self.panel {
                    self.commitPreview()
                }
                else if event.window != self.handle { self.clickedOutside() }
            }
            return event
        }
        localKey = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.window === self.panel, self.panel.isKeyWindow, self.panel.firstResponder === self.editor,
               self.editor.handleFontSizeShortcut(event) { return nil }
            let index = self.defaults.integer(forKey: "shortcut")
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let matches = (index == 0 && event.keyCode == 49 && flags == .option) || (index == 1 && event.keyCode == 38 && flags == [.command, .shift]) || (index == 2 && event.keyCode == 40 && flags == [.command, .shift])
            if matches { DispatchQueue.main.async { self.toggle() }; return nil }
            return event
        }
        if !CommandLine.arguments.contains("--settings-preview") && !CommandLine.arguments.contains("--paper-preview") {
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkHover() }
            timer.tolerance = 0.03
            RunLoop.main.add(timer, forMode: .common)
            hoverTimer = timer
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(deactivated), name: NSApplication.didResignActiveNotification, object: nil)
        if preview || !defaults.bool(forKey: "hasLaunched") { showPanel(); defaults.set(true, forKey: "hasLaunched") }
        if CommandLine.arguments.contains("--settings-preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.captureSettingsPreview() }
        }
        if CommandLine.arguments.contains("--paper-preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.capturePaperPreview() }
        }
        if preview {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.capturePreview() }
        }
    }
    func buildApplicationMenu() {
        let main = NSMenu()
        let app = NSMenuItem(); let appMenu = NSMenu(); app.submenu = appMenu
        appMenu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 QuickNote", action: #selector(quit), keyEquivalent: "q").target = self
        main.addItem(app)
        let edit = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "编辑"); edit.submenu = menu
        for (title, selector, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            menu.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "放大字体", action: #selector(FontSizingTextView.enlargeSelectedText(_:)), keyEquivalent: "+")
        menu.addItem(withTitle: "缩小字体", action: #selector(FontSizingTextView.shrinkSelectedText(_:)), keyEquivalent: "-")
        main.addItem(edit); NSApp.mainMenu = main
    }
    func label(_ text: String, size: CGFloat = 12, color: NSColor = muted) -> NSTextField {
        let v = NSTextField(labelWithString: text); v.font = .systemFont(ofSize: size); v.textColor = color; v.translatesAutoresizingMaskIntoConstraints = false; return v
    }
    func enabled(_ key: PaperPreference) -> Bool { defaults.bool(forKey: key.rawValue) }

    func setPreference(_ key: PaperPreference, _ value: Bool) {
        defaults.set(value, forKey: key.rawValue)
        switch key {
        case .dockLeft:
            handleView.left = value
            positionHandle(on: currentScreen)
            if panel.isVisible { panel.setFrame(drawerFrame(), display: true) }
        case .sound:
            soundButton.image = symbol(value ? "speaker.wave.2" : "speaker.slash")
            soundButton.toolTip = value ? "关闭纸笔声音" : "开启纸笔声音"
        case .mediumImages: editor.refreshImageDensity()
        case .inkMotion: editor.stopInk()
        default: break
        }
        editor.needsDisplay = true
    }

    func buildPanel() {
        panel = NotePanel(contentRect: .init(x: 0, y: 0, width: 320, height: 310), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "速记"; panel.identifier = NSUserInterfaceItemIdentifier("QuickNoteEditor")
        panel.isFloatingPanel = true; panel.hidesOnDeactivate = false; panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.delegate = self
        let root = PaperSurface(chrome, radius: 18)
        panel.contentView = root
        paperLabel("速记", .init(x: 16, y: 12, width: 160, height: 24), in: root, size: 15.5, weight: .semibold)
        soundButton = PaperButton("纸笔声音", icon: enabled(.sound) ? "speaker.wave.2" : "speaker.slash", style: .icon) { [weak self] in
            guard let self else { return }
            self.setPreference(.sound, !self.enabled(.sound))
            self.settingsController?.showCurrentPage()
        }
        pinButton = PaperButton("临时置顶", icon: "pin", style: .icon) { [weak self] in
            guard let self else { return }; self.setPinned(!self.pinned)
        }
        let close = PaperButton("收起", icon: "xmark", style: .icon) { [weak self] in self?.hideAction() }
        for (index, button) in [soundButton!, pinButton!, close].enumerated() {
            button.frame = .init(x: 216 + index*31, y: 9, width: 28, height: 28)
            button.toolTip = button.title; button.contentTintColor = muted; root.addSubview(button)
        }
        root.addSubview(PaperSurface(line, frame: .init(x: 15, y: 45, width: 290, height: 1)))
        let scroll = PaperScrollView(frame: .init(x: 0, y: 46, width: 320, height: 220))
        scroll.autoresizingMask = [.width, .height]; scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false; scroll.horizontalScrollElasticity = .none
        scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.borderType = .noBorder; root.addSubview(scroll)
        editor = PaperView(frame: scroll.bounds)
        editor.preference = { [weak self] in self?.enabled($0) == true }
        editor.minSize = scroll.bounds.size
        editor.maxSize = .init(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true; editor.isHorizontallyResizable = false; editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true; editor.textContainer?.lineFragmentPadding = 0
        editor.isRichText = true; editor.importsGraphics = false; editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false; editor.isAutomaticDashSubstitutionEnabled = false
        editor.textContainerInset = .init(width: 20, height: 12)
        editor.insertionPointColor = ink; editor.backgroundColor = chrome
        editor.delegate = self; editor.store = store
        editor.isEditable = store != nil && store?.isBlocked == false
        editor.previewImage = { [weak self] in self?.showImagePreview(at: $0) }
        editor.imagePasteFailed = { [weak self] in self?.alert("无法粘贴图片", $0) }
        editor.escape = { [weak self] in if self?.pinned == false { self?.hideAction() } }
        scroll.documentView = editor; scroll.tile()
        placeholder = paperLabel("", .init(x: 19, y: 62, width: 281, height: 26), in: root, size: 15, color: NSColor(hex: 0xB5ADA1))
        placeholder.stringValue = "随时记下想法…"
        saveIcon = NSImageView(frame: .init(x: 16, y: 280, width: 13, height: 13))
        saveIcon.image = symbol("checkmark.circle"); saveIcon.contentTintColor = PaperIdentity.quiet; root.addSubview(saveIcon)
        statusLabel = paperLabel("自动保存", .init(x: 34, y: 278, width: 184, height: 20), in: root, color: PaperIdentity.quiet)
        archiveLink = PaperButton("查看留档", style: .quiet) { [weak self] in self?.showArchive() }
        archiveLink.frame = .init(x: 29, y: 276, width: 188, height: 29)
        archiveLink.contentTintColor = NSColor(hex: 0xA66B20); archiveLink.isHidden = true; root.addSubview(archiveLink)
        tearButton = PaperButton("撕纸换新", icon: "scissors", style: .quiet) { [weak self] in self?.tearSheet() }
        tearButton.frame = .init(x: 222, y: 276, width: 86, height: 29)
        tearButton.contentTintColor = muted; root.addSubview(tearButton)
        loadSheet()
        if store == nil { statusLabel.stringValue = "存储不可用 · 请先导出文字" }
    }

    func setPinned(_ value: Bool) {
        pinned = value
        pinButton.state = value ? .on : .off
        pinButton.toolTip = value ? "取消置顶" : "临时置顶"
        pinButton.contentTintColor = value ? PaperIdentity.accent : muted
        if !dirty && store != nil && store?.recoveryMessage == nil { statusLabel.stringValue = value ? "自动保存 · 已置顶" : "自动保存" }
    }

    func loadSheet() {
        editor.stopInk()
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 28; style.lineBreakMode = .byCharWrapping
        editor.defaultParagraphStyle = style
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: ink, .paragraphStyle: style]
        editor.textStorage?.setAttributedString(NSAttributedString(string: store?.text ?? "", attributes: attributes))
        editor.loadFontSizes(store?.fontSizes ?? [])
        editor.loadImages(store?.images ?? [])
        editor.loadCrossedItems(store?.crossedItems ?? [])
        editor.typingAttributes = attributes
        editor.undoManager?.removeAllActions()
        editor.setSelectedRange(.init(location: 0, length: 0))
        editor.scrollRangeToVisible(editor.selectedRange())
        placeholder.isHidden = !editor.string.isEmpty
        tearButton.isEnabled = !editor.string.isEmpty && store?.isBlocked == false
        dirty = false
    }

    func buildHandle() {
        handle = NSPanel(contentRect: NSRect(x: 0, y: 0, width: HandleView.restingWidth, height: HandleView.paperHeight), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        handle.level = .floating; handle.hidesOnDeactivate = false; handle.isOpaque = false; handle.backgroundColor = .clear; handle.hasShadow = false
        handle.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        handleView = HandleView(frame: NSRect(x: 0, y: 0, width: HandleView.restingWidth, height: HandleView.paperHeight)); handle.contentView = handleView
        handleView.left = enabled(.dockLeft)
        handleView.clicked = { [weak self] in self?.showPanel() }
        handleView.moved = { [weak self] y in
            guard let self else { return }; let area = self.currentScreen.visibleFrame
            self.handle.setFrameOrigin(NSPoint(x: self.enabled(.dockLeft) ? area.minX : area.maxX-self.handle.frame.width, y: min(max(y, area.minY+16), area.maxY-HandleView.paperHeight-16)))
        }
        handleView.finishedDrag = { [weak self] in
            guard let self else { return }; let area = self.currentScreen.visibleFrame
            self.defaults.set((self.handle.frame.midY-area.minY)/area.height, forKey: "handleFraction")
        }
        positionHandle(on: NSScreen.screens[0]); handle.orderFrontRegardless()
    }
    func positionHandle(on screen: NSScreen) {
        let area = screen.visibleFrame
        let fraction = defaults.object(forKey: "handleFraction") == nil ? 0.5 : defaults.double(forKey: "handleFraction")
        let y = min(max(area.minY + area.height * fraction - HandleView.paperHeight/2, area.minY+16), area.maxY-HandleView.paperHeight-16)
        let width = HandleView.restingWidth
        handle.setFrame(NSRect(x: enabled(.dockLeft) ? area.minX : area.maxX-width, y: y, width: width, height: HandleView.paperHeight), display: true)
    }
    func drawerFrame() -> NSRect {
        let area = currentScreen.visibleFrame
        let width = min(CGFloat(320), area.width-24)
        let height = min(CGFloat(310), area.height-32)
        let y = min(max(handle.frame.midY-height/2, area.minY+16), area.maxY-height-16)
        return .init(x: enabled(.dockLeft) ? area.minX : area.maxX-width, y: y, width: width, height: height)
    }
    func showPanel(asPreview: Bool = false) {
        let opening = !panel.isVisible
        if opening { previousApp = NSWorkspace.shared.frontmostApplication }
        let destination = drawerFrame()
        let animate = opening && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(animate ? destination.offsetBy(dx: enabled(.dockLeft) ? -24 : 24, dy: 0) : destination, display: true)
        panel.alphaValue = animate ? 0 : 1
        panel.contentView?.layoutSubtreeIfNeeded()
        editor.enclosingScrollView?.tile()
        handle.orderOut(nil)
        if asPreview {
            panel.acceptsEditingFocus = false
            panel.setAccessibilityHelp("悬停预览，点击后继续编辑")
            editor.isEditable = false
            panel.makeFirstResponder(nil)
            panel.orderFrontRegardless()
        } else {
            drawerInteraction.beginEditing()
            panel.acceptsEditingFocus = true
            panel.setAccessibilityHelp("正在编辑，鼠标移开仍可继续输入")
            editor.isEditable = store != nil && store?.isBlocked == false
            NSApp.activate(ignoringOtherApps: true); panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(editor)
        }
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().setFrame(destination, display: true)
                panel.animator().alphaValue = 1
            }
        }
        let location = min(max(0, defaults.integer(forKey: "selection")), (editor.string as NSString).length)
        editor.setSelectedRange(NSRange(location: location, length: 0)); editor.scrollRangeToVisible(editor.selectedRange())
    }
    func checkHover() {
        guard !inDialog, imagePreview?.window?.isVisible != true, archiveController?.window?.isVisible != true, settingsController?.window?.isVisible != true else { return }
        let pointer = NSEvent.mouseLocation
        let action = drawerInteraction.update(
            insideHandle: handle.frame.contains(pointer),
            insidePanel: panel.isVisible && panel.frame.contains(pointer),
            buttonDown: NSEvent.pressedMouseButtons != 0,
            now: ProcessInfo.processInfo.systemUptime)
        switch action {
        case .expandHandle: showPanel(asPreview: true)
        case .collapseHandle: _ = hidePanel(restoreFocus: false)
        case nil: break
        }
    }
    func commitPreview() {
        guard drawerInteraction.state == .hovered else { return }
        drawerInteraction.beginEditing()
        panel.acceptsEditingFocus = true
        editor.isEditable = store != nil && store?.isBlocked == false
        panel.setAccessibilityHelp("正在编辑，鼠标移开仍可继续输入")
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(editor)
    }
    @discardableResult func hidePanel(restoreFocus: Bool) -> Bool {
        guard panel.isVisible, !inDialog, !tearing, imagePreview?.window?.isVisible != true else { return false }
        if editor.hasMarkedText() { editor.unmarkText() }
        if dirty && !persist() { drawerInteraction.beginEditing(); panel.acceptsEditingFocus = true; panel.makeKeyAndOrderFront(nil); return false }
        let hadEditingFocus = drawerInteraction.state == .editing
        setPinned(false)
        drawerInteraction.didHide()
        defaults.set(editor.selectedRange().location, forKey: "selection")
        panel.orderOut(nil); handle.orderFrontRegardless()
        if restoreFocus && hadEditingFocus, let app = previousApp, app.processIdentifier != ProcessInfo.processInfo.processIdentifier { app.activate(options: []) }
        return true
    }
    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.panel.isKeyWindow, self.drawerInteraction.state == .editing else { return }
            self.clickedOutside()
        }
    }
    func clickedOutside() {
        let auxiliaryWindowVisible = imagePreview?.window?.isVisible == true
            || archiveController?.window?.isVisible == true
            || settingsController?.window?.isVisible == true
        guard !auxiliaryWindowVisible, panel.isVisible, !inDialog, !pinned, enabled(.collapseOnBlur) else { return }
        hidePanel(restoreFocus: false)
    }
    @objc func deactivated() {
        imagePreview?.close()
        clickedOutside()
    }
    @objc func hideAction() { hidePanel(restoreFocus: true) }
    @objc func menuToggle() { DispatchQueue.main.async { self.toggle() } }
    @objc func toggle() {
        if imagePreview?.window?.isVisible == true { imagePreview?.close(); return }
        if drawerInteraction.state == .hovered { showPanel() }
        else if panel.isVisible { hidePanel(restoreFocus: true) }
        else { showPanel() }
    }
    func textDidChange(_ notification: Notification) {
        placeholder.isHidden = !editor.string.isEmpty
        tearButton.isEnabled = !editor.string.isEmpty && editor.isEditable
        if editor.isComposing { return }
        dirty = true
        // Synchronous durable save per text change: no debounce window before closing.
        _ = persist()
        defaults.set(editor.selectedRange().location, forKey: "selection")
    }
    @discardableResult func persist() -> Bool {
        defer {
            saveIcon.image = symbol(dirty || store == nil || store?.isBlocked == true ? "exclamationmark.circle" : "checkmark.circle")
            saveIcon.contentTintColor = statusLabel.textColor
            settingsController?.refreshStatus()
        }
        guard !editor.isComposing else { return false }
        guard let store else { statusLabel.stringValue = "无法保存 · 请导出文字"; statusLabel.textColor = .systemRed; return false }
        do {
            try store.save(editor.string, fontSizes: editor.savedFontSizes, images: editor.savedImages, crossedItems: editor.savedCrossedItems); dirty = false
            statusLabel.stringValue = pinned ? "自动保存 · 已置顶" : "自动保存"; statusLabel.textColor = PaperIdentity.quiet; statusLabel.toolTip = nil
            saveTimer?.invalidate(); saveTimer = nil
            return true
        } catch {
            statusLabel.stringValue = "未保存 · 正在重试"; statusLabel.textColor = NSColor(hex: 0x881337)
            statusLabel.toolTip = error.localizedDescription
            if saveTimer == nil { saveTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in _ = self?.persist() } }
            return false
        }
    }
    func buildStatusMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = PaperIdentity.image(size: 18, template: true); statusItem.button?.toolTip = "QuickNote"
        statusItem.menu = optionsMenu()
    }
    func item(_ title: String, _ action: Selector) -> NSMenuItem { let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; return item }
    func optionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = 216; menu.font = .systemFont(ofSize: 13.5)
        menu.delegate = self
        menu.addItem(item(panel.isVisible ? "收起 QuickNote" : "打开 QuickNote", #selector(menuToggle)))
        menu.addItem(.separator())
        let settings = item("设置…", #selector(showSettings)); settings.keyEquivalent = ","; menu.addItem(settings)
        menu.addItem(item("检查更新…", #selector(checkForUpdates)))
        menu.addItem(.separator())
        let quitItem = item("退出 QuickNote", #selector(quit)); quitItem.keyEquivalent = "q"; menu.addItem(quitItem)
        return menu
    }
    func menuWillOpen(_ menu: NSMenu) {
        menu.items.first?.title = panel.isVisible ? "收起 QuickNote" : "打开 QuickNote"
    }
    @objc func showSettings() {
        if settingsController == nil { settingsController = SettingsWindowController(app: self) }
        settingsController?.showWindow(nil)
    }
    @objc func checkForUpdates() { updater.check() }
    @objc func retrySave() { _ = persist() }
    @objc func openData() { if let store { NSWorkspace.shared.open(store.directory) } }
    func showImagePreview(at location: Int) {
        guard let store else { return }
        let runs = editor.savedImages
        guard let index = runs.firstIndex(where: { $0.location == location }) else { return }
        imagePreview?.close()
        let viewer = ImageWindowController(store: store, runs: runs, index: index)
        imagePreview = viewer
        viewer.onClose = { [weak self] in
            guard let self else { return }
            self.imagePreview = nil
            if NSApp.isActive && self.panel.isVisible {
                self.panel.makeKeyAndOrderFront(nil)
                self.panel.makeFirstResponder(self.editor)
            }
        }
        viewer.present()
    }

    @objc func showArchive() {
        if archiveController == nil { archiveController = ArchiveWindowController(app: self) }
        archiveController?.present()
    }

    func tearSheet(forceArchive: Bool = false) {
        guard !tearing, !editor.hasMarkedText(), !editor.string.isEmpty, let store else { return }
        if dirty && !persist() { return }
        let archive = forceArchive || enabled(.archiveOnTear)
        let effect = editor.enclosingScrollView.flatMap(TearOverlay.init(capturing:))
        do { try store.tear(archive: archive) }
        catch { alert("换纸失败", error.localizedDescription); return }
        loadSheet()
        if enabled(.sound) { PaperSound.shared.play(.tear) }
        tearing = true; editor.isEditable = false
        let finish = { [weak self] in
            guard let self else { return }
            self.tearing = false; self.editor.isEditable = true
            self.panel.makeFirstResponder(self.editor)
            self.archiveController?.reload()
            self.showTearNotice(archived: archive)
        }
        if let effect, let root = panel.contentView, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            root.addSubview(effect); effect.start(completion: finish)
        } else { finish() }
    }
    private func showTearNotice(archived: Bool) {
        noticeTimer?.invalidate()
        if archived {
            archiveLink.title = "已撕纸留档 · 查看留档(" + String((try? store?.archiveEntries().count) ?? 0) + ")" + (pinned ? " · 已置顶" : "")
            statusLabel.isHidden = true; archiveLink.isHidden = false
        } else { statusLabel.stringValue = pinned ? "已换新纸 · 已置顶" : "已换新纸" }
        noticeTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.archiveLink.isHidden = true; self.statusLabel.isHidden = false
            self.setPinned(self.pinned)
        }
    }

    @objc func exportText() {
        inDialog = true; defer { inDialog = false }
        let save = NSSavePanel(); save.nameFieldStringValue = "QuickNote.txt"; save.allowedContentTypes = [.plainText]
        if save.runModal() == .OK, let url = save.url {
            do { try NoteStore.plainText(editor.string, images: editor.savedImages).write(to: url, atomically: true, encoding: .utf8) } catch { alert("导出失败", error.localizedDescription) }
        }
    }
    @objc func restoreBackup() {
        guard let store else { return }
        inDialog = true; defer { inDialog = false }
        let open = NSOpenPanel(); open.directoryURL = store.backupDirectory; open.allowedContentTypes = [.json]; open.message = "选择备份；恢复前会保留当前已保存内容。"; open.prompt = "查看备份"
        guard open.runModal() == .OK, let url = open.url else { return }
        do {
            let candidate = try store.backupText(at: url)
            let dialog = PaperConfirmation(title: "恢复内容", heading: "恢复这份备份？", subtitle: "当前草稿将先保存到撕纸留档。",
                                          label: "备份预览", detail: candidate, confirm: "确认恢复")
            guard dialog.run() == .confirm else { return }
            if dirty && !persist() { alert("当前内容尚未保存", "请先导出当前文字，再恢复备份。"); return }
            try store.putBack(from: url)
            loadSheet(); editor.isEditable = true
            placeholder.isHidden = !editor.string.isEmpty; statusLabel.stringValue = "已恢复并保存"; statusLabel.textColor = muted
        } catch { alert("恢复失败", error.localizedDescription) }
    }
    @objc func about() { alert("QuickNote " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""), "一张随时续写的草稿纸。") }
    @objc func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }; defaults.set(SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval, forKey: "launchAtLogin"); statusItem.menu = optionsMenu() }
        catch { alert("无法更改登录启动", error.localizedDescription) }
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if editor.hasMarkedText() { editor.unmarkText() }
        if dirty && !persist() { showPanel(); alert("文字尚未保存", "请重试保存或导出文字后再退出。"); return .terminateCancel }
        defaults.set(editor.selectedRange().location, forKey: "selection")
        return .terminateNow
    }
    func alert(_ title: String, _ message: String) {
        let old = inDialog; inDialog = true; defer { inDialog = old }
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = message; alert.addButton(withTitle: "好"); alert.runModal()
    }
    @objc func screenChanged() {
        let screen = NSScreen.screens.first { $0.frame.intersects(handle.frame) } ?? NSScreen.main ?? NSScreen.screens[0]
        positionHandle(on: screen)
        if panel.isVisible { panel.setFrame(drawerFrame(), display: true) }
    }
    @objc func changeShortcut(_ sender: NSMenuItem) { registerShortcut(sender.tag); statusItem.menu = optionsMenu() }
    func registerShortcut(_ index: Int) {
        let previousIndex = defaults.integer(forKey: "shortcut")
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        if hotHandler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                guard let context else { return noErr }
                let app = Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { app.toggle() }; return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotHandler)
        }
        let choices: [(UInt32, UInt32)] = [(UInt32(kVK_Space), UInt32(optionKey)), (UInt32(kVK_ANSI_J), UInt32(cmdKey | shiftKey)), (UInt32(kVK_ANSI_K), UInt32(cmdKey | shiftKey))]
        let selected = min(max(index, 0), 2)
        let result = RegisterEventHotKey(choices[selected].0, choices[selected].1, EventHotKeyID(signature: 0x514e4f54, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        if result == noErr { defaults.set(selected, forKey: "shortcut"); handleView?.toolTip = "QuickNote · \(["⌥ Space", "⌘⇧J", "⌘⇧K"][selected]) · 点击落笔，可上下拖动" }
        else {
            let previous = min(max(previousIndex, 0), 2)
            RegisterEventHotKey(choices[previous].0, choices[previous].1, EventHotKeyID(signature: 0x514e4f54, id: 1), GetApplicationEventTarget(), 0, &hotKey)
            alert("快捷键被占用", "请在设置的“通用”页面选择另一组快捷键。侧边入口仍可使用。") }
    }

}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
