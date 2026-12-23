//
//  RouteProfile.swift
//  OpenHealthSync
//
//  A finished run to explore: where it was, how fast and at what heart rate
//  at every moment, ready for the map and the chart of its full-screen page.
//  Display only: none of this is sent to the server.
//
//  Time here is time on the workout's own clock, which stands still during a
//  pause. A pause takes no room on the chart, so both sides of it lie at the
//  same time there, and nothing is drawn or worked out across it.
//

import Foundation

// MARK: - The workout's clock

/// Turns a moment of the day into time on the workout's clock.
nonisolated struct WorkoutClock: Sendable {
    let start: Date
    /// Not overlapping, oldest first.
    let pauses: [DateInterval]

    func elapsed(at date: Date) -> TimeInterval {
        pauses.reduce(date.timeIntervalSince(start)) { total, pause in
            total - max(0, min(date, pause.end).timeIntervalSince(max(start, pause.start)))
        }
    }

    /// The moments a pause begins and ends still belong to the run.
    func isPaused(at date: Date) -> Bool {
        pauses.contains { date > $0.start && date < $0.end }
    }

    /// Which part of the run a moment is in: 0 until the first pause.
    func part(at date: Date) -> Int {
        pauses.count { $0.end <= date }
    }
}

// MARK: - The run

