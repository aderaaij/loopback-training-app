//
//  SessionStepsTests.swift
//  OpenHealthSyncTests
//
//  A planned session's steps as the Next Run snapshot carries them to the
//  watch app (Models/SessionSteps.swift): which parts a session has, in
//  which order, with which goal and target; and the session itself written
//  down for the watch app's Start button.
//
//  The words for a goal and a target come from the phone's own formatters,
//  in the language the tests run in. So the tests go by what holds in any
//  language: the figures, and that the snapshot has the same words the
//  session's own screen writes.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@MainActor
@Suite("A session's steps for the watch app")
struct SessionStepsTests {
    private static func pace(_ slow: Double, _ fast: Double) -> SpeedRangeAlert {
        SpeedRangeAlert(
            target: Measurement(value: slow, unit: UnitSpeed.metersPerSecond)...Measurement(value: fast, unit: UnitSpeed.metersPerSecond),
            metric: .current
        )
    }

    /// A made-up session: ten minutes to warm up, four times 400 m with a
    /// minute and a half between, ten minutes to cool down.
    private static func intervals(activity: HKWorkoutActivityType = .running) -> CustomWorkout {
        CustomWorkout(
            activity: activity,
            location: .outdoor,
            displayName: "4 × 400 m",
            warmup: WorkoutStep(goal: .time(10, .minutes)),
            blocks: [
                IntervalBlock(
                    steps: [
                        IntervalStep(.work, goal: .distance(400, .meters), alert: pace(2.5, 4.0)),
                        IntervalStep(.recovery, goal: .time(90, .seconds)),
                    ],
                    iterations: 4
                ),
            ],
            cooldown: WorkoutStep(goal: .time(10, .minutes), alert: HeartRateZoneAlert(zone: 2))
        )
    }

    private static let wording = StepWording(units: .metric, isOnFoot: true)

    // MARK: - The parts

    @Test func aSessionIsItsWarmupItsSetsAndItsCooldown() throws {
        let blocks = try #require(WorkoutPlan.Workout.custom(Self.intervals()).snapshotSteps(units: .metric))
        #expect(blocks.map(\.times) == [1, 4, 1])
        #expect(blocks.map { $0.steps.map(\.kind) } == [[.warmup], [.work, .recovery], [.cooldown]])
    }

    @Test func aStepHasTheWordsOfTheSessionsOwnScreen() throws {
        let blocks = try #require(WorkoutPlan.Workout.custom(Self.intervals()).snapshotSteps(units: .metric))
        let warmup = blocks[0].steps[0], work = blocks[1].steps[0], recovery = blocks[1].steps[1], cooldown = blocks[2].steps[0]

        #expect(warmup.goal == Self.wording.goal(.time(10, .minutes)))
        #expect(warmup.goal.contains("10"))
        #expect(work.goal == Self.wording.goal(.distance(400, .meters)))
        #expect(work.goal.contains("400"))
        #expect(recovery.goal == Self.wording.goal(.time(90, .seconds)))
        #expect(cooldown.goal == warmup.goal)
    }

    @Test func aTargetIsWrittenWhereAStepHasOne() throws {
        let blocks = try #require(WorkoutPlan.Workout.custom(Self.intervals()).snapshotSteps(units: .metric))
        #expect(blocks[0].steps[0].target == nil)
        #expect(blocks[1].steps[1].target == nil)

        // 4 m/s is 4:10 a kilometre, 2.5 m/s is 6:40.
        let pace = try #require(blocks[1].steps[0].target)
        #expect(pace == Self.wording.alert(Self.pace(2.5, 4.0)))
        #expect(pace.contains("4:10"))
        #expect(pace.contains("6:40"))

        let zone = try #require(blocks[2].steps[0].target)
        #expect(zone == Self.wording.alert(HeartRateZoneAlert(zone: 2)))
        #expect(zone.contains("2"))
    }

