//
//  NextRunSnapshotTests.swift
//  OpenHealthSyncTests
//
//  The Next Run widget's side of things that needs no phone: which run it
//  shows at a given moment, when it has to be drawn again, how it words a
//  day, how the app puts the snapshot together, and the link a tap opens.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The Next Run widget's snapshot")
struct NextRunSnapshotTests {
    private static let lisbon = TimeZone(identifier: "Europe/Lisbon")!
    private static let british = Locale(identifier: "en_GB")

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = lisbon
        calendar.locale = british
        return calendar
    }

    /// A moment in March 2026, in Lisbon. The 10th is a Tuesday.
    private static func moment(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private static func run(
        _ title: String, day: Int, hour: Int? = nil, minute: Int? = nil,
        length: String? = nil, shoe: String? = nil, id: UUID = UUID()
    ) -> NextRunSnapshot.Run {
        NextRunSnapshot.Run(
            id: id, title: title,
            date: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute),
            length: length, shoe: shoe
        )
    }

    // MARK: - Which run shows

    @Test func withoutASnapshotNothingIsKnown() {
        #expect(NextRunContent(nil, at: Self.moment(10), calendar: Self.calendar) == .unknown)
    }

    @Test func anEmptySnapshotMeansNothingIsPlanned() {
        let snapshot = NextRunSnapshot(runs: [])
        #expect(NextRunContent(snapshot, at: Self.moment(10), calendar: Self.calendar) == .nothingPlanned)
    }

    @Test func theSoonestRunShowsWithTheOnesAfterIt() {
        let tempo = Self.run("Tempo", day: 11)
        let long = Self.run("Long run", day: 15)
        let easy = Self.run("Easy run", day: 17)
        let content = NextRunContent(
            NextRunSnapshot(runs: [tempo, long, easy]), at: Self.moment(10), calendar: Self.calendar
        )
        #expect(content == .run(tempo, then: [long, easy]))
    }

    @Test func aRunStaysTheNextOneForTheWholeOfItsDay() {
        let morning = Self.run("Tempo", day: 10, hour: 7, minute: 30)
        let later = Self.run("Long run", day: 15)
        let content = NextRunContent(
            NextRunSnapshot(runs: [morning, later]), at: Self.moment(10, 23, 59), calendar: Self.calendar
        )
        #expect(content == .run(morning, then: [later]))
    }

    @Test func aDayThatHasGoneByMakesWayForTheNextRun() {
        let tempo = Self.run("Tempo", day: 10)
        let long = Self.run("Long run", day: 15)
        let content = NextRunContent(
            NextRunSnapshot(runs: [tempo, long]), at: Self.moment(11, 0, 0), calendar: Self.calendar
        )
        #expect(content == .run(long, then: []))
    }

    @Test func onceEveryRunIsBehindUsNothingIsKnown() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 10), Self.run("Long run", day: 15)])
        #expect(NextRunContent(snapshot, at: Self.moment(16), calendar: Self.calendar) == .unknown)
    }

    @Test func aRunKeepsItsDayInAnotherTimeZone() {
        // Written in Lisbon for the 15th, read in Auckland: still the 15th
        // there, although the two places share only part of that day.
        var auckland = Calendar(identifier: .gregorian)
        auckland.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        let long = Self.run("Long run", day: 15)
        let morningThere = auckland.date(from: DateComponents(year: 2026, month: 3, day: 15, hour: 8))!
        let content = NextRunContent(NextRunSnapshot(runs: [long]), at: morningThere, calendar: auckland)
        #expect(content == .run(long, then: []))
    }

    // MARK: - When to draw again

    @Test func itIsDrawnAgainAtEveryMidnightUntilTheLastRunHasPassed() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 10), Self.run("Long run", day: 12)])
        let now = Self.moment(10, 9)
        let moments = NextRunContent.turningPoints(for: snapshot, from: now, calendar: Self.calendar)
        #expect(moments == [now, Self.moment(11, 0), Self.moment(12, 0), Self.moment(13, 0)])
    }

    @Test func withNothingAheadItIsDrawnOnce() {
        let now = Self.moment(16)
        let past = NextRunSnapshot(runs: [Self.run("Tempo", day: 10)])
        #expect(NextRunContent.turningPoints(for: past, from: now, calendar: Self.calendar) == [now])
        #expect(NextRunContent.turningPoints(for: nil, from: now, calendar: Self.calendar) == [now])
        #expect(NextRunContent.turningPoints(for: NextRunSnapshot(runs: []), from: now, calendar: Self.calendar) == [now])
    }

    @Test func aRunFarAwayDoesNotMakeAYearOfEntries() {
        let far = NextRunSnapshot.Run(
            id: UUID(), title: "Race", date: DateComponents(year: 2027, month: 3, day: 10)
        )
        let moments = NextRunContent.turningPoints(
            for: NextRunSnapshot(runs: [far]), from: Self.moment(10), calendar: Self.calendar
        )
        #expect(moments.count <= NextRunSnapshot.limit * 4 + 1)
    }

    // MARK: - Wording

    @Test func todayAndTomorrowAreSaidInWords() {
        let now = Self.moment(10)
        let today = NextRunWording.day(
            of: Self.run("Tempo", day: 10), now: now, calendar: Self.calendar, locale: Self.british
        )
        let tomorrow = NextRunWording.day(
            of: Self.run("Tempo", day: 11), now: now, calendar: Self.calendar, locale: Self.british
        )
        #expect(today == DayWording.standalone(String(localized: "today")))
        #expect(tomorrow == DayWording.standalone(String(localized: "tomorrow")))
    }

    @Test func aDayWithinAWeekIsItsWeekday() {
        let day = NextRunWording.day(
            of: Self.run("Long run", day: 15), now: Self.moment(10), calendar: Self.calendar, locale: Self.british
        )
        #expect(day == "Sunday")
    }

    @Test func aDayFurtherOffCarriesItsDate() {
        let day = NextRunWording.day(
            of: Self.run("Easy run", day: 17), now: Self.moment(10), calendar: Self.calendar, locale: Self.british
        )
        #expect(day == "Tue 17 Mar")
    }

    @Test func theShortDayFitsANarrowColumn() {
        let now = Self.moment(10)
        let near = NextRunWording.shortDay(
            of: Self.run("Long run", day: 15), now: now, calendar: Self.calendar, locale: Self.british
        )
        let far = NextRunWording.shortDay(
            of: Self.run("Easy run", day: 17), now: now, calendar: Self.calendar, locale: Self.british
        )
        let tomorrow = NextRunWording.shortDay(
            of: Self.run("Tempo", day: 11), now: now, calendar: Self.calendar, locale: Self.british
        )
        #expect(near == "Sun")
        #expect(far == "17 Mar")
        #expect(tomorrow == DayWording.standalone(String(localized: "tomorrow")))
    }

    @Test func aTimeOfDayIsWrittenWhenTheRunHasOne() {
        let timed = Self.run("Tempo", day: 11, hour: 7, minute: 30)
        #expect(NextRunWording.time(of: timed, calendar: Self.calendar, locale: Self.british) == "07:30")
        let when = NextRunWording.when(of: timed, now: Self.moment(10), calendar: Self.calendar, locale: Self.british)
        #expect(when == "\(DayWording.standalone(String(localized: "tomorrow"))) · 07:30")
    }

    @Test func midnightIsHowNoTimeArrives() {
        let allDay = Self.run("Tempo", day: 11, hour: 0, minute: 0)
        #expect(allDay.hour == nil)
        #expect(NextRunWording.time(of: allDay, calendar: Self.calendar, locale: Self.british) == nil)
    }

    // MARK: - Putting the snapshot together

    private static func session(_ title: String, day: Int, id: UUID = UUID()) -> NextRunSnapshot.Session {
        NextRunSnapshot.Session(
            id: id, title: title, date: DateComponents(year: 2026, month: 3, day: day), length: "8 km"
        )
    }

    @Test func aPlannedPairIsNamed() {
        let id = UUID(), pair = UUID()
        let snapshot = NextRunSnapshot.make(
            sessions: [Self.session("Easy run", day: 11, id: id)],
            listedSessions: [id], plannedShoes: [id: pair],
            shoeNames: [pair: "Daily trainer"], previous: nil
        )
        #expect(snapshot.runs.map(\.shoe) == ["Daily trainer"])
        #expect(snapshot.runs.first?.length == "8 km")
    }

    @Test func aRunWithoutAPlannedPairHasNone() {
        let id = UUID()
        let before = NextRunSnapshot(runs: [Self.run("Easy run", day: 11, shoe: "Daily trainer", id: id)])
        let snapshot = NextRunSnapshot.make(
            sessions: [Self.session("Easy run", day: 11, id: id)],
            listedSessions: [id], plannedShoes: [:],
            shoeNames: [:], previous: before
        )
        #expect(snapshot.runs.map(\.shoe) == [nil])
    }

    @Test func thePairStaysWhileItCannotBeToldYet() {
        let id = UUID(), pair = UUID()
        let before = NextRunSnapshot(runs: [Self.run("Easy run", day: 11, shoe: "Daily trainer", id: id)])
        // The agenda hasn't been loaded: the session isn't listed.
        let unlisted = NextRunSnapshot.make(
            sessions: [Self.session("Easy run", day: 11, id: id)],
            listedSessions: [], plannedShoes: [:],
            shoeNames: [pair: "Daily trainer"], previous: before
        )
        // The pairs haven't been loaded: there are no names to go by.
        let unnamed = NextRunSnapshot.make(
            sessions: [Self.session("Easy run", day: 11, id: id)],
            listedSessions: [id], plannedShoes: [id: pair],
            shoeNames: nil, previous: before
        )
        #expect(unlisted.runs.map(\.shoe) == ["Daily trainer"])
        #expect(unnamed.runs.map(\.shoe) == ["Daily trainer"])
    }

    @Test func aPairThatIsGoneIsNotNamed() {
        let id = UUID()
        let before = NextRunSnapshot(runs: [Self.run("Easy run", day: 11, shoe: "Old pair", id: id)])
        let snapshot = NextRunSnapshot.make(
            sessions: [Self.session("Easy run", day: 11, id: id)],
            listedSessions: [id], plannedShoes: [id: UUID()],
            shoeNames: [:], previous: before
        )
        #expect(snapshot.runs.map(\.shoe) == [nil])
    }

    @Test func aSessionTheScheduleHoldsTwiceShowsOnce() {
        let id = UUID()
        let snapshot = NextRunSnapshot.make(
            sessions: [Self.session("Easy run", day: 11, id: id), Self.session("Easy run", day: 11, id: id)],
            listedSessions: [], plannedShoes: [:], shoeNames: nil, previous: nil
        )
        #expect(snapshot.runs.count == 1)
    }

    @Test func noMoreRunsAreWrittenThanTheLimit() {
        let sessions = (1...20).map { Self.session("Run \($0)", day: $0) }
        let snapshot = NextRunSnapshot.make(
            sessions: sessions, listedSessions: [], plannedShoes: [:], shoeNames: nil, previous: nil
        )
        #expect(snapshot.runs.count == NextRunSnapshot.limit)
        #expect(snapshot.runs.first?.title == "Run 1")
    }

    @Test func theSnapshotSurvivesBeingWrittenAndRead() throws {
        let snapshot = NextRunSnapshot(runs: [
            Self.run("Tempo", day: 11, hour: 7, minute: 30, length: "45 min", shoe: "Race pair"),
            Self.run("Long run", day: 15, length: "18 km"),
        ])
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: data) == snapshot)
    }

    // MARK: - The agenda's planned pair

    @Test func theAgendaSaysWhichPairIsPlanned() throws {
        let json = """
        {"date": "2026-03-11", "kind": "run", "title": "Easy run", "activityType": "running",
         "status": "synced", "planId": null, "planName": null, "routineId": null,
         "queueId": "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11",
         "plannedShoeId": "5E0C8A0E-7B1C-4E55-8F0E-2A6B1D3C4E21",
         "completed": false, "conflict": false}
        """
        let entry = try JSONDecoder().decode(CalendarEntry.self, from: Data(json.utf8))
        #expect(entry.plannedShoeId == UUID(uuidString: "5E0C8A0E-7B1C-4E55-8F0E-2A6B1D3C4E21"))
    }

    @Test func anAgendaWithoutPlannedPairsStillReads() throws {
        let json = """
        {"date": "2026-03-11", "kind": "run", "title": "Easy run", "activityType": "running",
         "status": "synced", "planId": null, "planName": null, "routineId": null,
         "queueId": "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11", "completed": false, "conflict": false}
        """
        let entry = try JSONDecoder().decode(CalendarEntry.self, from: Data(json.utf8))
        #expect(entry.plannedShoeId == nil)
    }

    // MARK: - The link a tap opens

    @Test func aLinkNamesItsRun() throws {
        let id = try #require(UUID(uuidString: "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11"))
        let url = try #require(SessionLink.url(forRun: id))
        #expect(url.absoluteString == "loopbacktraining://open?item=run-0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11")
        #expect(SessionLink.runId(from: url) == id)
    }

    @Test(arguments: [
        "loopbacktraining://open?item=strength-2026-03-11-Lower%20body",
        "loopbacktraining://open?item=run-not-an-id",
        "loopbacktraining://open",
        "loopbacktraining://elsewhere?item=run-0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11",
        "https://loopback.ardenlab.dev/connect/#server=x&user=y&code=z",
    ])
    func otherLinksNameNoRun(_ link: String) throws {
        let url = try #require(URL(string: link))
        #expect(SessionLink.runId(from: url) == nil)
    }
}
