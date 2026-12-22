//
//  RunShareMap.swift
//  OpenHealthSync
//
//  The map behind the route on the picture of a run, for an athlete who
//  switched it on: a picture of Apple's map of the area, in the quiet
//  look the run's own screen uses, light or dark with the card, and where the route's points fall on it.
//
//  To draw it the phone asks Apple Maps for that area, as the run's screen
//  does for its own map. The route is not sent: the card draws it on top.
//  Apple's mark and its "Legal" stay in the corners of the map, which is
//  what using its maps asks.
//

import MapKit
import UIKit

nonisolated struct RunShareMap: Sendable {
    /// What the map was made for. A map is used again for the same route at
    /// the same size, light or dark.
    let route: RunShareRoute
    let isDark: Bool
    /// Points, as the card measured its map.
    let size: CGSize
    let image: UIImage
    /// The route's points on the image, in points from its top left.
    let line: [CGPoint]

    func fits(_ route: RunShareRoute, size: CGSize, isDark: Bool) -> Bool {
        self.route == route && self.size == size && self.isDark == isDark
    }

    /// Kept clear between the route and the edge of the map.
    private static let margin: CGFloat = 26
    /// More at the bottom, where Apple's mark and "Legal" are.
    private static let marginUnderRoute: CGFloat = 38
    /// A map never shows less than this from side to side, in meters: closer
    /// in there is little left of it but one street.
    private static let narrowest: Double = 600
    /// How long to wait for Apple's map. The Share button waits with it.
    private static let patience: Duration = .seconds(10)

    /// Nil when the map can't be had: no connection, no answer in time, or
    /// a route that lies across the date line.
    @MainActor
    static func make(of route: RunShareRoute, size: CGSize, isDark: Bool) async -> RunShareMap? {
        guard size.width > margin * 2, size.height > margin + marginUnderRoute else { return nil }

        let corners = [CGPoint.zero, CGPoint(x: route.size.width, y: route.size.height)]
            .map { coordinate(route.ground.coordinate(of: $0)) }
        guard corners.allSatisfy(CLLocationCoordinate2DIsValid) else { return nil }
        let northWest = MKMapPoint(corners[0])
        let southEast = MKMapPoint(corners[1])
        guard southEast.x >= northWest.x, southEast.y >= northWest.y else { return nil }

        // The route's box goes in the middle of the room the margins leave,
        // as large as fits.
        let room = CGRect(
            x: margin, y: margin,
            width: size.width - margin * 2, height: size.height - margin - marginUnderRoute
        )
        let closest = narrowest * MKMapPointsPerMeterAtLatitude(corners[0].latitude) / size.width
        let mapPointsPerPoint = max(
            (southEast.x - northWest.x) / room.width,
            (southEast.y - northWest.y) / room.height,
            closest
        )
        guard mapPointsPerPoint.isFinite, mapPointsPerPoint > 0 else { return nil }

        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(
            x: (northWest.x + southEast.x) / 2 - room.midX * mapPointsPerPoint,
            y: (northWest.y + southEast.y) / 2 - room.midY * mapPointsPerPoint,
            width: size.width * mapPointsPerPoint,
            height: size.height * mapPointsPerPoint
        )
        options.size = size
        // Light or dark as the card, whatever the phone is set to, and as
        // fine as the card.
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = isDark ? .dark : .light
            traits.displayScale = RunShareFormat.pixelsPerPoint
        }
        // The look of the map on the run's screen: no shops, no traffic.
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        look.showsTraffic = false
        options.preferredConfiguration = look

        guard let snapshot = await MapRequest(options).snapshot(within: patience) else { return nil }
        return RunShareMap(
            route: route,
            isDark: isDark,
            size: size,
            image: snapshot.image,
            line: route.points.map { snapshot.point(for: coordinate(route.ground.coordinate(of: $0))) }
        )
    }

    private static func coordinate(_ place: (latitude: Double, longitude: Double)) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }
}

/// One wait for one map. On a poor connection Apple's map can take longer
/// than anyone waits for a picture, so the wait ends by itself.
@MainActor
private final class MapRequest {
    private let snapshotter: MKMapSnapshotter
    private var waiting: CheckedContinuation<MKMapSnapshotter.Snapshot?, Never>?

    init(_ options: MKMapSnapshotter.Options) {
        snapshotter = MKMapSnapshotter(options: options)
    }

    func snapshot(within patience: Duration) async -> MKMapSnapshotter.Snapshot? {
        await withCheckedContinuation { continuation in
            waiting = continuation
            snapshotter.start(with: .main) { snapshot, _ in
                MainActor.assumeIsolated { self.finish(snapshot) }
            }
            Task {
                try? await Task.sleep(for: patience)
                self.finish(nil)
            }
        }
    }

    /// Whichever comes first, the map or the end of the wait, is the answer.
    private func finish(_ snapshot: MKMapSnapshotter.Snapshot?) {
        guard let waiting else { return }
        self.waiting = nil
        if snapshot == nil { snapshotter.cancel() }
        waiting.resume(returning: snapshot)
    }
}
