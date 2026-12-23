//
//  TrainingTimelineTests.swift
//  OpenHealthSyncTests
//
//  What the Training tab's calendar shows on which day
//  (Models/TrainingTimeline.swift).
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite struct TrainingTimelineTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return calendar
    }()

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute))!
    }

    private static func session(_ day: Int, _ hour: Int, complete: Bool) -> ScheduledWorkoutPlan {
        let plan = WorkoutPlan(.goal(SingleGoalWorkout(activity: .running, goal: .open)), id: UUID())
        var scheduled = ScheduledWorkoutPlan(
            plan, date: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date(day, hour))
        )
        scheduled.complete = complete
        return scheduled
    }

    private static func workout(_ day: Int, _ hour: Int, _ minute: Int = 0, type: String = "running") -> WorkoutSummary {
        WorkoutSummary(id: UUID(), activityType: type, activityName: type, startDate: date(day, hour, minute),
                       duration: 1800, distance: 5000)
    }

    private static func strength(_ day: Int, completed: Bool) throws -> CalendarEntry {
        let json = #"{"date":"2026-05-0\#(day)","kind":"strength","title":"Legs","completed":\#(completed),"conflict":false}"#
        return try JSONDecoder().decode(CalendarEntry.self, from: Data(json.utf8))
    }

    private static func shown(
        _ day: Int, scheduled: [ScheduledWorkoutPlan] = [], entries: [CalendarEntry] = [],
        runsOffWatch: [CalendarEntry] = [], workouts: [WorkoutSummary] = [], links: [UUID: UUID] = [:]
    ) -> [String] {
        let days = TrainingTimeline.itemsByDay(
            scheduled: scheduled, calendarEntries: entries, runsOffWatch: runsOffWatch,
            workouts: workouts, links: links, calendar: calendar
        )
        return (days[calendar.dateComponents([.year, .month, .day], from: date(day, 12))] ?? []).map { item in
            switch item {
            case .scheduledPlan: "session"
            case .strengthSession: "strength"
            case .runOffWatch: "off watch"
            case .pastWorkout(let workout): workout.activityType
            }
        }
    }

    @Test func aWorkoutNearACompletedSessionIsThatSession() {
        let done = Self.session(4, 7, complete: true)
        #expect(Self.shown(4, scheduled: [done], workouts: [Self.workout(4, 7, 40)]) == ["session"])
        #expect(Self.shown(4, scheduled: [done], workouts: [Self.workout(4, 9)]) == ["session", "running"])
        let open = Self.session(4, 7, complete: false)
        #expect(Self.shown(4, scheduled: [open], workouts: [Self.workout(4, 6, 40)]) == ["running", "session"])
    }

    @Test func aLinkIsTakenOverTheTime() {
        let done = Self.session(4, 7, complete: true)
        let evening = Self.workout(4, 19)
        let morning = Self.workout(4, 7)
        let links = [done.plan.id: evening.id]
        // The linked one goes, the one that only started close by stays.
        #expect(Self.shown(4, scheduled: [done], workouts: [evening, morning], links: links) == ["session", "running"])
        // Done on another day: a row of its own there.
        let later = Self.workout(5, 7)
        #expect(Self.shown(5, scheduled: [done], workouts: [later], links: [done.plan.id: later.id]) == ["running"])
    }

    @Test func aCompletedStrengthSessionStandsForItsWorkout() throws {
        let lifted = Self.workout(6, 18, type: "traditionalStrength")
        let run = Self.workout(6, 8)
        #expect(Self.shown(6, entries: [try Self.strength(6, completed: true)], workouts: [lifted, run]) == ["strength", "running"])
        #expect(Self.shown(6, entries: [try Self.strength(6, completed: false)], workouts: [lifted]) == ["strength", "traditionalStrength"])
    }

    // MARK: - Runs that aren't on the watch

    private static func run(_ day: Int, id: UUID = UUID(), status: String = "synced", completed: Bool = false) throws -> CalendarEntry {
        let json = #"{"date":"2026-05-0\#(day)","kind":"run","title":"Easy","status":"\#(status)","queueId":"\#(id)","completed":\#(completed),"conflict":false}"#
        return try JSONDecoder().decode(CalendarEntry.self, from: Data(json.utf8))
    }

    @Test func onlyRunsStillToDoAndMissingFromTheScheduleAreOffTheWatch() throws {
        let onWatch = UUID(), later = UUID(), today = UUID()
        let entries = [
            try Self.run(3),
            try Self.run(7, id: later),
            try Self.run(5, id: onWatch),
            try Self.run(4, id: today),
            try Self.run(4, completed: true),
            try Self.run(6, status: "skipped"),
            try Self.strength(6, completed: false),
        ]
        let missing = entries.runsOffWatch(scheduled: [onWatch], today: Self.date(4, 15), calendar: Self.calendar)
        #expect(missing.map(\.queueId) == [today, later])
    }

    /// The agenda can be older than the run that was just sent.
    @Test func aRunThatHasBeenRunIsNotOffTheWatch() throws {
        let ran = UUID(), ahead = UUID()
        let entries = [try Self.run(4, id: ran), try Self.run(5, id: ahead)]
        let missing = entries.runsOffWatch(scheduled: [], done: [ran], today: Self.date(4, 15), calendar: Self.calendar)
        #expect(missing.map(\.queueId) == [ahead])
    }

    @Test func aRunOffTheWatchIsOnItsDay() throws {
        let run = try Self.run(6)
        #expect(Self.shown(6, entries: [run], runsOffWatch: [run]) == ["off watch"])
        #expect(Self.shown(5, entries: [run], runsOffWatch: [run]).isEmpty)
    }
}
