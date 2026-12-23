//
//  RunTrack.swift
//  OpenHealthSync
//
//  A finished run's route as it goes into a file: every point Health has,
//  each with the heart rate and the cadence at that moment, in one piece per
//  stretch without a pause.
//
//  A file of exact places and times leads to the athlete's door when the run
//  began there. `hidingEnds` takes the places where the run began and ended
//  out of it.
//

import Foundation

nonisolated struct RunTrack: Sendable, Equatable {
    /// A figure Health recorded over a stretch of time, or at one moment.
    nonisolated struct Reading: Sendable, Equatable {
        let start: Date
        let end: Date
        let value: Double
    }

    nonisolated struct Point: Sendable, Equatable {
        let time: Date
        let latitude: Double
        let longitude: Double
        /// Meters. Nil where the GPS had no height.
        let elevation: Double?
        /// Beats per minute.
        let heartRate: Int?
        /// Steps per minute, both feet counted, as everywhere in the app.
        let stepsPerMinute: Double?
    }

    nonisolated struct Place: Sendable, Equatable {
        let latitude: Double
        let longitude: Double
    }

    /// At least two points each. A pause, or a stretch left out, lies
    /// between one and the next.
    let segments: [[Point]]
    /// Where the run began and ended, also when that was during a pause.
    let start: Place
    let finish: Place

    /// How long after a reading it still stands for a point. The watch reads
    /// heart rate about every five seconds.
    private static let readingLasts: TimeInterval = 10

    /// Nil without a route.
    ///
    /// - Parameter pauses: Apart from each other, oldest first.
    init?(route: [RoutePoint], heartRate: [Reading], stepsPerMinute: [Reading], pauses: [DateInterval]) {
        let fixes = route.filter {
            $0.horizontalAccuracy >= 0 && abs($0.latitude) <= 90 && abs($0.longitude) <= 180
                && !($0.latitude == 0 && $0.longitude == 0)
        }
        guard let first = fixes.first, let last = fixes.last else { return nil }

        var beats = Lookup(heartRate)
        var steps = Lookup(stepsPerMinute)
        var pieces: [[Point]] = [[]]
        var pausesOver = 0
        for fix in fixes {
            while pausesOver < pauses.count, pauses[pausesOver].end <= fix.timestamp {
                pausesOver += 1
                if pieces.last?.isEmpty == false { pieces.append([]) }
            }
            // Standing still, the GPS only wanders.
            if pausesOver < pauses.count, pauses[pausesOver].start < fix.timestamp { continue }
            pieces[pieces.count - 1].append(Point(
                time: fix.timestamp,
                latitude: fix.latitude,
                longitude: fix.longitude,
                // How Core Location says that it has no height.
                elevation: fix.verticalAccuracy > 0 ? fix.altitude : nil,
                heartRate: beats.value(at: fix.timestamp).map { Int($0.rounded()) },
                stepsPerMinute: steps.value(at: fix.timestamp)
            ))
        }
        self.init(
            pieces: pieces,
            start: Place(latitude: first.latitude, longitude: first.longitude),
            finish: Place(latitude: last.latitude, longitude: last.longitude)
        )
    }

    private init?(pieces: [[Point]], start: Place, finish: Place) {
        segments = pieces.filter { $0.count > 1 }
        guard !segments.isEmpty else { return nil }
        self.start = start
        self.finish = finish
    }

    /// Walks through readings beside points that come in the order of time.
    private struct Lookup {
        private let readings: [Reading]
        private var next = 0

        init(_ readings: [Reading]) {
            self.readings = readings.filter { $0.value > 0 }.sorted { $0.start < $1.start }
        }

        /// The newest reading by then, unless it is too old.
        mutating func value(at time: Date) -> Double? {
            while next < readings.count, readings[next].start <= time { next += 1 }
            guard next > 0 else { return nil }
            let reading = readings[next - 1]
            return time.timeIntervalSince(reading.end) <= RunTrack.readingLasts ? reading.value : nil
        }
    }
}

// MARK: - Hiding the start and the finish

nonisolated extension RunTrack {
    /// How far around the start and the finish nothing is left, in meters, at
    /// the least. As on the picture of a run, but never less on a short run.
    static let hiddenAtLeast: Double = 200

    /// The run without the two areas where it began and ended. Nil when
    /// nothing is left of it.
    ///
    /// Where the run passes such an area halfway, that goes too: many runs
    /// pass their own start, and a line or a pause at the door would show it.
    /// Several lines that stop at one circle give away its middle, so the
    /// door is not in the middle: see `Shift`.
    func hidingEnds(shift: Shift) -> RunTrack? {
        let centers = [shift.applied(to: start), shift.applied(to: finish)]
        let radius = Self.hiddenAtLeast + Shift.farthest
        var pieces: [[Point]] = []
        for segment in segments {
            pieces.append([])
            for point in segment {
                if centers.contains(where: { $0.distance(to: point) <= radius }) {
                    if pieces.last?.isEmpty == false { pieces.append([]) }
                } else {
                    pieces[pieces.count - 1].append(point)
                }
            }
        }
        return RunTrack(pieces: pieces, start: start, finish: finish)
    }

    /// How far the middle of a hidden area lies from the place it hides.
    ///
    /// Picked once and kept on the phone. Picked anew for each file, the
    /// middles of a few files would lie around the door.
    nonisolated struct Shift: Sendable, Equatable {
        static let nearest: Double = 50
        static let farthest: Double = 100

        /// Meters.
        let north: Double
        let east: Double

        /// - Parameters:
        ///   - direction: In radians.
        ///   - meters: Held between `nearest` and `farthest`.
        init(direction: Double, meters: Double) {
            let meters = min(max(meters, Self.nearest), Self.farthest)
            north = meters * cos(direction)
            east = meters * sin(direction)
        }

        private static let directionKey = "runFileShiftDirection"
        private static let metersKey = "runFileShiftMeters"

        static func kept(in defaults: UserDefaults = .standard) -> Shift {
            if let direction = defaults.object(forKey: directionKey) as? Double,
               let meters = defaults.object(forKey: metersKey) as? Double {
                return Shift(direction: direction, meters: meters)
            }
            let direction = Double.random(in: 0..<(2 * .pi))
            let meters = Double.random(in: nearest...farthest)
            defaults.set(direction, forKey: directionKey)
            defaults.set(meters, forKey: metersKey)
            return Shift(direction: direction, meters: meters)
        }

        fileprivate func applied(to place: Place) -> Place {
            Place(
                latitude: place.latitude + north / Place.metersPerDegree,
                longitude: place.longitude + east / place.metersPerDegreeEast
            )
        }
    }
}

nonisolated private extension RunTrack.Place {
    static let metersPerDegree = 111_320.0

    var metersPerDegreeEast: Double {
        max(Self.metersPerDegree * cos(latitude * .pi / 180), 1)
    }

    /// In meters, as on flat ground: right for the few hundred that matter.
    func distance(to point: RunTrack.Point) -> Double {
        var east = abs(point.longitude - longitude)
        // Across the date line the degrees jump by a full turn.
        if east > 180 { east = 360 - east }
        return hypot(east * metersPerDegreeEast, (point.latitude - latitude) * Self.metersPerDegree)
    }
}
