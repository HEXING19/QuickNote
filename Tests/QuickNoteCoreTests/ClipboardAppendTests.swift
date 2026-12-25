import AppKit
import XCTest
@testable import QuickNoteCore

final class ClipboardAppendTests: XCTestCase {
    func testSeparatesNonemptySheetAndPreservesWhitespaceLiterally() throws {
        let text = "  一\r\n\n🖋️\t \n"
        let first = try XCTUnwrap(ClipboardAppend(text, previous: nil, emptySheet: true))
        XCTAssertEqual(first.suffix, text)
        XCTAssertNil(ClipboardAppend(text, previous: text, emptySheet: false))
        XCTAssertNil(ClipboardAppend("", previous: text, emptySheet: false))
        let next = try XCTUnwrap(ClipboardAppend(text, previous: text + " ", emptySheet: false))
        XCTAssertEqual(next.suffix, "\n" + text)
        XCTAssertNotNil(ClipboardAppend("é", previous: "e\u{301}", emptySheet: false))
    }

    func testReadsOnlyTextAndDistinguishesFailures() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        XCTAssertEqual(ClipboardInput.read(board), .empty)
        board.setString("", forType: .string)
        XCTAssertEqual(ClipboardInput.read(board), .empty)
        board.clearContents()
        board.setData(Data([1]), forType: .png)
        XCTAssertEqual(ClipboardInput.read(board), .image)
        board.setString("  计划\r\n\n执行  ", forType: .string)
        XCTAssertEqual(ClipboardInput.read(board), .text("  计划\r\n\n执行  "))
        board.clearContents()
        board.setData(Data([1]), forType: .init("com.example.unsupported"))
        XCTAssertEqual(ClipboardInput.read(board), .unsupported)
        board.clearContents()
        let rich = NSAttributedString(string: "标题\n正文", attributes: [.foregroundColor: NSColor.red])
        let rtf = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        board.setData(rtf, forType: .rtf)
        XCTAssertEqual(ClipboardInput.read(board), .text("标题\n正文"))
    }

    func testReceiptMirrorsAndStaysOnSecondaryDisplay() {
        let visible = CGRect(x: -1920, y: -220, width: 1850, height: 1024)
        for left in [true, false] {
            for success in [true, false] {
                for midY in [visible.minY, visible.midY, visible.maxY] {
                    let handle = CGRect(x: left ? visible.minX : visible.maxX-29.4, y: midY-25.2, width: 29.4, height: 50.4)
                    let frame = ReceiptLayout.frame(handle: handle, left: left, visible: visible, success: success)
                    XCTAssertTrue(visible.contains(frame))
                    XCTAssertEqual(frame.width, 244)
                    XCTAssertEqual(left ? frame.minX-handle.maxX : handle.minX-frame.maxX, 10, accuracy: 0.01)
                    if midY == visible.midY { XCTAssertEqual(frame.midY, handle.midY, accuracy: 0.5) }
                    if midY == visible.minY { XCTAssertEqual(frame.minY, visible.minY) }
                    if midY == visible.maxY { XCTAssertEqual(frame.maxY, visible.maxY) }
                }
            }
        }
    }
}
