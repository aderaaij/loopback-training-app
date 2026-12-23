//
//  SessionLength.swift
//  OpenHealthSync
//
//  How long a planned session takes, and one round of a set in it. A step
//  that lasts a set time counts for that time. A step over a distance is
//  worked out from its target pace, which makes the total an estimate. A step
//  with neither can't be known beforehand, and the total is then the least
//  the session takes.
//

import Foundation
import WorkoutKit

struct SessionLength: Equatable {
    /// How much is known about the length.
    enum Certainty {
        case exact
        /// A distance in it is counted at the middle of its target pace.
        case estimate
        /// Something in it has no time to count.
        case atLeast
    }

    /// Every distance at the fast end of its target.
    private var shortest: TimeInterval = 0
    /// Every distance at the middle of its target.
    private var likely: TimeInterval = 0
    private var isEstimated = false
    private var isIncomplete = false

    var certainty: Certainty {
        if isIncomplete { return .atLeast }
        return isEstimated ? .estimate : .exact
    }

    /// The length to show. An estimate is rounded, to whole minutes from five
    /// minutes up and to a quarter of a minute below that: a target pace is a
    /// range, so its seconds mean nothing.
    var seconds: TimeInterval {
        switch certainty {
        case .exact: return likely
        case .atLeast: return shortest
        case .estimate:
            let step: TimeInterval = likely >= 300 ? 60 : 15
            return max((likely / step).rounded() * step, step)
        }
    }

    /// One round of a set, however often it is repeated. Nil when nothing in
    /// it has a time to count.
    init?(roundOf block: IntervalBlock) {
        for step in block.steps { add(step.step) }
        guard shortest > 0 else { return nil }
    }

    /// The whole session, warm-up and cooldown included. Nil when nothing in
    /// it has a time to count.
    init?(_ workout: CustomWorkout) {
        if let warmup = workout.warmup { add(warmup) }
        for block in workout.blocks {
            for step in block.steps { add(step.step, times: block.iterations) }
        }
        if let cooldown = workout.cooldown { add(cooldown) }
        guard shortest > 0 else { return nil }
    }

    private mutating func add(_ step: WorkoutStep, times: Int = 1) {
        switch step.goal {
        case .time(let value, let unit):
            let time = Measurement(value: value, unit: unit).converted(to: .seconds).value * Double(times)
            shortest += time
            likely += time
        case .distance(let value, let unit):
            guard let target = (step.alert as? SpeedRangeAlert)?.target else { return isIncomplete = true }
            let slow = target.lowerBound.converted(to: .metersPerSecond).value
            let fast = target.upperBound.converted(to: .metersPerSecond).value
            guard slow > 0, fast > 0 else { return isIncomplete = true }
            let meters = Measurement(value: value, unit: unit).converted(to: .meters).value * Double(times)
            shortest += meters / fast
            // The middle of the pace, as the athlete reads the target, which
            // is not the middle of the speed.
            likely += (meters / slow + meters / fast) / 2
            isEstimated = true
        default:
            isIncomplete = true
        }
    }
}

extension StepWording {
    /// "45 min", "≈ 36 min" for an estimate, "≥ 37 min" for the least it takes.
    func length(_ length: SessionLength) -> String {
        let time = seconds(length.seconds)
        switch length.certainty {
        case .exact: return time
        case .estimate: return "≈ \(time)"
        case .atLeast: return "≥ \(time)"
        }
    }
}
