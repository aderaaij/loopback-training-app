//
//  SyncWindowTests.swift
//  OpenHealthSyncTests
//
//  Which days a health sync reads again.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The days a health sync reads")
struct SyncWindowTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func start(lastSync: Date?, now: Date) -> Date {
        HealthMetricsSyncer.windowStart(lastSync: lastSync, now: now, calendar: calendar)
    }

    @Test("From the midnight a week before the last sync")
    func week() {
        #expect(start(lastSync: date(6, 10, 9), now: date(6, 20, 15)) == date(6, 3))
        #expect(start(lastSync: nil, now: date(6, 20, 15)) == date(6, 13))
        // The clocks went forward in between.
        #expect(start(lastSync: date(3, 31, 0), now: date(3, 31, 12)) == date(3, 24))
    }

    @Test("A last sync from when the clock was ahead doesn't stop the ones after it")
    func clockAhead() {
        #expect(start(lastSync: date(8, 1, 9), now: date(6, 20, 15)) == date(6, 13))
    }
}
