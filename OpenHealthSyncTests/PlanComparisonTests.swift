//
//  PlanComparisonTests.swift
//  OpenHealthSyncTests
//
//  Whether a finished run matches its planned session
//  (Models/PlanComparison.swift), the basis of the run check-in. The rules as
//  they were agreed: a run under 90% of its session is shorter; running on
//  after the last step counts once it lasts a tenth of the session's time,
//  never under five minutes and never needing more than ten; a run is slower
//  when over half its paced steps fell under 90% of their target; and
//  shorter beats different beats longer.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct PlanComparisonTests {
    // MARK: - Sessions, as the demo server's plan has them

    /// "Long run 11.6k": one distance step.
    private let longRun = PlannedSession(steps: [
        PlannedStep(keyPath: "0.0.0", role: .work, goal: .distance(11_600)),
    ])

    /// "6 × 3:00 @ 10K effort": 15:00 warmup, six times 3:00 at pace with
    /// 1:30 easy, 10:00 cooldown. 52:00 in all, fourteen steps.
    private var intervals: PlannedSession {
        var steps = [PlannedStep(keyPath: "0.0.0", role: .warmup, goal: .time(900))]
        for rep in 0..<6 {
            steps.append(PlannedStep(keyPath: "1.\(rep).0", role: .work, goal: .time(180), minSpeed: 3.23))
            steps.append(PlannedStep(keyPath: "1.\(rep).1", role: .recovery, goal: .time(90)))
        }
        steps.append(PlannedStep(keyPath: "2.0.0", role: .cooldown, goal: .time(600)))
        return PlannedSession(steps: steps)
    }

    /// "Easy run 8.7k": a timed warmup and cooldown around a distance step.
    private let easyRun = PlannedSession(steps: [
        PlannedStep(keyPath: "0.0.0", role: .warmup, goal: .time(600)),
        PlannedStep(keyPath: "1.0.0", role: .work, goal: .distance(8_700)),
        PlannedStep(keyPath: "2.0.0", role: .cooldown, goal: .time(300)),
    ])

    /// The intervals session run in full on the watch, the work steps at
    /// `workSpeeds` meters per second, then `tail` seconds more at
    /// `tailSpeed`.
    private func intervalsRun(
        workSpeeds: [Double] = Array(repeating: 3.3, count: 6),
        tail: Double = 0,
        tailSpeed: Double = 2.8
    ) -> RecordedRun {
        var steps = [RecordedStep(keyPath: "0.0.0", distance: 900 * 2.6, duration: 900)]
        for (rep, speed) in workSpeeds.enumerated() {
            steps.append(RecordedStep(keyPath: "1.\(rep).0", distance: 180 * speed, duration: 180))
            steps.append(RecordedStep(keyPath: "1.\(rep).1", distance: 90 * 2.2, duration: 90))
        }
        steps.append(RecordedStep(keyPath: "2.0.0", distance: 600 * 2.5, duration: 600))
        let stepMeters = steps.reduce(0) { $0 + ($1.distance ?? 0) }
        return RecordedRun(
            distance: stepMeters + tail * tailSpeed,
            duration: 3_120 + tail,
            steps: steps,
            tailSeconds: tail,
            recordedOnWatch: true
        )
    }

    // MARK: - A run that matches

    @Test func aRunThatFollowedItsSessionIsNoDeviation() {
        // The watch records a finished distance step a little over its goal.
        let run = RecordedRun(
            distance: 11_612, duration: 4_060,
            steps: [RecordedStep(keyPath: "0.0.0", distance: 11_612, duration: 4_060)],
            tailSeconds: 0, recordedOnWatch: true
        )
        #expect(PlanComparison.compare(plan: longRun, run: run) == nil)
        #expect(PlanComparison.compare(plan: intervals, run: intervalsRun()) == nil)
    }

    @Test func endingAFewSecondsEarlyInTheCooldownIsNotShort() {
        var run = intervalsRun()
        run.steps[run.steps.count - 1].duration = 560
        run.duration -= 40
        #expect(PlanComparison.compare(plan: intervals, run: run) == nil)
    }

    // MARK: - On a treadmill

    /// The watch estimates a treadmill's distance, and the athlete goes by
    /// the treadmill's own.
    @Test func aTreadmillsDistanceIsAnEstimate() {
        func run(_ meters: Double, indoor: Bool = true, tail: Double = 0) -> RecordedRun {
            RecordedRun(
                distance: meters + tail * 2.8, duration: meters * 0.35 + tail,
                steps: [RecordedStep(keyPath: "0.0.0", distance: meters, duration: meters * 0.35)],
                tailSeconds: tail, recordedOnWatch: true, indoor: indoor
            )
        }
        // Stopped at the treadmill's 11.6 km.
        #expect(PlanComparison.compare(plan: longRun, run: run(10_100)) == nil)
        #expect(PlanComparison.compare(plan: longRun, run: run(10_100, indoor: false))?.kind == .shorter)
        #expect(PlanComparison.compare(plan: longRun, run: run(8_000))?.kind == .shorter)
        // Ran on to them.
        #expect(PlanComparison.compare(plan: longRun, run: run(11_600, tail: 480)) == nil)
        #expect(PlanComparison.compare(plan: longRun, run: run(11_600, indoor: false, tail: 480))?.kind == .longer)
        #expect(PlanComparison.compare(plan: longRun, run: run(11_600, tail: 1_200))?.kind == .longer)
    }

    @Test func aTreadmillsPaceIsNoVerdictAndItsTimeCounts() {
        var slow = intervalsRun(workSpeeds: Array(repeating: 2.6, count: 6))
        #expect(PlanComparison.compare(plan: intervals, run: slow)?.difference == .pace)
        slow.indoor = true
        #expect(PlanComparison.compare(plan: intervals, run: slow) == nil)

        // A session in minutes is measured by the clock, indoors as well.
        var onward = intervalsRun(tail: 480)
        onward.indoor = true
        #expect(PlanComparison.compare(plan: intervals, run: onward)?.kind == .longer)
    }

    // MARK: - Shorter

    @Test func aRunCutShortIsShorter() throws {
        let run = RecordedRun(
            distance: 6_000, duration: 2_100,
            steps: [RecordedStep(keyPath: "0.0.0", distance: 6_000, duration: 2_100)],
            tailSeconds: 0, recordedOnWatch: true
        )
        let deviation = try #require(PlanComparison.compare(plan: longRun, run: run))
        #expect(deviation.kind == .shorter)
        #expect(deviation.difference == nil)
        #expect(deviation.measure == .distance)
        #expect(deviation.planned == 11_600)
        #expect(deviation.actual == 6_000)
        #expect(!deviation.estimated)
        #expect(deviation.stepsPlanned == 1)
        #expect(deviation.stepsCompleted == 0)
    }

    @Test func theLineIsAtNinetyPercent() {
        func run(_ meters: Double) -> RecordedRun {
            RecordedRun(
                distance: meters, duration: meters * 0.35,
                steps: [RecordedStep(keyPath: "0.0.0", distance: meters, duration: meters * 0.35)],
                tailSeconds: 0, recordedOnWatch: true
            )
        }
        #expect(PlanComparison.compare(plan: longRun, run: run(10_300))?.kind == .shorter)  // 88.8%
        #expect(PlanComparison.compare(plan: longRun, run: run(10_600)) == nil)             // 91.4%
    }

    @Test func intervalsStoppedHalfwayCountTheStepsDone() throws {
        // Warmup and three of the six repeats, then home.
        var run = intervalsRun()
        run.steps = Array(run.steps.prefix(7))
        run.duration = 900 + 3 * 270
        run.distance = run.steps.reduce(0) { $0 + ($1.distance ?? 0) }
        let deviation = try #require(PlanComparison.compare(plan: intervals, run: run))
        #expect(deviation.kind == .shorter)
        #expect(deviation.measure == .time)
        #expect(deviation.planned == 3_120)
        #expect(deviation.actual == 1_710)
        #expect(deviation.stepsPlanned == 14)
        #expect(deviation.stepsCompleted == 7)
    }

    @Test func aStepCountsAsFinishedFromNinetyEightPercent() throws {
        let plan = PlannedSession(steps: [
            PlannedStep(keyPath: "0.0.0", role: .work, goal: .distance(5_000)),
            PlannedStep(keyPath: "0.0.1", role: .work, goal: .distance(5_000)),
        ])
        func run(first: Double) -> RecordedRun {
            RecordedRun(
                distance: first + 3_000, duration: 2_800,
                steps: [
                    RecordedStep(keyPath: "0.0.0", distance: first, duration: 1_750),
                    RecordedStep(keyPath: "0.0.1", distance: 3_000, duration: 1_050),
                ],
                tailSeconds: 0, recordedOnWatch: true
            )
        }
        #expect(try #require(PlanComparison.compare(plan: plan, run: run(first: 4_990))).stepsCompleted == 1)
        #expect(try #require(PlanComparison.compare(plan: plan, run: run(first: 4_800))).stepsCompleted == 0)
    }

    /// The watch can have a step that ran its time down as a moment less,
    /// and marks a step it saw through. The mark is about the goal the watch
    /// had, so it counts this close under the session's and no further.
    @Test func aStepTheWatchSawThroughIsFinishedALittleUnderItsGoal() throws {
        let plan = PlannedSession(steps: [
            PlannedStep(keyPath: "0.0.0", role: .work, goal: .time(20)),
            PlannedStep(keyPath: "0.0.1", role: .recovery, goal: .time(600)),
        ])
        func finished(_ stride: [RecordedStep]) throws -> Int? {
            let run = RecordedRun(
                distance: 370, duration: 140,
                steps: stride + [RecordedStep(keyPath: "0.0.1", distance: 300, duration: 120)],
                tailSeconds: 0, recordedOnWatch: true
            )
            return try #require(PlanComparison.compare(plan: plan, run: run)).stepsCompleted
        }
        func stride(_ seconds: Double, metGoal: Bool) -> RecordedStep {
            RecordedStep(keyPath: "0.0.0", distance: 70, duration: seconds, metGoal: metGoal)
        }
        #expect(try finished([stride(19.4, metGoal: true)]) == 1)
        #expect(try finished([stride(19.4, metGoal: false)]) == 0)
        #expect(try finished([stride(15, metGoal: true)]) == 0)
        // Of two records of one step the last says how it ended.
        #expect(try finished([stride(8, metGoal: false), stride(11.4, metGoal: true)]) == 1)
        #expect(try finished([stride(8, metGoal: true), stride(11.4, metGoal: false)]) == 0)

        #expect(PlanComparison.isFinished(385, of: 400, inMeters: true, metGoal: true))
        #expect(!PlanComparison.isFinished(385, of: 400, inMeters: true, metGoal: false))
        #expect(!PlanComparison.isFinished(380, of: 400, inMeters: true, metGoal: true))
    }

    @Test func theWatchMarksAStepItSawThrough() {
        // Health hands the mark over as a number; a workout already read keeps it as text.
        #expect(RecordedRun.metGoal(NSNumber(value: 1)))
        #expect(RecordedRun.metGoal("1"))
        #expect(!RecordedRun.metGoal(NSNumber(value: 0)))
        #expect(!RecordedRun.metGoal("0"))
        #expect(!RecordedRun.metGoal(nil))

        let read = IntervalResults.Record.all(in: DetailedWorkout(
            id: UUID(), planWorkoutId: nil, activityType: "running", startDate: .distantPast, endDate: .distantPast,
            duration: 80, totalDistance: 170, totalEnergyBurned: nil, source: "test", sourceName: nil, route: nil,
            heartRate: nil, cadence: nil, power: nil, speed: nil, strideLength: nil, verticalOscillation: nil,
            groundContactTime: nil, splits: nil,
            activities: [
                Self.activity("0.0.0", seconds: 19.4, metadata: ["WOIntervalStepSuccessful": "1"]),
                Self.activity("0.0.1", seconds: 60, metadata: [:]),
            ],
            events: nil, metadata: nil, effortScore: nil, estimatedEffortScore: nil, endHeartRate: nil,
            heartRateAfter1Min: nil, heartRateAfter2Min: nil, vo2Max: nil
        ))
        #expect(read.map(\.metGoal) == [true, false])
    }

    private static func activity(_ keyPath: String, seconds: Double, metadata: [String: String]) -> WorkoutActivityData {
        let start = Date(timeIntervalSince1970: keyPath == "0.0.0" ? 0 : 20)
        return WorkoutActivityData(
            activityType: "running", startDate: start, endDate: start.addingTimeInterval(seconds), duration: seconds,
            totalDistance: 70, totalEnergyBurned: nil, averageHeartRate: nil, events: nil,
            metadata: metadata.merging(["WOIntervalStepKeyPath": keyPath]) { own, _ in own }
        )
    }

    @Test func twoRecordsForOneStepAreAddedUp() {
        let run = RecordedRun(
            distance: 11_610, duration: 4_060,
            steps: [
                RecordedStep(keyPath: "0.0.0", distance: 6_000, duration: 2_100),
                RecordedStep(keyPath: "0.0.0", distance: 5_610, duration: 1_960),
            ],
            tailSeconds: 0, recordedOnWatch: true
        )
        #expect(PlanComparison.compare(plan: longRun, run: run) == nil)
    }

    // MARK: - Longer

    @Test func longerNeedsATenthOfTheSessionBetweenFiveAndTenMinutes() {
        #expect(PlanComparison.longAfter(sessionSeconds: 20 * 60) == 300)   // a tenth would be 2:00
        #expect(PlanComparison.longAfter(sessionSeconds: 51 * 60) == 306)
        #expect(PlanComparison.longAfter(sessionSeconds: 80 * 60) == 480)
        #expect(PlanComparison.longAfter(sessionSeconds: 100 * 60) == 600)
        #expect(PlanComparison.longAfter(sessionSeconds: 180 * 60) == 600)  // a tenth would be 18:00
    }

    /// The run the rule was set by: 4:34 of running on after a 51:00 session
    /// is rounding off the kilometers, not worth a question.
    @Test func fourAndAHalfMinutesAfterAFiftyOneMinuteSessionIsNotLonger() {
        let plan = PlannedSession(steps: [
            PlannedStep(keyPath: "0.0.0", role: .warmup, goal: .time(600)),
            PlannedStep(keyPath: "1.0.0", role: .work, goal: .time(600)),
            PlannedStep(keyPath: "1.0.1", role: .recovery, goal: .time(180)),
            PlannedStep(keyPath: "1.1.0", role: .work, goal: .time(600)),
            PlannedStep(keyPath: "1.1.1", role: .recovery, goal: .time(180)),
            PlannedStep(keyPath: "1.2.0", role: .work, goal: .time(600)),
            PlannedStep(keyPath: "1.2.1", role: .recovery, goal: .time(180)),
            PlannedStep(keyPath: "2.0.0", role: .cooldown, goal: .time(120)),
        ])
        func run(tail: Double) -> RecordedRun {
            let steps = plan.steps.map { step -> RecordedStep in
                guard case .time(let seconds) = step.goal else { fatalError("time steps only") }
                return RecordedStep(keyPath: step.keyPath, distance: seconds * 2.9, duration: seconds)
            }
            return RecordedRun(
                distance: (3_060 + tail) * 2.9, duration: 3_060 + tail,
                steps: steps, tailSeconds: tail, recordedOnWatch: true
            )
        }
        #expect(PlanComparison.compare(plan: plan, run: run(tail: 274)) == nil)
        #expect(PlanComparison.compare(plan: plan, run: run(tail: 310))?.kind == .longer)
    }

    @Test func runningOnAfterTheLastStepIsLonger() throws {
        let deviation = try #require(PlanComparison.compare(plan: intervals, run: intervalsRun(tail: 480)))
        #expect(deviation.kind == .longer)
        #expect(deviation.measure == .time)
        #expect(deviation.planned == 3_120)
        // The whole run, not just the extra.
        #expect(deviation.actual == 3_600)
        #expect(deviation.stepsPlanned == 14)
        #expect(deviation.stepsCompleted == 14)
    }

    @Test func walkingHomeWithTheWatchRunningIsNotLonger() {
        // Under 60% of the speed held during the steps is a walk.
        #expect(PlanComparison.compare(plan: intervals, run: intervalsRun(tail: 480, tailSpeed: 1.3)) == nil)
    }

    @Test func timeBetweenStepsIsNotTimeAfterThem() {
        // Eight minutes the steps don't account for, but the workout ended a
        // minute after the last one: that time was not spent running on.
        var run = intervalsRun(tail: 480)
        run.tailSeconds = 60
        #expect(PlanComparison.compare(plan: intervals, run: run) == nil)
    }

    @Test func aSessionWithAnOpenStepHasNoAfter() {
        let plan = PlannedSession(steps: [
            PlannedStep(keyPath: "0.0.0", role: .warmup, goal: .time(600)),
            PlannedStep(keyPath: "1.0.0", role: .work, goal: .open),
        ])
        let run = RecordedRun(
            distance: 9_000, duration: 3_300,
            steps: [
                RecordedStep(keyPath: "0.0.0", distance: 1_500, duration: 600),
                RecordedStep(keyPath: "1.0.0", distance: 6_500, duration: 2_100),
            ],
            tailSeconds: 600, recordedOnWatch: true
        )
        #expect(PlanComparison.compare(plan: plan, run: run) == nil)
    }

    // MARK: - Different

    @Test func mostPacedStepsWellUnderTargetIsSlower() throws {
        // The slow end of the target is 3.23 m/s; under 90% of it is 2.907.
        let slow = intervalsRun(workSpeeds: [2.8, 2.8, 2.8, 2.8, 3.3, 3.3])
        let deviation = try #require(PlanComparison.compare(plan: intervals, run: slow))
        #expect(deviation.kind == .different)
        #expect(deviation.difference == .pace)
        #expect(deviation.stepsCompleted == 14)
    }

    @Test func halfThePacedStepsUnderTargetIsNotEnough() {
        let half = intervalsRun(workSpeeds: [2.8, 2.8, 2.8, 3.3, 3.3, 3.3])
        #expect(PlanComparison.compare(plan: intervals, run: half) == nil)
    }

    @Test func aLittleUnderTargetIsNotSlow() {
        // 2.95 m/s is under the target's slow end but within 90% of it.
        let near = intervalsRun(workSpeeds: Array(repeating: 2.95, count: 6))
        #expect(PlanComparison.compare(plan: intervals, run: near) == nil)
    }

    @Test func intervalsWithoutTheWatchsStepsWereNotRunWithIt() throws {
        let run = RecordedRun(distance: 9_000, duration: 3_125, steps: [], tailSeconds: nil, recordedOnWatch: true)
        let deviation = try #require(PlanComparison.compare(plan: intervals, run: run))
        #expect(deviation.kind == .different)
        #expect(deviation.difference == .structure)
        #expect(deviation.actual == 3_125)
        #expect(deviation.stepsPlanned == nil)
        #expect(deviation.stepsCompleted == nil)
    }

    /// Another watch or app never writes step records, so their absence
    /// says nothing.
    @Test func anotherDevicesRunIsOnlyHeldToItsTotals() {
        let run = RecordedRun(distance: 9_000, duration: 3_125, steps: [], tailSeconds: nil, recordedOnWatch: false)
        #expect(PlanComparison.compare(plan: intervals, run: run) == nil)
    }

    @Test func aPlainRunWithoutStepsIsAPlainRunEitherWay() {
        let run = RecordedRun(distance: 11_650, duration: 4_080, steps: [], tailSeconds: nil, recordedOnWatch: true)
        #expect(PlanComparison.compare(plan: longRun, run: run) == nil)
    }

    // MARK: - Totals only

    @Test func totalsAloneCanShowAShortOrALongRun() throws {
        func run(_ meters: Double) -> RecordedRun {
            RecordedRun(distance: meters, duration: meters * 0.35, steps: [], tailSeconds: nil, recordedOnWatch: false)
        }
        let short = try #require(PlanComparison.compare(plan: longRun, run: run(8_000)))
        #expect(short.kind == .shorter)
        #expect(short.actual == 8_000)
        #expect(short.stepsPlanned == nil)

        // The session takes 67:40 at this pace, so 6:46 extra makes it long:
        // 800 m more is 4:40, 1.6 km more is 9:20.
        #expect(PlanComparison.compare(plan: longRun, run: run(12_400)) == nil)
        let long = try #require(PlanComparison.compare(plan: longRun, run: run(13_200)))
        #expect(long.kind == .longer)
        #expect(long.measure == .distance)
        #expect(long.actual == 13_200)
    }

    // MARK: - Order

    @Test func shorterBeatsDifferent() {
        let run = RecordedRun(distance: 4_000, duration: 1_500, steps: [], tailSeconds: nil, recordedOnWatch: true)
        #expect(PlanComparison.compare(plan: intervals, run: run)?.kind == .shorter)
    }

    @Test func differentBeatsLonger() {
        let run = intervalsRun(workSpeeds: Array(repeating: 2.7, count: 6), tail: 600)
        #expect(PlanComparison.compare(plan: intervals, run: run)?.difference == .pace)
    }

    // MARK: - Sessions mixing distance and time

    @Test func aMixedSessionIsMeasuredInTimeAtTheRunsOwnPace() throws {
        // Stopped 4 km into the 8.7 km: 10:00 + 4 km + nothing.
        let run = RecordedRun(
            distance: 5_600, duration: 2_016,   // 0.36 s per meter
            steps: [
                RecordedStep(keyPath: "0.0.0", distance: 1_600, duration: 600),
                RecordedStep(keyPath: "1.0.0", distance: 4_000, duration: 1_416),
            ],
            tailSeconds: 0, recordedOnWatch: true
        )
        let deviation = try #require(PlanComparison.compare(plan: easyRun, run: run))
        #expect(deviation.kind == .shorter)
        #expect(deviation.measure == .time)
        #expect(deviation.estimated)
        #expect(abs(deviation.planned - (600 + 8_700 * 0.36 + 300)) < 0.001)
        #expect(abs(deviation.actual - (600 + 4_000 * 0.36)) < 0.001)
        #expect(deviation.stepsCompleted == 1)
    }

    // MARK: - Nothing to hold the run against

    @Test func aSessionOfOpenStepsIsNeverADeviation() {
        let plan = PlannedSession(steps: [PlannedStep(keyPath: "0.0.0", role: .work, goal: .open)])
        let run = RecordedRun(distance: 500, duration: 200, steps: [], tailSeconds: nil, recordedOnWatch: true)
        #expect(PlanComparison.compare(plan: plan, run: run) == nil)
        #expect(PlanComparison.compare(plan: PlannedSession(steps: []), run: run) == nil)
    }

    @Test func aRunWithoutDistanceCannotBeHeldToADistanceSession() {
        // An indoor run from a device that recorded no distance.
        let run = RecordedRun(distance: nil, duration: 1_200, steps: [], tailSeconds: nil, recordedOnWatch: false)
        #expect(PlanComparison.compare(plan: longRun, run: run) == nil)
        // A mixed session needs the run's pace to be put on one scale.
        #expect(PlanComparison.compare(plan: easyRun, run: run) == nil)
    }
}

