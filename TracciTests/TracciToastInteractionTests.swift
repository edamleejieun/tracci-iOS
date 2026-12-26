import XCTest
@testable import Tracci

final class TracciToastInteractionTests: XCTestCase {
    func testDownwardSwipePastDistanceDismisses() {
        XCTAssertTrue(
            TracciToastInteraction.shouldDismiss(translation: 40, velocity: 0)
        )
    }

    func testShortFastFlingDismisses() {
        XCTAssertTrue(
            TracciToastInteraction.shouldDismiss(translation: 12, velocity: 1200)
        )
    }

    func testSmallSlowDragDoesNotDismiss() {
        XCTAssertFalse(
            TracciToastInteraction.shouldDismiss(translation: 12, velocity: 80)
        )
    }

    func testUpwardDragDoesNotDismiss() {
        XCTAssertFalse(
            TracciToastInteraction.shouldDismiss(translation: -40, velocity: -1200)
        )
    }

    func testUpwardRubberBandIsDamped() {
        let damped = TracciToastInteraction.rubberBand(translation: -40)
        XCTAssertGreaterThan(damped, -40)
        XCTAssertLessThan(damped, 0)
    }
}
