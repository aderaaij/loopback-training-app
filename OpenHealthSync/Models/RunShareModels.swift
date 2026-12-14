//
//  RunShareModels.swift
//  OpenHealthSync
//
//  What goes on the picture an athlete shares of a finished run, worked out
//  from what the run's screen already holds. Nothing here asks Apple Health
//  or the server for anything, and nothing leaves the phone.
//
//  As it comes, the card carries no place: no map, no place name, no
//  coordinate and no time of day. The route is reduced to a shape, and the
//  stretch around its start and its end is left off, so the line does not
//  lead to a front door. Heart rate is health data and stays off the card
//  until the athlete asks for it.
//
//  A map behind the route is the athlete's to switch on (see RunShareMap).
//  It shows where the run was, so it is off until they do. The two ends of
//  the route stay off the picture either way.
//
//  The card can be drawn over a photo of the athlete's own choosing (see
//  RunSharePhoto). What the photo shows is theirs to judge. Nothing its file
//  says about where and when it was taken reaches the picture.
//

import CoreGraphics
import Foundation

// MARK: - Format

/// The two shapes the picture comes in.
nonisolated enum RunShareFormat: String, CaseIterable, Identifiable, Sendable {
    /// 9:16, a full-screen story.
    case story
    /// 4:5, the tallest picture a feed shows whole.
    case post

    var id: String { rawValue }

    /// The card is laid out on a canvas 360 points across in either shape, so
    /// one set of type sizes serves both.
    var canvas: CGSize {
        switch self {
        case .story: CGSize(width: 360, height: 640)
        case .post: CGSize(width: 360, height: 450)
        }
    }

    /// Three pixels to the point: 1080 across, the width both shapes are
    /// posted at.
    static let pixelsPerPoint: CGFloat = 3

    var label: String {
        switch self {
        case .story:
            String(localized: "Story", comment: "A choice of shape for a picture to share: tall, 9 by 16, as a story on social media.")
        case .post:
            String(localized: "Post", comment: "A choice of shape for a picture to share: 4 by 5, as a post in a feed on social media. A noun.")
        }
    }
}

/// What the share sheet remembers from one time to the next: the shape and
/// the three switches. Nothing about any run.
enum RunSharePreferences {
    static let formatKey = "runShareFormat"
    static let showRouteKey = "runShareShowRoute"
    static let showMapKey = "runShareShowMap"
    static let showHeartRateKey = "runShareShowHeartRate"
}

// MARK: - Route

