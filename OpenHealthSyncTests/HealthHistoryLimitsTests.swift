//
//  HealthHistoryLimitsTests.swift
//  OpenHealthSyncTests
//
//  What follows from an athlete sharing only the recent part of Apple Health:
//  the days that go, what is said about it, and what is sent once more is
//  shared (Models/HealthHistoryLimits.swift).
//

import Foundation
import HealthKit
import Testing
@testable import OpenHealthSync

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func date(_ text: String) -> Date {
    try! Date(text, strategy: .iso8601)
}

@Suite("Days cut by a limit on Health history")
struct HealthHistoryLimitDaysTests {
    private func firstDay(_ limit: String, _ zone: String) -> Date {
        HealthHistoryLimits.firstWholeDay(from: date(limit), calendar: calendar(zone))
    }

    private func firstNight(_ limit: String, _ zone: String) -> Date {
        HealthHistoryLimits.firstWholeNight(from: date(limit), calendar: calendar(zone))
    }

    @Test("The day the limit falls in is left out")
    func midday() {
        #expect(firstDay("2027-03-09T10:32:03Z", "Europe/Lisbon") == date("2027-03-10T00:00:00Z"))
        #expect(firstDay("2027-03-09T23:59:59Z", "Europe/Lisbon") == date("2027-03-10T00:00:00Z"))
    }

    @Test("A limit exactly at midnight cuts nothing, one a second later does")
    func midnight() {
        #expect(firstDay("2027-03-09T00:00:00Z", "Europe/Lisbon") == date("2027-03-09T00:00:00Z"))
        #expect(firstDay("2027-03-09T00:00:01Z", "Europe/Lisbon") == date("2027-03-10T00:00:00Z"))
    }

    @Test("The same moment cuts another day in another time zone")
    func timeZoneChange() {
        // 23:30 in Lisbon on the 9th, 08:30 in Tokyo on the 10th.
        let limit = "2027-03-09T23:30:00Z"
        #expect(firstDay(limit, "Europe/Lisbon") == date("2027-03-10T00:00:00Z"))
        #expect(firstDay(limit, "Asia/Tokyo") == date("2027-03-10T15:00:00Z"))
        // Midnight in Lisbon is the middle of the day in New York.
        #expect(firstDay("2027-03-10T00:00:00Z", "America/New_York") == date("2027-03-10T05:00:00Z"))
    }

    @Test("Days of 23 and 25 hours")
    func daylightSaving() {
        // Amsterdam: forward on 28 March 2027, back on 31 October 2027.
        #expect(firstDay("2027-03-28T10:00:00Z", "Europe/Amsterdam") == date("2027-03-28T22:00:00Z"))
        #expect(firstDay("2027-10-31T10:00:00Z", "Europe/Amsterdam") == date("2027-10-31T23:00:00Z"))
        // The second 02:30 of that night.
        #expect(firstDay("2027-10-31T01:30:00Z", "Europe/Amsterdam") == date("2027-10-31T23:00:00Z"))
    }

    @Test("A day that begins at 01:00")
    func noMidnight() {
        // The Azores go from 00:00 to 01:00 on 28 March 2027.
        #expect(firstDay("2027-03-27T12:00:00Z", "Atlantic/Azores") == date("2027-03-28T01:00:00Z"))
        #expect(firstDay("2027-03-28T01:00:00Z", "Atlantic/Azores") == date("2027-03-28T01:00:00Z"))
    }

    @Test("A night counts from noon to noon")
    func nights() {
        // The night under way at the limit goes, the next one is whole.
        #expect(firstNight("2027-03-09T02:00:00Z", "Europe/Lisbon") == date("2027-03-09T12:00:00Z"))
        #expect(firstNight("2027-03-09T12:00:00Z", "Europe/Lisbon") == date("2027-03-09T12:00:00Z"))
        #expect(firstNight("2027-03-09T12:00:01Z", "Europe/Lisbon") == date("2027-03-10T12:00:00Z"))
        // Noon follows the clock when it goes forward in between.
        #expect(firstNight("2027-03-27T13:00:00Z", "Europe/Amsterdam") == date("2027-03-28T10:00:00Z"))
    }