nonisolated struct RouteProfile: Sendable {
    struct Place: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    struct Point: Equatable, Sendable {
        let elapsed: TimeInterval
        /// Meters from the start.
        let distance: Double
        let place: Place
        /// Meters per second, smoothed.
        let speed: Double
    }

    struct Reading: Equatable, Sendable {
        let elapsed: TimeInterval
        let value: Double
    }

    /// What is known of one moment. Without a place it is a moment GPS missed.
    struct Moment: Equatable, Sendable {
        let elapsed: TimeInterval
        var place: Place?
        var distance: Double?
        var speed: Double?
        var bpm: Double?
    }

    /// The route in pieces: it breaks at a pause and where GPS was lost.
    let stretches: [[Point]]
    /// The heart rate, broken at a pause and where nothing was measured.
    let heartRate: [[Reading]]
    let activeDuration: TimeInterval
    /// When the pauses were, on the workout's clock.
    let pauses: [TimeInterval]

    /// The two lines of the chart: averages over short steps, so that a long
    /// run is a line and not a smear. Speeds in meters per second.
    let speedTrace: [[Reading]]
    let heartRateTrace: [[Reading]]

    /// Nobody runs faster than this, in meters per second: GPS jumped.
    private static let fastest = 12.0
    /// Worse than this many meters, a reading says little about where.
    private static let worstAccuracy = 50.0
    /// Speed is averaged over so many seconds: GPS wavers from one reading to
    /// the next, and a rep of a minute still has to show.
    private static let smoothing: TimeInterval = 20
    /// About as many points as a phone can show side by side.
    private static let traceSteps = 240.0

    init(route: [RoutePoint], heartRate samples: [TimeSeries], start: Date, end: Date,
         pauses intervals: [DateInterval], totalDistance: Double?) {
        let clock = WorkoutClock(start: start, pauses: intervals.sorted { $0.start < $1.start })
        activeDuration = max(clock.elapsed(at: end), 0)
        pauses = clock.pauses
            .filter { $0.start > start && $0.end < end }
            .map { clock.elapsed(at: $0.start) }

        let pieces = Self.pieces(of: Self.clean(route, clock: clock, end: end), clock: clock)
        stretches = Self.stretches(pieces, clock: clock, totalDistance: totalDistance)
        heartRate = Self.heartRate(samples, clock: clock, end: end)

        let step = max(activeDuration / Self.traceSteps, 1)
        speedTrace = stretches.map { Self.trace($0.map { Reading(elapsed: $0.elapsed, value: $0.speed) }, step: step) }
        heartRateTrace = heartRate.map { Self.trace($0, step: step) }
    }

    // MARK: A moment

    /// What there is to say about a moment. Between two readings it is worked
    /// out from both; between two stretches there is nothing to say.
    func moment(at time: TimeInterval) -> Moment {
        let time = min(max(time, 0), activeDuration)
        var moment = Moment(elapsed: time)
        if let (a, b, t) = Self.around(time, in: stretches, elapsed: \.elapsed) {
            moment.place = Place(
                latitude: a.place.latitude + (b.place.latitude - a.place.latitude) * t,
                // Across the date line the degrees jump by a full turn.
                longitude: (a.place.longitude
                    + (b.place.longitude - a.place.longitude).remainder(dividingBy: 360) * t)
                    .remainder(dividingBy: 360)
            )
            moment.distance = a.distance + (b.distance - a.distance) * t
            moment.speed = a.speed + (b.speed - a.speed) * t
        }
        if let (a, b, t) = Self.around(time, in: heartRate, elapsed: \.elapsed) {
            moment.bpm = a.value + (b.value - a.value) * t
        }
        return moment
    }

    /// The two neighbours of a time within one piece, and how far it is from
    /// the first to the second.
    private static func around<T>(_ time: TimeInterval, in pieces: [[T]],
                                  elapsed: (T) -> TimeInterval) -> (T, T, Double)? {
        guard let piece = pieces.first(where: { piece in
            guard let first = piece.first, let last = piece.last else { return false }
            return elapsed(first) <= time && time <= elapsed(last)
        }) else { return nil }

        // The first one at or after the time.
        var low = 0, high = piece.count - 1
        while low < high {
            let middle = (low + high) / 2
            if elapsed(piece[middle]) < time { low = middle + 1 } else { high = middle }
        }
        let after = piece[low], before = piece[max(low - 1, 0)]
        let span = elapsed(after) - elapsed(before)
        return (before, after, span > 0 ? (time - elapsed(before)) / span : 1)
    }

    // MARK: From GPS to a line

    /// The fixes that can be right, in order, without those of a pause and
    /// without the odd one that lies far off and is back a second later.
    private static func clean(_ route: [RoutePoint], clock: WorkoutClock, end: Date) -> [RoutePoint] {
        var fixes: [RoutePoint] = []
        let running = route
            .filter {
                abs($0.latitude) <= 90 && abs($0.longitude) <= 180
                    && !($0.latitude == 0 && $0.longitude == 0)
                    && $0.timestamp >= clock.start && $0.timestamp <= end
                    && !clock.isPaused(at: $0.timestamp)
            }
            .sorted { $0.timestamp < $1.timestamp }
        // An app that doesn't write down how sure a fix is calls all of them
        // unsure. The run's page draws those too.
        let sure = running.filter { (0...worstAccuracy).contains($0.horizontalAccuracy) }
        for fix in sure.count * 2 >= running.count ? sure : running where fixes.last.map({ $0.timestamp < fix.timestamp }) ?? true {
            fixes.append(fix)
        }
        guard fixes.count > 2 else { return fixes }
        return fixes.indices.filter { index in
            let before = index > 0 ? speed(from: fixes[index - 1], to: fixes[index]) : .infinity
            let after = index + 1 < fixes.count ? speed(from: fixes[index], to: fixes[index + 1]) : .infinity
            return min(before, after) <= fastest
        }.map { fixes[$0] }
    }

    /// Breaks the line at a pause, where no fix came in for a while, and at a
    /// jump no runner makes.
    private static func pieces(of fixes: [RoutePoint], clock: WorkoutClock) -> [[RoutePoint]] {
        guard let first = fixes.first else { return [] }
        // Some apps, and the longest runs, have a fix only now and then.
        let longestStep = max(20, 5 * middleStep(fixes))

        var pieces = [[first]]
        for (a, b) in zip(fixes, fixes.dropFirst()) {
            if clock.part(at: a.timestamp) != clock.part(at: b.timestamp)
                || b.timestamp.timeIntervalSince(a.timestamp) > longestStep
                || speed(from: a, to: b) > fastest {
                pieces.append([])
            }
            pieces[pieces.count - 1].append(b)
        }
        return pieces.filter { $0.count > 1 }
    }

    private static func stretches(_ pieces: [[RoutePoint]], clock: WorkoutClock,
                                  totalDistance: Double?) -> [[Point]] {
        // How far along the route each piece starts. A stretch without GPS
        // counts as a straight line; the way walked in a pause doesn't count.
        var walked = 0.0
        var distances: [[Double]] = []
        for (index, piece) in pieces.enumerated() {
            if index > 0, let last = pieces[index - 1].last, let first = piece.first,
               clock.part(at: last.timestamp) == clock.part(at: first.timestamp),
               speed(from: last, to: first) <= fastest {
                walked += meters(from: last, to: first)
            }
            var along = [walked]
            for (a, b) in zip(piece, piece.dropFirst()) {
                walked += meters(from: a, to: b)
                along.append(walked)
            }
            distances.append(along)
        }

        // The watch measures the distance with more than GPS. Where the two
        // agree but for a little, the route ends on the distance the run's
        // page shows; where they don't, part of the route is missing.
        var scale = 1.0
        if let totalDistance, walked > 0, (0.95...1.05).contains(totalDistance / walked) {
            scale = totalDistance / walked
        }

        // The speed a fix came with is measured apart from the place, and
        // doesn't jump when the place does. Not every app writes it down.
        let all = pieces.joined()
        let hasSpeeds = all.count { $0.speed > 0 } * 2 >= all.count

        return zip(pieces, distances).map { piece, along in
            let times = piece.map { clock.elapsed(at: $0.timestamp) }
            let raw = piece.indices.map { index in
                if hasSpeeds, piece[index].speed >= 0 { return min(piece[index].speed, fastest) }
                let a = max(index - 1, 0), b = min(index + 1, piece.count - 1)
                return min(scale * (along[b] - along[a]) / (times[b] - times[a]), fastest)
            }
            let speeds = smoothed(raw, at: times, over: max(smoothing, 4 * middleStep(piece)))
            return piece.indices.map {
                Point(elapsed: times[$0], distance: along[$0] * scale,
                      place: Place(latitude: piece[$0].latitude, longitude: piece[$0].longitude),
                      speed: speeds[$0])
            }
        }
    }

    /// How long after one fix the next one usually comes.
    private static func middleStep(_ fixes: [RoutePoint]) -> TimeInterval {
        let steps = zip(fixes, fixes.dropFirst()).map { $1.timestamp.timeIntervalSince($0.timestamp) }.sorted()
        return steps.isEmpty ? 0 : steps[steps.count / 2]
    }

    /// First the median of five, which a single wild reading can't move, then
    /// the average of what is around it.
    private static func smoothed(_ values: [Double], at times: [TimeInterval], over window: TimeInterval) -> [Double] {
        let steady = values.indices.map { index in
            let near = values[max(index - 2, 0)...min(index + 2, values.count - 1)].sorted()
            return near.count.isMultiple(of: 2)
                ? (near[near.count / 2 - 1] + near[near.count / 2]) / 2
                : near[near.count / 2]
        }
        var result: [Double] = []
        result.reserveCapacity(values.count)
        var first = 0, next = 0, sum = 0.0
        for time in times {
            while next < steady.count, times[next] <= time + window / 2 { sum += steady[next]; next += 1 }
            while times[first] < time - window / 2 { sum -= steady[first]; first += 1 }
            result.append(max(sum / Double(next - first), 0))
        }
        return result
    }

    private static func speed(from a: RoutePoint, to b: RoutePoint) -> Double {
        meters(from: a, to: b) / max(b.timestamp.timeIntervalSince(a.timestamp), 0.001)
    }

    /// Flat, which between two fixes of a run it is.
    private static func meters(from a: RoutePoint, to b: RoutePoint) -> Double {
        let north = (b.latitude - a.latitude) * 111_195
        let east = (b.longitude - a.longitude).remainder(dividingBy: 360) * 111_195
            * cos((a.latitude + b.latitude) / 2 * .pi / 180)
        return hypot(north, east)
    }

    // MARK: Heart rate

    private static func heartRate(_ samples: [TimeSeries], clock: WorkoutClock, end: Date) -> [[Reading]] {
        let kept = samples
            .filter {
                $0.value > 0 && $0.timestamp >= clock.start && $0.timestamp <= end
                    && !clock.isPaused(at: $0.timestamp)
            }
            .sorted { $0.timestamp < $1.timestamp }
        var pieces: [[Reading]] = []
        var last: Date?
        for sample in kept {
            if last.map({
                sample.timestamp.timeIntervalSince($0) > HeartRateProfile.longestHold
                    || clock.part(at: $0) != clock.part(at: sample.timestamp)
            }) ?? true {
                pieces.append([])
            }
            pieces[pieces.count - 1].append(
                Reading(elapsed: clock.elapsed(at: sample.timestamp), value: sample.value))
            last = sample.timestamp
        }
        return pieces.filter { $0.count > 1 }
    }

    // MARK: The chart

    /// One reading for each step. A piece keeps its two ends, so that the
    /// line reaches the pause it stops at.
    private static func trace(_ readings: [Reading], step: TimeInterval) -> [Reading] {
        guard let first = readings.first, let last = readings.last, readings.count > 2 else { return readings }
        var trace = [first]
        var bin: [Reading] = []
        func closeBin() {
            guard !bin.isEmpty else { return }
            let count = Double(bin.count)
            trace.append(Reading(elapsed: bin.reduce(0) { $0 + $1.elapsed } / count,
                                 value: bin.reduce(0) { $0 + $1.value } / count))
            bin = []
        }
        for reading in readings.dropFirst().dropLast() {
            if let open = bin.first, Int(open.elapsed / step) != Int(reading.elapsed / step) { closeBin() }
            bin.append(reading)
        }
        closeBin()
        trace.append(last)
        return trace
    }
}

