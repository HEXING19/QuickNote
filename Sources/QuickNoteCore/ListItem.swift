import Foundation

/// UTF-16 ranges shared by TextKit hit testing, drawing and Return handling.
package struct ListItem {
    private static let pattern = try! NSRegularExpression(
        pattern: #"^(([0-9]+)[、.]|[-•](?=[ \t]))[ \t]*"#, options: .anchorsMatchLines
    )

    package let marker: NSRange
    package let body: NSRange
    private let digits: NSRange
    package var line: NSRange { NSRange(location: marker.location, length: NSMaxRange(body) - marker.location) }

    package static func parse(_ string: String) -> [ListItem] {
        let text = string as NSString
        return pattern.matches(in: string, range: NSRange(location: 0, length: text.length)).map { match in
            var end = 0
            text.getLineStart(nil, end: nil, contentsEnd: &end, for: match.range)
            let start = NSMaxRange(match.range)
            return ListItem(marker: match.range(at: 1), body: NSRange(location: start, length: end-start),
                            digits: match.range(at: 2))
        }
    }

    /// Retain spaces and leading zeroes without limiting the number to Int.max.
    package func nextPrefix(in text: NSString) -> String {
        let prefix = NSRange(location: marker.location, length: body.location-marker.location)
        guard digits.location != NSNotFound else { return text.substring(with: prefix) }
        var bytes = Array(text.substring(with: digits).utf8)
        var carry = true
        for i in bytes.indices.reversed() where carry {
            carry = bytes[i] == 57
            bytes[i] = carry ? 48 : bytes[i]+1
        }
        if carry { bytes.insert(49, at: 0) }
        let suffix = NSRange(location: NSMaxRange(digits), length: prefix.length-digits.length)
        return String(decoding: bytes, as: UTF8.self) + text.substring(with: suffix)
    }
}
