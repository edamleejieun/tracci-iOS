import XCTest
@testable import Tracci

final class TracciSearchHighlightTests: XCTestCase {
    func testHighlightsCaseInsensitiveMatch() {
        let result = TracciSearchHighlight.ranges(in: "West Lake", query: "lake")
        XCTAssertEqual(result, [NSRange(location: 5, length: 4)])
    }

    func testEmptyQueryReturnsNoRanges() {
        XCTAssertTrue(TracciSearchHighlight.ranges(in: "西湖", query: "  ").isEmpty)
    }
}