// MARK: - The difference, stored and sent

@Suite struct PlanDeviationCoding {
    /// A check-in is kept on the phone as JSON between launches. A stored
    /// entry that no longer decodes drops the whole list, so the keys are
    /// part of what a build promises the next one.
    @Test func decodesWhatAnEarlierBuildStored() throws {
        let stored = #"{"kind":"shorter","measure":"distance","planned":8000,"actual":5200,"estimated":false,"stepsPlanned":3,"stepsCompleted":1}"#
        let deviation = try JSONDecoder().decode(PlanDeviation.self, from: Data(stored.utf8))
        #expect(deviation == PlanDeviation(
            kind: .shorter, difference: nil, measure: .distance,
            planned: 8_000, actual: 5_200, estimated: false, stepsPlanned: 3, stepsCompleted: 1
        ))
    }

    @Test func survivesBeingStoredAndReadBack() throws {
        let deviation = PlanDeviation(
            kind: .different, difference: .pace, measure: .time,
            planned: 3_120, actual: 3_180, estimated: true, stepsPlanned: 14, stepsCompleted: 14
        )
        let data = try JSONEncoder().encode(deviation)
        #expect(try JSONDecoder().decode(PlanDeviation.self, from: data) == deviation)
    }

    /// `plan_deviation` as server 0.1.38 returns it on a workout.
    @Test func readsTheServersRecord() throws {
        let json = """
        {
          "kind": "shorter", "difference": null, "measure": "distance",
          "planned": 8000.0, "actual": 5200.0, "estimated": false,
          "steps_planned": 3, "steps_completed": 1,
          "session_name": "Easy run 8k", "reason": "pain", "note": "left calf",
          "detected_at": "2026-12-06T08:14:22.118204Z", "answered_at": "2026-12-06T08:20:03Z"
        }
        """
        let record = try WorkoutAPIClient.decoder.decode(PlanDeviationRecord.self, from: Data(json.utf8))
        #expect(record.reason == "pain")
        #expect(record.note == "left calf")
        #expect(record.sessionName == "Easy run 8k")
        #expect(record.deviation == PlanDeviation(
            kind: .shorter, difference: nil, measure: .distance,
            planned: 8_000, actual: 5_200, estimated: false, stepsPlanned: 3, stepsCompleted: 1
        ))
    }

    @Test func aKindFromANewerServerIsNotGuessedAt() throws {
        let json = #"{"kind":"rerouted","measure":"distance","planned":8000,"actual":8100,"detected_at":"2026-12-06T08:14:22Z"}"#
        let record = try WorkoutAPIClient.decoder.decode(PlanDeviationRecord.self, from: Data(json.utf8))
        #expect(record.deviation == nil)
    }

    @Test func everyKindOfDifferenceHasReasonsToOffer() {
        for kind in [PlanDeviation.Kind.shorter, .longer, .different] {
            let options = PlanDeviationReason.options(for: kind)
            #expect(!options.isEmpty)
            // "Other" closes each list, and nothing is offered twice.
            #expect(options.last == .other)
            #expect(Set(options).count == options.count)
        }
        // The server takes a reason as a short lowercase word.
        for reason in PlanDeviationReason.allCases {
            #expect(reason.rawValue.wholeMatch(of: #/[a-z][a-z_]{0,39}/#) != nil)
        }
        // Pain opens an injury and feeling ill an illness, as on a missed run.
        #expect(PlanDeviationReason.pain.setbackKind == .injury)
        #expect(PlanDeviationReason.ill.setbackKind == .illness)
        #expect(PlanDeviationReason.tired.setbackKind == nil)
    }
}
