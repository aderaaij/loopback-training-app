//
//  MissedWorkoutReminderTests.swift
//  OpenHealthSyncTests
//
//  The notification about a missed workout (Models/MissedWorkoutReminder.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Missed workout reminder")
struct MissedWorkoutReminderTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    @Test("Goes the same day before the hour, and the next day after it")
    func fireDate() {
        let calendar = utc
        #expect(MissedWorkoutReminder.fireDate(hour: 18, after: date(9, 7, calendar), calendar: calendar) == date(9, 18, calendar))
        #expect(MissedWorkoutReminder.fireDate(hour: 8, after: date(9, 9, calendar), calendar: calendar) == date(10, 8, calendar))
    }

    @Test("Names the day as it is called when the notification shows")
    func wording() {
        // The wording reads the phone's calendar, so the days are its days.
        let calendar = Calendar.current
        let missed = MissedWorkoutInfo(id: UUID(), displayName: "Easy run", scheduledDate: date(8, 7, calendar))
        let nextDay = MissedWorkoutReminder.body(for: missed, firing: date(9, 18, calendar))
        let dayAfter = MissedWorkoutReminder.body(for: missed, firing: date(10, 8, calendar))

        let yesterday = IntentPhrasing.whenPast(date(8, 7, calendar), now: date(9, 18, calendar))
        #expect(nextDay.contains("Easy run"))
        #expect(nextDay.contains(yesterday))
        #expect(!dayAfter.contains(yesterday))
        #expect(dayAfter.contains(IntentPhrasing.whenPast(date(8, 7, calendar), now: date(10, 8, calendar))))
    }
}
