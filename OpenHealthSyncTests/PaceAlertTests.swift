//
//  PaceAlertTests.swift
//  OpenHealthSyncTests
//
//  Pace targets held against the current or the average pace
//  (Models/PaceAlert.swift), in the session the watch gets and in what the
//  app reads back from it.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@MainActor
@Suite struct PaceAlertTests {
    /// A made-up session with a pace target on every kind of step.
    private func session(
        activity: String = "running", location: String = "outdoor",
        every: DistanceAlert.Interval? = nil, by paceAlert: PaceAlert = .current
    ) throws -> CustomWorkout {
        func pace(_ slow: Double, _ fast: Double) -> CompositionAlert {
            CompositionAlert(type: "speed", min: slow, max: fast, zone: nil, unit: "metersPerSecond")
        }
        func time(_ minutes: Double) -> CompositionGoal { CompositionGoal(type: "time", value: minutes, unit: "minutes") }
        return try WorkoutCompositionBuilder.buildCustomWorkout(
            from: QueuedWorkoutComposition(
                id: UUID(), displayName: "Session", activityType: activity, location: location, scheduledDate: .distantPast,
                warmup: CompositionStep(goal: time(10), alert: pace(2.5, 2.8)),
                blocks: [CompositionBlock(iterations: 3, steps: [
                    CompositionIntervalStep(
                        purpose: "work", goal: CompositionGoal(type: "distance", value: 2, unit: "kilometers"), alert: pace(3.2, 3.4)
                    ),
                    CompositionIntervalStep(
                        purpose: "recovery", goal: time(2),
                        alert: CompositionAlert(type: "heartRate", min: 110, max: 130, zone: nil, unit: nil)
                    ),
                ])],
                cooldown: CompositionStep(goal: time(10), alert: pace(2.4, 2.7))
            ),
            alertEvery: every, paceAlert: paceAlert
        )
    }

    private func alerts(_ workout: CustomWorkout) -> [any WorkoutAlert] {
        ([workout.warmup] + workout.blocks.flatMap(\.steps).map(\.step) + [workout.cooldown]).compactMap { $0?.alert }
    }

    private func paceMetrics(_ workout: CustomWorkout) -> [WorkoutAlertMetric] {
        alerts(workout).compactMap { ($0 as? SpeedRangeAlert)?.metric }
    }

    @Test func alertsGoByTheCurrentPaceUntilTheAthleteChooses() throws {
        let defaults = try #require(UserDefaults(suiteName: "PaceAlertTests"))
        defer { defaults.removePersistentDomain(forName: "PaceAlertTests") }
        #expect(PaceAlert.stored(in: defaults) == .current)
        defaults.set(PaceAlert.average.rawValue, forKey: PaceAlert.storageKey)
        #expect(PaceAlert.stored(in: defaults) == .average)
        defaults.set("rolling", forKey: PaceAlert.storageKey)
        #expect(PaceAlert.stored(in: defaults) == .current)

        #expect(try paceMetrics(session()) == [.current, .current, .current])
    }

    /// WorkoutKit takes the average for a run, outdoors and on a treadmill.
    @Test(arguments: ["outdoor", "indoor", "unknown"])
    func theAverageReachesEveryPaceTarget(location: String) throws {
        let workout = try session(location: location, by: .average)
        #expect(paceMetrics(workout) == [.average, .average, .average])
        #expect(alerts(workout).filter { $0 is HeartRateRangeAlert }.count == 1)
    }

    @Test func theAverageReachesTheStepsOfTheDistanceAlerts() throws {
        let workout = try session(every: .init(value: 1, unit: .kilometers), by: .average)
        #expect(paceMetrics(workout) == [.average, .average, .average, .average])
    }

    /// WorkoutKit takes no pace target on a walk, a hike or a swim, and
    /// building the workout with one stops the app.
    @Test(arguments: ["running", "cycling", "walking", "hiking", "swimming"], ["outdoor", "indoor", "unknown"])
    func aPaceTheWatchDoesNotTakeIsLeftOut(activity: String, location: String) throws {
        let takesPace = ["running", "cycling"].contains(activity)
        for choice in PaceAlert.allCases {
            let workout = try session(activity: activity, location: location, by: choice)
            #expect(paceMetrics(workout) == Array(repeating: choice.metric, count: takesPace ? 3 : 0))
            #expect(alerts(workout).filter { $0 is HeartRateRangeAlert }.count == 1)
        }
    }

    /// A changed setting rebuilds the runs on the watch that differ from
    /// what is there now, and reaches the watch app through the session
    /// written into the snapshot.
    @Test func theTwoAreDifferentSessionsAlsoWrittenDown() throws {
        let current = try session()
        let average = try session(by: .average)
        #expect(current != average)

        let id = UUID()
        let written = try WorkoutPlan(.custom(average), id: id).dataRepresentation
        #expect(try written != WorkoutPlan(.custom(current), id: id).dataRepresentation)
        let back = try WorkoutPlan(from: written)
        #expect(back.id == id)
        guard case .custom(let workout) = back.workout else { Issue.record("not a custom workout"); return }
        #expect(paceMetrics(workout) == [.average, .average, .average])
    }

    @Test func bothReadTheSameInTheApp() throws {
        let kilometer = DistanceAlert.Interval(value: 1, unit: .kilometers)
        for every in [nil, kilometer] {
            let current = try session(every: every)
            let average = try session(every: every, by: .average)
            #expect(PlannedSession(average) == PlannedSession(current))
            #expect(PlannedSession(average).steps.first?.minSpeed == 2.5)
            let steps = WorkoutPlan.Workout.custom(average).snapshotSteps(units: .metric)
            #expect(steps != nil)
            #expect(steps == WorkoutPlan.Workout.custom(current).snapshotSteps(units: .metric))

            let records = PlannedSession(average).steps.map {
                IntervalResults.Record(keyPath: $0.keyPath, distance: 1000, duration: 300, heartRate: nil)
            }
            func rows(_ plan: CustomWorkout) -> [String]? {
                IntervalResults(plan: plan, records: records, ranAsPlanned: true, alertEvery: every?.meters)?.rows
                    .map { "\($0.role) \(IntervalWording(row: $0, units: .metric).planned)" }
            }
            #expect(rows(average) != nil)
            #expect(rows(average) == rows(current))
        }
    }
}