// MARK: - Pace in colours

/// The five steps a run's paces are told apart in, 1 for the slowest and 5
/// for the fastest. They follow the run: from the pace nearly all of it was
/// slower than to the one nearly all of it was faster than, so that a stop at
/// a crossing or a leap of GPS doesn't leave the rest of the route one colour.
nonisolated struct PaceScale: Equatable, Sendable {
    static let count = 5
    /// Slower than this, in meters per second, is standing around. It has no
    /// pace worth a number.
    static let standstill = 0.5

    /// The paces between the steps, in seconds per kilometer or per mile, the
    /// slowest first. Round, to be read.
    let bounds: [Double]
    let metersPerUnit: Double

    /// An even run stays even: its steps are at least this far apart.
    private static let steps = [10.0, 15, 20, 30, 45, 60, 90, 120, 180, 240, 300]

    /// Nil for a run with less than a minute of moving on the map.
    init?(_ profile: RouteProfile, metersPerUnit: Double) {
        var paces: [(pace: Double, time: TimeInterval)] = []
        for stretch in profile.stretches {
            for (a, b) in zip(stretch, stretch.dropFirst()) {
                let speed = (a.speed + b.speed) / 2
                guard speed >= Self.standstill else { continue }
                paces.append((metersPerUnit / speed, b.elapsed - a.elapsed))
            }
        }
        let total = paces.reduce(0) { $0 + $1.time }
        guard total >= 60 else { return nil }
        paces.sort { $0.pace < $1.pace }

        func pace(at share: Double) -> Double {
            var passed = 0.0
            for (pace, time) in paces {
                passed += time
                if passed >= share * total { return pace }
            }
            return paces[paces.count - 1].pace
        }
        let fast = pace(at: 0.05), slow = pace(at: 0.95)
        let step = Self.steps.first { $0 * Double(Self.count) >= slow - fast } ?? 300
        let inner = Double(Self.count - 2) * step
        let fastest = max((((fast + slow) / 2 - inner / 2) / 5).rounded() * 5, 5)
        bounds = (0..<Self.count - 1).reversed().map { fastest + Double($0) * step }
        self.metersPerUnit = metersPerUnit
    }

    /// 1 to 5. A pace right on a bound is in the faster step.
    func level(speed: Double) -> Int {
        guard speed > 0 else { return 1 }
        return 1 + bounds.count { metersPerUnit / speed <= $0 }
    }
}

