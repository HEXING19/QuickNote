import AppKit
import CoreImage
import ImageIO

struct ImagePreview {
    let thumbnail: NSImage
    let pixels: NSSize

    static func pixelSize(of source: CGImageSource) -> NSSize {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return .zero }
        let rotated = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return .init(width: rotated ? h : w, height: rotated ? w : h)
    }

    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024
              ] as CFDictionary) else { return nil }
        thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        pixels = Self.pixelSize(of: source)
    }
}

final class PaperImage: NSTextAttachment {
    static let pasteboardTypes: [NSPasteboard.PasteboardType] = [.png, .init("public.jpeg"), .tiff]
    let id: String
    var filename: String?
    let resolution: String
    var medium: Bool
    var caption: String { filename ?? "图片 · " + id.prefix(8) }
    var cardHeight: CGFloat { medium ? 198 : 58 }
    static let margin: CGFloat = 12
    static let captionFont = NSFont.systemFont(ofSize: 11)
    static let dimensionsFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    var nameHovered = false
    var previewURL: URL?

    // Drawing and hit testing share the same coordinates in both card sizes.
    func nameFrame(in card: NSRect) -> NSRect {
        let width = ceil((resolution as NSString).size(withAttributes: [.font: Self.dimensionsFont]).width)
        if medium {
            return NSRect(x: card.minX+11, y: card.maxY-35, width: max(0, card.width-30-width), height: 22)
        }
        return NSRect(x: card.minX+90, y: card.minY+10, width: max(0, card.width-102), height: 20)
    }

    func nameHitFrame(in card: NSRect) -> NSRect {
        var rect = nameFrame(in: card)
        let width = ceil((caption as NSString).size(withAttributes: [.font: Self.captionFont]).width)
        rect.size.width = min(rect.width, width+20)
        return rect
    }

    init(id: String, preview: ImagePreview?, filename: String?, medium: Bool) {
        self.id = id
        self.filename = filename
        self.medium = medium
        if let pixels = preview?.pixels, pixels != .zero {
            resolution = "\(Int(pixels.width)) × \(Int(pixels.height))"
        } else {
            resolution = preview == nil ? "原图缺失" : ""
        }
        super.init(data: nil, ofType: nil)
        let cell = PaperImageCell()
        cell.image = preview?.thumbnail
        cell.attachment = self
        attachmentCell = cell
    }
    required init?(coder: NSCoder) { return nil }

    func setHovered(_ hovered: Bool, in view: NSView) {
        (attachmentCell as? PaperImageCell)?.setHovered(hovered, in: view)
    }
}

