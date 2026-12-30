import CoreLocation
import MapKit
import XCTest
@testable import Tracci

final class TripHeroMapRefreshTests: XCTestCase {

    func testRenderContentKeyChangesWhenLaterRouteCoordinateMoves() {
        let annotations = [
            TripHeroMapData.HeroMapAnnotation(
                id: "day-1-start",
                coordinate: coordinate(31.20, 121.40),
                title: "起点",
                timeText: "09:00",
                index: 1,
                dayIndex: 1
            )
        ]
        let originalSegment = TripHeroMapData.DayRouteSegment(
            dayIndex: 1,
            coordinates: [
                coordinate(31.20, 121.40),
                coordinate(31.21, 121.41),
                coordinate(31.22, 121.42),
                coordinate(31.23, 121.43)
            ]
        )
        let movedSegment = TripHeroMapData.DayRouteSegment(
            dayIndex: 1,
            coordinates: [
                coordinate(31.20, 121.40),
                coordinate(31.21, 121.41),
                coordinate(31.22, 121.42),
                coordinate(32.00, 122.00)
            ]
        )

        let originalKey = makeKey(annotations: annotations, segments: [originalSegment])
        let movedKey = makeKey(annotations: annotations, segments: [movedSegment])

        XCTAssertNotEqual(originalKey, movedKey)
    }

    func testRenderContentKeyChangesBetweenDayAndFullTripScope() {
        let annotations = [
            TripHeroMapData.HeroMapAnnotation(
                id: "only-node",
                coordinate: coordinate(31.20, 121.40),
                title: "节点",
                timeText: nil,
                index: 1
            )
        ]

        let dayKey = makeKey(annotations: annotations, segments: [], isFullTrip: false)
        let fullTripKey = makeKey(annotations: annotations, segments: [], isFullTrip: true)

        XCTAssertNotEqual(dayKey, fullTripKey)
    }

    func testDayRoutePolylineMetadataRoundTripsThroughStandardPolylineTitle() {
        let polyline = DayRoutePolylineMetadata.makePolyline(
            coordinates: [coordinate(31.20, 121.40), coordinate(31.21, 121.41)],
            dayIndex: 2,
            dayCount: 5,
            layer: .line
        )

        XCTAssertEqual(
            DayRoutePolylineMetadata(title: polyline.title),
            DayRoutePolylineMetadata(dayIndex: 2, dayCount: 5, layer: .line)
        )
    }

    func testDayRoutePolylineMetadataDoesNotConsumeSingleDayRouteTitles() {
        XCTAssertNil(DayRoutePolylineMetadata(title: TripDayRouteLayer.line.rawValue))
        XCTAssertNil(DayRoutePolylineMetadata(title: "\(TripDayRouteLayer.line.rawValue).upcoming"))
    }

    private func makeKey(
        annotations: [TripHeroMapData.HeroMapAnnotation],
        segments: [TripHeroMapData.DayRouteSegment],
        isFullTrip: Bool = true
    ) -> String {
        TripHeroMapView.makeRenderContentKey(
            annotations: annotations,
            destinationCoordinate: nil,
            daySegments: segments,
            isFullTripOverview: isFullTrip,
            fullTripDayCount: 2,
            tripStatus: .completed
        )
    }

    private func coordinate(_ latitude: CLLocationDegrees, _ longitude: CLLocationDegrees) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Route loader fallback

final class TripHeroRouteLoaderTests: XCTestCase {

    private func coordinate(_ latitude: CLLocationDegrees, _ longitude: CLLocationDegrees) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func testWalkingFailureRetriesAutomobile() async {
        let provider = MockRouteProvider { _, _, transportType in
            if transportType == .walking { throw RouteError.noRoute }
            return [
                CLLocationCoordinate2D(latitude: 31.24, longitude: 121.49),
                CLLocationCoordinate2D(latitude: 31.245, longitude: 121.50)
            ]
        }
        let loader = TripHeroRouteLoader(routeProvider: provider)

        let loaded = await loader.loadRoute(
            coordinates: [coordinate(31.24, 121.49), coordinate(31.24, 121.50)],
            passedIndex: nil
        )

        XCTAssertEqual(provider.requestedTypes, [.walking, .automobile])
        XCTAssertEqual(loaded?.passedCoordinates.count, 2)
        XCTAssertEqual(loaded?.passedCoordinates.last?.latitude, 31.245)
    }

