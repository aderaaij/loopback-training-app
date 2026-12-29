//
//  PlanComparison+Health.swift
//  OpenHealthSync
//
//  Builds the two sides `PlanComparison` holds against each other: the
//  session from the plan on the watch (WorkoutKit), the run from the
//  recorded workout (HealthKit).
//

import Foundation
import HealthKit
import WorkoutKit

extension PlannedSession {
    /// The session as the watch runs it. Steps are numbered the way the
    /// watch numbers them on the workout: warmup, blocks and cooldown count
    /// as parts in that order, and a part the plan lacks takes no number.
    nonisolated init(_ workout: CustomWorkout) {
        var steps: [PlannedStep] = []
        var part = 0

        if let warmup = workout.warmup {
            steps.append(PlannedStep(
                keyPath: "\(part).0.0", role: .warmup,
                goal: Self.goal(warmup.goal), minSpeed: Self.minSpeed(warmup.alert)
            ))
            part += 1
        }
        for block in workout.blocks {
            for iteration in 0..<block.iterations {
                for (index, interval) in block.steps.enumerated() {
                    steps.append(PlannedStep(
                        keyPath: "\(part).\(iteration).\(index)",
                        role: interval.purpose == .recovery ? .recovery : .work,
                        goal: Self.goal(interval.step.goal),
                        minSpeed: Self.minSpeed(interval.step.alert)
                    ))
                }
            }
            part += 1
        }
        if let cooldown = workout.cooldown {
            steps.append(PlannedStep(
                keyPath: "\(part).0.0", role: .cooldown,
                goal: Self.goal(cooldown.goal), minSpeed: Self.minSpeed(cooldown.alert)
            ))
        }

        self.init(steps: steps)
    }

    /// A pacer is its distance in one go. No pace to hold it against: missing
    /// a goal time is a race, not another way of running the session.
    nonisolated init(_ pacer: PacerWorkout) {
        self.init(steps: [PlannedStep(
            keyPath: "0.0.0", role: .work, goal: .distance(pacer.distance.converted(to: .meters).value), minSpeed: nil
        )])
    }

    private nonisolated static func goal(_ goal: WorkoutGoal) -> PlannedStep.Goal {
        switch goal {
        case .distance(let value, let unit):
            return .distance(Measurement(value: value, unit: unit).converted(to: .meters).value)
        case .time(let value, let unit):
            return .time(Measurement(value: value, unit: unit).converted(to: .seconds).value)
        default:
            return .open
        }
    }

    private nonisolated static func minSpeed(_ alert: (any WorkoutAlert)?) -> Double? {
        guard let alert = alert as? SpeedRangeAlert else { return nil }
        return alert.target.lowerBound.converted(to: .metersPerSecond).value
    }
}

extension IntervalResults.Record {
    /// The step records of a workout already read, in the order they were
    /// run. A record without a step's key was not run from a session.
    static func all(in workout: DetailedWorkout) -> [IntervalResults.Record] {
        (workout.activities ?? [])
            .sorted { $0.startDate < $1.startDate }
            .compactMap { activity in
                guard let key = activity.metadata?[RecordedRun.stepKeyPath] else { return nil }
                return IntervalResults.Record(
                    keyPath: key, distance: activity.totalDistance,
                    duration: activity.duration, heartRate: activity.averageHeartRate,
                    metGoal: RecordedRun.metGoal(activity.metadata?[RecordedRun.stepMetGoal])
                )
            }
    }
}

extension PlanComparison {
    /// The plan to hold a run against. A session can be on the watch as a
    /// pacer or as its steps, and may have been swapped since: where either
    /// is a pacer, the plan WorkoutKit kept with the run is the one that was
    /// run. `kept` is only that when it is this session's.
    static func planRun(kept: WorkoutPlan?, session: WorkoutPlan, ids: Set<UUID>) -> WorkoutPlan {
        guard let kept, ids.contains(kept.id), kept.workout.isPacer || session.workout.isPacer else { return session }
        return kept
    }

    /// The two sides to hold against each other. Nil when there are none:
    /// another activity, or a kind of session the app doesn't take apart.
    static func sides(
        _ session: WorkoutPlan.Workout, _ run: RecordedRun, activity: HKWorkoutActivityType
    ) -> (plan: PlannedSession, run: RecordedRun)? {
        switch session {
        case .custom(let custom) where custom.activity == activity:
            return (PlannedSession(custom), run)
        case .pacer(let pacer) where pacer.activity == activity:
            // By its totals: how the watch numbers a pacer's record, if it
            // keeps one, isn't known.
            var run = run
            run.steps = []
            run.tailSeconds = nil
            return (PlannedSession(pacer), run)
        default:
            return nil
        }
    }
}

extension RecordedRun {
    /// The key the watch's Workout app puts on each step's record.
    nonisolated static let stepKeyPath = "WOIntervalStepKeyPath"
    /// The key it puts on a step that ran to its goal, with the value 1. A
    /// step ended by hand has none, and neither has the step the workout
    /// ended in, even at its goal (seen on a watch, December 2026).
    nonisolated static let stepMetGoal = "WOIntervalStepSuccessful"

    /// Health hands the value over as a number, and a workout already read
    /// keeps it as text.
    nonisolated static func metGoal(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        return (value as? String) == "1"
    }

    nonisolated init(_ workout: HKWorkout) {
        let distanceType = Self.distanceType(for: workout.workoutActivityType)
        func meters(_ statistics: HKStatistics?) -> Double? {
            statistics?.sumQuantity()?.doubleValue(for: .meter())
        }

        var steps: [RecordedStep] = []
        var lastEnd: Date?
        for activity in workout.workoutActivities {
            guard let key = activity.metadata?[Self.stepKeyPath] else { continue }
            steps.append(RecordedStep(
                keyPath: "\(key)",
                distance: meters(activity.statistics(for: distanceType)),
                duration: activity.duration,
                metGoal: Self.metGoal(activity.metadata?[Self.stepMetGoal])
            ))
            if let end = activity.endDate, end > (lastEnd ?? .distantPast) { lastEnd = end }
        }

        self.init(
            distance: meters(workout.statistics(for: distanceType)),
            duration: workout.duration,
            steps: steps,
            tailSeconds: lastEnd.map { workout.endDate.timeIntervalSince($0) },
            recordedOnWatch: workout.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple.health"),
            indoor: workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? false
        )
    }

    /// The kind of distance Health keeps for this activity.
    nonisolated static func distanceType(for activity: HKWorkoutActivityType) -> HKQuantityType {
        switch activity {
        case .cycling, .handCycling: HKQuantityType(.distanceCycling)
        case .swimming: HKQuantityType(.distanceSwimming)
        default: HKQuantityType(.distanceWalkingRunning)
        }
    }
}
