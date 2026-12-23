//
//  MissedWorkoutTests.swift
//  OpenHealthSyncTests
//
//  Checking in on missed runs one after the other, and the day the picker
//  opens on when a run is moved (Models/MissedWorkoutModels.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct MissedWorkoutTests {
    private static let calendar = Calendar.current
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 5, day: 6, hour: 14))!

    private static func run(_ name: String = "Easy run", inDays days: Int) -> MissedWorkoutInfo {
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now))!
        return MissedWorkoutInfo(
            id: UUID(), displayName: name,
            scheduledDate: calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
        )
    }

    private static func daysAhead(_ date: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day!
    }

    /// The detector drops a run as soon as it is handled, while the check-in
    /// is still open on the others.
    @Test func everyMissedRunIsAskedAbout() {
        let detector = MissedWorkoutDetector()
        detector.missedWorkouts = [Self.run("A", inDays: -1), Self.run("B", inDays: -2), Self.run("C", inDays: -3)]
        var queue = CheckInQueue(detector.missedWorkouts)
        var asked: [String] = []
        while let run = queue.current {
            asked.append("\(run.displayName) \(queue.position)/\(queue.count)")
            detector.missedWorkouts.removeAll { $0.id == run.id }
            queue.advance()
        }
        #expect(asked == ["A 1/3", "B 2/3", "C 3/3"])
        #expect(detector.missedWorkouts.isEmpty)
    }

    @Test(arguments: [
        (-3, 1),   // missed: tomorrow
        (0, 1),
        (4, 5),    // the day after its own
        (12, 13),  // the last day the picker shows
        (13, 12),  // on that last day itself: the one before it
        (20, 13),  // beyond the picker
    ])
    func thePickerOpensOnADayItShows(plannedIn: Int, suggested: Int) {
        let run = Self.run(inDays: plannedIn)
        let day = run.suggestedDay(now: Self.now)
        #expect(Self.daysAhead(day) == suggested)
        #expect(run.canMove(to: day, now: Self.now))
    }

    // MARK: - Which check-in settles which miss

    private static func phone(in zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private static func time(_ day: Int, _ hour: Int, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
    }

    private static func checkIn(
        on id: UUID, day: Date, action: MissedWorkoutAction, newDate: Date? = nil, filed: Date, calendar: Calendar
    ) -> WorkoutFeedback {
        let checkIn = WorkoutFeedback(
            workoutId: id, workoutName: "Easy run", scheduledDate: day, reason: .busy,
            action: action, newDate: newDate, calendar: calendar
        )
        checkIn.detectedAt = filed
        checkIn.acknowledgedAt = filed
        return checkIn
    }

    /// Moved from Wednesday to Thursday, thought better of, and then not run
    /// on Wednesday after all.
    @Test func aRunMovedAwayAndBackIsMissedLikeAnyOther() {
        let phone = Self.phone(in: "Europe/Lisbon")
        let (id, wednesday, thursday) = (UUID(), Self.time(6, 7, in: phone), Self.time(7, 7, in: phone))
        let away = Self.checkIn(
            on: id, day: wednesday, action: .move, newDate: thursday, filed: Self.time(5, 18, in: phone), calendar: phone
        )
        let back = Self.checkIn(
            on: id, day: thursday, action: .move, newDate: wednesday, filed: Self.time(5, 19, in: phone), calendar: phone
        )
        #expect([away, back].latest(for: id, scheduledOn: wednesday, calendar: phone) == nil)

        let reason = Self.checkIn(
            on: id, day: wednesday, action: .adjust, filed: Self.time(7, 9, in: phone), calendar: phone
        )
        #expect([away, back, reason].latest(for: id, scheduledOn: wednesday, calendar: phone)?.id == reason.id)
    }

    /// Between the answer and the watch having the new day, a second tap on
    /// the notification has to find the first.
    @Test func aMissedRunThatWasMovedIsSettled() {
        let phone = Self.phone(in: "Europe/Lisbon")
        let (id, wednesday) = (UUID(), Self.time(6, 7, in: phone))
        let moved = Self.checkIn(
            on: id, day: wednesday, action: .move, newDate: Self.time(8, 7, in: phone),
            filed: Self.time(7, 9, in: phone), calendar: phone
        )
        #expect([moved].latest(for: id, scheduledOn: wednesday, calendar: phone)?.id == moved.id)
    }

    /// The watch holds a session by its day and time on the clock, wherever
    /// that clock is: seven o'clock in Lisbon is seven o'clock in Los Angeles,
    /// which is another moment.
    @Test(arguments: [("Europe/Lisbon", "America/Los_Angeles", 7), ("Europe/Lisbon", "Asia/Tokyo", 18), ("Europe/Lisbon", "Atlantic/Azores", 0)])
    func anAnsweredMissStaysAnsweredInAnotherTimeZone(home: String, away: String, hour: Int) {
        let (home, away, id) = (Self.phone(in: home), Self.phone(in: away), UUID())
        let answered = Self.checkIn(
            on: id, day: Self.time(6, hour, in: home), action: .skip, filed: Self.time(7, 9, in: home), calendar: home
        )
        #expect(answered.covers(workoutId: id, scheduledOn: Self.time(6, hour, in: away), calendar: away))
        #expect(!answered.covers(workoutId: id, scheduledOn: Self.time(7, hour, in: away), calendar: away))
        #expect(!answered.covers(workoutId: id, scheduledOn: Self.time(5, hour, in: away), calendar: away))

        // From a build that didn't write the day down.
        answered.scheduledDay = nil
        #expect(answered.covers(workoutId: id, scheduledOn: Self.time(6, hour, in: away), calendar: away))
    }
}
