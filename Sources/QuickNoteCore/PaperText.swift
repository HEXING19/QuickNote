import Foundation

/// All offsets are UTF-16, like NSTextStorage and the persisted list markers.
package enum PaperText {
    private static let divider = try! NSRegularExpression(pattern: #"^\h*---+\h*$"#, options: .anchorsMatchLines)
    private static let link = try! NSRegularExpression(pattern: #"(https?://)[^\s)）\]】"'，。；、<>\uFFFC]+"#)
    private static let endings = CharacterSet(charactersIn: ".,;:!?。，；：！？、…}》」』”’")

    package static func dividers(in text: String) -> [NSRange] {
        divider.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).map(\.range)
    }

    package static func links(in text: String) -> [NSRange] {
        let source = text as NSString
        return link.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap {
            var range = $0.range
            while range.length > 0, let scalar = UnicodeScalar(source.character(at: NSMaxRange(range)-1)),
                  endings.contains(scalar) { range.length -= 1 }
            return range.length > $0.range(at: 1).length ? range : nil
        }
    }

    package static func matches(_ query: String, in text: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let source = text as NSString
        var start = 0
        var hits: [NSRange] = []
        while start < source.length {
            let hit = source.range(of: query, options: .caseInsensitive,
                                   range: NSRange(location: start, length: source.length-start))
            guard hit.location != NSNotFound, hit.length > 0 else { break }
            hits.append(hit)
            start = NSMaxRange(hit)
        }
        return hits
    }

    package struct Block {
        package let range: NSRange
        private let skipped: [NSRange]
        package let hasUnfinished: Bool

        fileprivate init(range: NSRange, skipped: [NSRange], unfinished: Bool) {
            self.range = range
            self.skipped = skipped
            hasUnfinished = !skipped.isEmpty && unfinished
        }

        package func copy(from text: String, unfinishedOnly: Bool) -> String {
            let value = NSMutableString(string: (text as NSString).substring(with: range))
            if unfinishedOnly {
                for line in skipped.reversed() {
                    value.deleteCharacters(in: NSRange(location: line.location-range.location, length: line.length))
                }
            }
            return (value as String).trimmingCharacters(in: .newlines)
                .replacingOccurrences(of: NoteStore.imageMarker, with: "[图片]")
        }
    }

    package static func blocks(in text: String, dividers: [NSRange], completed: IndexSet) -> [Block] {
        let source = text as NSString
        var start = 0
        var blocks: [Block] = []
        for divider in dividers + [NSRange(location: source.length, length: 0)] {
            var end = divider.location
            if end > start, divider.length > 0 {
                source.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: end-1, length: 0))
            }
            if end > start {
                let range = NSRange(location: start, length: end-start)
                let content = CharacterSet.whitespacesAndNewlines.inverted
                let skipped = completed.intersection(IndexSet(integersIn: start..<end)).map {
                    NSIntersectionRange(range, source.lineRange(for: NSRange(location: $0, length: 0)))
                }
                var cursor = start
                var unfinished = false
                for line in skipped + [NSRange(location: end, length: 0)] {
                    if source.rangeOfCharacter(from: content, range: NSRange(location: cursor, length: line.location-cursor)).location != NSNotFound {
                        unfinished = true
                        break
                    }
                    cursor = NSMaxRange(line)
                }
                if unfinished || !skipped.isEmpty {
                    blocks.append(Block(range: range, skipped: skipped, unfinished: unfinished))
                }
            }
            start = NSMaxRange(source.lineRange(for: divider))
        }
        return blocks
    }
}
