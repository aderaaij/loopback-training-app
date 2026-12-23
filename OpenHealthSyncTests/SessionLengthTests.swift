//
//  SessionLengthTests.swift
//  OpenHealthSyncTests
//
//  How long a planned session and one round of its set take
//  (Models/SessionLength.swift).
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@MainActor
@Suite("How long a planned session takes")
struct SessionLengthTests {
    /// A target from its two paces, in seconds a kilometre.
    private static func pace(_ fast: Double, _ slow: Double) -> SpeedRangeAlert {
        SpeedRangeAlert(
            target: Measurement(value: 1000 / slow, unit: UnitSpeed.metersPerSecond)...Measurement(value: 1000 / fast, unit: UnitSpeed.metersPerSecond),
            metric: .current
        )
    }

    private static func session(_ steps: [IntervalStep], times: Int) -> CustomWorkout {
        CustomWorkout(
            activity: .running, location: .outdoor, displayName: "Made up",
            warmup: WorkoutStep(goal: .time(15, .minutes)),
            blocks: [IntervalBlock(steps: steps, iterations: times)],
            cooldown: WorkoutStep(goal: .time(10, .minutes))
        )
    }

    /// 1000 m at 5:00 to 5:30 is 5:15, and with the two minutes after it 7:15.
    @Test func aDistanceCountsAtTheMiddleOfItsPace() throws {
        let workout = Self.session([
            IntervalStep(.work, goal: .distance(1000, .meters), alert: Self.pace(300, 330)),
            IntervalStep(.recovery, goal: .time(2, .minutes)),
        ], times: 5)

        let round = try #require(SessionLength(roundOf: workout.blocks[0]))
        #expect(round.certainty == .estimate)
        #expect(round.seconds == 7 * 60)

        // 25 min around five rounds of 7:15, not of the rounded 7:00.
        let whole = try #require(SessionLength(workout))
        #expect(whole.certainty == .estimate)
        #expect(whole.seconds == 61 * 60)
    }

    /// 200 m at 4:00 to 4:20 is 50 s, and with a minute after it 1:50.
    @Test func aShortRoundKeepsItsQuarterMinutes() throws {
        let block = IntervalBlock(steps: [
            IntervalStep(.work, goal: .distance(200, .meters), alert: Self.pace(240, 260)),
            IntervalStep(.recovery, goal: .time(1, .minutes)),
        ], iterations: 8)
        #expect(try #require(SessionLength(roundOf: block)).seconds == 105)
    }

    @Test func timesAloneAreExact() throws {
        let workout = Self.session([
            IntervalStep(.work, goal: .time(200, .seconds), alert: Self.pace(300, 330)),
            IntervalStep(.recovery, goal: .time(70, .seconds)),
        ], times: 4)
        let round = try #require(SessionLength(roundOf: workout.blocks[0]))
        #expect(round.certainty == .exact)
        #expect(round.seconds == 270)
        #expect(try #require(SessionLength(workout)).seconds == 25 * 60 + 4 * 270)
    }

    /// A distance without a pace, or with a target that is no pace, and an
    /// open step have no time to count.
    @Test(arguments: [
        IntervalStep(.work, goal: .distance(800, .meters)),
        IntervalStep(.work, goal: .distance(800, .meters), alert: HeartRateZoneAlert(zone: 4)),
        IntervalStep(.work, goal: .open),
    ])
    func aStepWithoutATimeMakesItTheLeastItTakes(step: IntervalStep) throws {
        let workout = Self.session([step, IntervalStep(.recovery, goal: .time(2, .minutes))], times: 6)
        let whole = try #require(SessionLength(workout))
        #expect(whole.certainty == .atLeast)
        #expect(whole.seconds == 37 * 60)
    }

    /// The least it takes has the paced distances at their fastest.
    @Test func theLeastItTakesCountsTheFastEnd() throws {
        let block = IntervalBlock(steps: [
            IntervalStep(.work, goal: .distance(1000, .meters), alert: Self.pace(300, 330)),
            IntervalStep(.recovery, goal: .open),
        ], iterations: 3)
        let round = try #require(SessionLength(roundOf: block))
        #expect(round.certainty == .atLeast)
        #expect(abs(round.seconds - 300) < 0.001)
    }

    @Test func nothingToCountHasNoLength() {
        let block = IntervalBlock(steps: [IntervalStep(.work, goal: .distance(5, .kilometers))], iterations: 1)
        #expect(SessionLength(roundOf: block) == nil)
    }

    @Test func theMarkSaysHowMuchIsKnown() throws {
        let wording = StepWording(units: .metric, isOnFoot: true)
        func words(_ step: IntervalStep) throws -> String {
            wording.length(try #require(SessionLength(roundOf: IntervalBlock(
                steps: [step, IntervalStep(.recovery, goal: .time(2, .minutes))], iterations: 1
            ))))
        }
        #expect(try words(IntervalStep(.work, goal: .time(4, .minutes))) == wording.seconds(360))
        #expect(try words(IntervalStep(.work, goal: .distance(800, .meters), alert: Self.pace(290, 305))) == "≈ \(wording.seconds(360))")
        #expect(try words(IntervalStep(.work, goal: .open)) == "≥ \(wording.seconds(120))")
    }
}
