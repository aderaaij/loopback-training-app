//
//  OtherCalendarTests.swift
//  OpenHealthSyncTests
//
//  A phone set to another calendar than the Gregorian one, as in Thailand,
//  where it is the standard and 2027 is 2570. What the server gives and gets
//  is Gregorian, and so is what the widgets and the watch app are handed.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite("Another calendar")
struct OtherCalendarTests {
    private static let calendars: [Calendar.Identifier] = [.gregorian, .buddhist, .japanese, .islamicUmmAlQura, .persian]

    private func phone(_ identifier: Calendar.Identifier) -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        return calendar
    }

    /// Saturday 30 January 2027, nine in the morning.
    private var now: Date {
        phone(.gregorian).date(from: DateComponents(year: 2027, month: 1, day: 30, hour: 9))!
    }

    private func race() throws -> PlanRace {
        try #require(PlanRace(isoDate: "2027-02-07", name: "Winter Half", distance: 21_097.5, targetTime: 6900))
    }

    @Test("The race countdown counts to the race's own day", arguments: calendars)
    func raceCountdown(_ identifier: Calendar.Identifier) throws {
        let calendar = phone(identifier)
        let plan = NextRunSnapshot.RacePlan(name: "Half", races: [try race()])
        let next = try #require(NextRunSnapshot.Race.next(among: [plan], at: now, calendar: calendar))
        #expect(RaceCountdown(NextRunSnapshot(runs: [], race: next), at: now, calendar: calendar) == .ahead(next, days: 8))
    }

    @Test("A strength session is written down on its Gregorian day", arguments: calendars)
    func strength(_ identifier: Calendar.Identifier) throws {
        let calendar = phone(identifier)
        let entry = try JSONDecoder().decode(CalendarEntry.self, from: Data(#"""
        {"date": "2027-02-01", "kind": "strength", "title": "Legs", "completed": false, "conflict": false}
        """#.utf8))
        let ahead = NextRunSnapshot.Strength.ahead(in: [entry], at: now, calendar: calendar)
        #expect(ahead == [NextRunSnapshot.Strength(title: "Legs", year: 2027, month: 2, day: 1)])
        #expect(ahead.first?.startOfDay(in: calendar) == phone(.gregorian).date(from: DateComponents(year: 2027, month: 2, day: 1)))
    }

    @MainActor @Test("The pacer is offered on the race's day", arguments: calendars)
    func pacer(_ identifier: Calendar.Identifier) throws {
        let calendar = phone(identifier)
        let start = phone(.gregorian).date(from: DateComponents(year: 2027, month: 2, day: 7, hour: 8))!
        let session = CustomWorkout(
            activity: .running, location: .outdoor, displayName: "Race",
            blocks: [IntervalBlock(steps: [IntervalStep(.work, step: WorkoutStep(goal: .distance(21.1, .kilometers)))], iterations: 1)]
        )
        let day = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: start)
        #expect(RacePacer.offered(for: session, on: day, among: [try race()], calendar: calendar) != nil)
    }

    @Test("A run keeps its day and its time", arguments: calendars)
    func run(_ identifier: Calendar.Identifier) throws {
        let calendar = phone(identifier)
        let start = phone(.gregorian).date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 7, minute: 30))!
        // As the watch's schedule holds it.
        let day = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: start)
        let run = NextRunSnapshot.Run(id: UUID(), title: "Easy run", date: calendar.gregorian(day))
        #expect([run.year, run.month, run.day, run.hour, run.minute] == [2027, 1, 31, 7, 30])
        #expect(run.time(in: calendar) == start)
        guard case .next(let next, _) = NextRunContent(NextRunSnapshot(runs: [run]), at: now, calendar: calendar) else {
            Issue.record("No next run")
            return
        }
        #expect(next.run == run)
        #expect(NextRunWording.day(of: run, now: now, calendar: calendar, locale: Locale(identifier: "en_GB")) == "Tomorrow")
    }

    @Test("The plan's week is counted from its Gregorian start", arguments: calendars)
    func planWeek(_ identifier: Calendar.Identifier) throws {
        let calendar = phone(identifier)
        let plan = try JSONDecoder().decode(TrainingPlan.self, from: Data(#"""
        {"id": "7d8e4c1a-0b2f-4e5d-9a6c-3f1e2d4b5a69", "name": "Half", "activity_type": "running", "status": "active",
         "start_date": "2027-01-04", "end_date": "2027-02-07"}
        """#.utf8))
        let weeks = try #require(NextRunSnapshot.RacePlan(plan, calendar: calendar).weeks)
        #expect(weeks == NextRunSnapshot.PlanWeeks(year: 2027, month: 1, day: 4, count: 5))
        #expect(weeks.week(at: now, calendar: calendar) == 4)
    }
}