/// A piece of the route in one colour.
nonisolated struct PacedPiece: Equatable, Sendable {
    let level: Int
    let places: [RouteProfile.Place]

    /// Shorter than this many meters, a colour is a speck: the piece takes
    /// that of the one before it. On a long run it is a speck sooner, which
    /// also keeps the map to some hundreds of pieces.
    private static func shortest(over distance: Double) -> Double { max(60, distance / 300) }

    /// The route cut where its colour changes, in the order it was run.
    /// Pieces of one stretch share
    /// the point they meet at; between stretches there is nothing.
    static func pieces(of profile: RouteProfile, scale: PaceScale) -> [PacedPiece] {
        let shortest = shortest(over: profile.stretches.last?.last?.distance ?? 0)
        return profile.stretches.flatMap { stretch -> [PacedPiece] in
            // Each cut is the first point of a run of one level.
            var cuts: [(level: Int, from: Int)] = []
            for (index, (a, b)) in zip(stretch, stretch.dropFirst()).enumerated() {
                let level = scale.level(speed: (a.speed + b.speed) / 2)
                if cuts.last?.level != level { cuts.append((level, index)) }
            }
            func length(_ index: Int) -> Double {
                let to = index + 1 < cuts.count ? cuts[index + 1].from : stretch.count - 1
                return stretch[to].distance - stretch[cuts[index].from].distance
            }
            var kept: [(level: Int, from: Int)] = []
            for index in cuts.indices where kept.isEmpty || length(index) >= shortest {
                if kept.last?.level != cuts[index].level { kept.append(cuts[index]) }
            }
            return kept.indices.map { index in
                let to = index + 1 < kept.count ? kept[index + 1].from : stretch.count - 1
                return PacedPiece(level: kept[index].level, places: stretch[kept[index].from...to].map(\.place))
            }
        }
    }
}

