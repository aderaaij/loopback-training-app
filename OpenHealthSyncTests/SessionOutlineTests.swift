//
//  SessionOutlineTests.swift
//  OpenHealthSyncTests
//
//  A planned session in one line, as the calendar's card has it
//  (Models/SessionSteps.swift). By the figures and the words the app writes
//  itself, so that the tests hold in any language.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@MainActor
@Suite("A planned session in one line")
struct SessionOutlineTests {
    private static let wording = StepWording(units: .metric, isOnFoot: true)
    private static let warmup = String(localized: "Warmup")
    private static let cooldown = String(localized: "Cooldown")

    private static func session(
        warmup: WorkoutStep? = nil,
        _ blocks: [IntervalBlock],
        cooldown: WorkoutStep? = nil
    ) -> WorkoutPlan.Workout {
        .custom(CustomWorkout(
            activity: .running, location: .outdoor, displayName: "Session",
            warmup: warmup, blocks: blocks, cooldown: cooldown
        ))
    }

    private static func goal(_ goal: WorkoutGoal) -> String { wording.goal(goal) }

    @Test func aRunOfOneLengthIsThatLength() {
        let run = Self.session([IntervalBlock(steps: [IntervalStep(.work, goal: .distance(11600, .meters))], iterations: 1)])
        #expect(Self.wording.outline(run) == Self.goal(.distance(11600, .meters)))
    }

    @Test func repsAreCountedWithoutTheirRecovery() {
        let run = Self.session(
            warmup: WorkoutStep(goal: .time(15, .minutes)),
            [IntervalBlock(steps: [
                IntervalStep(.work, goal: .time(3, .minutes)),
                IntervalStep(.recovery, goal: .time(90, .seconds)),
            ], iterations: 6)],
            cooldown: WorkoutStep(goal: .time(10, .minutes))
        )
        #expect(Self.wording.outline(run) == "\(Self.warmup) · 6 × \(Self.goal(.time(3, .minutes))) · \(Self.cooldown)")
    }

    @Test func aRoundOfSeveralEffortsIsInBrackets() {
        let run = Self.session([IntervalBlock(steps: [
            IntervalStep(.work, goal: .distance(400, .meters)),
            IntervalStep(.recovery, goal: .time(60, .seconds)),
            IntervalStep(.work, goal: .distance(200, .meters)),
        ], iterations: 3)])
        #expect(Self.wording.outline(run) == "3 × (\(Self.goal(.distance(400, .meters))) + \(Self.goal(.distance(200, .meters))))")
    }

    @Test func aBlockOfRecoveryAloneStillHasItsLength() {
        let run = Self.session([
            IntervalBlock(steps: [IntervalStep(.work, goal: .distance(3000, .meters))], iterations: 1),
            IntervalBlock(steps: [IntervalStep(.recovery, goal: .time(5, .minutes))], iterations: 1),
        ])
        #expect(Self.wording.outline(run) == "\(Self.goal(.distance(3000, .meters))) · \(Self.goal(.time(5, .minutes)))")
    }

    @Test func theLeastASessionTakesIsNotItsLength() throws {
        let unpaced = Self.session(
            warmup: WorkoutStep(goal: .time(10, .minutes)),
            [IntervalBlock(steps: [IntervalStep(.work, goal: .distance(8700, .meters))], iterations: 1)]
        )
        #expect(Self.wording.wholeLength(unpaced) == nil)

        let timed = Self.session(
            warmup: WorkoutStep(goal: .time(10, .minutes)),
            [IntervalBlock(steps: [IntervalStep(.work, goal: .time(20, .minutes))], iterations: 1)]
        )
        #expect(try #require(Self.wording.wholeLength(timed)) == Self.wording.seconds(30 * 60))
    }
}
