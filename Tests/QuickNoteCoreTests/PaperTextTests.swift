import XCTest
@testable import QuickNoteCore

final class PaperTextTests: XCTestCase {
    func testBlocksUseOriginalMarkerLocations() throws {
        let text = "  ---  \r\n\t\r\n---\r\n📝 计划\r\n- 已做\r\n- 下一个\r\n----\r\n---\r\n- 全部完成\r\n"
        let source = text as NSString
        let done = IndexSet([source.range(of: "- 已做").location, source.range(of: "- 全部").location])
        let blocks = PaperText.blocks(in: text, dividers: PaperText.dividers(in: text), completed: done)
        XCTAssertEqual(blocks.count, 2)
        let first = try XCTUnwrap(blocks.first)
        XCTAssertTrue(first.hasUnfinished)
        XCTAssertEqual(first.copy(from: text, unfinishedOnly: true), "📝 计划\r\n- 下一个")
        XCTAssertEqual(first.copy(from: text, unfinishedOnly: false), "📝 计划\r\n- 已做\r\n- 下一个")
        XCTAssertFalse(try XCTUnwrap(blocks.last).hasUnfinished)
    }

    func testEmptyAndWholeSheet() throws {
        for text in ["", " \n\t", "---", "---\n---", " \n---\n  \n"] {
            XCTAssertTrue(PaperText.blocks(in: text, dividers: PaperText.dividers(in: text), completed: []).isEmpty)
        }
        let text = "- done\n\n  方案---A\n\u{fffc}"
        let blocks = PaperText.blocks(in: text, dividers: PaperText.dividers(in: text), completed: [0])
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(try XCTUnwrap(blocks.first).copy(from: text, unfinishedOnly: true), "  方案---A\n[图片]")
    }

    func testLinksAndLiteralMatches() {
        let text = #"📄（https://api.quicknote.app/v1?a=B&n=1），http://test.cn。 https://a.cn,... 【https://b.cn】"#
        XCTAssertEqual(PaperText.links(in: text).map { (text as NSString).substring(with: $0) },
                       ["https://api.quicknote.app/v1?a=B&n=1", "http://test.cn", "https://a.cn", "https://b.cn"])
        XCTAssertEqual(PaperText.matches("a.", in: "📝A. ab a."), [NSRange(location: 2, length: 2), NSRange(location: 8, length: 2)])
        XCTAssertEqual(PaperText.matches("", in: text), [])
    }
}
