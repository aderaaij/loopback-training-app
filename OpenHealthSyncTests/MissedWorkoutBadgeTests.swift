//
//  MissedWorkoutBadgeTests.swift
//  OpenHealthSyncTests
//
//  The number on the app's icon: which missed workouts it counts
//  (Models/MissedWorkoutBadge.swift) and how it follows them
//  (Managers/AppIconBadge.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@MainActor
@Suite struct MissedWorkoutBadgeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 7, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute))!
    }

    private func session(_ name: String, _ date: Date?, done: Bool = false) -> MissedWorkoutBadge.Session {
        .init(id: UUID(), name: name, date: date, isDone: done)
    }

    private func names(
        _ sessions: [MissedWorkoutBadge.Session], now: Date,
        isSettled: (UUID, Date) -> Bool = { _, _ in false }
    ) -> [String] {
        MissedWorkoutBadge.missed(in: sessions, now: now, calendar: calendar, isSettled: isSettled).map(\.displayName)
    }

    // MARK: - Which are missed

    @Test func onlyOpenSessionsOfEarlierDaysAreMissed() {
        let sessions = [
            session("Older", date(3)), session("Yesterday", date(5)), session("Done", date(5), done: true),
            session("This morning", date(6)), session("Tomorrow", date(7)), session("No date", nil),
        ]
        #expect(names(sessions, now: date(6, 14)) == ["Yesterday", "Older"])
    }

    @Test func aSessionIsMissedFromMidnightOn() {
        let evening = [session("Evening run", date(5, 23, 30))]
        #expect(names(evening, now: date(5, 23, 59)) == [])
        #expect(names(evening, now: date(6, 0, 0)) == ["Evening run"])
    }

    @Test func aCheckInSettlesTheDayItWasAboutAndNoOther() {
        // Moved from the 3rd to the 5th, and missed again there.
        let moved = session("Moved", date(5))
        #expect(names([moved], now: date(6)) { id, day in id == moved.id && day == self.date(3) } == ["Moved"])
        #expect(names([moved], now: date(6)) { id, day in id == moved.id && day == self.date(5) } == [])
    }

    /// After an illness the plan goes on where it stopped: the server skips
    /// the runs of the lost weeks and plans them again under other ids. The
    /// watch goes on holding the old ones.
    @Test func aSessionTheServerSkippedIsNotMissed() throws {
        let (lost, coach, open) = (UUID(), UUID(), UUID())
        let plan = try JSONDecoder().decode([PlanWorkout].self, from: Data("""
        [{"id": "\(lost)", "activity_type": "running", "title": "Lost", "status": "skipped"},
         {"id": "\(open)", "activity_type": "running", "title": "Open", "status": "synced"}]
        """.utf8))
        let agenda = try JSONDecoder().decode([CalendarEntry].self, from: Data("""
        [{"date": "2026-05-04", "kind": "run", "title": "Coach", "status": "skipped",
          "queueId": "\(coach)", "completed": false, "conflict": false}]
        """.utf8))
        let skipped = MissedWorkoutBadge.skipped(in: plan, and: agenda)
        #expect(skipped == [lost, coach])

        let sessions = [(lost, "Lost"), (coach, "Coach"), (open, "Open")].map { id, name in
            MissedWorkoutBadge.Session(id: id, name: name, date: date(4), isDone: false, isSkipped: skipped.contains(id))
        }
        #expect(names(sessions, now: date(6)) == ["Open"])
    }

    /// The coach planned Sunday's run as one to leave out when the week was
    /// full. Left out, it is not missed: no banner, no number, no question.
    @Test func anOptionalSessionThatWasLeftOutIsNotMissed() throws {
        let (bonus, alsoBonus, tempo, old) = (UUID(), UUID(), UUID(), UUID())
        let plan = try JSONDecoder().decode([PlanWorkout].self, from: Data("""
        [{"id": "\(bonus)", "activity_type": "running", "title": "Bonus", "status": "synced", "optional": true},
         {"id": "\(tempo)", "activity_type": "running", "title": "Tempo", "status": "synced", "optional": false},
         {"id": "\(old)", "activity_type": "running", "title": "From an older server", "status": "synced"}]
        """.utf8))
        // A run in no plan is known from the agenda alone.
        let agenda = try JSONDecoder().decode([CalendarEntry].self, from: Data("""
        [{"date": "2026-05-04", "kind": "run", "title": "Also bonus", "status": "synced",
          "queueId": "\(alsoBonus)", "completed": false, "conflict": false, "optional": true},
         {"date": "2026-05-04", "kind": "run", "title": "Tempo", "status": "synced",
          "queueId": "\(tempo)", "completed": false, "conflict": false, "optional": false},
         {"date": "2026-05-04", "kind": "strength", "title": "Upper A", "status": null,
          "completed": false, "conflict": false, "optional": false},
         {"date": "2026-05-04", "kind": "run", "title": "From an older server", "status": "synced",
          "queueId": "\(old)", "completed": false, "conflict": false}]
        """.utf8))
        let optional = OptionalSession.ids(in: plan, and: agenda)
        #expect(optional == [bonus, alsoBonus])

        let sessions = [(bonus, "Bonus"), (alsoBonus, "Also bonus"), (tempo, "Tempo"), (old, "From an older server")]
            .map { id, name in
                MissedWorkoutBadge.Session(
                    id: id, name: name, date: date(4), isDone: false, isOptional: optional.contains(id)
                )
            }
        #expect(Set(names(sessions, now: date(6))) == ["Tempo", "From an older server"])
    }

    /// It is still on the watch and still to do until its day is over.
    @Test func anOptionalSessionIsStillToDoAndCannotBeMissed() {
        let bonus = MissedWorkoutBadge.Session(id: UUID(), name: "Bonus", date: date(5), isDone: false, isOptional: true)
        #expect(bonus.isStillToDo)
        #expect(!bonus.canBeMissed)
        #expect(session("Tempo", date(5)).canBeMissed)
        #expect(!session("Done", date(5), done: true).canBeMissed)
    }

    // MARK: - Which are counted

    @Test func withTheAppClosedTheNumberOnlyGoesDown() {
        let (a, b, new) = (UUID(), UUID(), UUID())
        #expect(MissedWorkoutBadge.counted(missed: [a, new], before: [a, b], appIsOpen: false) == [a])
        #expect(MissedWorkoutBadge.counted(missed: [a, new], before: [a, b], appIsOpen: true) == [a, new])
        #expect(MissedWorkoutBadge.counted(missed: [new], before: [], appIsOpen: false) == [])
    }

    // MARK: - What iOS is told

    /// The icon, and whether the app is open, for one test.
    private final class Icon {
        var numbers: [Int] = []
        var appIsOpen = true
        /// Every write but the last takes a moment longer than the next.
        var delays: [Duration] = []
        let defaults: UserDefaults

        init() {
            let suite = "MissedWorkoutBadgeTests-\(UUID().uuidString)"
            defaults = UserDefaults(suiteName: suite)!
        }

        /// A new one stands for the app started anew.
        func badge() -> AppIconBadge {
            AppIconBadge(defaults: defaults, appIsOpen: { self.appIsOpen }) { number in
                if !self.delays.isEmpty { try? await Task.sleep(for: self.delays.removeFirst()) }
                self.numbers.append(number)
            }
        }
    }

    private func missed(_ count: Int) -> [MissedWorkoutInfo] {
        (0..<count).map { MissedWorkoutInfo(id: UUID(), displayName: "Run \($0)", scheduledDate: date(3)) }
    }

    @Test func theNumberFollowsTheListTheBannerShows() async {
        let icon = Icon()
        let badge = icon.badge()
        let detector = MissedWorkoutDetector()
        detector.badge = badge
        let runs = missed(3)

        detector.missedWorkouts = runs
        detector.missedWorkouts.removeAll { $0.id == runs[1].id }
        detector.missedWorkouts = []
        await badge.settled()
        #expect(icon.numbers == [3, 2, 0])
    }

    @Test func numbersLandInTheOrderTheyWereSet() async {
        let icon = Icon()
        icon.delays = [.milliseconds(50), .zero]
        let badge = icon.badge()
        let runs = missed(2)
        badge.show(runs)
        badge.show([runs[0]])
        await badge.settled()
        #expect(icon.numbers == [2, 1])
    }

    @Test func aStartInTheBackgroundTakesOffButNeverAdds() async {
        let icon = Icon()
        let runs = missed(2)
        let before = icon.badge()
        before.show(runs)
        await before.settled()

        icon.appIsOpen = false
        let after = icon.badge()
        after.show([runs[0]] + missed(1))
        await after.settled()
        #expect(icon.numbers == [2, 1])

        // Opened: the one that came in between counts now.
        icon.appIsOpen = true
        after.show([runs[0]] + missed(1))
        await after.settled()
        #expect(icon.numbers == [2, 1, 2])
    }

    @Test func signedOutNothingIsMissed() async {
        let icon = Icon()
        let badge = icon.badge()
        let detector = MissedWorkoutDetector()
        detector.badge = badge
        detector.missedWorkouts = missed(2)
        detector.isSignedIn = { false }
        detector.refresh()
        await badge.settled()
        #expect(detector.missedWorkouts.isEmpty)
        #expect(icon.numbers == [2, 0])
    }

    @Test func iOSIsLeftAloneWhileThereIsNoNumber() async {
        let icon = Icon()
        let badge = icon.badge()
        badge.show([])
        await badge.settled()
        #expect(icon.numbers.isEmpty)
    }
}