// MARK: - The chart's axes

/// The paces the chart runs between, and where the steps' colours change on
/// it. Slow is at the bottom.
nonisolated struct PaceAxis: Equatable, Sendable {
    /// Seconds per kilometer or per mile.
    let slowest: Double
    let fastest: Double

    init(_ profile: RouteProfile, scale: PaceScale) {
        let step = scale.bounds[0] - scale.bounds[1]
        let paces = profile.speedTrace.joined()
            .filter { $0.value >= PaceScale.standstill }
            .map { scale.metersPerUnit / $0.value }
        // All of the steps show. What lies further out than a step and a half
        // runs along the edge.
        slowest = min(max(paces.max() ?? 0, scale.bounds[0] + step / 2), scale.bounds[0] + step * 1.5)
        fastest = max(min(paces.min() ?? .infinity, scale.bounds[3] - step / 2), scale.bounds[3] - step * 1.5, 1)
    }

    /// The pace to draw for a speed, inside the chart.
    func pace(speed: Double, scale: PaceScale) -> Double {
        guard speed >= PaceScale.standstill else { return slowest }
        return min(max(scale.metersPerUnit / speed, fastest), slowest)
    }

    /// How high a pace is on the chart, 0 for the bottom and 1 for the top.
    func height(of pace: Double) -> Double {
        (slowest - pace) / (slowest - fastest)
    }
}