/// A run's route as a drawing: north up, no scale. The points fill a box
/// whose longer side is 1.
nonisolated struct RunShareRoute: Sendable, Equatable {
    /// East to the right, south down.
    let points: [CGPoint]
    /// The box the points fill. Its longer side is 1.
    let size: CGSize
    /// Where the box lies. The line on its own never uses it.
    let ground: Ground

    /// Where on earth the box of a route lies: what a map needs to be put
    /// behind the line, and nothing a card without a map reads.
    nonisolated struct Ground: Sendable, Equatable {
        /// The box's top left corner, in degrees.
        let north: Double
        let west: Double
        /// Degrees to the box's longer side, which is 1 in the drawing.
        let latitudeSpan: Double
        let longitudeSpan: Double

        /// Where a point of the drawing is on earth.
        func coordinate(of point: CGPoint) -> (latitude: Double, longitude: Double) {
            var longitude = west + point.x * longitudeSpan
            // Across the date line the degrees run past a half turn.
            if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
            return (north - point.y * latitudeSpan, longitude)
        }
    }

    /// How far around the start and around the end the line is left off, in
    /// meters. A route that begins and ends at home would otherwise point at
    /// the door.
    static let hiddenRadius: Double = 200
    /// On a short route the hidden stretch is this share of how far the route
    /// reaches instead, so that something is left to draw.
    private static let hiddenShare: Double = 0.12
    /// A route that never gets this far from itself, in meters, is a
    /// treadmill's drift or a walk around the garden, not a shape.
    private static let smallestExtent: Double = 100
    /// Bends smaller than this, in meters, are the GPS wandering.
    private static let noise: Double = 2.5

    /// Off the main thread: a long run is a couple of thousand points.
    @concurrent
    static func prepared(from route: [RoutePoint]) async -> RunShareRoute? {
        RunShareRoute(route: route)
    }

    /// Nil when there is nothing worth drawing, or when the ends could not
    /// be left off: a route is never drawn whole.
    init?(route: [RoutePoint]) {
        let fixes = route.filter {
            abs($0.latitude) <= 90 && abs($0.longitude) <= 180
                && !($0.latitude == 0 && $0.longitude == 0)
        }
        guard let origin = fixes.first, fixes.count >= 2 else { return nil }

        // Flat meters around where the run began. A run is small enough for
        // the curve of the earth not to show in its shape.
        let metersPerDegree = 111_320.0
        let eastScale = metersPerDegree * cos(origin.latitude * .pi / 180)
        let line = fixes.map { fix -> CGPoint in
            var east = fix.longitude - origin.longitude
            // Across the date line the degrees jump by a full turn.
            if east > 180 { east -= 360 } else if east < -180 { east += 360 }
            return CGPoint(x: east * eastScale, y: (origin.latitude - fix.latitude) * metersPerDegree)
        }

        let extent = Self.bounds(of: line).diagonal
        guard extent >= Self.smallestExtent else { return nil }

        let radius = min(Self.hiddenRadius, extent * Self.hiddenShare)
        guard let shown = Self.withoutEnds(line, radius: radius) else { return nil }

        // Finer than a pixel of the finished picture, and never finer than
        // the GPS itself.
        let drawn = Self.simplified(shown, tolerance: max(extent / 1200, Self.noise))
        let box = Self.bounds(of: drawn)
        let longer = max(box.width, box.height)
        guard drawn.count >= 2, longer > 0 else { return nil }

        points = drawn.map { CGPoint(x: ($0.x - box.minX) / longer, y: ($0.y - box.minY) / longer) }
        size = CGSize(width: box.width / longer, height: box.height / longer)
        ground = Ground(
            north: origin.latitude - box.minY / metersPerDegree,
            west: origin.longitude + box.minX / eastScale,
            latitudeSpan: longer / metersPerDegree,
            longitudeSpan: longer / eastScale
        )
    }

    /// The points placed in `rect`: as large as fits and in proportion.
    ///
    /// - Parameter anchor: Where in `rect` the drawing sits when it doesn't
    ///   fill it, each way from 0 (left, top) to 1 (right, bottom). The
    ///   middle by default.
    func points(in rect: CGRect, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> [CGPoint] {
        let scale = min(
            size.width > 0 ? rect.width / size.width : .infinity,
            size.height > 0 ? rect.height / size.height : .infinity
        )
        guard scale.isFinite else { return [] }
        let left = rect.minX + (rect.width - size.width * scale) * anchor.x
        let top = rect.minY + (rect.height - size.height * scale) * anchor.y
        return points.map { CGPoint(x: left + $0.x * scale, y: top + $0.y * scale) }
    }

    // MARK: Leaving the ends off

    /// The line from where it first leaves the circle around its start to
    /// where it last enters the circle around its end. Only those two
    /// stretches go: where a run passes its own start halfway, the line runs
    /// on, since a gap there would mark the spot.
    static func withoutEnds(_ line: [CGPoint], radius: Double) -> [CGPoint]? {
        guard let start = line.first, let end = line.last,
              let head = line.firstIndex(where: { distance($0, start) > radius }),
              let tail = line.lastIndex(where: { distance($0, end) > radius }),
              head <= tail
        else { return nil }

        var shown = Array(line[head...tail])
        // Begin and end on the circles themselves, not at whichever reading
        // happened to come next.
        if head > 0 {
            shown.insert(crossing(inside: line[head - 1], outside: line[head], center: start, radius: radius), at: 0)
        }
        if tail < line.count - 1 {
            shown.append(crossing(inside: line[tail + 1], outside: line[tail], center: end, radius: radius))
        }
        return shown
    }

    /// Where the step from a point inside a circle to one outside it crosses
    /// the circle.
    private static func crossing(inside: CGPoint, outside: CGPoint, center: CGPoint, radius: Double) -> CGPoint {
        let step = CGPoint(x: outside.x - inside.x, y: outside.y - inside.y)
        let from = CGPoint(x: inside.x - center.x, y: inside.y - center.y)
        let a = step.x * step.x + step.y * step.y
        let b = 2 * (from.x * step.x + from.y * step.y)
        let c = from.x * from.x + from.y * from.y - radius * radius
        let root = b * b - 4 * a * c
        guard a > 0, root >= 0 else { return outside }
        let t = min(max((-b + root.squareRoot()) / (2 * a), 0), 1)
        return CGPoint(x: inside.x + step.x * t, y: inside.y + step.y * t)
    }

    // MARK: Fewer points

    /// Ramer–Douglas–Peucker: drops every point that lies within `tolerance`
    /// of the line between the points kept around it.
    static func simplified(_ line: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard line.count > 2 else { return line }
        var keep = [Bool](repeating: false, count: line.count)
        keep[0] = true
        keep[line.count - 1] = true
        var spans = [(0, line.count - 1)]
        while let (low, high) = spans.popLast() {
            guard high > low + 1 else { continue }
            var farthest = low
            var reach = 0.0
            for index in (low + 1)..<high {
                let away = distance(line[index], toSegmentFrom: line[low], to: line[high])
                if away > reach {
                    reach = away
                    farthest = index
                }
            }
            if reach > tolerance {
                keep[farthest] = true
                spans.append((low, farthest))
                spans.append((farthest, high))
            }
        }
        return zip(line, keep).compactMap { $1 ? $0 : nil }
    }

    // MARK: Geometry

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private static func distance(_ point: CGPoint, toSegmentFrom a: CGPoint, to b: CGPoint) -> Double {
        let along = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let length = along.x * along.x + along.y * along.y
        guard length > 0 else { return distance(point, a) }
        let t = min(max(((point.x - a.x) * along.x + (point.y - a.y) * along.y) / length, 0), 1)
        return distance(point, CGPoint(x: a.x + along.x * t, y: a.y + along.y * t))
    }

    private static func bounds(of line: [CGPoint]) -> (minX: Double, minY: Double, width: Double, height: Double, diagonal: Double) {
        guard let first = line.first else { return (0, 0, 0, 0, 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in line {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return (minX, minY, maxX - minX, maxY - minY, hypot(maxX - minX, maxY - minY))
    }
}

// MARK: - The run

/// A finished run as the card needs it: the figures and the prepared route,
/// taken from what the run's screen has loaded.
struct RunShareRun: Equatable {
    let title: String
    let date: Date
    /// Meters.
    let distance: Double
    let duration: TimeInterval
    let averageHeartRate: Int?
    /// Meters climbed, as the watch recorded it.
    let elevationGain: Double?
    /// The athlete's own rating, 1 to 10.
    let effort: Double?
    /// Seconds per kilometer for each whole kilometer, in the order run.
    let splitPaces: [Double]
    let route: RunShareRoute?

    /// - Parameters:
    ///   - detailed: What the screen read from Apple Health; nil when that
    ///     failed and only the summary is there.
    ///   - sessionTitle: The planned session the run counts for, if any.
    static func prepared(summary: WorkoutSummary, detailed: DetailedWorkout?, sessionTitle: String?) async -> RunShareRun {
        let named = sessionTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let beats = detailed?.heartRate?.map(\.value).filter { $0 > 0 } ?? []
        var route: RunShareRoute?
        if let points = detailed?.route, points.count > 1 {
            route = await RunShareRoute.prepared(from: points)
        }
        return RunShareRun(
            title: named.flatMap { $0.isEmpty ? nil : $0 } ?? summary.activityName,
            date: summary.startDate,
            distance: detailed?.totalDistance ?? summary.distance ?? 0,
            duration: detailed?.duration ?? summary.duration,
            averageHeartRate: beats.isEmpty ? nil : Int((beats.reduce(0, +) / Double(beats.count)).rounded()),
            elevationGain: detailed.flatMap(elevationGain),
            // An estimate is the watch's guess. On a picture for other
            // people, effort is only what the athlete said it was.
            effort: detailed?.effortScore,
            // A last part well short of a kilometer has a pace of its own
            // that says little beside the whole ones.
            splitPaces: (detailed?.splits ?? []).filter { $0.distance >= 500 && $0.pace > 0 }.map(\.pace),
            route: route
        )
    }

    /// The climb the watch saved with the workout, which is the figure
    /// Fitness shows. The extractor keeps metadata as text, so a quantity
    /// arrives as "124.6 m" or "12460 cm". No figure is made up from the
    /// route's altitudes: summed GPS heights overstate a climb.
    private static func elevationGain(_ workout: DetailedWorkout) -> Double? {
        guard let parts = workout.metadata?["HKElevationAscended"]?.split(separator: " "),
              parts.count == 2, let value = Double(parts[0]), value.isFinite
        else { return nil }
        let metersPerUnit: [Substring: Double] = [
            "m": 1, "cm": 0.01, "mm": 0.001, "km": 1000, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344,
        ]
        return metersPerUnit[parts[1]].map { value * $0 }
    }
}

// MARK: - The card

/// One figure on the card: a label over a number and, where it has one, a
/// unit. All three are in the reader's language already.
struct RunShareFigure: Equatable, Identifiable {
    enum Kind: String {
        case distance, time, pace, elevation, heartRate, effort
    }

    let kind: Kind
    let label: String
    let value: String
    var unit: String?

    var id: Kind { kind }

    /// "Distance 8.42 km": the figure as VoiceOver reads it.
    var spoken: String {
        [label, value, unit].compactMap(\.self).joined(separator: " ")
    }
}

/// The drawing on the card.
enum RunShareGraphic: Equatable {
    case route(RunShareRoute)
    /// The same line on a map of where it was run.
    case map(RunShareRoute)
    /// A bar for each kilometer, by its pace in seconds per kilometer.
    case splits([Double])
    /// A run with neither, such as one on a treadmill: the figures carry
    /// the card.
    case none
}

/// Everything the card shows, as text ready to draw. Two cards with the same
/// content are the same picture.
struct RunShareCardContent: Equatable {
    let title: String
    /// When the run began. Only its day is used.
    let date: Date
    /// "SAT 12 DEC 2026": the day only. When someone is usually out is not
    /// for a picture.
    let dateLine: String
    let distance: RunShareFigure
    /// Time and average pace.
    let headline: [RunShareFigure]
    /// At most three more, from what the run has.
    let secondary: [RunShareFigure]
    private(set) var graphic: RunShareGraphic
    /// The card is drawn over a photo the athlete chose.
    let overPhoto: Bool
    /// The name, the day and the figures in words.
    private let spokenFigures: [String]

    /// The picture in words, for VoiceOver.
    var spokenDescription: String {
        var spoken = spokenFigures
        switch graphic {
        case .route:
            spoken.append(String(localized: "The route as a line, without a map", comment: "Part of a spoken description of a picture of a run, after its figures."))
        case .map:
            spoken.append(String(localized: "The route on a map", comment: "Part of a spoken description of a picture of a run, after its figures."))
        case .splits:
            spoken.append(String(localized: "The pace of each kilometer as bars", comment: "Part of a spoken description of a picture of a run, after its figures."))
        case .none:
            break
        }
        if overPhoto {
            spoken.append(String(localized: "Over a photo you chose", comment: "Part of a spoken description of a picture of a run, after its figures: the figures are drawn over a photo from the reader's own library."))
        }
        return spoken.joined(separator: ", ")
    }

    /// The same card with its route as a bare line: what is drawn when the
    /// map could not be had.
    var withoutMap: RunShareCardContent {
        guard case .map(let route) = graphic else { return self }
        var card = self
        card.graphic = .route(route)
        return card
    }

    /// - Parameters:
    ///   - showMap: Put a map behind the route. Counts only where the route
    ///     is shown, and not over a photo, which has the middle of the card.
    ///   - overPhoto: The card goes over a photo of the athlete's choosing.
    ///     The photo is the picture then, so the map and the bars for the
    ///     splits stay off it.
    init(
        run: RunShareRun, showRoute: Bool, showMap: Bool = false, showHeartRate: Bool,
        overPhoto: Bool = false, units: DisplayUnits
    ) {
        title = run.title
        date = run.date
        dateLine = run.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()).localizedUppercase
        distance = RunShareFigure(
            kind: .distance, label: String(localized: "Distance"),
            value: units.distanceNumber(meters: run.distance), unit: units.distanceUnit
        )
        headline = [
            RunShareFigure(
                kind: .time,
                label: String(localized: "Time", comment: "A length of time, not a time of day: time spent running, or the time a distance takes."),
                value: DurationText.stopwatch(run.duration)
            ),
            RunShareFigure(
                kind: .pace,
                label: String(localized: "Avg pace", comment: "Label over a workout's average pace, kept short."),
                value: units.paceNumber(duration: run.duration, meters: run.distance), unit: units.paceUnit
            ),
        ]

        var more: [RunShareFigure] = []
        if let gain = run.elevationGain, gain >= 1 {
            more.append(RunShareFigure(
                kind: .elevation,
                label: String(localized: "Elev gain", comment: "Label over how many meters or feet a run climbed in total, kept short."),
                value: units.elevationNumber(meters: gain), unit: units.elevationUnit
            ))
        }
        if showHeartRate, let beats = run.averageHeartRate {
            more.append(RunShareFigure(
                kind: .heartRate,
                label: String(localized: "Avg HR", comment: "Label over a workout's average heart rate, kept short."),
                value: "\(beats)", unit: UnitLabel.bpm
            ))
        }
        if let effort = run.effort {
            more.append(RunShareFigure(
                kind: .effort,
                label: String(localized: "Effort", comment: "Label over how hard the athlete rated a run, from 1 to 10."),
                value: effort == effort.rounded() ? effort.formatted(decimals: 0) : effort.formatted(decimals: 1),
                unit: "/10"
            ))
        }
        secondary = more

        self.overPhoto = overPhoto
        if showRoute, let route = run.route {
            graphic = showMap && !overPhoto ? .map(route) : .route(route)
        } else if run.splitPaces.count > 1, !overPhoto {
            graphic = .splits(run.splitPaces)
        } else {
            graphic = .none
        }

        spokenFigures = [run.title, run.date.formatted(date: .complete, time: .omitted)]
            + ([distance] + headline + secondary).map(\.spoken)
    }
}