    @Test("Each kind of data begins at its own limit, and no earlier than asked")
    func perType() {
        let limits = HealthHistoryLimits(earliest: ["steps": date("2027-03-09T10:00:00Z")])
        let lisbon = calendar("Europe/Lisbon")
        let longAgo = date("2026-03-01T00:00:00Z"), recent = date("2027-04-01T00:00:00Z")
        #expect(limits.firstDay(of: "steps", from: longAgo, calendar: lisbon) == date("2027-03-10T00:00:00Z"))
        #expect(limits.firstDay(of: "steps", from: recent, calendar: lisbon) == recent)
        #expect(limits.firstDay(of: "weight", from: longAgo, calendar: lisbon) == longAgo)
    }
}

@Suite("What is said about limited Health history")
struct HealthHistoryNoticeTests {
    private let early = date("2027-03-09T10:00:00Z")
    private let later = date("2027-03-20T10:00:00Z")
    private let lisbon = calendar("Europe/Lisbon")

    @Test("Nothing without a limit")
    func none() {
        #expect(HealthHistoryLimits().notice(for: ["a"], calendar: lisbon) == nil)
        #expect(HealthHistoryLimits(earliest: ["b": early]).notice(for: ["a"], calendar: lisbon) == nil)
    }

    @Test("All of it only when every kind begins on the same day")
    func all() {
        let sameDay = HealthHistoryLimits(earliest: ["a": early, "b": early + 60])
        #expect(sameDay.notice(for: ["a", "b"], calendar: lisbon) == .init(from: early + 60, isAll: true))
        #expect(sameDay.notice(for: ["a", "b", "c"], calendar: lisbon)?.isAll == false)

        let twoDays = HealthHistoryLimits(earliest: ["a": early, "b": later])
        #expect(twoDays.notice(for: ["a", "b"], calendar: lisbon) == .init(from: later, isAll: false))
    }
}

@Suite("Health history shared later")
struct HealthHistorySentTests {
    private let yearAgo = date("2026-04-08T00:00:00Z")
    private let limit = date("2027-03-09T10:00:00Z")
    private let later = date("2027-05-01T10:00:00Z")
    private let lisbon = calendar("Europe/Lisbon")

    private func sent(_ limits: [String: Date]) -> HealthHistorySent {
        var sent = HealthHistorySent()
        sent.note(HealthHistoryLimits(earliest: limits))
        return sent
    }

    private func toLookInto(_ sent: HealthHistorySent, now: [String: Date], from start: Date? = nil) -> [String: DateInterval] {
        sent.toLookInto(["a", "b"], now: HealthHistoryLimits(earliest: now), from: start ?? yearAgo, calendar: lisbon)
    }

    @Test("Without a limit there is never anything to look into")
    func neverLimited() {
        #expect(toLookInto(sent([:]), now: [:]).isEmpty)
        #expect(toLookInto(sent([:]), now: ["a": limit]).isEmpty)
    }

    @Test("The same limit, or a later one, brings nothing older")
    func unchanged() {
        #expect(toLookInto(sent(["a": limit]), now: ["a": limit]).isEmpty)
        #expect(toLookInto(sent(["a": limit]), now: ["a": later]).isEmpty)
    }

    @Test("A limit that is gone or moved back is worth a look, up to the first day that was sent")
    func widened() {
        let end = date("2027-03-10T00:00:00Z")
        #expect(toLookInto(sent(["a": limit, "b": limit]), now: ["b": limit]) == ["a": DateInterval(start: yearAgo, end: end)])
        let before = date("2027-01-01T10:00:00Z")
        #expect(toLookInto(sent(["a": limit]), now: ["a": before]) == ["a": DateInterval(start: before, end: end)])
    }

    @Test("Nothing to look into once the limit is older than what is sent at all")
    func outOfRange() {
        #expect(toLookInto(sent(["a": limit]), now: [:], from: later).isEmpty)
    }