private final class PaperImageCell: NSTextAttachmentCell {
    private var paper: PaperImage? { attachment as? PaperImage }
    private static let captionColor = NSColor(hex: 0x888074)
    private static let blurContext = CIContext()
    private static let magnifier = NSImage(size: .init(width: 10, height: 10), flipped: true) { rect in
        symbol("plus.magnifyingglass")?.draw(in: rect)
        PaperIdentity.paper.setFill()
        rect.fill(using: .sourceAtop)
        return true
    }
    private var blurred: NSImage?
    private var hover: CGFloat = 0
    private var animation: Timer?

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let available = max(1, lineFrag.width - 2 * textContainer.lineFragmentPadding)
        return NSRect(x: 0, y: 0, width: available, height: (paper?.cardHeight ?? 0) + 2 * PaperImage.margin)
    }

    func setHovered(_ hovered: Bool, in view: NSView) {
        animation?.invalidate()
        let start = ProcessInfo.processInfo.systemUptime
        let from = hover
        let target: CGFloat = hovered ? 1 : 0
        guard from != target, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            hover = target
            if !hovered { blurred = nil }
            view.needsDisplay = true
            return
        }
        let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self, weak view] timer in
            guard let self, let view else { timer.invalidate(); return }
            let t = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.2)
            self.hover = from + (target - from) * t * t * (3 - 2 * t)
            view.needsDisplay = true
            if t == 1 {
                timer.invalidate()
                if !hovered { self.blurred = nil }
            }
        }
        animation = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func draw(withFrame rect: NSRect, in controlView: NSView?, characterIndex: Int, layoutManager: NSLayoutManager) {
        guard let paper else { return }
        let card = rect.insetBy(dx: 0, dy: PaperImage.margin)
        let large = paper.medium
        let radius: CGFloat = large ? 11 : 10
        let path = NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        if large {
            let shadow = NSShadow()
            shadow.shadowOffset = .init(width: 0, height: 1)
            shadow.shadowBlurRadius = 3
            shadow.shadowColor = NSColor(hex: 0x282016).withAlphaComponent(0.05)
            shadow.set()
        }
        (large ? PaperIdentity.card : NSColor(hex: 0xF4F0E7).withAlphaComponent(0.9)).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        let border = NSColor(hex: large ? 0xE4DDD0 : 0xE5DED1)
        let active = PaperIdentity.accent.withAlphaComponent(0.65)
        (border.blended(withFraction: hover, of: active) ?? border).setStroke()
        NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), xRadius: radius-0.5, yRadius: radius-0.5).stroke()

        let inset: CGFloat = large ? 7 : 6
        let box = NSRect(x: card.minX+inset, y: card.minY+inset, width: large ? card.width-2*inset : 74, height: large ? 146 : 46)
        drawPhoto(in: box, large: large)
        drawCaption(paper, in: card)
    }

    private func drawPhoto(in box: NSRect, large: Bool) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).addClip()
        NSColor(hex: 0xE8E2D5).setFill()
        box.fill()
        if let image, image.size.width > 0, image.size.height > 0 {
            let scale = max(box.width/image.size.width, box.height/image.size.height) * (1 + 0.015 * hover)
            let w = image.size.width*scale, h = image.size.height*scale
            let dest = NSRect(x: box.midX-w/2, y: box.midY-h/2, width: w, height: h)
            image.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            if large && hover > 0 && paper?.nameHovered != true { drawHint(in: box, photo: image, destination: dest) }
        }
        NSColor.black.withAlphaComponent(0.06).setStroke()
        NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5).stroke()
    }

    private func drawHint(in box: NSRect, photo: NSImage, destination: NSRect) {
        let text = NSAttributedString(string: "用「预览」打开", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: PaperIdentity.paper
        ])
        let size = text.size()
        let width = ceil(size.width) + 10 + 4 + 16
        let height = ceil(size.height) + 4
        let tag = NSRect(x: box.maxX-8-width, y: box.maxY-8-height, width: width, height: height)
        let path = NSBezierPath(roundedRect: tag, xRadius: 6, yRadius: 6)
        // Blur the photo behind the hint once per hover.
        if blurred == nil, let cg = photo.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let input = CIImage(cgImage: cg)
            let ratio = input.extent.width / destination.width
            // Core Image uses a bottom-left origin. Only render the small strip under the label.
            let crop = CGRect(x: (tag.minX - destination.minX) * ratio, y: (destination.maxY - tag.maxY) * ratio,
                              width: tag.width * ratio, height: tag.height * ratio)
            let output = input.clampedToExtent().applyingGaussianBlur(sigma: 5 * ratio)
            if let bitmap = Self.blurContext.createCGImage(output, from: crop) {
                blurred = NSImage(cgImage: bitmap, size: tag.size)
            }
        }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        blurred?.draw(in: tag, from: .zero, operation: .sourceOver, fraction: hover, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: .clear, ending: .black.withAlphaComponent(0.45 * hover))?
            .draw(from: .init(x: box.midX, y: box.maxY-48), to: .init(x: box.midX, y: box.maxY), options: [])
        NSColor(hex: 0x1F1D1A).withAlphaComponent(0.8 * hover).setFill()
        path.fill()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(hover)
        Self.magnifier.draw(in: NSRect(x: tag.minX+8, y: tag.midY-5, width: 10, height: 10))
        text.draw(at: NSPoint(x: tag.minX+22, y: tag.midY-size.height/2))
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCaption(_ paper: PaperImage, in card: NSRect) {
        let rect = paper.nameFrame(in: card)
        let dimensions = NSAttributedString(string: paper.resolution, attributes: [
            .font: PaperImage.dimensionsFont, .foregroundColor: Self.captionColor.withAlphaComponent(0.85)
        ])
        let anchor = paper.medium ? NSPoint(x: rect.maxX+8, y: rect.midY) : NSPoint(x: rect.minX, y: rect.midY+18)
        dimensions.draw(at: .init(x: anchor.x, y: anchor.y-dimensions.size().height/2))
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let color = paper.nameHovered ? NSColor(hex: 0xA66B20) : Self.captionColor
        let title = NSAttributedString(string: paper.caption.components(separatedBy: .newlines).joined(separator: " "), attributes: [
            .font: PaperImage.captionFont, .foregroundColor: color, .paragraphStyle: style
        ])
        let height = ceil(title.size().height)
        let width = max(0, rect.width - (paper.nameHovered ? 16 : 0))
        title.draw(in: .init(x: rect.minX, y: rect.midY-height/2, width: width, height: height))
        if paper.nameHovered {
            let pencil = NSRect(x: rect.minX+min(width, ceil(title.size().width))+4, y: rect.midY-6, width: 12, height: 12)
            symbol("pencil")?.withSymbolConfiguration(.init(paletteColors: [color]))?.draw(in: pencil)
        }
    }
}