    /// WorkoutKit's own unit reads "count/min".
    @Test func heartRateAndCadenceAreInWordsPeopleUse() {
        let heartRate = Self.wording.alert(HeartRateRangeAlert.heartRate(120...145))
        #expect(heartRate.contains("120"))
        #expect(heartRate.contains("145 \(UnitLabel.bpm)"))
        #expect(!heartRate.contains("count"))

        let cadence = Self.wording.alert(CadenceRangeAlert.cadence(170...180))
        #expect(cadence.contains("170"))
        #expect(cadence.contains("180/\(UnitLabel.minutes)"))
        #expect(!cadence.contains("count"))
    }

    @Test func aTargetOnFootIsAPaceAndOnABikeASpeed() throws {
        let run = try #require(WorkoutPlan.Workout.custom(Self.intervals()).snapshotSteps(units: .metric))
        let ride = try #require(WorkoutPlan.Workout.custom(Self.intervals(activity: .cycling)).snapshotSteps(units: .metric))
        let onFoot = try #require(run[1].steps[0].target)
        let onABike = try #require(ride[1].steps[0].target)
        #expect(onFoot != onABike)
        #expect(onABike == StepWording(units: .metric, isOnFoot: false).alert(Self.pace(2.5, 4.0)))
    }

    @Test func aDistanceFollowsTheAthletesUnits() throws {
        let workout = CustomWorkout(
            activity: .running, location: .outdoor, displayName: "Kilometre repeats",
            blocks: [IntervalBlock(steps: [IntervalStep(.work, goal: .distance(2, .kilometers))], iterations: 3)]
        )
        let metric = try #require(WorkoutPlan.Workout.custom(workout).snapshotSteps(units: .metric))
        let imperial = try #require(WorkoutPlan.Workout.custom(workout).snapshotSteps(units: .imperial))
        #expect(metric[0].steps[0].goal.contains("2"))
        // Two kilometres are 1.24 miles, with a point or a comma.
        #expect(imperial[0].steps[0].goal.contains("24"))
        #expect(metric[0].steps[0].goal != imperial[0].steps[0].goal)
    }

    @Test func aSetThatIsRunOnceStillCounts() throws {
        let workout = CustomWorkout(
            activity: .running, location: .outdoor, displayName: "Easy run",
            blocks: [IntervalBlock(steps: [IntervalStep(.work, goal: .time(45, .minutes), alert: HeartRateZoneAlert(zone: 2))], iterations: 1)]
        )
        let blocks = try #require(WorkoutPlan.Workout.custom(workout).snapshotSteps(units: .metric))
        #expect(blocks.count == 1)
        #expect(blocks[0].times == 1)
        #expect(blocks[0].steps.map(\.kind) == [.work])
        #expect(blocks[0].steps[0].target != nil)
    }

    @Test func aRunOfOneLengthHasNothingToList() {
        let plain = SingleGoalWorkout(activity: .running, location: .outdoor, goal: .distance(9, .kilometers))
        #expect(WorkoutPlan.Workout.goal(plain).snapshotSteps(units: .metric) == nil)

        let paced = PacerWorkout(
            activity: .running, location: .outdoor,
            distance: Measurement(value: 5, unit: .kilometers), time: Measurement(value: 30, unit: .minutes)
        )
        #expect(WorkoutPlan.Workout.pacer(paced).snapshotSteps(units: .metric) == nil)
    }

    // MARK: - The session itself

    /// The phone writes the snapshot again only when it differs from the
    /// one it wrote before. That works with the session inside it as long
    /// as an equal session is written down the same way every time.
    @Test func anEqualSessionIsWrittenDownTheSameWayEveryTime() throws {
        let id = try #require(UUID(uuidString: "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11"))
        let first = try WorkoutPlan(.custom(Self.intervals()), id: id).dataRepresentation
        let again = try WorkoutPlan(.custom(Self.intervals()), id: id).dataRepresentation
        #expect(first == again)
    }

    /// The run a watch app starts has to count for its planned session,
    /// which the phone and the server know by this id.
    @Test func theSessionReadsBackUnderTheSameId() throws {
        let id = try #require(UUID(uuidString: "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11"))
        let plan = WorkoutPlan(.custom(Self.intervals()), id: id)
        let back = try WorkoutPlan(from: plan.dataRepresentation)
        #expect(back.id == id)
        #expect(back == plan)
    }
}
