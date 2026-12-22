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
}
