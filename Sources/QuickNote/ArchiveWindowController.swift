import AppKit
import QuickNoteCore

final class ArchiveWindowController: NSWindowController, NSWindowDelegate {
    private weak var app: AppDelegate?
    private let sidebar = PaperSurface(PaperIdentity.sidebar)
    private let content = PaperSurface(PaperIdentity.canvas)
    let search = PaperSearchBar(frame: .init(x: 10, y: 39, width: 208, height: 29), archive: true)
    private var filtered: [NoteStore.ArchiveEntry] = []
    private var selection: URL?
    private var entries: [NoteStore.ArchiveEntry] = []
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .init(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()
    private let filenameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .init(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        return formatter
    }()

    init(app: AppDelegate) {
        self.app = app
        let window = paperWindow("撕纸留档", width: 692, height: 468)
        super.init(window: window)
        window.delegate = self
        sidebar.addSubview(search)
        search.changed = { [weak self] _ in self?.filter() }
        sidebar.frame = .init(x: 0, y: 0, width: 228, height: 468)
        content.frame = .init(x: 229, y: 0, width: 463, height: 468)
        window.contentView?.addSubview(sidebar); window.contentView?.addSubview(content)
    }
    required init?(coder: NSCoder) { fatalError() }
    func present() {
        reload()
        NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        guard let app else { return }
        app.archiveController = nil
        if NSApp.isActive && app.panel.isVisible {
            app.panel.makeKeyAndOrderFront(nil)
            app.panel.makeFirstResponder(app.editor)
        }
    }
    func reload() {
        guard let app, let store = app.store else { return }
        do { entries = try store.archiveEntries() }
        catch { app.alert("无法读取留档", error.localizedDescription); return }
        filter()
    }

    private func filter() {
        guard let app, let store = app.store else { return }
        let query = search.field.stringValue
        filtered = entries.filter { $0.matches(query) }
        if !filtered.contains(where: { $0.url == selection }) { selection = filtered.first?.url }
        sidebar.subviews.filter { $0 !== search }.forEach { $0.removeFromSuperview() }
        let count = query.isEmpty ? "共 \(entries.count) 张" : "\(filtered.count) / \(entries.count)"
        paperLabel(count, .init(x: 101, y: 11, width: 110, height: 20), in: sidebar, color: muted).alignment = .right
        let scroll = NSScrollView(frame: .init(x: 0, y: 76, width: 228, height: 344))
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        sidebar.addSubview(scroll)
        let list = PaperSurface(PaperIdentity.sidebar, frame: .init(x: 0, y: 0, width: 228, height: max(344, filtered.count*58)))
        scroll.documentView = list
        if filtered.isEmpty && !query.isEmpty {
            paperLabel("没有匹配的留档纸页", .init(x: 8, y: 111, width: 212, height: 20), in: list, color: muted).alignment = .center
            let clear = PaperButton("清除搜索条件", style: .quiet) { [weak self] in self?.search.cancel() }
            clear.frame = .init(x: 56, y: 135, width: 116, height: 26)
            clear.contentTintColor = PaperIdentity.deepAmber
            list.addSubview(clear)
        }
        for (i, entry) in filtered.enumerated() {
            let row = PaperSurface(entry.url == selection ? PaperIdentity.selected : .clear,
                                   frame: .init(x: 8, y: i*58+1, width: 211, height: 55), radius: 8)
            list.addSubview(row)
            let icon = NSImageView(frame: .init(x: 10, y: 12, width: 13, height: 13))
            icon.image = symbol(entry.isTear ? "scissors" : "doc.text"); icon.contentTintColor = entry.isTear ? PaperIdentity.accent : muted
            row.addSubview(icon)
            let title = ArchiveTitle(labelWithString: entry.title)
            title.font = .systemFont(ofSize: 13, weight: .medium)
            title.frame = .init(x: 28, y: 9, width: 174, height: 20)
            title.textColor = ink; title.lineBreakMode = .byTruncatingTail
            title.hits = PaperText.matches(query, in: entry.title)
            row.addSubview(title)
            paperLabel(formatter.string(from: entry.date), .init(x: 28, y: 33, width: 108, height: 18), in: row, size: 11, color: muted)
            paperLabel(entry.isTear ? "撕纸留档" : "自动快照", .init(x: 143, y: 33, width: 58, height: 18), in: row, size: 11, color: muted).alignment = .right
            let hit = NSButton(frame: row.bounds); hit.isTransparent = true; hit.target = self; hit.action = #selector(choose(_:))
            hit.tag = i; hit.setAccessibilityLabel(entry.title); row.addSubview(hit)
            if entry.url == selection { list.scrollToVisible(row.frame) }
        }
        let tear = PaperButton("撕下当前草稿留档", icon: "scissors") { [weak app] in app?.tearSheet(forceArchive: true) }
        tear.frame = .init(x: 8, y: 429, width: 211, height: 29)
        tear.isEnabled = !app.editor.string.isEmpty && !app.tearing && !store.isBlocked
        sidebar.addSubview(tear)
        showDetail()
    }
    @objc private func choose(_ sender: NSButton) { selection = filtered[sender.tag].url; filter() }
    private func showDetail() {
        guard let app, let store = app.store else { return }
        content.subviews.forEach { $0.removeFromSuperview() }
        paperLabel("撕纸留档", .init(x: 23, y: 10, width: 150, height: 22), in: content, size: 14.5, weight: .semibold)
        paperLabel("与「撕纸换新」联动", .init(x: 265, y: 11, width: 174, height: 20), in: content, color: muted).alignment = .right
        content.addSubview(PaperSurface(line, frame: .init(x: 0, y: 39, width: 463, height: 1)))
        guard let entry = entries.first(where: { $0.url == selection }) else {
            guard search.field.stringValue.isEmpty else { return }
            paperLabel("撕下的纸和自动快照会保存在这里。", .init(x: 25, y: 210, width: 412, height: 24), in: content, size: 13, color: muted).alignment = .center
            return
        }
        do {
            let sheet = try store.preview(at: entry.url)
            let plain = NoteStore.plainText(sheet.text, images: sheet.images)
            paperLabel(entry.title, .init(x: 24, y: 63, width: 229, height: 23), in: content, size: 13, weight: .medium)
            paperLabel(formatter.string(from: entry.date) + " · " + String(sheet.text.count) + " 字", .init(x: 256, y: 63, width: 182, height: 20), in: content, color: muted).alignment = .right
            let card = PaperSurface(PaperIdentity.card, frame: .init(x: 24, y: 94, width: 415, height: 312), radius: 10)
            card.cardBorder(); content.addSubview(card)
            let scroll = NSScrollView(frame: .init(x: 1, y: 1, width: 413, height: 280))
            scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
            scroll.scrollerStyle = .overlay; card.addSubview(scroll)
            let preview = PaperView(frame: scroll.bounds)
            preview.escape = { [weak self] in self?.search.cancel() }
            preview.isEditable = false; preview.backgroundColor = chrome; preview.drawsBackground = true; preview.isVerticallyResizable = true
            preview.autoresizingMask = [.width]; preview.textContainer?.widthTracksTextView = true
            preview.textContainerInset = .init(width: 12, height: 15); preview.store = store
            preview.loadPaperText(sheet.text)
            preview.preference = { [weak app] key in key == .lists || (key == .mediumImages && app?.enabled(key) == true) }
            preview.imageError = { [weak app] in app?.alert($0, $1) }
            preview.loadFontSizes(sheet.fontSizes); preview.loadImages(sheet.images); preview.loadCrossedItems(sheet.crossedItems)
            scroll.documentView = preview
            preview.tools.search(search.field.stringValue, archive: true)
            let name = "QuickNote_\(entry.isTear ? "Tear" : "Snapshot")_\(filenameFormatter.string(from: entry.date)).txt"
            paperLabel(name, .init(x: 14, y: 289, width: 291, height: 18), in: card, size: 10.5, color: muted, mono: true)
            paperLabel(entry.isTear ? "撕纸留档" : "自动快照", .init(x: 323, y: 287, width: 76, height: 18), in: card, size: 11, color: muted).alignment = .right
            let delete = PaperButton("删除", icon: "trash") { [weak self] in
                let dialog = NSAlert(); dialog.messageText = "删除这张留档？"
                dialog.informativeText = entry.title; dialog.addButton(withTitle: "删除"); dialog.addButton(withTitle: "取消")
                guard dialog.runModal() == .alertFirstButtonReturn else { return }
                do { try store.deleteArchive(entry); self?.reload() } catch { app.alert("删除失败", error.localizedDescription) }
            }
            delete.contentTintColor = NSColor(hex: 0x9E4235)
            let copy = PaperButton("复制内容", icon: "doc.on.doc") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(plain, forType: .string)
            }
            let restore = PaperButton("放回当前纸面", icon: "arrow.counterclockwise", style: .primary) { [weak self] in
                guard !app.tearing, !app.editor.hasMarkedText(), !app.dirty || app.persist() else { return }
                do {
                    try store.putBack(from: entry.url); app.loadSheet()
                    self?.close(); app.showPanel()
                } catch { app.alert("放回失败", error.localizedDescription) }
            }
            for (b, x, width) in [(delete, 24, 69), (copy, 212, 94), (restore, 314, 125)] {
                b.frame = .init(x: x, y: 422, width: width, height: 29); content.addSubview(b)
            }
        } catch { app.alert("无法预览留档", error.localizedDescription) }
    }
}

private final class ArchiveTitle: NSTextField {
    var hits: [NSRange] = []
    override func draw(_ dirtyRect: NSRect) {
        if let font, let rect = cell?.drawingRect(forBounds: bounds) {
            let source = stringValue as NSString
            let attributes = [NSAttributedString.Key.font: font]
            PaperIdentity.match.withAlphaComponent(0.45).setFill()
            for hit in hits {
                let x = rect.minX + (source.substring(to: hit.location) as NSString).size(withAttributes: attributes).width
                let width = (source.substring(with: hit) as NSString).size(withAttributes: attributes).width
                let box = NSRect(x: x, y: rect.minY, width: width, height: 17)
                NSBezierPath(roundedRect: box, xRadius: 2, yRadius: 2).fill()
            }
        }
        super.draw(dirtyRect)
    }
}
