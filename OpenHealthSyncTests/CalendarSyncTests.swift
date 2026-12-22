//
//  CalendarSyncTests.swift
//  OpenHealthSyncTests
//
//  Which entry in the iOS Calendar belongs to a session that was done
//  (Managers/CalendarSync.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Calendar sync")
struct CalendarSyncTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func day(_ day: Int, hour: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    private func entry(on done: Date, among starts: [Date]) -> Int? {
        CalendarSync.entry(forSessionOn: done, among: starts, calendar: calendar)
    }

    @Test("A run missed on one day and done on another keeps both entries where they are")
    func missedThenDone() {
        // In whichever order Calendar lists the two.
        #expect(entry(on: day(3), among: [day(1), day(3)]) == 1)
        #expect(entry(on: day(3), among: [day(3), day(1)]) == 0)
        // Another hour of the same day is still that day's entry.
        #expect(entry(on: day(3, hour: 19), among: [day(1), day(3)]) == 1)
    }

    @Test("A session done on a day Calendar doesn't have takes its latest entry along")
    func onlyAnotherDay() {
        #expect(entry(on: day(3), among: [day(1)]) == 0)
        #expect(entry(on: day(5), among: [day(1), day(3), day(2)]) == 1)
    }

    @Test("A session without an entry gets a new one")
    func none() {
        #expect(entry(on: day(3), among: []) == nil)
    }
}
