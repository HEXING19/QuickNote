import XCTest
@testable import QuickNoteCore
final class NoteStoreTests: XCTestCase {
    func temporary() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func testUnicodeSurvivesReopenAndEmptyEdits() throws {
        let dir = try temporary()
        let store = try NoteStore(directory: dir)
        try store.save("随手记录\n第二行 📝")
        XCTAssertEqual(try NoteStore(directory: dir).text, "随手记录\n第二行 📝")
        try store.save("")
        XCTAssertEqual(try NoteStore(directory: dir).text, "")
        XCTAssertFalse(store.backups().isEmpty)
    }
    func testCorruptionRecoversPreviousAndPreservesOriginal() throws {
        let dir = try temporary()
        let store = try NoteStore(directory: dir)
        try store.save("上一份完整记录")
        try store.save("最新记录")
        try Data("corrupt".utf8).write(to: store.primary)
        let reopened = try NoteStore(directory: dir)
        XCTAssertEqual(reopened.text, "上一份完整记录")
        XCTAssertNotNil(reopened.recoveryMessage)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("unreadable-") })
    }
    func testUnrecoverableFileCannotBeOverwritten() throws {
        let dir = try temporary()
        let primary = dir.appendingPathComponent("scratchpad.json")
        try Data("broken".utf8).write(to: primary)
        let store = try NoteStore(directory: dir)
        XCTAssertTrue(store.isBlocked)
        XCTAssertThrowsError(try store.save(""))
        XCTAssertEqual(try String(contentsOf: primary, encoding: .utf8), "broken")
    }
    func testRestoreProtectsCurrentText() throws {
        let store = try NoteStore(directory: temporary())
        try store.save("要找回的内容")
        try store.save("后来误删", forceSnapshot: true)
        let backup = try XCTUnwrap(store.backups().first)
        XCTAssertEqual(try store.restore(from: backup), "要找回的内容")
        XCTAssertEqual(try NoteStore(directory: store.directory).text, "要找回的内容")
        XCTAssertTrue(try store.backups().contains { try store.backupText(at: $0) == "后来误删" })
    }
    func testWriteFailureLeavesPriorText() throws {
        let store = try NoteStore(directory: temporary())
        try store.save("已保存")
        try FileManager.default.removeItem(at: store.primary)
        try FileManager.default.createDirectory(at: store.primary, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.save("尚未保存"))
        XCTAssertEqual(store.text, "已保存")
    }

    func testImageSurvivesReopenDeletionAndBackupRestore() throws {
        let store = try NoteStore(directory: temporary())
        try store.save("原有文字 📝")
        let bytes = Data([18, 54, 62])
        let id = try store.storeImage(bytes)
        XCTAssertEqual(try store.storeImage(bytes), id)
        let text = "原有文字 📝\n\(NoteStore.imageMarker)\n继续写"
        let image = NoteStore.ImageRun(location: ("原有文字 📝\n" as NSString).length, id: id)
        try store.save(text, images: [image])
        let reopened = try NoteStore(directory: store.directory)
        XCTAssertEqual(reopened.images, [image])
        XCTAssertEqual(reopened.imageData(for: id), bytes)
        try reopened.save("删除图片", forceSnapshot: true)
        let backup = try XCTUnwrap(reopened.backups().first { (try? reopened.backupText(at: $0)) == "原有文字 📝\n[图片]\n继续写" })
        XCTAssertEqual(try reopened.restore(from: backup), text)
        XCTAssertEqual(reopened.images, [image])
        XCTAssertEqual(reopened.imageData(for: id), bytes)
    }

    func testMissingImageDoesNotDiscardTextOrImageReference() throws {
        let directory = try temporary()
        let store = try NoteStore(directory: directory)
        let id = try store.storeImage(Data([123]))
        let image = NoteStore.ImageRun(location: 0, id: id)
        let text = "\(NoteStore.imageMarker)\n仍需保留的文字"
        try store.save(text, images: [image])
        try FileManager.default.removeItem(at: directory.appendingPathComponent("Images"))
        let reopened = try NoteStore(directory: directory)
        XCTAssertEqual(reopened.text, text)
        XCTAssertEqual(reopened.images, [image])
        XCTAssertNil(reopened.imageData(for: id))
        XCTAssertThrowsError(try store.save("普通文字", images: [image]))
        XCTAssertThrowsError(try store.save(text, images: [image, image]))
        XCTAssertThrowsError(try store.save(text, images: [.init(location: 0, id: "../previous.json")]))
    }

    func testImageNamesBelongToEachOccurrenceAndSurviveArchiving() throws {
        let store = try NoteStore(directory: temporary())
        let bytes = Data([0, 1, 2, 3])
        let id = try store.storeImage(bytes)
        let text = NoteStore.imageMarker + "\n" + NoteStore.imageMarker
        let first = NoteStore.ImageRun(location: 0, id: id, filename: "修改前")
        let second = NoteStore.ImageRun(location: 2, id: id, filename: "原图.png")
        try store.save(text, images: [first, second])
        let renamed = NoteStore.ImageRun(location: 0, id: id, filename: "产品周会备忘")
        try store.save(text, images: [renamed, second])
        try store.tear(archive: true)
        let archive = try XCTUnwrap(store.archiveEntries().first(where: { $0.isTear }))
        XCTAssertEqual(try store.preview(at: archive.url).images, [renamed, second])
        try store.putBack(from: archive.url)
        let reopened = try NoteStore(directory: store.directory)
        XCTAssertEqual(reopened.images, [renamed, second])
        XCTAssertEqual(reopened.imageData(for: id), bytes)
        XCTAssertEqual(NoteStore.plainText(reopened.text, images: reopened.images), "[图片]\n[图片]")
    }

    func testTearAndPutBackProtectOriginalImageAndCurrentSheet() throws {
        let store = try NoteStore(directory: temporary())
        let id = try store.storeImage(Data([1, 2, 3]))
        let first = "1、" + String(repeating: "棉", count: 21)
        let text = first + "\n" + NoteStore.imageMarker
        let image = NoteStore.ImageRun(location: (first as NSString).length + 1, id: id, filename: "示意图.png")
        try store.save(text, images: [image], crossedItems: [0])
        try store.tear(archive: true)
        XCTAssertEqual(store.text, "")
        let entries = try store.archiveEntries()
        XCTAssertEqual(entries.count, 1)
        let tear = try XCTUnwrap(entries.first)
        XCTAssertTrue(tear.isTear)
        XCTAssertEqual(tear.title, String(first.prefix(20)))
        XCTAssertEqual(try store.backupText(at: tear.url), first + "\n[图片]")
        try store.save("新草稿")
        try store.putBack(from: tear.url)
        let reopened = try NoteStore(directory: store.directory)
        XCTAssertEqual(reopened.text, text)
        XCTAssertEqual(reopened.images, [image])
        XCTAssertEqual(reopened.crossedItems, [0])
        let protected = try XCTUnwrap(reopened.archiveEntries().first { $0.isTear && $0.title == "新草稿" })
        try reopened.deleteArchive(protected)
        XCTAssertFalse(try reopened.archiveEntries().contains { $0.url == protected.url })
        XCTAssertEqual(reopened.imageData(for: id), Data([1, 2, 3]))
    }

    func testTearOptionalAndPreservationFailure() throws {
        let store = try NoteStore(directory: temporary())
        try store.save("不要留档")
        try store.tear(archive: false)
        XCTAssertTrue(try store.archiveEntries().isEmpty)
        try store.save("保留在纸面")
        try Data().write(to: store.directory.appendingPathComponent("Tears"))
        XCTAssertThrowsError(try store.tear(archive: true))
        XCTAssertEqual(try NoteStore(directory: store.directory).text, "保留在纸面")
    }
}

