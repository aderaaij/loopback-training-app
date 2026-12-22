//
//  HeartRateZones.swift
//  OpenHealthSync
//
//  The five heart-rate zones of a workout, how long it spent in each, and
//  its heart rate over time, ready to draw. The zones are the athlete's own
//  from Apple Health where the phone has them (iOS 27), and an estimate
//  where it doesn't. Display only: none of this is sent to the server.
//

import Foundation

// MARK: - The zones

nonisolated struct HeartRateZones: Equatable, Sendable {
    enum Basis: Equatable, Sendable {
        /// The zones Apple Health keeps for the athlete.
        case health
        /// Tenths of a maximum heart rate nobody measured, in bpm.
        case estimated(maximum: Int)
    }

    static let count = 5

    /// The lowest heart rate of zones 2 to 5, in whole bpm. Zone 1 is
    /// everything under the first.
    let lowerBounds: [Int]
    let basis: Basis

    /// Nil unless the bounds make five zones, each above the one before.
    init?(lowerBounds: [Double], basis: Basis) {
        let bounds = lowerBounds.map { Int($0.rounded()) }
        guard bounds.count == Self.count - 1,
              bounds.allSatisfy({ $0 > 0 }),
              zip(bounds, bounds.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        self.lowerBounds = bounds
        self.basis = basis
    }

    /// Zones from 60, 70, 80 and 90 percent of 190 bpm, or of the workout's
    /// highest reading when that is higher.
    static func estimated(highestReading: Double) -> HeartRateZones {
        let maximum = max(highestReading, 190).rounded()
        return HeartRateZones(lowerBounds: [0.6, 0.7, 0.8, 0.9].map { $0 * maximum },
                              basis: .estimated(maximum: Int(maximum)))!
    }

    /// 1 to 5.
    func zone(for bpm: Double) -> Int {
        1 + lowerBounds.count { bpm >= Double($0) }
    }

    /// "<114", "133–151" or "171+", in bpm.
    func rangeText(zone: Int) -> String {
        switch zone {
        case ...1: "<\(lowerBounds[0])"
        case Self.count...: "\(lowerBounds[Self.count - 2])+"
        default: "\(lowerBounds[zone - 2])–\(lowerBounds[zone - 1] - 1)"
        }
    }

    // "Recovery" and "Moderate" have their own keys: elsewhere the words
    // name a kind of health data and how bad a setback is.
    static func name(zone: Int) -> String {
        switch zone {
        case ...1: String(localized: "zone.recovery", defaultValue: "Recovery", comment: "Name of heart-rate zone 1, the lightest.")
        case 2: String(localized: "Easy", comment: "How hard a workout was: light. Also the name of heart-rate zone 2.")
        case 3: String(localized: "effort.moderate", defaultValue: "Moderate", comment: "How hard a workout was: in the middle. Also the name of heart-rate zone 3.")
        case 4: String(localized: "Threshold", comment: "Name of heart-rate zone 4, around the lactate threshold.")
        default: String(localized: "Max", comment: "How hard a workout was: all out. Also the name of heart-rate zone 5.")
        }
    }
}

// MARK: - A workout's heart rate

/// Time here is time on the workout's own clock, which stands still during a
/// pause, so it agrees with the duration on the same screen.
nonisolated struct HeartRateProfile: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let elapsed: TimeInterval
        let bpm: Double
    }

    let zones: HeartRateZones
    /// Seconds in zones 1 to 5.
    let timeInZones: [TimeInterval]
    let activeDuration: TimeInterval
    /// The line to draw, in pieces: it breaks where nothing was measured.
    let trace: [[Point]]

    /// A reading stands until the next one, but no longer than this: past it
    /// the watch had lost the heart rate.
    static let longestHold: TimeInterval = 90
    /// About as many points as a phone can show side by side.
    private static let traceSteps = 240.0

    /// `recordedTimes` are the seconds per zone Health kept with the workout;
    /// without them they are counted from the readings. Nil with fewer than
    /// two readings to go on.
    init?(samples: [TimeSeries], start: Date, end: Date, pauses: [DateInterval],
          zones: HeartRateZones, recordedTimes: [TimeInterval]? = nil) {
        func elapsed(at date: Date) -> TimeInterval {
            pauses.reduce(date.timeIntervalSince(start)) { total, pause in
                total - max(0, min(date, pause.end).timeIntervalSince(max(start, pause.start)))
            }
        }

        let points = samples
            .filter { sample in
                sample.value > 0 && sample.timestamp >= start && sample.timestamp <= end
                    && !pauses.contains { sample.timestamp > $0.start && sample.timestamp < $0.end }
            }
            .sorted { $0.timestamp < $1.timestamp }
            .map { Point(elapsed: elapsed(at: $0.timestamp), bpm: $0.value) }
        let total = elapsed(at: end)
        guard points.count > 1, total > 0 else { return nil }

        self.zones = zones
        activeDuration = total

        if let recordedTimes, recordedTimes.count == HeartRateZones.count, recordedTimes.contains(where: { $0 > 0 }) {
            timeInZones = recordedTimes
        } else {
            var times = [TimeInterval](repeating: 0, count: HeartRateZones.count)
            for (index, point) in points.enumerated() {
                let next = index + 1 < points.count ? points[index + 1].elapsed : total
                times[zones.zone(for: point.bpm) - 1] += min(max(next - point.elapsed, 0), Self.longestHold)
            }
            timeInZones = times
        }

        trace = Self.trace(points, step: max(total / Self.traceSteps, 1))
    }

    /// The share of the measured time spent in a zone, 0 to 1.
    func share(zone: Int) -> Double {
        let measured = timeInZones.reduce(0, +)
        return measured > 0 ? timeInZones[zone - 1] / measured : 0
    }

    /// Averages the readings within each step, so that a long workout is a
    /// line and not a smear.
    private static func trace(_ points: [Point], step: TimeInterval) -> [[Point]] {
        var pieces: [[Point]] = []
        var piece: [Point] = []
        var bin: [Point] = []

        func closeBin() {
            guard !bin.isEmpty else { return }
            let count = Double(bin.count)
            piece.append(Point(elapsed: bin.map(\.elapsed).reduce(0, +) / count,
                               bpm: bin.map(\.bpm).reduce(0, +) / count))
            bin = []
        }

        for (index, point) in points.enumerated() {
            if index > 0, point.elapsed - points[index - 1].elapsed > longestHold {
                closeBin()
                pieces.append(piece)
                piece = []
            } else if let first = bin.first, Int(first.elapsed / step) != Int(point.elapsed / step) {
                closeBin()
            }
            bin.append(point)
        }
        closeBin()
        pieces.append(piece)
        return pieces.filter { $0.count > 1 }
    }

    // MARK: Axes

    /// The heart rates the chart runs between: the line with a little room,
    /// and never so few that an even run looks like a mountain range.
    var bpmRange: ClosedRange<Double> {
        let values = trace.joined().map(\.bpm)
        let low = (values.min() ?? 60) - 5, high = (values.max() ?? 180) + 5
        let missing = max(0, 50 - (high - low)) / 2
        return (low - missing)...(high + missing)
    }

    /// Round times to mark under the chart: at most five, from zero on.
    var timeMarks: [TimeInterval] {
        let minutes = [1.0, 2, 5, 10, 15, 20, 30, 60, 120, 240, 480]
        let step = (minutes.first { activeDuration / ($0 * 60) <= 4.5 } ?? 960) * 60
        return Array(stride(from: 0, through: activeDuration, by: step))
    }
}
