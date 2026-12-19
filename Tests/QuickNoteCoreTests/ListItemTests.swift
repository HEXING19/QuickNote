import XCTest
@testable import QuickNoteCore

final class ListItemTests: XCTestCase {
    func testMarkerExcludesSpacingAndBodyExcludesLineBreaks() {
        let text = "📝\r\n1、中文\r\n009.  task\n- \t待办\n• \n10、" as NSString
        let items = ListItem.parse(text as String)
        XCTAssertEqual(items.map { text.substring(with: $0.marker) }, ["1、", "009.", "-", "•", "10、"])
        XCTAssertEqual(items.map { text.substring(with: $0.body) }, ["中文", "task", "待办", "", ""])
        XCTAssertEqual(items.map { $0.nextPrefix(in: text) }, ["2、", "010.  ", "- \t", "• ", "11、"])
        XCTAssertEqual(items.first?.marker.location, 4)
        XCTAssertEqual(items.map { text.substring(with: $0.line) }, ["1、中文", "009.  task", "- \t待办", "• ", "10、"])
    }

    func testOnlyLineStartsAndSeparatedBullets() {
        XCTAssertTrue(ListItem.parse("前文1、事项\n---\n-无空格\n•\n 2. 事项\n文字 • 事项").isEmpty)
    }

    func testLongNumberCarry() throws {
        let text = String(repeating: "9", count: 32) + ". "
        let item = try XCTUnwrap(ListItem.parse(text).first)
        XCTAssertEqual(item.nextPrefix(in: text as NSString), "1" + String(repeating: "0", count: 32) + ". ")
    }
}
