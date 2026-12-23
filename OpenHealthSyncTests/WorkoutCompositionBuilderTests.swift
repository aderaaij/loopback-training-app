//
//  WorkoutCompositionBuilderTests.swift
//  OpenHealthSyncTests
//
//  Turning a session from the server's queue into the workout the watch
//  runs (Managers/WorkoutCompositionBuilder.swift), and the timestamps and
//  workout context the server sends (Models/WorkoutContextModels.swift).
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite struct WorkoutCompositionBuilderTests {
    /// A session from the demo server's queue, as
    /// `GET /api/workouts/queue/scheduled` sent it. It carries a `purpose`
    /// on the warmup and cooldown, which the app doesn't read, and calls the
    /// easy step between repeats "rest".
    private let intervals = """
    {"id":"bacc2e7d-53f5-4582-935a-96275134af26","displayName":"6 × 3:00 @ 10K effort","activityType":"running",
     "location":"outdoor","scheduledDate":"2026-12-02T06:30:00Z",
     "warmup":{"goal":{"type":"time","unit":"seconds","value":900},"purpose":"warmup"},
     "blocks":[{"iterations":6,"steps":[
        {"purpose":"work","goal":{"type":"time","unit":"seconds","value":180},
         "alert":{"type":"speed","unit":"metersPerSecond","min":3.23,"max":3.39}},
        {"purpose":"rest","goal":{"type":"time","unit":"seconds","value":90}}]}],
     "cooldown":{"goal":{"type":"time","unit":"seconds","value":600},"purpose":"cooldown"}}
    """

    private func composition(_ json: String) throws -> QueuedWorkoutComposition {
        try WorkoutAPIClient.decoder.decode(QueuedWorkoutComposition.self, from: Data(json.utf8))
    }

    @Test func buildsTheWatchWorkoutFromAQueuedSession() throws {
        let source = try composition(intervals)
        #expect(source.scheduledDate == ISO8601DateFormatter().date(from: "2026-12-02T06:30:00Z"))

        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(from: source)
        #expect(workout.displayName == "6 × 3:00 @ 10K effort")
        #expect(workout.activity == .running)
        #expect(workout.location == .outdoor)
        #expect(workout.warmup?.goal == .time(900, .seconds))
        #expect(workout.cooldown?.goal == .time(600, .seconds))

        #expect(workout.blocks.count == 1)
        let block = try #require(workout.blocks.first)
        #expect(block.iterations == 6)
        #expect(block.steps.map(\.step.goal) == [.time(180, .seconds), .time(90, .seconds)])

        let pace = try #require(block.steps.first?.step.alert as? SpeedRangeAlert)
        #expect(pace.target.lowerBound == Measurement(value: 3.23, unit: UnitSpeed.metersPerSecond))
        #expect(pace.target.upperBound == Measurement(value: 3.39, unit: UnitSpeed.metersPerSecond))
        #expect(block.steps.last?.step.alert == nil)
    }

    /// "recovery" is the server's word today; "rest" is in older queue rows
    /// and in the demo server's sessions. It was read as a word the app did
    /// not know and became a second work step.
    @Test func anOlderRowsRestStepIsARecovery() throws {
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(intervals))
        #expect(workout.blocks.first?.steps.map(\.purpose) == [.work, .recovery])

        let todays = intervals.replacingOccurrences(of: #""purpose":"rest""#, with: #""purpose":"recovery""#)
        #expect(todays != intervals)
        let same = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(todays))
        #expect(same.blocks.first?.steps.map(\.purpose) == [.work, .recovery])
    }

    /// The queue stores a session as it was sent. A range with its ends
    /// swapped stopped the app where the range was built: a closed range
    /// can't run from the higher value to the lower.
    @Test func aRangeWrittenTheWrongWayRoundIsPutInOrder() throws {
        let swapped = intervals.replacingOccurrences(of: #""min":3.23,"max":3.39"#, with: #""min":3.39,"max":3.23"#)
        #expect(swapped != intervals)
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(swapped))
        let pace = try #require(workout.blocks.first?.steps.first?.step.alert as? SpeedRangeAlert)
        #expect(pace.target.lowerBound.value == 3.23)
        #expect(pace.target.upperBound.value == 3.39)

        let heartRate = intervals.replacingOccurrences(
            of: #"{"type":"speed","unit":"metersPerSecond","min":3.23,"max":3.39}"#,
            with: #"{"type":"heartRate","min":165,"max":150}"#
        )
        #expect(heartRate != intervals)
        let other = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(heartRate))
        #expect(other.blocks.first?.steps.first?.step.alert is HeartRateRangeAlert)
    }

    // MARK: - A step's name

    private func session(
        _ title: String, iterations: Int = 1,
        steps: String = #"{"purpose":"work","goal":{"type":"distance","unit":"kilometers","value":8.4}}"#
    ) throws -> QueuedWorkoutComposition {
        try composition("""
        {"id":"bacc2e7d-53f5-4582-935a-96275134af26","displayName":"\(title)","activityType":"running",
         "location":"outdoor","scheduledDate":"2026-12-02T06:30:00Z",
         "warmup":{"goal":{"type":"time","unit":"seconds","value":600}},
         "blocks":[{"iterations":\(iterations),"steps":[\(steps)]}],
         "cooldown":{"goal":{"type":"time","unit":"seconds","value":600}}}
        """)
    }

    private func stepNames(_ workout: CustomWorkout) -> [String?] {
        workout.blocks.flatMap(\.steps).map(\.step.displayName)
    }

    @Test func theOneMainStepIsNamedAfterTheSession() throws {
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(from: session("Easy run"))
        #expect(stepNames(workout) == ["Easy run"])
        // The watch has its own names for these.
        #expect(workout.warmup?.displayName == nil)
        #expect(workout.cooldown?.displayName == nil)
    }

    @Test func theNameIsOnEveryPieceOfAStepCutForTheDistanceAlerts() throws {
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(
            from: session("Easy run"), alertEvery: DistanceAlert.Interval(value: 1, unit: .kilometers)
        )
        #expect(workout.blocks.map(\.iterations) == [8, 1])
        #expect(stepNames(workout) == ["Easy run", "Easy run"])
    }

    @Test func aStepOfASessionWithMoreOfThemHasNoName() throws {
        #expect(stepNames(try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(intervals))) == [nil, nil])
        // One step, but run four times: the title is the four together.
        #expect(stepNames(try WorkoutCompositionBuilder.buildCustomWorkout(from: session("4 × 2 km", iterations: 4))) == [nil])
        let two = #"{"purpose":"work","goal":{"type":"open"}},{"purpose":"work","goal":{"type":"open"}}"#
        #expect(stepNames(try WorkoutCompositionBuilder.buildCustomWorkout(from: session("Progression", steps: two))) == [nil, nil])
    }

    @Test func aTitleTooLongOrEmptyIsNoName() throws {
        let longest = String(repeating: "a", count: WorkoutCompositionBuilder.longestStepName)
        #expect(try WorkoutCompositionBuilder.mainStepName(for: session(longest)) == longest)
        #expect(try WorkoutCompositionBuilder.mainStepName(for: session(longest + "a")) == nil)
        #expect(try WorkoutCompositionBuilder.mainStepName(for: session("  Easy run ")) == "Easy run")
        #expect(try WorkoutCompositionBuilder.mainStepName(for: session("  ")) == nil)
        #expect(try WorkoutCompositionBuilder.mainStepName(for: session(#"Easy\nrun"#)) == nil)
    }

    /// The session goes to the watch app in this form, and comes back from a
    /// recorded run. The app also holds a session built anew against the one
    /// on the watch to see whether it has changed: equal has to stay equal,
    /// or it would be put on the watch again.
    @Test func theNameSurvivesBeingWrittenDownAndTheSameSessionStaysTheSame() throws {
        let source = try session("Easy run")
        let first = WorkoutPlan(.custom(try WorkoutCompositionBuilder.buildCustomWorkout(from: source)), id: source.id)
        let again = WorkoutPlan(.custom(try WorkoutCompositionBuilder.buildCustomWorkout(from: source)), id: source.id)
        #expect(first.workout == again.workout)
        #expect(try first.dataRepresentation == again.dataRepresentation)

        let back = try WorkoutPlan(from: first.dataRepresentation)
        guard case .custom(let custom) = back.workout else {
            Issue.record("Not a custom workout any more")
            return
        }
        #expect(stepNames(custom) == ["Easy run"])
        #expect(back.workout == first.workout)
    }

    /// A run from before steps had names, held against its session with one:
    /// the comparison goes by goals and targets.
    @Test func theNameIsNoPartOfComparingARunWithItsSession() throws {
        let named = try WorkoutCompositionBuilder.buildCustomWorkout(from: session("Easy run"))
        let unnamed = try WorkoutCompositionBuilder.buildCustomWorkout(
            from: session(String(repeating: "Easy run ", count: 5).trimmingCharacters(in: .whitespaces))
        )
        #expect(stepNames(unnamed) == [nil])
        #expect(PlannedSession(named) == PlannedSession(unnamed))
    }

    /// An older app meets a newer server's vocabulary: nothing fails, each
    /// unknown word falls back.
    @Test func wordsTheAppDoesNotKnowFallBack() throws {
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition("""
        {"id":"bacc2e7d-53f5-4582-935a-96275134af26","displayName":"Something new","activityType":"rowing",
         "location":"pool","scheduledDate":"2026-12-02T06:30:00Z",
         "blocks":[{"iterations":1,"steps":[
            {"purpose":"strides","goal":{"type":"pace","value":5,"unit":"furlongs"},"alert":{"type":"mood","min":1,"max":2}},
            {"purpose":"work","goal":{"type":"distance","unit":"kilometers"}}]}]}
        """))
        #expect(workout.activity == .running)
        #expect(workout.location == .unknown)
        // No warmup or cooldown key at all.
        #expect(workout.warmup == nil)
        #expect(workout.cooldown == nil)
        let steps = try #require(workout.blocks.first?.steps)
        #expect(steps.map(\.purpose) == [.work, .work])
        // An unknown goal, and a distance without a value, are open steps.
        #expect(steps.map(\.step.goal) == [.open, .open])
        #expect(steps.first?.step.alert == nil)
    }
}

