import AppKit
import ImageIO

final class PaperImage: NSTextAttachment {
    static let pasteboardTypes: [NSPasteboard.PasteboardType] = [.png, .init("public.jpeg"), .tiff]
    let id: String
    let filename: String?
    var medium: Bool
    var caption: String { filename ?? "图片 · " + id.prefix(8) }

    init(id: String, thumbnail: NSImage?, filename: String?, medium: Bool) {
        self.id = id; self.filename = filename; self.medium = medium
        super.init(data: nil, ofType: nil)
        let cell = PaperImageCell(imageCell: thumbnail ?? symbol("photo.badge.exclamationmark"))
        cell.attachment = self; attachmentCell = cell
    }
    required init?(coder: NSCoder) { return nil }
    static func thumbnail(from data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

private final class PaperImageCell: NSTextAttachmentCell {
    private var paper: PaperImage? { attachment as? PaperImage }
    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let available = max(1, lineFrag.width - 2*textContainer.lineFragmentPadding)
        return NSRect(x: 0, y: 0, width: min(available, paper?.medium == true ? 330 : 250), height: paper?.medium == true ? 176 : 56)
    }
    override func draw(withFrame rect: NSRect, in controlView: NSView?, characterIndex: Int, layoutManager: NSLayoutManager) {
        let card = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        PaperIdentity.card.setFill(); card.fill()
        PaperIdentity.border.setStroke(); card.stroke()
        let medium = paper?.medium == true
        let box = NSRect(x: rect.minX+5, y: rect.minY+5, width: medium ? rect.width-10 : 74, height: medium ? 146 : 46)
        if let image, image.size.width > 0, image.size.height > 0 {
            let scale = medium ? min(box.width/image.size.width, box.height/image.size.height) : max(box.width/image.size.width, box.height/image.size.height)
            let w = image.size.width*scale, h = image.size.height*scale
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).addClip()
            image.draw(in: .init(x: box.midX-w/2, y: box.midY-h/2, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        let caption = medium ? NSRect(x: rect.minX+10, y: box.maxY+3, width: rect.width-20, height: 18) :
            NSRect(x: box.maxX+10, y: rect.midY-8, width: max(0, rect.width-100), height: 18)
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingMiddle
        ((paper?.caption ?? "图片") as NSString).draw(in: caption, withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: muted, .paragraphStyle: style])
    }
}
