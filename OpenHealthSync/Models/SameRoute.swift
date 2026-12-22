//
//  SameRoute.swift
//  OpenHealthSync
//
//  Whether two runs followed the same path, and which of the earlier ones a
//  run's page shows. Nothing here asks Apple Health or the server for
//  anything.
//
//  Two runs are on the same route when every part of each lies within 35
//  meters of the other, at the same point along the way, and they are about
//  equally long. A match that is missed costs a line on a page; a wrong one
//  compares two runs that can't be compared, so in doubt it is no match:
//
//  - A start some tens of meters along the route is the same route. One a
//    few hundred meters along it is not.
//  - The other way round is another route: its hills are the other way round
//    too. An out-and-back has no other way round.
//  - A bit extra is another route, from about a hundred meters off the path.
//    So is one lap more or less.
//  - A stretch without GPS counts as a straight line. On a straight road that
//    is where the run went; around a bend it is not, and the run is left out.
//

import Foundation

// MARK: - The path of a run

/// The path of one run as a point every 50 meters, to about a meter: enough
/// to tell routes apart by, and all that is kept of one.
nonisolated struct RouteTrace: Codable, Sendable, Equatable {
    /// Meters between two points.
    static let step: Double = 50
    /// Shorter than this there is too little to tell a route by.
    private static let shortest: Double = 1000
    /// How far beside the other path is still on it: a street's width and the
    /// error of two GPS readings.
    private static let corridor: Double = 35
    /// How far apart two runs may start.
    private static let startsWithin: Double = 150
    /// So many points in a row off the other path, a hundred meters and more,
    /// is another way. Fewer is a GPS reading gone astray.
    private static let astray = 3

    /// In hundred-thousandths of a degree.
    private let latitudes: [Int32]
    private let longitudes: [Int32]
    /// Along the path, in meters.
    let length: Double

    private struct Point {
        var x: Double
        var y: Double

        func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }

        /// To the nearest point of the line from `a` to `b`.
        func distance(from a: Point, to b: Point) -> Double {
            let along = Point(x: b.x - a.x, y: b.y - a.y)
            let square = along.x * along.x + along.y * along.y
            guard square > 0 else { return distance(to: a) }
            let t = min(max(((x - a.x) * along.x + (y - a.y) * along.y) / square, 0), 1)
            return distance(to: Point(x: a.x + along.x * t, y: a.y + along.y * t))
        }
    }

    /// Flat meters around one place. A run is small enough for that.
    private struct Plane {
        static let metersPerDegree = 111_320.0
        let latitude: Double
        let longitude: Double
        let eastScale: Double

        init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
            eastScale = max(Self.metersPerDegree * cos(latitude * .pi / 180), 1)
        }

        func point(_ latitude: Double, _ longitude: Double) -> Point {
            // Across the date line the degrees jump by a full turn.
            let east = (longitude - self.longitude).remainder(dividingBy: 360)
            return Point(x: east * eastScale, y: (latitude - self.latitude) * Self.metersPerDegree)
        }

        func degrees(_ point: Point) -> (latitude: Double, longitude: Double) {
            (latitude + point.y / Self.metersPerDegree,
             (longitude + point.x / eastScale).remainder(dividingBy: 360))
        }
    }

    /// Nil for a route too short to tell from another.
    init?(route: [RoutePoint]) {
        let fixes = route.filter {
            abs($0.latitude) <= 90 && abs($0.longitude) <= 180
                && !($0.latitude == 0 && $0.longitude == 0)
                && (0...50).contains($0.horizontalAccuracy)
        }
        guard let first = fixes.first else { return nil }
        let plane = Plane(latitude: first.latitude, longitude: first.longitude)

        var last = Point(x: 0, y: 0)
        var points = [last]
        var walked = 0.0
        /// Meters since the last point that was kept.
        var since = 0.0
        for fix in fixes.dropFirst() {
            let next = plane.point(fix.latitude, fix.longitude)
            let far = last.distance(to: next)
            // Standing still, GPS wanders on the spot.
            guard far >= 5 else { continue }
            var along = Self.step - since
            while along <= far {
                let t = along / far
                points.append(Point(x: last.x + (next.x - last.x) * t, y: last.y + (next.y - last.y) * t))
                along += Self.step
            }
            since = far - (along - Self.step)
            walked += far
            last = next
        }
        guard walked >= Self.shortest else { return nil }
        if since > 0 { points.append(last) }

        let places = points.map(plane.degrees)
        latitudes = places.map { Int32(($0.latitude * 100_000).rounded()) }
        longitudes = places.map { Int32(($0.longitude * 100_000).rounded()) }
        length = walked.rounded()
    }

    /// Whether the path covers the run. A route can come in from the watch in
    /// pieces, and one that was read halfway is not to be kept. Over a run
    /// that ended less than a day ago the last piece can still be on its way,
    /// so then hardly anything may be missing; later, what GPS made shorter
    /// is as good as it gets.
    func covers(_ distance: Double, endedAt end: Date, now: Date) -> Bool {
        length >= distance * (now.timeIntervalSince(end) < 86_400 ? 0.98 : 0.9)
    }

    // MARK: Matching

    /// Whether two runs were about equally long: within 2 percent or 150
    /// meters, which two recordings of one route can differ by, and always
    /// within a lap of a track. With 3 percent, 25 laps and 26 pass for the
    /// same too often. Asked first, since it takes no route.
    static func equallyLong(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) <= min(max(max(a, b) * 0.02, 150), 350)
    }

    func isSameRoute(as other: RouteTrace) -> Bool {
        guard let latitude = latitudes.first, let longitude = longitudes.first,
              // What the watch measured was compared before; this keeps a
              // path that is missing a part from passing for the whole. Wide,
              // because a restless GPS alone makes a path 5 percent longer.
              abs(length - other.length) <= max(length, other.length) * 0.1
        else { return false }
        let plane = Plane(latitude: Double(latitude) / 100_000, longitude: Double(longitude) / 100_000)
        let line = points(on: plane), otherLine = other.points(on: plane)
        guard line[0].distance(to: otherLine[0]) <= Self.startsWithin else { return false }
        return Self.keeps(line, to: otherLine) && Self.keeps(otherLine, to: line)
    }

    private func points(on plane: Plane) -> [Point] {
        zip(latitudes, longitudes).map { plane.point(Double($0) / 100_000, Double($1) / 100_000) }
    }

    /// Whether every part of `line` lies beside `other`, looking only around
    /// the same point along the way.
    private static func keeps(_ line: [Point], to other: [Point]) -> Bool {
        guard line.count > 1, other.count > 1 else { return false }
        let scale = Double(other.count - 1) / Double(line.count - 1)
        // For the start that lay further along, and for what two recordings
        // of the same way differ in length up to there.
        let reach = Int((150 / step + Double(line.count) * 0.01).rounded(.up))
        let allowed = max(2, line.count / 20)
        var off = 0
        var inARow = 0

        for (index, point) in line.enumerated() {
            let middle = Int(Double(index) * scale)
            let low = max(middle - reach, 0), high = min(middle + reach, other.count - 2)
            let isBeside = low <= high && (low...high).contains {
                point.distance(from: other[$0], to: other[$0 + 1]) <= corridor
            }
            if isBeside {
                inARow = 0
            } else {
                off += 1
                inARow += 1
                if inARow >= astray || off > allowed { return false }
            }
        }
        return true
    }
}