    @Test("Sharing nothing looks like sharing everything, and stays noted until a sample turns up")
    func switchedOff() {
        var sent = sent(["a": limit])
        sent.sent(["a"], now: HealthHistoryLimits(), readable: [])
        #expect(!toLookInto(sent, now: [:]).isEmpty)
        sent.sent(["a"], now: HealthHistoryLimits(), readable: ["a"])
        #expect(toLookInto(sent, now: [:]).isEmpty)
    }

    @Test("Off, on again with a later limit, and then in full: what was never sent still goes")
    func theLongWayRound() {
        var sent = sent(["a": limit])
        sent.note(HealthHistoryLimits(earliest: ["a": later]))
        #expect(sent.back["a"] == limit)
        sent.sent(["a"], now: HealthHistoryLimits(earliest: ["a": later]), readable: [])
        #expect(sent.back["a"] == limit)
        #expect(toLookInto(sent, now: [:])["a"]?.end == date("2027-03-10T00:00:00Z"))
    }

    @Test("Only what was sent is settled")
    func perType() {
        var sent = sent(["a": limit, "b": limit])
        sent.sent(["a"], now: HealthHistoryLimits(), readable: ["a", "b"])
        #expect(sent.back == ["b": limit])
    }

    private func toSendAgain(_ sent: HealthHistorySent, now: [String: Date], readable: Set<String>) -> Range<Date>? {
        sent.toSendAgain(
            workouts: "workout", expected: ["heart", "route"], now: HealthHistoryLimits(earliest: now), readable: readable
        )
    }

    @Test("Everything shared in full: the workouts from before the limit go again")
    func againInFull() {
        let sent = sent(["workout": limit, "heart": limit, "route": limit, "effort": limit])
        // No effort was ever rated, so nothing older of it turns up.
        #expect(toSendAgain(sent, now: [:], readable: ["workout", "heart", "route"]) == .distantPast..<limit)
        #expect(toSendAgain(sent, now: [:], readable: []) == nil)
    }

    @Test("Workouts already on the server don't go again without what is still held back")
    func neverWithLess() {
        let sent = sent(["workout": limit, "heart": limit, "route": limit])
        // Only the workouts themselves were shared from further back.
        #expect(toSendAgain(sent, now: ["heart": limit, "route": limit], readable: ["workout"]) == nil)
        // The routes as well, and not the heart rate.
        #expect(toSendAgain(sent, now: ["heart": limit], readable: ["workout", "route"]) == nil)
        // The heart rate switched off, which looks like no limit.
        #expect(toSendAgain(sent, now: [:], readable: ["workout", "route"]) == nil)
    }

    @Test("With a limit further back, or a later one, only the workouts after it go again")
    func againInPart() {
        let before = date("2027-01-01T10:00:00Z")
        let sent = sent(["heart": later, "route": limit])
        #expect(toSendAgain(sent, now: ["heart": before, "route": before], readable: ["heart", "route"]) == before..<later)
        #expect(toSendAgain(sent, now: ["route": limit], readable: ["heart"]) == limit..<later)
    }

    @Test("Kept between launches, and forgotten with the account")
    func kept() {
        let defaults = UserDefaults(suiteName: "HealthHistorySentTests-\(UUID().uuidString)")!
        let key = "healthHistorySent"
        #expect(SyncPositions.keys.contains(key))
        #expect(SyncPositions.keys.contains("workoutHistorySent"))

        sent([:]).save(key: key, in: defaults)
        #expect(defaults.object(forKey: key) == nil)
        sent(["a": limit]).save(key: key, in: defaults)
        #expect(HealthHistorySent(key: key, in: defaults) == sent(["a": limit]))
    }

    @Test("Only domains that are on are asked about, and only what has samples")
    func domains() {
        #expect(DataDomains.activity.sampleTypes.contains(HKQuantityType(.stepCount)))
        #expect(!DataDomains.activity.sampleTypes.contains(HKCategoryType(.sleepAnalysis)))
        let training = DataDomains.training
        #expect(training.sampleTypes.count == training.healthKitReadTypes.count - 1)
    }
}
