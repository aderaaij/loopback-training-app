//
//  MissedWorkoutReplyTests.swift
//  OpenHealthSyncTests
//
//  What a button on the notification about a missed workout does
//  (Models/MissedWorkoutReply.swift).
//

import Foundation
import SwiftData
import Testing
import UserNotifications
@testable import OpenHealthSync

@MainActor
@Suite("Missed workout reply")
struct MissedWorkoutReplyTests {
    private typealias Reply = MissedWorkoutReply

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    private var run: MissedWorkoutInfo {
        MissedWorkoutInfo(
            id: UUID(uuidString: "5F0C1D4E-3B7A-4C55-9E0B-6A1D2C3B4A50")!,
            displayName: "Easy run", scheduledDate: date(8)
        )
    }

    private func outcome(
        _ button: Reply.Button, about workout: MissedWorkoutInfo?,
        isStillMissed: Bool = true, answer: Reply.Answer = .none, tomorrow: Reply.Tomorrow = .free,
        isSignedIn: Bool = true, isSameAccount: Bool = true
    ) -> Reply.Outcome {
        Reply.outcome(
            of: button, on: .init(workout: workout, accountId: "1", accountName: "sam"),
            isStillMissed: isStillMissed, answer: answer, tomorrow: tomorrow,
            isSignedIn: isSignedIn, isSameAccount: isSameAccount
        )
    }

    // MARK: - Buttons

    @Test("Every quick reason has a button, and none opens a setback")
    func buttons() {
        for reason in Reply.quickReasons {
            #expect(Reply.Button(identifier: Reply.Button.identifier(for: reason)) == .reason(reason))
            #expect(reason.setbackKind == nil)
        }
        // iOS shows four, and one opens the app.
        #expect(Reply.quickReasons.count == 3)
        #expect(Reply.Button(identifier: Reply.Button.openIdentifier) == .open)
        #expect(Reply.Button(identifier: UNNotificationDefaultActionIdentifier) == .open)
        #expect(Reply.Button(identifier: Reply.Button.moveToTomorrowIdentifier) == .moveToTomorrow)
        #expect(Reply.Button(identifier: Reply.Button.pickDayIdentifier) == .pickDay)
        #expect(Reply.Button(identifier: Reply.Button.skipIdentifier) == .skip)
    }

    @Test("Dismissing, or a button this build doesn't have, is no answer", arguments: [
        UNNotificationDismissActionIdentifier, Reply.Button.dismissIdentifier, "REASON_sick", "REASON_later", "",
    ])
    func noAnswer(identifier: String) {
        let button = Reply.Button(identifier: identifier)
        #expect(button == .dismiss)
        #expect(outcome(button, about: run) == .nothing)
    }

    // MARK: - What the notification carries

    @Test("The workout and the account come back as they went in")
    func noticeRoundTrip() throws {
        let one = Reply.Notice(workout: run, accountId: "1", accountName: "sam")
        #expect(Reply.Notice(userInfo: one.userInfo) == one)
        // iOS only keeps a property list.
        #expect(PropertyListSerialization.propertyList(one.userInfo, isValidFor: .binary))

        let several = Reply.Notice(workout: nil, accountId: nil, accountName: "sam")
        #expect(Reply.Notice(userInfo: several.userInfo) == several)
        #expect(Reply.Notice(userInfo: [:]).workout == nil)
    }

    @Test("An answer counts for the account the notification was made for")
    func account() {
        func account(_ id: String?, _ name: String) -> AccountChange.Account {
            .init(id: id, username: name, serverURL: "https://loopback.example")
        }
        let notice = Reply.Notice(workout: run, accountId: "1", accountName: "sam")
        #expect(notice.isFor(account("1", "sam")))
        #expect(!notice.isFor(account("2", "robin")))
        #expect(!notice.isFor(account("2", "sam")))
        // The id was read only after the notification was made.
        let early = Reply.Notice(workout: run, accountId: nil, accountName: "sam")
        #expect(early.isFor(account("1", "sam")))
        #expect(!early.isFor(account("2", "robin")))
        // From a build before the notification said whose it was.
        #expect(Reply.Notice(userInfo: [:]).isFor(account("1", "sam")))
    }

    // MARK: - Whether it is still missed

