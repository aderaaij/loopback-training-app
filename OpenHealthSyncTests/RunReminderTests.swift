//
//  RunReminderTests.swift
//  OpenHealthSyncTests
//
//  Which reminders of planned sessions are set, when they go and what they
//  open.
//

import Foundation
import Testing
import UserNotifications
@testable import OpenHealthSync

@Suite("Run reminder")
struct RunReminderTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }

    private func run(_ title: String, _ date: Date, length: String? = nil, id: UUID = UUID()) -> RunReminder.Session {
        RunReminder.Session(runId: id, title: title, date: date, length: length)
    }

    private func strength(_ title: String, _ date: Date) -> RunReminder.Session {
        RunReminder.Session(runId: nil, title: title, date: date)
    }

    private func when(_ notice: RunReminder.Notice) -> [Int?] {
        [notice.fires.month, notice.fires.day, notice.fires.hour, notice.fires.minute]
    }

    @Test func offSetsNothing() {
        #expect(RunReminder.off.notices(for: [run("Easy", at(12, 9))], now: at(10), calendar: calendar).isEmpty)
    }

    @Test func theEveningBeforeIsTheDayBefore() throws {
        // Across the end of a month, too.
        let session = run("Easy", at(1, 6, 30, month: 2))
        let notice = try #require(RunReminder.eveningBefore.notices(for: [session], now: at(20), calendar: calendar).first)
        #expect(when(notice) == [1, 31, 20, 0])
        #expect(notice.identifier == "run-reminder-2027-02-01")
    }

    @Test func theMorningIsTheDayItself() throws {
        let notice = try #require(RunReminder.morning.notices(for: [run("Easy", at(12, 18))], now: at(10), calendar: calendar).first)
        #expect(when(notice) == [1, 12, 7, 0])
        #expect(notice.identifier == "run-reminder-2027-01-12")
    }

    @Test func aMomentThatHasPassedIsLeftOut() {
        let sessions = [run("Today", at(12, 18)), run("Tomorrow", at(13, 9)), run("After", at(14, 9))]
        #expect(RunReminder.morning.notices(for: sessions, now: at(12, 7), calendar: calendar).map(\.identifier)
            == ["run-reminder-2027-01-13", "run-reminder-2027-01-14"])
        #expect(RunReminder.eveningBefore.notices(for: sessions, now: at(12, 20, 1), calendar: calendar).map(\.identifier)
            == ["run-reminder-2027-01-14"])
    }

    @Test func aDayGetsOneAndTheRunLeads() throws {
        let id = UUID()
        let sessions = [strength("Upper Body", at(12)), run("Easy Run", at(12, 18), length: "8 km", id: id)]
        let notices = RunReminder.morning.notices(for: sessions, now: at(10), calendar: calendar)
        let notice = try #require(notices.first)
        #expect(notices.count == 1)
        #expect(notice.title.contains("Easy Run"))
        #expect(notice.body == "8 km · Upper Body")
        #expect(notice.link.flatMap(SessionLink.runId(from:)) == id)
    }

    @Test func aStrengthDayOpensNothing() throws {
        let notice = try #require(RunReminder.morning.notices(for: [strength("Legs", at(12))], now: at(10), calendar: calendar).first)
        #expect(notice.title.contains("Legs"))
        #expect(notice.body.isEmpty)
        #expect(notice.link == nil)
    }

    @Test func noMoreThanSevenSoonestFirst() {
        let sessions = (11...25).reversed().map { run("Run \($0)", at($0, 9)) }
        let notices = RunReminder.morning.notices(for: sessions, now: at(10), calendar: calendar)
        #expect(notices.map(\.fires.day) == [11, 12, 13, 14, 15, 16, 17])
    }

    /// The day the clocks go forward, in the night.
    @Test func theHourHoldsWhenTheClocksChange() throws {
        let notice = try #require(RunReminder.morning.notices(for: [run("Long", at(28, 9, month: 3))], now: at(20, month: 3), calendar: calendar).first)
        #expect(when(notice) == [3, 28, 7, 0])
    }

    @Test @MainActor func aSetReminderIsRecognisedAndAChangedOneIsNot() throws {
        let id = UUID()
        func notice(_ choice: RunReminder, _ length: String) throws -> RunReminder.Notice {
            try #require(choice.notices(for: [run("Easy", at(12, 9), length: length, id: id)], now: at(10), calendar: calendar).first)
        }
        let request = RunReminderScheduler.request(for: try notice(.morning, "8 km"))
        #expect(RunReminderScheduler.matches(request, try notice(.morning, "8 km")))
        #expect(!RunReminderScheduler.matches(request, try notice(.morning, "10 km")))
        #expect(!RunReminderScheduler.matches(request, try notice(.eveningBefore, "8 km")))
    }

    /// With the app open, only this one is shown.
    @Test func aReminderShowsWhileTheAppIsOpen() {
        let identifier = RunReminder.identifier(for: at(12), calendar: calendar)
        #expect(RunReminder.presentation(of: identifier) == [.banner, .list, .sound])
        #expect(RunReminder.presentation(of: "plan-finished").isEmpty)
    }

    @Test func anUnknownChoiceIsOff() throws {
        let defaults = try #require(UserDefaults(suiteName: "RunReminderTests"))
        defer { defaults.removePersistentDomain(forName: "RunReminderTests") }
        #expect(RunReminder.stored(in: defaults) == .off)
        defaults.set("noon", forKey: RunReminder.storageKey)
        #expect(RunReminder.stored(in: defaults) == .off)
        defaults.set("morning", forKey: RunReminder.storageKey)
        #expect(RunReminder.stored(in: defaults) == .morning)
    }
}
