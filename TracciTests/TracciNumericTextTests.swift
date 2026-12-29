import XCTest
@testable import Tracci

final class TracciNumericTextTests: XCTestCase {
    func testParsesPlainCount() {
        XCTAssertEqual(TracciNumericText.parseValue(from: "12"), 12)
    }

    func testParsesCurrencyText() {
        XCTAssertEqual(TracciNumericText.parseValue(from: "¥1,280.50"), 1280.50)
    }

    func testReturnsNilForNonNumericFact() {
        XCTAssertNil(TracciNumericText.parseValue(from: "杭州"))
    }
}