    @Test("A workout done, moved or removed since is no longer missed")
    func stillMissed() {
        func isStillMissed(_ schedule: [MissedWorkoutBadge.Session]?) -> Bool {
            Reply.isStillMissed(run, in: schedule, calendar: calendar)
        }
        func session(_ day: Date?, isDone: Bool = false) -> MissedWorkoutBadge.Session {
            .init(id: run.id, name: run.displayName, date: day, isDone: isDone)
        }
        let other = MissedWorkoutBadge.Session(id: UUID(), name: "Tempo", date: date(8), isDone: false)

        #expect(isStillMissed([other, session(date(8))]))
        #expect(isStillMissed([session(date(8, 18))]))
        #expect(!isStillMissed([session(date(8), isDone: true)]))
        #expect(!isStillMissed([.init(id: run.id, name: run.displayName, date: date(8), isDone: false, isSkipped: true)]))
        // The coach made it optional after the notification went out.
        #expect(!isStillMissed([.init(id: run.id, name: run.displayName, date: date(8), isDone: false, isOptional: true)]))
        #expect(!isStillMissed([session(date(11))]))
        #expect(!isStillMissed([other]))
        #expect(!isStillMissed([]))
        // The schedule can't be read: the notification is believed.
        #expect(isStillMissed(nil))    }

    // MARK: - Outcomes

    @Test("A reason is saved and sent; signed out it waits on the phone")
    func reason() {
        #expect(outcome(.reason(.tired), about: run) == .save(run, .tired, sending: true))
        #expect(outcome(.reason(.tired), about: run, isSignedIn: false) == .save(run, .tired, sending: false))
        #expect(outcome(.reason(.tired), about: run, isStillMissed: false) == .nothing)
        // A second tap, on the watch or after the app was used.
        #expect(outcome(.reason(.tired), about: run, answer: .reasonOnly) == .nothing)
        #expect(outcome(.reason(.tired), about: run, answer: .settled) == .nothing)
        #expect(outcome(.reason(.tired), about: run, isSameAccount: false) == .nothing)
        // One tap can't say which of several it is about.
        #expect(outcome(.reason(.tired), about: nil) == .nothing)
    }

    @Test("Opening asks about the workout, or about all of several")
    func open() {
        #expect(outcome(.open, about: run) == .ask(run, pickingDay: false))
        #expect(outcome(.open, about: run, answer: .reasonOnly) == .ask(run, pickingDay: false))
        #expect(outcome(.open, about: run, answer: .settled) == .nothing)
        #expect(outcome(.open, about: nil, isStillMissed: false) == .askAboutAll)
        #expect(outcome(.open, about: run, isStillMissed: false) == .nothing)
        #expect(outcome(.open, about: run, isSignedIn: false) == .nothing)
        #expect(outcome(.open, about: run, isSameAccount: false) == .nothing)
    }

    @Test("With its reason given, the workout can be moved or skipped, once")
    func decide() {
        #expect(outcome(.moveToTomorrow, about: run, answer: .reasonOnly) == .moveToTomorrow(run))
        #expect(outcome(.skip, about: run, answer: .reasonOnly) == .skip(run))
        #expect(outcome(.pickDay, about: run, answer: .reasonOnly) == .ask(run, pickingDay: true))
        // Skipping and picking a day don't depend on tomorrow.
        #expect(outcome(.skip, about: run, answer: .reasonOnly, tomorrow: .unknown) == .skip(run))

        for button in [Reply.Button.moveToTomorrow, .skip, .pickDay] {
            #expect(outcome(button, about: run, answer: .settled) == .nothing)
            #expect(outcome(button, about: run, answer: .none) == .nothing)
            #expect(outcome(button, about: nil, answer: .reasonOnly) == .nothing)
            #expect(outcome(button, about: run, isStillMissed: false, answer: .reasonOnly) == .nothing)
            #expect(outcome(button, about: run, answer: .reasonOnly, isSignedIn: false) == .nothing)
            #expect(outcome(button, about: run, answer: .reasonOnly, isSameAccount: false) == .nothing)
        }
        // iOS starts the app in the background for these, or opens it.
        #expect(!Reply.Button.moveToTomorrow.opensApp && !Reply.Button.skip.opensApp)
        #expect(Reply.Button.pickDay.opensApp && Reply.Button.open.opensApp)
    }

    @Test("Nothing moves onto a tomorrow that has a workout, or can't be read")
    func tomorrow() {
        func tomorrow(_ sessions: [MissedWorkoutBadge.Session]?) -> Reply.Tomorrow {
            Reply.Tomorrow(in: sessions, for: run, now: date(9, 20), calendar: calendar)
        }
        func session(_ day: Int, isDone: Bool = false, id: UUID = UUID()) -> MissedWorkoutBadge.Session {
            .init(id: id, name: "Tempo", date: date(day), isDone: isDone)
        }
        #expect(tomorrow([session(9), session(11)]) == .free)
        #expect(tomorrow([session(10)]) == .taken(["Tempo"]))
        #expect(tomorrow([session(10, isDone: true), session(10, id: run.id)]) == .free)
        #expect(tomorrow([.init(id: UUID(), name: "Tempo", date: date(10), isDone: false, isSkipped: true)]) == .free)
        #expect(tomorrow(nil) == .unknown)

        for tomorrow in [Reply.Tomorrow.taken(["Tempo"]), .unknown] {
            #expect(outcome(.moveToTomorrow, about: run, answer: .reasonOnly, tomorrow: tomorrow) == .askWhatNext(run))
        }
    }

    @Test("A decision keeps the reason and the note, and comes after it")
    func decision() {
        let given = WorkoutFeedback(quickReason: .busy, for: run)
        given.reasonNote = "Late meeting"
        given.detectedAt = date(9)
        #expect(given.answer == .reasonOnly)

        let moved = WorkoutFeedback(deciding: .move, newDate: date(10), after: given)
        #expect(moved.id != given.id)
        #expect(moved.workoutId == run.id && moved.scheduledDate == run.scheduledDate)
        #expect(moved.reason == .busy && moved.reasonNote == "Late meeting")
        #expect(moved.action == .move && moved.newDate == date(10) && !moved.synced)
        #expect(moved.answer == .settled)

        given.dismissed = true
        #expect(given.answer == .settled)
    }

    @Test("The last check-in of a missed workout holds, and it counts once")
    func lastCheckIn() {
        let given = WorkoutFeedback(quickReason: .busy, for: run)
        given.detectedAt = date(9)
        let skipped = WorkoutFeedback(deciding: .skip, after: given)
        skipped.detectedAt = date(9, 8)
        // The same workout, missed again on the day it was moved to.
        let again = WorkoutFeedback(
            quickReason: .tired, for: MissedWorkoutInfo(id: run.id, displayName: "Easy run", scheduledDate: date(12))
        )
        again.detectedAt = date(13)
        let other = WorkoutFeedback(quickReason: .weather, for: otherRun)

        let all = [again, skipped, given, other]
        #expect(all.latest(for: run.id, scheduledOn: run.scheduledDate)?.id == skipped.id)
        #expect(all.latest(for: UUID(), scheduledOn: run.scheduledDate) == nil)
        #expect(all.lastOfEach().map(\.id) == [again.id, skipped.id, other.id])
    }

    @Test("Only what follows a reason shows with the app open")
    func presentation() {
        #expect(Reply.presentation(of: Reply.whatNextRequestId) == [.banner, .list])
        #expect(Reply.presentation(of: "missed-workout-batch") == [])
    }

    @Test("Giving only a reason never skips or moves the workout")
    func checkIn() {
        let feedback = WorkoutFeedback(quickReason: .weather, for: run)
        #expect(feedback.action == .adjust)
        #expect(feedback.newDate == nil)
        #expect(!feedback.dismissed)
        #expect(!feedback.synced)
        #expect(feedback.payload.reason == "weather")
        #expect(feedback.payload.action == "adjust")
        #expect(feedback.covers(workoutId: run.id, scheduledOn: run.scheduledDate))
    }

    // MARK: - The banner, the icon and the question

    private final class Icon {
        var numbers: [Int] = []
        let defaults = UserDefaults(suiteName: "MissedWorkoutReplyTests-\(UUID().uuidString)")!

        func badge(appIsOpen: Bool) -> AppIconBadge {
            AppIconBadge(defaults: defaults, appIsOpen: { appIsOpen }) { self.numbers.append($0) }
        }
    }

    private var otherRun: MissedWorkoutInfo {
        MissedWorkoutInfo(id: UUID(), displayName: "Tempo", scheduledDate: date(7))
    }

    @Test("With the app started for the tap, only that workout leaves the number")
    func settledWithoutAList() async {
        let icon = Icon()
        let before = icon.badge(appIsOpen: true)
        before.show([run, otherRun])
        await before.settled()

        let detector = MissedWorkoutDetector()
        let badge = icon.badge(appIsOpen: false)
        detector.badge = badge
        detector.settle(run.id)
        // A second tap, and a workout the number never counted.
        detector.settle(run.id)
        detector.settle(UUID())
        await badge.settled()
        #expect(icon.numbers == [2, 1])
    }

    @Test("With the app in memory it leaves the banner and closes its question")
    func settledWithAList() async {
        let icon = Icon()
        let detector = MissedWorkoutDetector()
        let badge = icon.badge(appIsOpen: true)
        detector.badge = badge
        let other = otherRun
        detector.missedWorkouts = [run, other]
        detector.ask(about: [run])
        #expect(detector.asking?.workouts == [run])

        detector.settle(run.id)
        await badge.settled()
        #expect(detector.missedWorkouts == [other])
        #expect(detector.asking == nil)
        #expect(icon.numbers == [2, 1])
    }

    @Test("A question isn't opened over one that is on screen, nor about nothing")
    func oneQuestionAtATime() {
        let detector = MissedWorkoutDetector()
        detector.ask(about: [])
        #expect(detector.asking == nil)
        detector.isCheckingIn = true
        detector.ask(about: [run])
        #expect(detector.asking == nil)
    }
}
