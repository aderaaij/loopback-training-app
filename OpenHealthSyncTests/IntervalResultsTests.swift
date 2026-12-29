//
//  IntervalResultsTests.swift
//  OpenHealthSyncTests
//
//  A structured run step by step, planned against run
//  (Models/IntervalResults.swift). The cases are the server's
//  (backend/tests/test_step_results.py), with the plan as the phone builds
//  it for the watch. All figures are made up.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite struct IntervalResultsTests {
    typealias Record = IntervalResults.Record

    private let kilometer = DistanceAlert.Interval(value: 1, unit: .kilometers)
    private let mile = DistanceAlert.Interval(value: 1, unit: .miles)

    // MARK: - Sessions, built for the watch the way the app builds them

    private func step(
        _ type: String, _ value: Double? = nil, _ unit: String? = nil, _ purpose: String = "work", pace: Bool = false
    ) -> CompositionIntervalStep {
        CompositionIntervalStep(
            purpose: purpose, goal: CompositionGoal(type: type, value: value, unit: unit),
            alert: pace ? CompositionAlert(type: "speed", min: 1000.0 / 310, max: 1000.0 / 295, zone: nil, unit: "metersPerSecond") : nil
        )
    }

    private func session(
        warmup: Bool = true, cooldown: Bool = true, alertEvery: DistanceAlert.Interval? = nil, _ blocks: [CompositionBlock]
    ) throws -> CustomWorkout {
        func ends(_ minutes: Double) -> CompositionStep {
            CompositionStep(goal: CompositionGoal(type: "time", value: minutes, unit: "minutes"), alert: nil)
        }
        return try WorkoutCompositionBuilder.buildCustomWorkout(from: QueuedWorkoutComposition(
            id: UUID(), displayName: "Session", activityType: "running", location: "outdoor", scheduledDate: .distantPast,
            warmup: warmup ? ends(15) : nil, blocks: blocks, cooldown: cooldown ? ends(10) : nil
        ), alertEvery: alertEvery)
    }

    /// So many times 800 m at pace with 90 seconds easy.
    private func reps(_ count: Int = 6, meters: Double = 800) -> CompositionBlock {
        CompositionBlock(iterations: count, steps: [
            step("distance", meters, "meters", pace: true), step("time", 90, "seconds", "recovery"),
        ])
    }

    private func records(_ steps: (String, Double?, Double, Double?)...) -> [Record] {
        steps.map { Record(keyPath: $0.0, distance: $0.1, duration: $0.2, heartRate: $0.3) }
    }

    /// The session of six reps, run in full.
    private func intervals(_ count: Int = 6, warmup: Bool = true, cooldown: Bool = true) -> [Record] {
        let part = warmup ? 1 : 0
        var out = warmup ? records(("0.0.0", 2300, 900, 135)) : []
        for rep in 0..<count {
            out += records(("\(part).\(rep).0", 803, 243, 168.4), ("\(part).\(rep).1", 190, 90, 150))
        }
        return out + (cooldown ? records(("\(part + 1).0.0", 1500, 600, 140)) : [])
    }

    private func results(
        _ plan: CustomWorkout, _ records: [Record], ranAsPlanned: Bool = true, alertEvery: DistanceAlert.Interval? = nil
    ) -> [IntervalResults.Row]? {
        IntervalResults(plan: plan, records: records, ranAsPlanned: ranAsPlanned, alertEvery: alertEvery?.meters)?.rows
    }

    // MARK: - Which record is which step

    @Test func theWarmupIsPartZero() throws {
        let rows = try #require(results(session([reps()]), intervals()))
        #expect(rows.map(\.role) == [.warmup] + Array(repeating: [.work, .recovery], count: 6).flatMap(\.self) + [.cooldown])
        #expect(rows[5].number == 3 && rows[5].count == 6)
        #expect(rows[5].goal == .distance(800, .meters))
        #expect(rows[5].target is SpeedRangeAlert)
        #expect(rows[5].result == Record(keyPath: "1.2.0", distance: 803, duration: 243, heartRate: 168.4))
        #expect(rows.allSatisfy { $0.state == .done })
    }

    @Test func withoutAWarmupTheFirstBlockIsPartZero() throws {
        let run = intervals(warmup: false)
        let rows = try #require(results(session(warmup: false, [reps()]), run))
        #expect(rows.first?.role == .work && rows.first?.result?.keyPath == "0.0.0")
        #expect(try results(session([reps()]), run) == nil)
    }

    @Test func twoBlocksAreCountedApart() throws {
        let plan = try session(warmup: false, cooldown: false, [reps(2), reps(3, meters: 400)])
        let run = records(
            ("0.0.0", 803, 243, nil), ("0.0.1", 190, 90, nil), ("0.1.0", 802, 242, nil), ("0.1.1", 190, 90, nil),
            ("1.0.0", 402, 115, nil), ("1.0.1", 190, 90, nil), ("1.1.0", 401, 114, nil), ("1.1.1", 190, 90, nil),
            ("1.2.0", 403, 116, nil), ("1.2.1", 190, 90, nil)
        )
        let work = try #require(results(plan, run)).filter { $0.role == .work }
        #expect(work.map(\.number) == [1, 2, 1, 2, 3])
        #expect(work.map(\.count) == [2, 2, 3, 3, 3])
        #expect(work.map(\.part) == [0, 0, 1, 1, 1])
        #expect(work.last?.result?.distance == 403)
    }

    @Test func severalRepsInOneBlockAreCountedOn() throws {
        let block = CompositionBlock(iterations: 2, steps: [step("distance", 400, "meters"), step("distance", 200, "meters", "recovery"),
                                                            step("distance", 300, "meters"), step("distance", 200, "meters", "recovery")])
        let rows = try #require(results(session(warmup: false, cooldown: false, [block]), records(("0.0.0", 401, 100, nil))))
        #expect(rows.filter { $0.role == .work }.map(\.number) == [1, 2, 3, 4])
        #expect(rows.allSatisfy { $0.count == 4 })
    }

    @Test func twoRecordsOfOneStepAreOneStep() throws {
        var run = intervals(2)
        run.replaceSubrange(3...3, with: records(("1.1.0", 400, 120, 160), ("1.1.0", 402, 124, 170)))
        let result = try #require(results(session([reps(2)]), run)?[3].result)
        #expect(result.distance == 802 && result.duration == 244)
        #expect(result.heartRate.map { Int($0.rounded()) } == 165)
    }

    // MARK: - Finished, cut short, not run

    @Test func aRunStoppedEarlyListsWhatWasNotRun() throws {
        let run = Array(intervals().prefix(7)) + records(("1.3.0", 300, 91, 160))
        let rows = try #require(results(session([reps()]), run))
        #expect(rows.count == 14)
        #expect(rows[6].state == .done && rows[7].state == .cutShort)
        #expect(rows[8...].allSatisfy { $0.state == .notRun && $0.result == nil })
    }

    @Test(arguments: [(784.0, IntervalResults.State.done), (783.0, .cutShort)])
    func aStepIsFinishedFrom98Percent(meters: Double, state: IntervalResults.State) throws {
        var run = intervals()
        run[1].distance = meters
        #expect(try results(session([reps()]), run)?[1].state == state)
    }

    /// So many strides of 20 seconds with a minute easy.
    private func strides(_ count: Int = 2) throws -> CustomWorkout {
        try session(warmup: false, cooldown: false, [
            CompositionBlock(iterations: count, steps: [step("time", 20, "seconds"), step("time", 60, "seconds", "recovery")]),
        ])
    }

    /// The watch can have a step that ran its time down as a moment less.
    /// It marks a step it saw through, and leaves one ended by hand unmarked.
    @Test func aStepTheWatchSawThroughIsFinishedALittleUnderItsGoal() throws {
        var run = records(("0.0.0", 70, 19.4, 150), ("0.0.1", 95, 60, 145), ("0.1.0", 71, 19.4, 148), ("0.1.1", 96, 60, 144))
        run[0].metGoal = true
        #expect(try #require(results(strides(), run)).map(\.state) == [.done, .done, .cutShort, .done])
    }

    /// The mark is about the goal the watch had, which a session changed
    /// since no longer shows.
    @Test func aStepWellUnderItsGoalIsCutShortWhateverTheWatchMarked() throws {
        var run = records(("0.0.0", 55, 15, 150), ("0.0.1", 95, 60, 145), ("0.1.0", 71, 20, 148), ("0.1.1", 96, 60, 144))
        run[0].metGoal = true
        #expect(try #require(results(strides(), run)).map(\.state) == [.cutShort, .done, .done, .done])
    }

    @Test func ofTwoRecordsOfOneStepTheLastSaysHowItEnded() throws {
        var run = records(("0.0.0", 28, 8, 150), ("0.0.0", 42, 11.4, 152), ("0.0.1", 95, 60, 145), ("0.1.0", 71, 20, 148))
        run[1].metGoal = true
        #expect(try #require(results(strides(), run))[0].state == .done)
        run[1].metGoal = false
        run[0].metGoal = true
        #expect(try #require(results(strides(), run))[0].state == .cutShort)
    }

    @Test func timedAndOpenSteps() throws {
        let block = CompositionBlock(iterations: 2, steps: [step("time", 3, "minutes"), step("open", nil, nil, "recovery")])
        let run = records(("0.0.0", 640, 180, 165), ("0.0.1", 60, 75, 140), ("0.1.0", 420, 120, 166), ("0.1.1", nil, 4, nil))
        let rows = try #require(results(session(warmup: false, cooldown: false, [block]), run))
        #expect(rows.map(\.state) == [.done, .done, .cutShort, .done])
        #expect(rows[1].goal == .open)
    }

    @Test func aStepWithoutADistanceIsNotCalledShort() throws {
        var run = intervals()
        run[1].distance = nil
        #expect(try results(session([reps()]), run)?[1].state == .done)
    }

    // MARK: - Distance alerts

    @Test func aPlainRunCutByTheAlertIsOneStep() throws {
        let run = [CompositionBlock(iterations: 1, steps: [step("distance", 3.4, "kilometers", pace: true)])]
        let cut = try session(alertEvery: kilometer, run)
        #expect(cut.blocks.count == 2)
        let rows = try #require(results(cut, records(
            ("0.0.0", 2300, 900, nil), ("1.0.0", 1001, 330, 150), ("1.1.0", 1002, 331, 150), ("1.2.0", 1001, 329, 150),
            ("2.0.0", 402, 133, 150), ("3.0.0", 1500, 600, nil)
        )))
        #expect(rows.map(\.role) == [.warmup, .work, .cooldown])
        #expect(rows[1].goal == .distance(3400, .meters))
        #expect(rows[1].count == 1)
        #expect(rows[1].result?.distance == 3406 && rows[1].result?.duration == 1123)

        // Per mile it is cut elsewhere, and still one step.
        let miles = try #require(results(session(alertEvery: mile, run), records(
            ("0.0.0", 2300, 900, nil), ("1.0.0", 1612, 530, nil), ("2.0.0", 1793, 590, nil), ("3.0.0", 1500, 600, nil)
        ), alertEvery: mile))
        #expect(miles.count == 3 && miles[1].result?.distance == 3405)

        // On its own it is one step, and there is nothing to list.
        let alone = try session(warmup: false, cooldown: false, alertEvery: kilometer, run)
        #expect(results(alone, records(("0.0.0", 1001, 330, nil), ("0.1.0", 1001, 330, nil))) == nil)
    }

    @Test func aLongRepCutByTheAlertIsOneRep() throws {
        let plan = try session(cooldown: false, alertEvery: kilometer, [reps(2, meters: 2000)])
        let rows = try #require(results(plan, records(
            ("0.0.0", 2300, 900, nil),
            ("1.0.0", 1003, 300, 160), ("1.0.1", 1002, 300, 170), ("1.0.2", 190, 90, nil),
            ("1.1.0", 1001, 320, 160)
        )))
        #expect(rows.map(\.role) == [.warmup, .work, .recovery, .work, .recovery])
        #expect(rows[1].goal == .distance(2000, .meters))
        #expect(rows[1].result == Record(keyPath: "1.0.0", distance: 2005, duration: 600, heartRate: 165))
        #expect(rows[3].number == 2 && rows[3].count == 2 && rows[3].state == .cutShort)
        #expect(rows[4].state == .notRun)
    }

    /// Every length the app could cut, at every distance it can tap at.
    @Test func whateverTheAppCutsIsPutTogetherAgain() throws {
        let alerts = [UnitLength.kilometers, .miles].flatMap { unit in
            (1...10).map { DistanceAlert.Interval(value: Double($0), unit: unit) }
        }
        for alert in alerts {
            for meters in stride(from: 1000.0, through: 42_000, by: 700) {
                for blocks in [
                    [CompositionBlock(iterations: 1, steps: [step("distance", meters, "meters")])],
                    [reps(2, meters: meters)],
                ] {
                    let plan = try session(alertEvery: alert, blocks)
                    let rows = try #require(results(plan, records(("0.0.0", 2300, 900, nil)), alertEvery: alert))
                    #expect(rows.count == (blocks[0].iterations == 1 ? 3 : 6), "\(meters) m, a tap every \(alert.meters) m")
                    let goal = try #require(rows.count > 1 ? rows[1].goal : nil)
                    guard case .distance(let length, _) = goal else { Issue.record("no distance"); continue }
                    #expect(abs(length - meters) <= 1)
                }
            }
        }
    }

    /// One length and then another, without a rest and without targets, looks
    /// like a step that was cut once. Each keeps its own figures.
    @Test(arguments: [[5.0, 3], [2, 3, 1], [1, 2, 3, 2, 1]])
    func stretchesOfTheirOwnLengthStayApart(kilometers: [Double]) throws {
        let steps = kilometers.map { step("distance", $0, "kilometers") }
        for blocks in [[CompositionBlock(iterations: 1, steps: steps)], steps.map { CompositionBlock(iterations: 1, steps: [$0]) }] {
            let rows = try #require(results(session(blocks), records(("0.0.0", 2300, 900, nil))))
            #expect(rows.filter { $0.role == .work }.map(\.goal) == kilometers.map { .distance($0, .kilometers) })
        }
    }

    @Test func kilometersAtTheirOwnTargetsStayApart() throws {
        let block = CompositionBlock(iterations: 1, steps: [step("distance", 1, "kilometers"), step("distance", 1, "kilometers", pace: true)])
        let rows = results(try session(warmup: false, cooldown: false, [block]), records(("0.0.0", 1001, 330, nil)))
        #expect(rows?.count == 2)
    }

    @Test func kilometerRepsWithARestStayReps() throws {
        let rows = try results(session([reps(5, meters: 1000)]), records(("0.0.0", 2300, 900, nil)))
        #expect(rows?.filter { $0.role == .work }.count == 5)
    }

    // MARK: - Nothing rather than a guess

    @Test func recordsOfAnotherSessionAreNotListed() throws {
        let run = intervals()
        #expect(try results(session([reps(5)]), run) == nil)
        #expect(try results(session([reps(8)]), run) == nil)
        #expect(try results(session(cooldown: false, [reps()]), run) == nil)
        var gap = run
        gap.remove(at: 4)
        #expect(try results(session([reps()]), gap) == nil)
        #expect(try results(session([reps()]), []) == nil)
    }

    /// The session as the phone has it can have been edited after the run.
    @Test func aSessionTheWatchMayNotHaveHadMustAgreeOnItsGoals() throws {
        #expect(try results(session([reps()]), intervals(), ranAsPlanned: false) != nil)
        // Every rep ran past 600 m, or stopped at the same 803 of 1000.
        #expect(try results(session([reps(meters: 600)]), intervals(), ranAsPlanned: false) == nil)
        #expect(try results(session([reps(meters: 1000)]), intervals(), ranAsPlanned: false) == nil)
        // Rests cut at the same moment, or two reps of three, are by hand.
        var run = intervals(3)
        for index in [2, 4, 6] { run[index].duration = 60 }
        run[1].distance = 600
        run[3].distance = 603
        let rows = try #require(results(session([reps(3)]), run, ranAsPlanned: false))
        #expect(rows.map(\.state) == [.done, .cutShort, .cutShort, .cutShort, .cutShort, .done, .cutShort, .done])

        // Reps the watch saw through at 803 m are not the session's of 1000,
        // and strides it saw through at 15 seconds not the session's of 20.
        var marked = intervals()
        for index in marked.indices.dropLast() { marked[index].metGoal = true }
        #expect(try results(session([reps(meters: 1000)]), marked, ranAsPlanned: false) == nil)
        var short = records(
            ("0.0.0", 55, 15, 150), ("0.0.1", 95, 60, 145), ("0.1.0", 56, 15, 148), ("0.1.1", 96, 60, 144),
            ("0.2.0", 55, 15, 149), ("0.2.1", 94, 60, 143)
        )
        for index in short.indices.dropLast() { short[index].metGoal = true }
        #expect(try results(strides(3), short, ranAsPlanned: false) == nil)
        // A moment under their goal they are the session's.
        for index in [0, 2, 4] { short[index].duration = 19.4 }
        #expect(try #require(results(strides(3), short, ranAsPlanned: false)).map(\.state) == Array(repeating: .done, count: 6))
    }

    // MARK: - In words

    private func row(
        _ goal: WorkoutGoal, _ state: IntervalResults.State, meters: Double?, seconds: Double, heartRate: Double? = nil
    ) -> IntervalResults.Row {
        IntervalResults.Row(role: .recovery, part: 0, number: 1, count: 1, goal: goal, target: nil, state: state,
                            result: Record(keyPath: "0.0.0", distance: meters, duration: seconds, heartRate: heartRate))
    }

    @Test func aRowSaysWhatItsGoalDoesNot() {
        let distance = IntervalWording(row: row(.distance(800, .meters), .done, meters: 800, seconds: 240, heartRate: 168.4), units: .metric)
        #expect(distance.result == "5:00 /km")
        #expect(distance.detail == "4:00 · 168 \(UnitLabel.bpm)")
        let time = IntervalWording(row: row(.time(240, .seconds), .done, meters: 800, seconds: 240), units: .metric)
        #expect(time.result == "5:00 /km")
        #expect(time.detail?.contains("800") == true && time.detail?.contains("4:00") == false)
        let short = IntervalWording(row: row(.distance(800, .meters), .cutShort, meters: 300, seconds: 90), units: .imperial)
        #expect(short.detail?.contains("300") == true && short.detail?.contains("1:30") == true)
    }

    @Test func standingStillHasNoPace() {
        let rest = IntervalWording(row: row(.time(90, .seconds), .done, meters: 20, seconds: 90), units: .metric)
        #expect(rest.result == "1:30")
        #expect(rest.detail?.contains("20") == true)
        let unknown = IntervalWording(row: row(.open, .done, meters: nil, seconds: 90), units: .metric)
        #expect(unknown.result == "1:30" && unknown.detail == nil)
    }
}
