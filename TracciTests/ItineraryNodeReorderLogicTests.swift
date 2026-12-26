import XCTest
@testable import Tracci

final class ItineraryNodeReorderLogicTests: XCTestCase {
    func testTargetUsesNearestMidY() {
        let frames: [String: CGRect] = [
            "a": CGRect(x: 0, y: 0, width: 100, height: 80),
            "b": CGRect(x: 0, y: 90, width: 100, height: 80),
            "c": CGRect(x: 0, y: 180, width: 100, height: 80)
        ]
        XCTAssertEqual(
            ItineraryNodeReorderLogic.targetNodeID(
                draggedCenterY: 130,
                orderedIDs: ["a", "b", "c"],
                frames: frames
            ),
            "b"
        )
    }

    func testAutoScrollUpNearTopEdge() {
        XCTAssertEqual(
            ItineraryNodeReorderLogic.autoScrollDirection(
                fingerY: 20,
                visibleMinY: 0,
                visibleMaxY: 600,
                edgeInset: 72
            ),
            .up
        )
    }

    func testNoAutoScrollInMiddle() {
        XCTAssertEqual(
            ItineraryNodeReorderLogic.autoScrollDirection(
                fingerY: 300,
                visibleMinY: 0,
                visibleMaxY: 600,
                edgeInset: 72
            ),
            .none
        )
    }
}
