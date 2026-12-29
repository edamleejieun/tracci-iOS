import Foundation
import SwiftUI

enum TracciSearchHighlight {
    static func ranges(in text: String, query: String) -> [NSRange] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let nsText = text as NSString
        var ranges: [NSRange] = []
        var searchRange = NSRange(location: 0, length: nsText.length)
        while true {
            let found = nsText.range(
                of: trimmed,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: searchRange
            )
            guard found.location != NSNotFound else { break }
            ranges.append(found)
            let next = found.location + max(found.length, 1)
            guard next < nsText.length else { break }
            searchRange = NSRange(location: next, length: nsText.length - next)
        }
        return ranges
    }

    static func attributed(
        text: String,
        query: String,
        font: Font,
        base: Color,
        highlight: Color
    ) -> AttributedString {
        var attributed = AttributedString(text)
        attributed.font = font
        attributed.foregroundColor = base
        for range in ranges(in: text, query: query) {
            guard let stringRange = Range(range, in: text),
                  let attributedRange = Range(stringRange, in: attributed)
            else { continue }
            attributed[attributedRange].foregroundColor = highlight
            attributed[attributedRange].font = font.weight(.semibold)
        }
        return attributed
    }
}