    func testAllModesFailFallsBackToStraightLine() async {
        let provider = MockRouteProvider { _, _, _ in throw RouteError.noRoute }
        let loader = TripHeroRouteLoader(routeProvider: provider)
        let from = coordinate(31.24, 121.49)
        let to = coordinate(31.24, 121.50)

        let loaded = await loader.loadRoute(coordinates: [from, to], passedIndex: nil)

        XCTAssertEqual(provider.requestedTypes, [.walking, .automobile])
        XCTAssertEqual(loaded?.passedCoordinates.map(\.latitude), [from.latitude, to.latitude])
        XCTAssertEqual(loaded?.passedCoordinates.map(\.longitude), [from.longitude, to.longitude])
    }

    func testDrivingModeUsesAutomobileFirst() async {
        let provider = MockRouteProvider { _, _, _ in
            [
                CLLocationCoordinate2D(latitude: 31.24, longitude: 121.49),
                CLLocationCoordinate2D(latitude: 31.24, longitude: 121.50)
            ]
        }
        let loader = TripHeroRouteLoader(routeProvider: provider)

        _ = await loader.loadRoute(
            coordinates: [coordinate(31.24, 121.49), coordinate(31.24, 121.50)],
            nodeTransportModes: [nil, .driving],
            passedIndex: nil
        )

        XCTAssertEqual(provider.requestedTypes, [.automobile])
    }

    func testLongHaulModeSkipsProviderAndStaysStraight() async {
        let provider = MockRouteProvider { _, _, _ in
            XCTFail("long-haul segment must not request a road route")
            return []
        }
        let loader = TripHeroRouteLoader(routeProvider: provider)

        let loaded = await loader.loadRoute(
            coordinates: [coordinate(31.24, 121.49), coordinate(39.90, 116.40)],
            nodeTransportModes: [nil, .flight],
            passedIndex: nil
        )

        XCTAssertTrue(provider.requestedTypes.isEmpty)
        XCTAssertEqual(loaded?.passedCoordinates.count, 2)
    }

    func testFullTripPartialFailureStillDeliversDayRoute() async {
        // 第一段步行/驾车都失败，第二段成功：整天仍应回调，第二段为真实路线。
        let provider = MockRouteProvider { from, _, _ in
            // 第一段（起点 31.24）两种模式都失败；第二段成功。
            if from.latitude < 31.245 { throw RouteError.noRoute }
            return [
                CLLocationCoordinate2D(latitude: 31.25, longitude: 121.51),
                CLLocationCoordinate2D(latitude: 31.255, longitude: 121.515),
                CLLocationCoordinate2D(latitude: 31.26, longitude: 121.52)
            ]
        }
        let loader = TripHeroRouteLoader(routeProvider: provider)
        let segment = TripHeroMapData.DayRouteSegment(
            dayIndex: 1,
            coordinates: [
                coordinate(31.24, 121.49),
                coordinate(31.24, 121.50),
                coordinate(31.25, 121.51)
            ]
        )

        var delivered: [TripHeroLoadedDayRoute] = []
        await loader.loadFullTripRoutes(daySegments: [segment]) { delivered.append($0) }

        XCTAssertEqual(delivered.count, 1)
        XCTAssertEqual(delivered.first?.dayIndex, 1)
        XCTAssertGreaterThan(delivered.first?.coordinates.count ?? 0, 2)
    }

    func testSegmentPlanMapping() {
        XCTAssertEqual(
            TripRouteSegmentPlan.plan(for: nil),
            .road(primary: .walking, fallback: .automobile)
        )
        XCTAssertEqual(
            TripRouteSegmentPlan.plan(for: .bus),
            .road(primary: .automobile, fallback: .walking)
        )
        XCTAssertEqual(TripRouteSegmentPlan.plan(for: .hsr), .straightLongHaul)
        XCTAssertEqual(
            TripRouteSegmentPlan.carrierMode(from: .driving, to: nil),
            .driving
        )
        XCTAssertEqual(
            TripRouteSegmentPlan.carrierMode(from: .driving, to: .flight),
            .flight
        )
    }
}

private final class MockRouteProvider: TripRouteProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedTypes: [MKDirectionsTransportType] = []
    private let handler: @Sendable (CLLocationCoordinate2D, CLLocationCoordinate2D, MKDirectionsTransportType) throws -> [CLLocationCoordinate2D]

    init(handler: @escaping @Sendable (CLLocationCoordinate2D, CLLocationCoordinate2D, MKDirectionsTransportType) throws -> [CLLocationCoordinate2D]) {
        self.handler = handler
    }

    var requestedTypes: [MKDirectionsTransportType] {
        lock.lock()
        defer { lock.unlock() }
        return recordedTypes
    }

    func route(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        transportType: MKDirectionsTransportType
    ) async throws -> [CLLocationCoordinate2D] {
        lock.lock()
        recordedTypes.append(transportType)
        lock.unlock()
        return try handler(from, to, transportType)
    }

    func clearCache() async {}
}
