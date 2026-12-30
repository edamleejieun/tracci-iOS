import MapKit
import os

/// Hero 地图所需的真实道路路线数据。地图 View 只负责把这些坐标渲染为 overlay。
struct TripHeroLoadedRoute {
    let passedCoordinates: [CLLocationCoordinate2D]
    let upcomingCoordinates: [CLLocationCoordinate2D]
}

struct TripHeroLoadedDayRoute {
    let dayIndex: Int
    let coordinates: [CLLocationCoordinate2D]
}

/// 单段路线的规划策略：道路路线（主模式失败后换备模式重试）或长途直连。
enum TripRouteSegmentPlan: Equatable {
    case road(primary: MKDirectionsTransportType, fallback: MKDirectionsTransportType)
    /// 飞机/火车/高铁没有道路路线，直线即预期表现，不发请求。
    case straightLongHaul

    /// 按节点交通方式选规划模式。
    /// - 自驾/大巴：驾车优先，失败退步行。
    /// - 飞机/火车/高铁：长途直连。
    /// - 其他/未标注：步行优先；步行无路（如跨江）时退驾车——
    ///   这是上海外滩↔陆家嘴一类路段此前全程直线的原因。
    /// 不用 `.transit`：MapKit 公交在国内支持很弱，失败率高于驾车兜底。
    static func plan(for mode: TransportMode?) -> TripRouteSegmentPlan {
        switch mode {
        case .driving, .bus:
            return .road(primary: .automobile, fallback: .walking)
        case .flight, .train, .hsr:
            return .straightLongHaul
        case .other, .none:
            return .road(primary: .walking, fallback: .automobile)
        }
    }

    /// 路段交通方式取两端节点中标注了交通方式的一端（终点优先），
    /// 与 TripNodeCarouselView 的 transportCarrier 约定一致。
    static func carrierMode(from: TransportMode?, to: TransportMode?) -> TransportMode? {
        to ?? from
    }
}

/// 将逐段路线请求和失败降级收口在地图渲染层之外。
struct TripHeroRouteLoader: Sendable {
    private let routeProvider: any TripRouteProviding
    private static let logger = Logger(subsystem: "com.tracci.app", category: "RouteLoader")

    init(routeProvider: any TripRouteProviding) {
        self.routeProvider = routeProvider
    }

    /// 单日路线允许局部失败；失败段先换交通模式重试，仍失败才退化为两点直线。
    /// - Parameter nodeTransportModes: 与 coordinates 一一对齐的节点交通方式，
    ///   非交通节点为 nil；缺省或长度不足时按未标注处理。
    func loadRoute(
        coordinates: [CLLocationCoordinate2D],
        nodeTransportModes: [TransportMode?] = [],
        passedIndex: Int?
    ) async -> TripHeroLoadedRoute? {
        guard coordinates.count > 1 else { return nil }

        var segmentRoutes: [[CLLocationCoordinate2D]] = []
        for index in 0..<(coordinates.count - 1) {
            if Task.isCancelled { return nil }

            let route = await loadSegment(
                from: coordinates[index],
                to: coordinates[index + 1],
                mode: Self.carrierMode(at: index, in: nodeTransportModes),
                segmentIndex: index
            )
            segmentRoutes.append(route)
        }

        guard !Task.isCancelled else { return nil }

        if let passedIndex, passedIndex > 0 {
            return TripHeroLoadedRoute(
                passedCoordinates: Self.join(segmentRoutes.prefix(min(passedIndex, segmentRoutes.count))),
                upcomingCoordinates: Self.join(segmentRoutes.dropFirst(min(passedIndex, segmentRoutes.count)))
            )
        }

        return TripHeroLoadedRoute(
            passedCoordinates: Self.join(segmentRoutes),
            upcomingCoordinates: []
        )
    }

    /// 全旅程路线按天回调；单段失败只降级该段（换模式重试后仍失败才直线），
    /// 不再整天保留直线。各天之间不连接跨天路线。
    func loadFullTripRoutes(
        daySegments: [TripHeroMapData.DayRouteSegment],
        onRouteLoaded: @MainActor (TripHeroLoadedDayRoute) -> Void
    ) async {
        for segment in daySegments {
            if Task.isCancelled { return }
            guard segment.coordinates.count > 1 else { continue }

            var routes: [[CLLocationCoordinate2D]] = []
            for index in 0..<(segment.coordinates.count - 1) {
                if Task.isCancelled { return }
                let route = await loadSegment(
                    from: segment.coordinates[index],
                    to: segment.coordinates[index + 1],
                    mode: Self.carrierMode(at: index, in: segment.transportModes),
                    segmentIndex: index
                )
                routes.append(route)
            }

            guard !Task.isCancelled else { return }

            let coordinates = Self.join(routes)
            guard coordinates.count > 1 else { continue }
            await onRouteLoaded(
                TripHeroLoadedDayRoute(dayIndex: segment.dayIndex, coordinates: coordinates)
            )
        }
    }

    // MARK: - Private

    private static func carrierMode(at segmentIndex: Int, in modes: [TransportMode?]) -> TransportMode? {
        let from = segmentIndex < modes.count ? modes[segmentIndex] : nil
        let to = segmentIndex + 1 < modes.count ? modes[segmentIndex + 1] : nil
        return TripRouteSegmentPlan.carrierMode(from: from, to: to)
    }

    /// 加载单段路线：主模式 → 备模式 → 直线。每次失败都打日志，
    /// 日志不含坐标，只含段序号与模式，避免把用户行程位置写进系统日志。
    private func loadSegment(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        mode: TransportMode?,
        segmentIndex: Int
    ) async -> [CLLocationCoordinate2D] {
        switch TripRouteSegmentPlan.plan(for: mode) {
        case .straightLongHaul:
            Self.logger.debug(
                "segment \(segmentIndex) long-haul (\(mode?.rawValue ?? "none", privacy: .public)), straight line by design"
            )
            return [from, to]

        case .road(let primary, let fallback):
            do {
                return try await routeProvider.route(from: from, to: to, transportType: primary)
            } catch {
                if Task.isCancelled { return [from, to] }
                Self.logger.notice(
                    "segment \(segmentIndex) primary route failed (transportType=\(primary.rawValue)), retrying fallback (transportType=\(fallback.rawValue)): \(String(describing: error), privacy: .public)"
                )
            }

            do {
                return try await routeProvider.route(from: from, to: to, transportType: fallback)
            } catch {
                Self.logger.error(
                    "segment \(segmentIndex) fallback route failed (transportType=\(fallback.rawValue)), using straight line: \(String(describing: error), privacy: .public)"
                )
                return [from, to]
            }
        }
    }

    private static func join<S: Sequence>(_ routes: S) -> [CLLocationCoordinate2D]
    where S.Element == [CLLocationCoordinate2D] {
        var coordinates: [CLLocationCoordinate2D] = []
        for route in routes {
            if coordinates.isEmpty {
                coordinates.append(contentsOf: route)
            } else {
                coordinates.append(contentsOf: route.dropFirst())
            }
        }
        return coordinates
    }
}
