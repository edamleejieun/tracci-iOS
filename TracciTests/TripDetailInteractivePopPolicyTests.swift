import XCTest
@testable import Tracci

final class TripDetailInteractivePopPolicyTests: XCTestCase {
    func testRoutingQueryTakesOverWhileReordering() {
        XCTAssertTrue(
            TripDetailInteractivePopPolicy.shouldTakeOverEdgeGesture(
                isMapExploreChromeVisible: false,
                isNodeReorderMode: true,
                isRootDetailPage: true
            )
        )
    }

    func testRoutingQueryFollowsRootFlagOnPlainDetail() {
        XCTAssertTrue(
            TripDetailInteractivePopPolicy.shouldTakeOverEdgeGesture(
                isMapExploreChromeVisible: false,
                isNodeReorderMode: false,
                isRootDetailPage: true
            )
        )
        XCTAssertFalse(
            TripDetailInteractivePopPolicy.shouldTakeOverEdgeGesture(
                isMapExploreChromeVisible: false,
                isNodeReorderMode: false,
                isRootDetailPage: false
            )
        )
    }

    func testPopBeganExitsCleanReorderAndAllowsRootPop() {
        XCTAssertEqual(
            TripDetailInteractivePopPolicy.outcomeForPopBegan(
                isMapExploreChromeVisible: false,
                isNodeReorderMode: true,
                isReorderDirty: false,
                isRootDetailPage: true
            ),
            .exitReorderAndPop
        )
    }

    func testPopBeganConfirmsDirtyReorderWithoutPopping() {
        XCTAssertEqual(
            TripDetailInteractivePopPolicy.outcomeForPopBegan(
                isMapExploreChromeVisible: false,
                isNodeReorderMode: true,
                isReorderDirty: true,
                isRootDetailPage: true
            ),
            .confirmAbandonReorder
        )
    }

    func testPopBeganDismissesMapWithoutPopping() {
        XCTAssertEqual(
            TripDetailInteractivePopPolicy.outcomeForPopBegan(
                isMapExploreChromeVisible: true,
                isNodeReorderMode: false,
                isReorderDirty: false,
                isRootDetailPage: true
            ),
            .dismissMap
        )
    }

    func testTripDetailRoutingQueryDoesNotExitReorder() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Features/Trip/TripDetailView.swift"),
            encoding: .utf8
        )
        guard let start = source.range(of: "shouldHandlePop: {"),
              let end = source.range(of: "onPopBegan:", range: start.upperBound..<source.endIndex)
        else {
            return XCTFail("TripDetailView 应继续声明 shouldHandlePop")
        }

        let routingQuery = String(source[start.lowerBound..<end.lowerBound])
        XCTAssertFalse(
            routingQuery.contains("exitNodeReorderMode"),
            "侧滑接管查询会在每次刷新时执行，不能在这里退出排序"
        )
        XCTAssertFalse(
            routingQuery.contains("dismissMapExplore"),
            "侧滑接管查询会在每次刷新时执行，不能在这里收起地图"
        )
        XCTAssertTrue(
            source.contains("onPopBegan:"),
            "真正的侧滑开始时才处理排序和地图拦截"
        )
    }

    func testTripDetailScrollsToForEachNodeIdentity() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Features/Trip/TripDetailView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            source.contains("scrollProxy.scrollTo(\n                        nodeId,"),
            "详情 ScrollViewReader 必须滚到 ForEach 的 node.id；trip-itinerary-node- 前缀 id 在当前层级里找不到"
        )
        XCTAssertTrue(
            source.contains("scrollProxy.scrollTo(\n                        \"itinerary-\\(nodeId)\","),
            "日志/开支混排时 ForEach 身份是 itinerary-<id>"
        )
        XCTAssertFalse(
            source.contains("TripUnifiedCreekFeed.nodeScrollAnchorID(for: nodeId)"),
            "不要再用 ScrollViewReader 找不到的前缀锚点"
        )
    }
}
