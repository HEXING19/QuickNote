import AppKit

/// A modal decision with a scrollable, selectable preview for release notes or a backup.
final class PaperConfirmation: NSObject, NSWindowDelegate {
    enum Choice { case confirm, later, skip }
    private let window: NSWindow
    private var choice = Choice.later
    init(title: String, heading: String, subtitle: String, label: String, detail: String, confirm: String, skipVersion: Bool = false) {
        window = paperWindow(title, width: 490, height: 350)
        super.init()
        window.delegate = self
        let root = window.contentView!
        let bar = PaperSurface(PaperIdentity.sidebar, frame: .init(x: 0, y: 0, width: 490, height: 33))
        root.addSubview(bar)
        paperLabel(title, .init(x: 95, y: 8, width: 300, height: 20), in: bar, size: 14.5, weight: .semibold).alignment = .center
        let icon = NSImageView(frame: .init(x: 23, y: 57, width: 44, height: 44))
        icon.image = PaperIdentity.image(size: 48); root.addSubview(icon)
        paperLabel(heading, .init(x: 81, y: 57, width: 382, height: 24), in: root, size: 16, weight: .semibold)
        paperLabel(subtitle, .init(x: 81, y: 83, width: 382, height: 21), in: root, color: muted)
        let card = PaperSurface(PaperIdentity.card, frame: .init(x: 21, y: 119, width: 448, height: 157), radius: 11)
        card.cardBorder(); root.addSubview(card)
        paperLabel(label, .init(x: 16, y: 15, width: 410, height: 21), in: card, size: 13.5, weight: .medium)
        let scroll = NSScrollView(frame: .init(x: 15, y: 43, width: 417, height: 103))
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = false; text.drawsBackground = false; text.textColor = ink
        text.font = .systemFont(ofSize: 13); text.textContainer?.lineFragmentPadding = 0
        text.isVerticallyResizable = true; text.autoresizingMask = [.width]; text.textContainer?.widthTracksTextView = true
        text.string = detail; scroll.documentView = text; card.addSubview(scroll)
        if skipVersion {
            let skip = PaperButton("跳过此版本", style: .quiet) { [weak self] in self?.finish(.skip) }
            skip.contentTintColor = muted; skip.frame = .init(x: 20, y: 301, width: 85, height: 29); root.addSubview(skip)
        }
        let cancel = PaperButton(skipVersion ? "稍后提醒" : "取消") { [weak self] in self?.finish(.later) }
        cancel.frame = .init(x: 278, y: 301, width: 79, height: 29)
        cancel.keyEquivalent = "\u{1b}"; root.addSubview(cancel)
        let accept = PaperButton(confirm, style: .primary) { [weak self] in self?.finish(.confirm) }
        accept.frame = .init(x: 365, y: 301, width: 104, height: 29)
        accept.keyEquivalent = "\r"; root.addSubview(accept)
    }
    func run() -> Choice {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.runModal(for: window)
        window.orderOut(nil)
        return choice
    }
    private func finish(_ choice: Choice) {
        self.choice = choice
        NSApp.stopModal()
    }
    func windowWillClose(_ notification: Notification) { finish(.later) }
}