// MARK: - What the page shows

/// A run and the earlier ones on its route.
nonisolated struct SameRouteRuns: Sendable, Equatable {
    struct Run: Sendable, Equatable, Identifiable {
        let id: UUID
        let start: Date
        /// Without the pauses.
        let duration: TimeInterval
        /// Meters.
        let distance: Double
        var heartRate: Int?
    }

    /// How many of the latest earlier runs are shown.
    static let latest = 5

    let this: Run
    /// Newest first.
    private(set) var earlier: [Run]
    /// Runs from before this day were not looked at.
    let since: Date

    /// The latest earlier runs, the fastest of all when it was longer ago,
    /// and this run among them, the fastest first.
    var shown: [Run] {
        var runs = Array(earlier.prefix(Self.latest))
        if let best = earlier.min(by: Self.isFaster), !runs.contains(where: { $0.id == best.id }) {
            runs.append(best)
        }
        return (runs + [this]).sorted(by: Self.isFaster)
    }

    /// Some of the earlier runs are not among those shown.
    var leavesSomeOut: Bool { earlier.count + 1 > shown.count }

    /// By the time it took and not by pace: the way is the same, and the
    /// distance is what GPS made of it that day. Two runs with the same time
    /// on screen are equally fast, and the first to run it stays ahead.
    private static func isFaster(_ a: Run, _ b: Run) -> Bool {
        (Int(a.duration), a.start) < (Int(b.duration), b.start)
    }

    mutating func note(heartRates: [UUID: Int]) {
        for index in earlier.indices { earlier[index].heartRate = heartRates[earlier[index].id] }
    }
}

nonisolated extension [TimeSeries] {
    /// The average of a heart-rate series, as a workout's page shows it.
    var averageHeartRate: Int? {
        let beats = map(\.value).filter { $0 > 0 }
        guard !beats.isEmpty else { return nil }
        return Int((beats.reduce(0, +) / Double(beats.count)).rounded())
    }
}
