import AppKit
import UniformTypeIdentifiers

package enum ClipboardInput: Equatable {
    case text(String), empty, image, unsupported

    package static func read(_ board: NSPasteboard) -> Self {
        let types = board.types ?? []
        if let text = board.string(forType: .string), !text.isEmpty {
            return .text(text)
        }
        // Some editors publish RTF without a separate plain-text representation.
        if let data = board.data(forType: .rtf),
           let rich = NSAttributedString(rtf: data, documentAttributes: nil) {
            let text = rich.string.replacingOccurrences(of: NoteStore.imageMarker, with: "")
            if !text.isEmpty { return .text(text) }
            if rich.containsAttachments { return .image }
        }
        if types.contains(where: { UTType($0.rawValue)?.conforms(to: .image) == true }) ||
            board.string(forType: .fileURL).flatMap(URL.init(string:))
                .flatMap({ UTType(filenameExtension: $0.pathExtension) })?.conforms(to: .image) == true {
            return .image
        }
        return types.isEmpty || types.contains(.string) || types.contains(.rtf) ? .empty : .unsupported
    }
}

/// A single, reversible edit. The caller advances the session history only after saving.
package struct ClipboardAppend {
    package let text: String
    package let previous: String?
    package let suffix: String

    package init?(_ text: String, previous: String?, emptySheet: Bool) {
        guard !text.isEmpty, previous?.utf8.elementsEqual(text.utf8) != true else { return nil }
        self.text = text
        self.previous = previous
        suffix = emptySheet ? text : "\n" + text
    }
}

package enum ReceiptLayout {
    package static func frame(handle: CGRect, left: Bool, visible: CGRect, success: Bool) -> CGRect {
        let width: CGFloat = min(244, visible.width)
        let height: CGFloat = min(success ? 89 : 57, visible.height)
        let x = left ? visible.minX + 66 : visible.maxX - 66 - width
        return CGRect(x: min(max(visible.minX, x), visible.maxX - width),
                      y: min(max(visible.minY, (handle.midY - height/2).rounded()), visible.maxY - height),
                      width: width, height: height)
    }
}
