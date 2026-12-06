import AppKit
import ImageIO
import UniformTypeIdentifiers
import QuickNoteCore

private final class ZoomImage: NSImageView {
    var clicked: (() -> Void)?
    override func mouseDown(with event: NSEvent) { clicked?() }
}

final class ImageWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?
    private let store: NoteStore
    private let runs: [NoteStore.ImageRun]
    private(set) var index: Int
    private var scale: CGFloat = 1
    private var pixels = NSSize.zero
    private var data: Data?
    private var type: UTType = .image
    private var filename = ""
    private var monitor: Any?
    private let scroll = NSScrollView()
    private let stage = NSView()
    private let image = ZoomImage()
    private var nameLabel: NSTextField!
    private var sizeLabel: NSTextField!
    private var zoomLabel: NSTextField!
    private var countLabel: NSTextField!
    private var previous: PaperButton!, next: PaperButton!, copy: PaperButton!, save: PaperButton!
    init(store: NoteStore, runs: [NoteStore.ImageRun], index: Int) {
        self.store = store; self.runs = runs; self.index = index
        let window = paperWindow("大图查看", width: 648, height: 476)
        super.init(window: window)
        window.delegate = self; window.level = .floating
        let root = window.contentView!
        let bar = PaperSurface(PaperIdentity.sidebar, frame: .init(x: 0, y: 0, width: 648, height: 42))
        root.addSubview(bar)
        nameLabel = paperLabel("", .init(x: 82, y: 5, width: 245, height: 19), in: bar, size: 12, weight: .medium, mono: true)
        sizeLabel = paperLabel("", .init(x: 82, y: 24, width: 246, height: 16), in: bar, size: 10.5, color: muted, mono: true)
        let minus = PaperButton("缩小", icon: "minus", style: .icon) { [weak self] in self?.zoom(by: -0.25) }
        let plus = PaperButton("放大", icon: "plus", style: .icon) { [weak self] in self?.zoom(by: 0.25) }
        zoomLabel = paperLabel("", .init(x: 353, y: 12, width: 52, height: 18), in: bar, size: 12, mono: true)
        zoomLabel.alignment = .center
        copy = PaperButton("复制", icon: "doc.on.doc") { [weak self] in self?.copyOriginal() }
        save = PaperButton("存储原图", icon: "square.and.arrow.down") { [weak self] in self?.saveOriginal() }
        for (button, x, width) in [(minus, 326, 27), (plus, 405, 27), (copy!, 455, 70), (save!, 535, 98)] {
            button.frame = .init(x: x, y: 7, width: width, height: 29); bar.addSubview(button)
        }
        scroll.frame = .init(x: 0, y: 42, width: 648, height: 398)
        scroll.backgroundColor = NSColor(hex: 0x1B1917); scroll.drawsBackground = true
        scroll.hasHorizontalScroller = true; scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        image.imageScaling = .scaleAxesIndependently
        image.clicked = { [weak self] in
            guard let self else { return }
            self.scale = abs(self.scale-1) < 0.001 ? self.fitScale : 1
            self.layoutImage()
        }
        stage.addSubview(image); scroll.documentView = stage; root.addSubview(scroll)
        previous = PaperButton("上一张", icon: "chevron.left", style: .icon) { [weak self] in self?.move(-1) }
        next = PaperButton("下一张", icon: "chevron.right", style: .icon) { [weak self] in self?.move(1) }
        previous.frame = .init(x: 257, y: 444, width: 28, height: 28); root.addSubview(previous)
        next.frame = .init(x: 363, y: 444, width: 28, height: 28); root.addSubview(next)
        countLabel = paperLabel("", .init(x: 285, y: 450, width: 78, height: 18), in: root, color: muted, mono: true)
        countLabel.alignment = .center
    }
    required init?(coder: NSCoder) { fatalError() }
    func present() {
        window?.makeKeyAndOrderFront(nil)
        loadImage()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window, self.window?.attachedSheet == nil else { return event }
            switch event.keyCode {
            case 49, 53: self.close()
            case 123: self.move(-1)
            case 124: self.move(1)
            default: return event
            }
            return nil
        }
    }
    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        onClose?()
        onClose = nil
    }
    private var backing: CGFloat { window?.backingScaleFactor ?? 1 }
    private var fitScale: CGFloat {
        guard pixels.width > 0, pixels.height > 0 else { return 1 }
        return max(0.5, min(1, scroll.contentSize.width*backing/pixels.width, scroll.contentSize.height*backing/pixels.height))
    }
    private func loadImage() {
        let run = runs[index]
        data = store.imageData(for: run.id)
        image.image = data.flatMap(NSImage.init(data:))
        if let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = properties[kCGImagePropertyPixelWidth] as? CGFloat, let h = properties[kCGImagePropertyPixelHeight] as? CGFloat {
            let rotated = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
            pixels = .init(width: rotated ? h : w, height: rotated ? w : h)
            type = CGImageSourceGetType(source).flatMap { UTType($0 as String) } ?? .image
        } else { pixels = .zero }
        filename = run.filename ?? "QuickNote-" + run.id.prefix(8) + "." + (type.preferredFilenameExtension ?? "img")
        nameLabel.stringValue = filename; nameLabel.toolTip = filename
        sizeLabel.stringValue = pixels == .zero ? "原图缺失或无法读取" : String(Int(pixels.width)) + " × " + String(Int(pixels.height))
        countLabel.stringValue = "\(index+1) / \(runs.count)"
        previous.isEnabled = index > 0; next.isEnabled = index+1 < runs.count
        copy.isEnabled = data != nil; save.isEnabled = data != nil
        scale = fitScale; layoutImage()
    }
    private func move(_ by: Int) {
        guard runs.indices.contains(index+by) else { return }
        index += by; loadImage()
    }
    private func zoom(by delta: CGFloat) {
        scale = max(0.5, min(2, scale+delta)); layoutImage()
    }
    private func layoutImage() {
        let size = NSSize(width: pixels.width*scale/backing, height: pixels.height*scale/backing)
        let view = scroll.contentSize
        stage.setFrameSize(.init(width: max(size.width, view.width), height: max(size.height, view.height)))
        image.frame = .init(x: (stage.bounds.width-size.width)/2, y: (stage.bounds.height-size.height)/2, width: size.width, height: size.height)
        stage.scroll(.init(x: max(0, (size.width-view.width)/2), y: max(0, (size.height-view.height)/2)))
        zoomLabel.stringValue = String(Int((scale*100).rounded()))+"%"
    }
    private func copyOriginal() {
        guard let data else { return }
        let pb = NSPasteboard.general
        pb.clearContents(); pb.setData(data, forType: .init(type.identifier))
    }
    private func saveOriginal() {
        guard let data, let window else { return }
        let save = NSSavePanel(); save.nameFieldStringValue = filename; save.allowedContentTypes = [type]
        save.beginSheetModal(for: window) { response in
            guard response == .OK, let url = save.url else { return }
            do { try data.write(to: url, options: .atomic) }
            catch { NSAlert(error: error).runModal() }
        }
    }
}