extension NoteStoreTests {
    func testUndoOnlyRemovesLatestTearAndProtectsNewText() throws {
        let store = try NoteStore(directory: temporary())
        let image = NoteStore.ImageRun(location: 6, id: try store.storeImage(Data([42])), filename: "图")
        let font = NoteStore.FontSizeRun(location: 2, length: 3, size: 17)
        for _ in 0..<2 {
            try store.save("- API\n\u{fffc}\n说明", fontSizes: [font], images: [image], crossedItems: [0])
            let first = try store.archiveEntries().filter(\.isTear)
            let torn = try store.tear(archive: true)
            if first.isEmpty { continue }
            try store.save("换纸时输入的文字")
            XCTAssertTrue(try store.undoTear(torn))
            let restored = try NoteStore(directory: store.directory)
            XCTAssertEqual(restored.text, "- API\n\u{fffc}\n说明")
            XCTAssertEqual(restored.crossedItems, [0])
            XCTAssertEqual(restored.images, [image])
            XCTAssertEqual(restored.fontSizes, [font])
            let entries = try restored.archiveEntries()
            XCTAssertEqual(entries.filter(\.isTear).map(\.url), first.map(\.url))
            XCTAssertTrue(entries.contains { !$0.isTear && $0.matches("换纸时") })
            XCTAssertTrue(entries.contains { $0.isTear && $0.matches("api") && $0.matches("说明") })
        }
    }

    func testUndoWithArchivingDisabled() throws {
        let store = try NoteStore(directory: temporary())
        try store.save("- 事项", crossedItems: [0])
        let torn = try store.tear(archive: false)
        XCTAssertTrue(try store.undoTear(torn))
        XCTAssertTrue(try store.archiveEntries().isEmpty)
        XCTAssertEqual(store.text, "- 事项")
        XCTAssertEqual(store.crossedItems, [0])
    }
}
