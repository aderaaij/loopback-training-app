//
//  RaceCountdownTests.swift
//  OpenHealthSyncTests
//
//  The Race Countdown widget's side of things that needs no phone: where a
//  plan's race date is read from, which race the widget counts down to, what
//  it shows on a given day, when it has to be drawn again, and how the race
//  travels in the snapshot.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The race countdown")
struct RaceCountdownTests {
    private static let lisbon = TimeZone(identifier: "Europe/Lisbon")!

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = lisbon
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }

    /// A moment in December 2026, in Lisbon.
    private static func moment(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private static func race(_ name: String = "Autumn 10K", month: Int = 12, day: Int = 27) -> NextRunSnapshot.Race {
        NextRunSnapshot.Race(name: name, year: 2026, month: month, day: day)
    }

    private func metadata(_ json: String) throws -> TrainingPlanMetadata {
        try JSONDecoder().decode(TrainingPlanMetadata.self, from: Data(json.utf8))
    }

    private func day(_ text: String, name: String? = nil) throws -> PlanRace {
        try #require(PlanRace(isoDate: text, name: name))
    }

    // MARK: - Reading the date

    @Test func readsARaceInAGoalOfTheList() throws {
        let plan = try metadata("""
        {"goals":[{"type":"race","distance":"10k","race_date":"2026-12-27","target_time":"0:55:00"},
                  {"type":"weekly_volume","unit":"km","target":31,"by_week":6}]}
        """)
        #expect(plan.races == [try day("2026-12-27")])
        #expect(plan.goals?.count == 2)
    }

    @Test func readsTheDateWhereTheCoachIsToldToPutIt() throws {
        let plan = try metadata(#"{"goals":{"race_date":"2026-12-27","target":"under 55 min"}}"#)
        #expect(plan.races == [try day("2026-12-27")])
    }

    @Test func readsADateNextToTheGoalsAndEitherSpellingOfTheKey() throws {
        let snake = try metadata(#"{"race_date":"2026-12-27","goals":[]}"#)
        let camel = try metadata(#"{"raceDate":"2026-12-27"}"#)
        #expect(snake.races == [try day("2026-12-27")])
        #expect(camel.races == [try day("2026-12-27")])
    }

    @Test func keepsTheNameTheCoachGave() throws {
        let plan = try metadata(#"{"goals":[{"type":"race","name":" Lisbon Half ","race_date":"2027-03-14"}]}"#)
        #expect(plan.races == [try day("2027-03-14", name: "Lisbon Half")])
        #expect(plan.races.first?.name == "Lisbon Half")
    }

    @Test func severalRacesComeSoonestFirstAndEachOnce() throws {
        let plan = try metadata("""
        {"race_date":"2027-03-14",
         "goals":[{"type":"race","race_date":"2026-12-27"},
                  {"type":"race","race_date":"2027-03-14"},
                  {"type":"race","race_date":"2026-12-27"}]}
        """)
        #expect(plan.races == [try day("2026-12-27"), try day("2027-03-14")])
    }

    @Test func aFullTimestampIsReadByItsFirstTenCharacters() throws {
        // As the server reads it.
        #expect(try day("2026-12-27T08:00:00Z") == day("2026-12-27"))
    }

    @Test func whatIsNotADayIsNotARace() throws {
        for text in ["2026-02-30", "2026-13-01", "2026-1-5", "27/12/2026", "soon", ""] {
            #expect(PlanRace(isoDate: text) == nil, "\(text)")
        }
    }

    @Test func aPlanWithNothingThatReadsAsARaceHasNone() throws {
        let plans = [
            #"{"goals":[{"type":"weekly_volume","target":30}]}"#,
            #"{"goals":[{"type":"weekly_volume","target":30}, "text", 5],"race_date":"soon"}"#,
            #"{"goals":"a race in December"}"#,
            #"{"race_date":20261227}"#,
            #"{}"#,
        ]
        for json in plans {
            #expect(try metadata(json).races.isEmpty, "\(json)")
        }
        // A goal that isn't one doesn't take the others with it.
        let mixed = try metadata(#"{"goals":[{"type":"weekly_volume","target":30}, "text", 5]}"#)
        #expect(mixed.goals?.count == 1)
    }

    // MARK: - Which race

    @Test func theSoonestRaceAheadAmongThePlansIsTheOne() throws {
        let plans: [(name: String, races: [PlanRace])] = [
            (name: "Spring block", races: [try day("2027-04-18")]),
            (name: "Autumn block", races: [try day("2026-12-01"), try day("2026-12-27", name: "Autumn 10K")]),
        ]
        let next = NextRunSnapshot.Race.next(among: plans, at: Self.moment(10), calendar: Self.calendar)
        #expect(next == Self.race("Autumn 10K", day: 27))
    }

    @Test func aRaceWithoutANameGoesByThePlansName() throws {
        let plans: [(name: String, races: [PlanRace])] = [(name: "Road to the autumn 10K", races: [try day("2026-12-27")])]
        let next = NextRunSnapshot.Race.next(among: plans, at: Self.moment(10), calendar: Self.calendar)
        #expect(next?.name == "Road to the autumn 10K")
    }

    @Test func theDayOfTheRaceIsStillTheRaceAndTheDayAfterIsNot() throws {
        let plans: [(name: String, races: [PlanRace])] = [(name: "Plan", races: [try day("2026-12-27")])]
        #expect(NextRunSnapshot.Race.next(among: plans, at: Self.moment(27, 23, 59), calendar: Self.calendar) != nil)
        #expect(NextRunSnapshot.Race.next(among: plans, at: Self.moment(28, 0, 1), calendar: Self.calendar) == nil)
    }

    @Test func noPlansOrNoRacesMeanNoRace() {
        #expect(NextRunSnapshot.Race.next(among: [], at: Self.moment(10), calendar: Self.calendar) == nil)
        let bare: [(name: String, races: [PlanRace])] = [(name: "Plan", races: [])]
        #expect(NextRunSnapshot.Race.next(among: bare, at: Self.moment(10), calendar: Self.calendar) == nil)
    }

    // MARK: - What shows

    @Test func withoutASnapshotNothingIsKnown() {
        #expect(RaceCountdown(nil, at: Self.moment(10), calendar: Self.calendar) == .unknown)
    }

    @Test func aSnapshotWithoutARaceMeansNoRace() {
        let snapshot = NextRunSnapshot(runs: [])
        #expect(RaceCountdown(snapshot, at: Self.moment(10), calendar: Self.calendar) == .noRace)
    }

    @Test func theCountIsInDaysOnTheCalendar() {
        let snapshot = NextRunSnapshot(runs: [], race: Self.race())
        #expect(RaceCountdown(snapshot, at: Self.moment(10), calendar: Self.calendar) == .ahead(Self.race(), days: 17))
        // Late the evening before is one day, not nought.
        #expect(RaceCountdown(snapshot, at: Self.moment(26, 23, 30), calendar: Self.calendar) == .ahead(Self.race(), days: 1))
    }

    @Test func onTheDayItIsRaceDayAndAfterwardsThereIsNoRace() {
        let snapshot = NextRunSnapshot(runs: [], race: Self.race())
        #expect(RaceCountdown(snapshot, at: Self.moment(27, 0, 5), calendar: Self.calendar) == .today(Self.race()))
        #expect(RaceCountdown(snapshot, at: Self.moment(28, 0, 5), calendar: Self.calendar) == .noRace)
    }

    @Test func theCountFollowsTheAthletesZoneNotTheServers() {
        var auckland = Calendar(identifier: .gregorian)
        auckland.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        // Noon on the 26th in Lisbon is already the 27th in Auckland.
        let snapshot = NextRunSnapshot(runs: [], race: Self.race())
        #expect(RaceCountdown(snapshot, at: Self.moment(26, 12), calendar: auckland) == .today(Self.race()))
    }

    // MARK: - When it is drawn again

    @Test func itIsDrawnAgainAtEveryMidnightUpToTheDayAfterTheRace() {
        let now = Self.moment(27)
        let snapshot = NextRunSnapshot(runs: [], race: Self.race(day: 30))
        let moments = RaceCountdown.turningPoints(for: snapshot, from: now, calendar: Self.calendar)
        #expect(moments == [now, Self.moment(28, 0), Self.moment(29, 0), Self.moment(30, 0), Self.moment(31, 0)])
    }

    @Test func aRaceFarOffDoesNotMakeAYearOfEntries() {
        let snapshot = NextRunSnapshot(runs: [], race: NextRunSnapshot.Race(name: "Marathon", year: 2027, month: 10, day: 10))
        let moments = RaceCountdown.turningPoints(for: snapshot, from: Self.moment(10), calendar: Self.calendar)
        #expect(moments.count == 9)
    }

    @Test func withoutARaceOrAfterItThereIsOnlyNow() {
        let now = Self.moment(10)
        #expect(RaceCountdown.turningPoints(for: nil, from: now, calendar: Self.calendar) == [now])
        #expect(RaceCountdown.turningPoints(for: NextRunSnapshot(runs: []), from: now, calendar: Self.calendar) == [now])
        let past = NextRunSnapshot(runs: [], race: Self.race(day: 3))
        #expect(RaceCountdown.turningPoints(for: past, from: now, calendar: Self.calendar) == [now])
    }

    // MARK: - In the snapshot

    @Test func aSnapshotFromAnOlderBuildStillReads() throws {
        let snapshot = try JSONDecoder().decode(NextRunSnapshot.self, from: Data(#"{"runs":[]}"#.utf8))
        #expect(snapshot.race == nil)
    }

    @Test func theRaceSurvivesBeingWrittenAndRead() throws {
        let snapshot = NextRunSnapshot(runs: [], race: Self.race())
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: data).race == Self.race())
        #expect(snapshot.withoutWorkouts.race == Self.race())
    }

    @Test func theRaceStaysUntilThePlansHaveBeenRead() {
        let before = NextRunSnapshot(runs: [], race: Self.race())
        func made(race: NextRunSnapshot.Race?, known: Bool) -> NextRunSnapshot {
            NextRunSnapshot.make(
                sessions: [], listedSessions: [], plannedShoes: [:], shoeNames: nil,
                race: race, raceKnown: known, previous: before
            )
        }
        // Not read yet: what was written stays.
        #expect(made(race: nil, known: false).race == Self.race())
        // Read, and nothing ahead: the race goes.
        #expect(made(race: nil, known: true).race == nil)
        // Read, and another one ahead: it takes over.
        let other = Self.race("Spring half", month: 12, day: 31)
        #expect(made(race: other, known: true).race == other)
    }

    // MARK: - The name and the races on the way

    @Test func theRaceOfGoalsAsAnObjectGivesItsName() throws {
        let plan = try metadata(#"{"goals":{"race":"Zaragoza Marathon","race_date":"2027-04-18"}}"#)
        #expect(plan.races == [try day("2027-04-18", name: "Zaragoza Marathon")])
    }

    @Test func readsTheRacesOnTheWayByTheirDate() throws {
        let plan = try metadata("""
        {"goals":{"race":"Zaragoza Marathon","race_date":"2027-04-18",
                  "tune_up_races":[{"date":"2027-03-14","name":"Zaragoza Half"},
                                   {"date":"2027-02-07","name":"Ebro 25K","approach":"long run"},
                                   {"name":"No day"}, "not an object"]}}
        """)
        #expect(plan.tuneUpRaces == [try day("2027-02-07", name: "Ebro 25K"), try day("2027-03-14", name: "Zaragoza Half")])
        // They are not the race the plan builds to.
        #expect(plan.races == [try day("2027-04-18", name: "Zaragoza Marathon")])
    }

    @Test func aPlanWithoutAListOfRacesOnTheWayHasNone() throws {
        #expect(try metadata(#"{"goals":{"race_date":"2027-04-18"}}"#).tuneUpRaces.isEmpty)
        #expect(try metadata(#"{"goals":[{"type":"race","race_date":"2027-04-18"}]}"#).tuneUpRaces.isEmpty)
        #expect(try metadata(#"{"goals":{"tune_up_races":"soon"}}"#).tuneUpRaces.isEmpty)
    }

    @Test func theRacesAheadComeSoonestFirstAndLeaveOutThoseGone() {
        let plans = [(name: "Plan", races: [
            try! day("2027-03-14", name: "Half"), try! day("2026-12-01", name: "Gone"),
            try! day("2027-02-07", name: "25K"), try! day("2027-02-07", name: "25K"),
        ])]
        let ahead = NextRunSnapshot.Race.ahead(among: plans, at: Self.moment(20), calendar: Self.calendar)
        #expect(ahead.map(\.name) == ["25K", "Half"])
    }

    @Test func theCountListsTheNextTwoRacesOnTheWayWithTheirDays() {
        let snapshot = NextRunSnapshot(runs: [], race: Self.race("Marathon", month: 12, day: 31), tuneUps: [
            Self.race("Gone", month: 12, day: 10), Self.race("A", month: 12, day: 22),
            Self.race("B", month: 12, day: 25), Self.race("C", month: 12, day: 28),
        ])
        let later = RaceCountdown.later(in: snapshot, at: Self.moment(20), calendar: Self.calendar)
        #expect(later.map(\.race.name) == ["A", "B"])
        #expect(later.map(\.days) == [2, 5])
    }

    @Test func aRaceOnTheWayIsListedOnItsOwnDayAndNotAfter() {
        let snapshot = NextRunSnapshot(runs: [], race: Self.race("Marathon", month: 12, day: 31), tuneUps: [
            Self.race("A", month: 12, day: 22),
        ])
        #expect(RaceCountdown.later(in: snapshot, at: Self.moment(22, 20), calendar: Self.calendar).map(\.days) == [0])
        #expect(RaceCountdown.later(in: snapshot, at: Self.moment(23), calendar: Self.calendar).isEmpty)
    }

    @Test func withoutARaceToCountDownToNothingIsListedBesideIt() {
        let tuneUps = [Self.race("A", month: 12, day: 22)]
        let over = NextRunSnapshot(runs: [], race: Self.race(month: 12, day: 19), tuneUps: tuneUps)
        #expect(RaceCountdown.later(in: over, at: Self.moment(20), calendar: Self.calendar).isEmpty)
        #expect(RaceCountdown.later(in: nil, at: Self.moment(20), calendar: Self.calendar).isEmpty)
    }

    @Test func theRacesOnTheWayTravelInTheSnapshotAndStayUntilThePlansAreRead() throws {
        let tuneUps = [Self.race("A", month: 12, day: 22)]
        let snapshot = NextRunSnapshot(runs: [], race: Self.race(), tuneUps: tuneUps)
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: data).tuneUps == tuneUps)
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: Data(#"{"runs":[]}"#.utf8)).tuneUps == nil)

        func made(_ tuneUps: [NextRunSnapshot.Race], known: Bool) -> NextRunSnapshot {
            NextRunSnapshot.make(
                sessions: [], listedSessions: [], plannedShoes: [:], shoeNames: nil,
                race: Self.race(), tuneUps: tuneUps, raceKnown: known, previous: snapshot
            )
        }
        #expect(made([], known: false).tuneUps == tuneUps)
        #expect(made([], known: true).tuneUps == nil)
    }
}
