import AppKit
import ServiceManagement

private final class ShortcutCell: NSPopUpButtonCell {
    override func draw(withFrame frame: NSRect, in controlView: NSView) {
        let r = frame.insetBy(dx: 0.25, dy: 0.25)
        let path = NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7)
        PaperIdentity.sidebar.setFill(); path.fill()
        NSColor(hex: 0x483E30).withAlphaComponent(0.16).setStroke(); path.lineWidth = 0.5; path.stroke()
        ((titleOfSelectedItem ?? "") as NSString).draw(at: .init(x: 12, y: frame.midY-8), withAttributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium), .foregroundColor: ink])
        symbol("chevron.down")?.draw(in: .init(x: frame.maxX-23, y: frame.midY-5, width: 10, height: 10))
    }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private weak var app: AppDelegate?
    private let content = PaperSurface(PaperIdentity.canvas)
    private var nav: [NSButton] = []
    private let pages = ["通用", "纸面与交互", "数据与备份", "关于"]
    private var page = 0
    private var pageBody = PaperSurface(PaperIdentity.canvas)
    private var nextY: CGFloat = 20
    private var status: NSTextField?
    private var retry: PaperButton?

    init(app: AppDelegate) {
        self.app = app
        let window = paperWindow("QuickNote 设置", width: 676, height: 476)
        super.init(window: window)
        window.delegate = self
        let root = window.contentView!
        let sidebar = PaperSurface(PaperIdentity.sidebar, frame: .init(x: 0, y: 0, width: 174, height: 476))
        root.addSubview(sidebar)
        content.frame = .init(x: 175, y: 0, width: 501, height: 476)
        root.addSubview(content)
        for (index, icon) in ["gearshape", "slider.horizontal.3", "externaldrive", "info.circle"].enumerated() {
            let button = NSButton(title: "   " + pages[index], target: self, action: #selector(selectPage(_:)))
            button.tag = index; button.image = symbol(icon); button.imagePosition = .imageLeading
            button.isBordered = false; button.alignment = .left
            button.imageHugsTitle = true; button.contentTintColor = ink
            button.frame = .init(x: 8, y: 44 + index*36, width: 158, height: 33)
            button.wantsLayer = true; button.layer?.cornerRadius = 8
            sidebar.addSubview(button); nav.append(button)
        }
        showPage(0)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func showWindow(_ sender: Any?) {
        showPage(page)
        NSApp.activate(ignoringOtherApps: true)
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc private func selectPage(_ button: NSButton) { showPage(button.tag) }

    func showPage(_ index: Int) {
        guard let app else { return }
        page = index
        content.subviews.forEach { $0.removeFromSuperview() }
        for (i, button) in nav.enumerated() {
            button.layer?.backgroundColor = (i == index ? PaperIdentity.selected : .clear).cgColor
            button.font = .systemFont(ofSize: 13, weight: i == index ? .medium : .regular)
        }
        paperLabel(pages[index], .init(x: 27, y: 10, width: 190, height: 22), in: content, size: 14.5, weight: .semibold)
        paperLabel("QuickNote 设置", .init(x: 334, y: 11, width: 140, height: 20), in: content, color: muted).alignment = .right
        content.addSubview(PaperSurface(line, frame: .init(x: 0, y: 39, width: 501, height: 1)))
        let scroll = NSScrollView(frame: .init(x: 0, y: 40, width: 501, height: 436))
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        pageBody = PaperSurface(PaperIdentity.canvas)
        content.addSubview(scroll)
        nextY = 20; status = nil; retry = nil
        switch index {
        case 0:
            let shortcut = NSPopUpButton()
            shortcut.cell = ShortcutCell(textCell: "", pullsDown: false)
            shortcut.addItems(withTitles: ["⌥ Space", "⌘⇧J", "⌘⇧K"])
            shortcut.selectItem(at: app.defaults.integer(forKey: "shortcut"))
            shortcut.target = self; shortcut.action = #selector(shortcutChanged(_:))
            let card = group(3)
            row(card, 0, "全局快捷键", "打开或收起 QuickNote", shortcut, width: 120)
            row(card, 1, "贴边位置", "把手与纸面吸附在屏幕左侧或右侧", segment(.dockLeft, ["左侧", "右侧"], reversed: true), width: 120)
            row(card, 2, "剪贴板静默追加", "复制文字后按快捷键直接追加至末尾，免浏览器与辅助功能权限", toggle(.clipboardAppend))
            let badge = PaperSurface(NSColor(hex: 0xEFEAE0), frame: .init(x: 122, y: 155, width: 37, height: 21), radius: 5)
            badge.layer?.borderColor = NSColor(hex: 0xE0D9CC).cgColor
            badge.layer?.borderWidth = 1
            paperLabel("⌘⇧A", .init(x: 0, y: 3, width: 37, height: 16), in: badge, size: 10.5,
                       color: NSColor(hex: 0x6E665B), mono: true).alignment = .center
            card.addSubview(badge)
            let other = group(2)
            row(other, 0, "失焦自动收起", "点击其他窗口时自动收起，置顶时可继续显示", toggle(.collapseOnBlur))
            let login = PaperButton("登录时启动", style: .toggle) { [weak self] in
                app.toggleLogin()
                self?.showPage(0)
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
            login.state = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval ? .on : .off
            row(other, 1, "登录时启动", "登录 Mac 时自动启动 QuickNote", login)
        case 1:
            let card = group(3)
            row(card, 0, "手写落笔动效", "落笔时墨色渐干，字底留下一道短暂的笔锋细痕", toggle(.inkMotion))
            row(card, 1, "纸面底纹", "选择素白棉纸或淡雅横线", segment(.ruled, ["素白棉纸", "淡雅横线"]), width: 148)
            row(card, 2, "追加音效", "剪贴板静默追加成功时播放轻柔的落笔声", toggle(.sound))
            let other = group(3)
            row(other, 0, "撕纸换新自动留档", "换新纸时，将旧纸封存到「撕纸留档」", toggle(.archiveOnTear))
            row(other, 1, "回车自动续编与行内轻划", "回车续写下一项，点击行首序号或符号可划掉或恢复", toggle(.lists))
            row(other, 2, "文中插图样式", "调整纸面上图片的显示大小", segment(.mediumImages, ["紧凑缩略", "适中预览"]), width: 148)
        case 2:
            let card = group(4)
            row(card, 0, "导出纯文本", "图片按原位置导出为 [图片]", PaperButton("导出文本…") { app.exportText() }, width: 90)
            row(card, 1, "撕纸留档", "查看撕下的草稿纸和自动快照", PaperButton("查看留档") { app.showArchive() }, width: 84)
            row(card, 2, "恢复内容", "选择本机备份，预览后恢复", PaperButton("选择备份…") { app.restoreBackup() }, width: 90)
            row(card, 3, "本机文件", "查看草稿、原图与备份文件", PaperButton("打开文件夹") { app.openData() }, width: 92)
            status = paperLabel("", .init(x: 28, y: nextY, width: 250, height: 26), in: pageBody, color: muted)
            retry = PaperButton("立即重试保存") { app.retrySave() }
            retry?.frame = .init(x: 350, y: nextY, width: 120, height: 29)
            pageBody.addSubview(retry!); nextY += 40
            refreshStatus()
        default:
            let card = group(2)
            let icon = NSImageView(frame: .init(x: 18, y: 13, width: 43, height: 43))
            icon.image = PaperIdentity.image(size: 48); card.addSubview(icon)
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2.0"
            paperLabel("QuickNote " + version, .init(x: 75, y: 12, width: 240, height: 24), in: card, size: 16, weight: .semibold)
            paperLabel("一张随时续写的草稿纸。", .init(x: 75, y: 38, width: 240, height: 22), in: card, color: muted)
            row(card, 1, "软件更新", "检查是否有可用的新版本", PaperButton("检查更新…") { app.checkForUpdates() }, width: 94)
        }
        pageBody.frame = .init(x: 0, y: 0, width: 501, height: max(436, nextY + 4))
        scroll.documentView = pageBody
    }
    private func group(_ rows: Int) -> PaperSurface {
        let card = PaperSurface(PaperIdentity.card, frame: .init(x: 27, y: nextY, width: 447, height: CGFloat(rows)*70), radius: 11)
        card.cardBorder(); pageBody.addSubview(card); nextY += card.frame.height + 16
        for i in 1..<rows {
            card.addSubview(PaperSurface(NSColor(hex: 0xEFEAE0), frame: .init(x: 18, y: i*70, width: 411, height: 1)))
        }
        return card
    }
    private func row(_ card: NSView, _ i: Int, _ title: String, _ detail: String, _ control: NSControl, width: CGFloat = 38) {
        let y = CGFloat(i)*70
        paperLabel(title, .init(x: 18, y: y+15, width: 400-width, height: 21), in: card, size: 13.5, weight: .medium)
        paperLabel(detail, .init(x: 18, y: y+39, width: 402-width, height: 19), in: card, color: muted)
        let h: CGFloat = width == 38 ? 22 : 29
        control.frame = .init(x: 429-width, y: y+(70-h)/2, width: width, height: h)
        control.setAccessibilityLabel(title); card.addSubview(control)
    }
    private func toggle(_ key: PaperPreference) -> NSControl {
        let button = PaperButton("", style: .toggle) {}
        button.state = app?.enabled(key) == true ? .on : .off
        button.invoke = { [weak app, weak button] in
            guard let app else { return }
            app.setPreference(key, !app.enabled(key))
            button?.state = app.enabled(key) ? .on : .off
        }
        return button
    }
    private func segment(_ key: PaperPreference, _ labels: [String], reversed: Bool = false) -> PaperSegment {
        PaperSegment(labels, second: (app?.enabled(key) == true) != reversed) { [weak app] second in
            app?.setPreference(key, second != reversed)
        }
    }
    @objc private func shortcutChanged(_ sender: NSPopUpButton) {
        app?.registerShortcut(sender.indexOfSelectedItem)
        sender.selectItem(at: app?.defaults.integer(forKey: "shortcut") ?? 0)
    }
    func windowWillClose(_ notification: Notification) {
        guard let app, NSApp.isActive, app.panel.isVisible else { return }
        app.panel.makeKeyAndOrderFront(nil)
        app.panel.makeFirstResponder(app.editor)
    }
    func refreshStatus() {
        let failed = app?.dirty == true || app?.store == nil || app?.store?.isBlocked == true
        status?.stringValue = failed ? "未保存 · 请重试或导出文字" : ""
        retry?.isHidden = !failed
    }
}