// MARK: - What the server sends about a workout

@Suite struct ServerTimestamps {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// The server writes `Z` on some fields and `+00:00` on others, some
    /// with fractions of a second.
    @Test func readsEveryShapeTheServerWrites() throws {
        let moment = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 8, minute: 14, second: 22)))
        #expect(parseServerDate("2026-12-06T08:14:22Z") == moment)
        #expect(parseServerDate("2026-12-06T08:14:22+00:00") == moment)
        #expect(parseServerDate("2026-12-06T09:14:22+01:00") == moment)

        let fraction = try #require(parseServerDate("2026-12-06T08:14:22.118204Z"))
        #expect(abs(fraction.timeIntervalSince(moment) - 0.118) < 0.001)
        let offsetFraction = try #require(parseServerDate("2026-12-06T08:14:22.118204+00:00"))
        #expect(abs(offsetFraction.timeIntervalSince(moment) - 0.118) < 0.001)
    }

    @Test func whatIsNotATimestampIsNoDate() {
        #expect(parseServerDate(nil) == nil)
        #expect(parseServerDate("") == nil)
        #expect(parseServerDate("2026-12-06") == nil)
        #expect(parseServerDate("yesterday") == nil)
    }

    /// A freestyle run matched no session: every key is null. `plan_link_manual`
    /// and `plan_deviation` are left out, as servers before 0.1.20 and before
    /// the run check-in do.
    @Test func aRunThatMatchedNothingHasAnEmptyContext() throws {
        let json = #"{"workout_id":"0b1f1a52-6f0e-4d57-9a43-2c1b6b0e7a11","plan_workout_id":null,"queue_item":null,"plan":null,"feedback":null}"#
        let context = try WorkoutAPIClient.decoder.decode(WorkoutContext.self, from: Data(json.utf8))
        #expect(context.workoutId == "0b1f1a52-6f0e-4d57-9a43-2c1b6b0e7a11")
        #expect(context.planWorkoutId == nil)
        #expect(context.planLinkManual == nil)
        #expect(context.queueItem?.id == nil)
        #expect(context.plan?.id == nil)
        #expect(context.feedback?.reason == nil)
        #expect(context.planDeviation?.reason == nil)
    }

    @Test func readsARunLinkedToItsSessionAndPlan() throws {
        let json = """
        {"workout_id":"0b1f1a52-6f0e-4d57-9a43-2c1b6b0e7a11","plan_workout_id":"bacc2e7d-53f5-4582-935a-96275134af26",
         "plan_link_manual":true,
         "queue_item":{"id":"bacc2e7d-53f5-4582-935a-96275134af26","title":"6 × 3:00 @ 10K effort","description":null,
                       "activity_type":"running","status":"completed","scheduled_date":"2026-12-02T06:30:00Z",
                       "plan_id":"50efa670-3cd5-4d74-8882-0d6a62b2afca","completed_at":"2026-12-02T07:31:12.440912+00:00"},
         "plan":{"id":"50efa670-3cd5-4d74-8882-0d6a62b2afca","name":"Road to the autumn 10K","activity_type":"running",
                 "status":"active","start_date":"2026-11-02","end_date":"2026-12-27"},
         "feedback":{"reason":"weather","reason_note":null,"action":"move","new_date":"2026-12-02T06:30:00Z",
                     "scheduled_date":"2026-12-01T06:30:00Z","dismissed":false,"created_at":"2026-12-01T19:02:44.901Z"},
         "plan_deviation":null}
        """
        let context = try WorkoutAPIClient.decoder.decode(WorkoutContext.self, from: Data(json.utf8))
        #expect(context.planLinkManual == true)
        #expect(context.queueItem?.status == "completed")
        #expect(context.queueItem?.planId == context.plan?.id)
        #expect(context.plan?.name == "Road to the autumn 10K")
        // The raw strings are the app's own reason and action names.
        #expect(context.feedback?.reason.flatMap(MissedWorkoutReason.init(rawValue:)) == .weather)
        #expect(context.feedback?.action.flatMap(MissedWorkoutAction.init(rawValue:)) == .move)
        // Kept as text, each read with the lenient parser.
        let scheduled = try #require(parseServerDate(context.queueItem?.scheduledDate))
        let completed = try #require(parseServerDate(context.queueItem?.completedAt))
        #expect(abs(completed.timeIntervalSince(scheduled) - 3672.44) < 0.01)
        #expect(parseServerDate(context.feedback?.createdAt) != nil)
    }
}
