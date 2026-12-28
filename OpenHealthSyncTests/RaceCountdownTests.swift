//
//  RaceCountdownTests.swift
//  OpenHealthSyncTests
//
//  The Race Countdown widget's side of things that needs no phone: reading
//  the races the server lists on a plan, which race the widget counts down
//  to, what it shows on a given day, when it has to be drawn again, and how
//  the race travels in the snapshot.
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

    /// A plan read with these fields beside the ones every plan has.
    private func plan(_ fields: String = "") throws -> TrainingPlan {
        let json = """
        {"id":"7d8e4c1a-0b2f-4e5d-9a6c-3f1e2d4b5a69","name":"Road to the autumn 10K",
         "activity_type":"running","status":"active","start_date":"2026-11-02"\(fields.isEmpty ? "" : ",")\(fields)}
        """
        return try JSONDecoder().decode(TrainingPlan.self, from: Data(json.utf8))
    }

    private func day(_ text: String, name: String? = nil, main: Bool = true) throws -> PlanRace {
        try #require(PlanRace(isoDate: text, name: name, isMain: main))
    }

    // MARK: - Reading the races

    @Test func readsTheRacesThePlanReadLists() throws {
        let read = try plan("""
        "races":[{"name":"Riverside 10K","date":"2027-01-10","priority":"B"},
                 {"name":"Harbour Half","date":"2027-02-07","priority":"A"},
                 {"name":null,"date":"2027-01-24","priority":"B"}]
        """)
        #expect(read.races == [
            try day("2027-01-10", name: "Riverside 10K", main: false),
            try day("2027-02-07", name: "Harbour Half"),
            try day("2027-01-24", main: false),
        ])
    }

    @Test func aServerThatListsNoRacesMeansNone() throws {
        // Older than 0.1.51, or nothing listed.
        #expect(try plan().races.isEmpty)
        #expect(try plan(#""races":null"#).races.isEmpty)
        #expect(try plan(#""races":[]"#).races.isEmpty)
    }

    @Test func aRaceThatCannotBeReadIsLeftOutAndThePlanStays() throws {
        let read = try plan("""
        "races":[{"name":"No day","date":"soon","priority":"A"}, "text",
                 {"name":"Harbour Half","date":"2027-02-07","priority":"A"}]
        """)
        #expect(read.races == [try day("2027-02-07", name: "Harbour Half")])
        #expect(try plan(#""races":"a race in February""#).races.isEmpty)
    }

    @Test func onlyAnARaceIsTheOneThePlanBuildsTo() throws {
        let read = try plan(#""races":[{"date":"2027-02-07","priority":"B"},{"date":"2027-02-14"}]"#)
        #expect(read.races.map(\.isMain) == [false, false])
    }

    @Test func aBlankNameIsNoName() throws {
        #expect(try day("2027-02-07", name: "  ").name == nil)
        #expect(try day("2027-02-07", name: " Harbour Half ").name == "Harbour Half")
    }

    @Test func aFullTimestampIsReadByItsFirstTenCharacters() throws {
        #expect(try day("2026-12-27T08:00:00Z") == day("2026-12-27"))
    }

    @Test func whatIsNotADayIsNotARace() throws {
        for text in ["2026-02-30", "2026-13-01", "2026-1-5", "27/12/2026", "soon", ""] {
            #expect(PlanRace(isoDate: text) == nil, "\(text)")
        }
    }

    // MARK: - Which race

    @Test func theSoonestARaceAheadAmongThePlansIsTheOne() throws {
        let plans: [NextRunSnapshot.RacePlan] = [
            .init(name: "Spring block", races: [try day("2027-04-18")]),
            .init(name: "Autumn block", races: [
                try day("2026-12-01"), try day("2026-12-20", name: "Riverside 5K", main: false),
                try day("2026-12-27", name: "Autumn 10K"),
            ]),
        ]
        let next = NextRunSnapshot.Race.next(among: plans, at: Self.moment(10), calendar: Self.calendar)
        // Not the sooner B race on the way.
        #expect(next == Self.race("Autumn 10K", day: 27))
    }

    @Test func aRaceWithoutANameGoesByThePlansName() throws {
        let plans: [NextRunSnapshot.RacePlan] = [.init(name: "Road to the autumn 10K", races: [try day("2026-12-27")])]
        let next = NextRunSnapshot.Race.next(among: plans, at: Self.moment(10), calendar: Self.calendar)
        #expect(next?.name == "Road to the autumn 10K")
    }

    @Test func theDayOfTheRaceIsStillTheRaceAndTheDayAfterIsNot() throws {
        let plans: [NextRunSnapshot.RacePlan] = [.init(name: "Plan", races: [try day("2026-12-27")])]
        #expect(NextRunSnapshot.Race.next(among: plans, at: Self.moment(27, 23, 59), calendar: Self.calendar) != nil)
        #expect(NextRunSnapshot.Race.next(among: plans, at: Self.moment(28, 0, 1), calendar: Self.calendar) == nil)
    }

    @Test func noPlansNoRacesOrOnlyRacesOnTheWayMeanNoRace() throws {
        #expect(NextRunSnapshot.Race.next(among: [], at: Self.moment(10), calendar: Self.calendar) == nil)
        let bare: [NextRunSnapshot.RacePlan] = [.init(name: "Plan", races: [])]
        #expect(NextRunSnapshot.Race.next(among: bare, at: Self.moment(10), calendar: Self.calendar) == nil)
        let onlyB: [NextRunSnapshot.RacePlan] = [.init(name: "Plan", races: [try day("2026-12-27", main: false)])]
        #expect(NextRunSnapshot.Race.next(among: onlyB, at: Self.moment(10), calendar: Self.calendar) == nil)
    }

    @Test func theRacesOnTheWayAreTheBRacesStillAheadUpToTheARace() throws {
        let plans: [NextRunSnapshot.RacePlan] = [.init(name: "Plan", races: [
            try day("2026-12-24", name: "Half", main: false), try day("2026-12-01", name: "Gone", main: false),
            try day("2026-12-31", name: "Marathon"),
            try day("2026-12-22", name: "25K", main: false), try day("2026-12-22", name: "25K", main: false),
            try day("2027-01-17", name: "After", main: false),
        ])]
        let race = NextRunSnapshot.Race.next(among: plans, at: Self.moment(20), calendar: Self.calendar)
        let onTheWay = NextRunSnapshot.Race.onTheWay(among: plans, to: race, at: Self.moment(20), calendar: Self.calendar)
        #expect(race?.name == "Marathon")
        #expect(onTheWay.map(\.name) == ["25K", "Half"])
    }

    @Test func withoutARaceToCountDownToThereIsNothingOnTheWay() throws {
        let plans: [NextRunSnapshot.RacePlan] = [.init(name: "Plan", races: [try day("2026-12-22", main: false)])]
        #expect(NextRunSnapshot.Race.onTheWay(among: plans, to: nil, at: Self.moment(20), calendar: Self.calendar).isEmpty)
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

    // MARK: - The races on the way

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

    // MARK: - Picking a race

    private static let spring = NextRunSnapshot.Race(name: "Spring 10K", year: 2027, month: 3, day: 14)

    private static var picking: NextRunSnapshot {
        NextRunSnapshot(
            runs: [], race: race("Marathon", month: 12, day: 31),
            tuneUps: [race("Half", month: 12, day: 24)],
            races: [
                race("Half", month: 12, day: 24), race("Mid 5K", month: 12, day: 28),
                race("Marathon", month: 12, day: 31), spring,
            ]
        )
    }

    @Test func aPickedRaceIsTheOneCountedDownToWithTheRacesBeforeItOnTheWay() {
        let snapshot = Self.picking.counting(
            on: Self.spring.choiceId, at: Self.moment(20), calendar: Self.calendar
        )
        #expect(snapshot.race?.name == "Spring 10K")
        #expect(snapshot.tuneUps?.map(\.name) == ["Half", "Mid 5K", "Marathon"])
        #expect(RaceCountdown.later(in: snapshot, at: Self.moment(20), calendar: Self.calendar).count == RaceCountdown.maxLater)
    }

    @Test func aPickedRaceInTheMiddleLeavesTheLaterOnesOut() {
        let snapshot = Self.picking.counting(
            on: Self.race("Half", month: 12, day: 24).choiceId, at: Self.moment(20), calendar: Self.calendar
        )
        #expect(snapshot.race?.name == "Half")
        #expect(snapshot.tuneUps == nil)
    }

    @Test func withoutAPickOrWithOneThatCannotBeFoundTheNextMainRaceStays() {
        let snapshot = Self.picking
        #expect(snapshot.counting(on: nil, at: Self.moment(20), calendar: Self.calendar) == snapshot)
        #expect(snapshot.counting(on: "next", at: Self.moment(20), calendar: Self.calendar) == snapshot)
        #expect(snapshot.counting(on: "2026-12-1-Gone", at: Self.moment(20), calendar: Self.calendar) == snapshot)
    }

    @Test func aPickedRaceThatHasGoneByGivesWayToTheNextMainRace() {
        let id = Self.race("Half", month: 12, day: 24).choiceId
        let snapshot = Self.picking
        #expect(snapshot.counting(on: id, at: Self.moment(24, 20), calendar: Self.calendar).race?.name == "Half")
        #expect(snapshot.counting(on: id, at: Self.moment(25), calendar: Self.calendar) == snapshot)
    }

    @Test func theRacesToPickFromTravelInTheSnapshotAndStayUntilThePlansAreRead() throws {
        let races = [Self.race("Half", month: 12, day: 24), Self.race("Marathon", month: 12, day: 31)]
        let snapshot = NextRunSnapshot(runs: [], race: races[1], races: races)
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: data).races == races)
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: Data(#"{"runs":[]}"#.utf8)).races == nil)

        func made(_ races: [NextRunSnapshot.Race], known: Bool) -> NextRunSnapshot {
            NextRunSnapshot.make(
                sessions: [], listedSessions: [], plannedShoes: [:], shoeNames: nil,
                race: races.last, races: races, raceKnown: known, previous: snapshot
            )
        }
        #expect(made([], known: false).races == races)
        #expect(made([], known: true).races == nil)
        let many = (1...20).map { Self.race("R\($0)", month: 12, day: min($0 + 10, 31)) }
        #expect(made(many, known: true).races?.count == NextRunSnapshot.raceLimit)
    }

    @Test func everyRaceAheadIsListedSoonestFirstWhateverItsKind() throws {
        let plans: [NextRunSnapshot.RacePlan] = [.init(name: "Plan", races: [
            try day("2026-12-31", name: "Marathon"), try day("2026-12-24", name: "Half", main: false),
            try day("2026-12-01", name: "Gone", main: false),
        ])]
        let all = NextRunSnapshot.Race.allAhead(among: plans, at: Self.moment(20), calendar: Self.calendar)
        #expect(all.map(\.name) == ["Half", "Marathon"])
    }

    // MARK: - What the race aims for, and beside the count

    @Test func readsWhatTheRaceAimsFor() throws {
        let read = try plan("""
        "races":[{"name":"Harbour Half","date":"2027-02-07","priority":"A",
                  "distance":21097.5,"target_time":6900,"target_pace":327.1},
                 {"name":"Riverside 10K","date":"2027-01-10","priority":"B",
                  "distance":null,"target_time":"fast","target_pace":-3}]
        """)
        #expect(read.races.count == 2)
        #expect(read.races.first?.distance == 21097.5)
        #expect(read.races.first?.targetTime == 6900)
        #expect(read.races.first?.targetPace == 327.1)
        // Null, unreadable or nothing at all is no aim, and the race stays.
        #expect(read.races.last?.distance == nil)
        #expect(read.races.last?.targetTime == nil)
        #expect(read.races.last?.targetPace == nil)
    }

    @Test func theRaceCarriesItsGoalAndPaceInTheAthletesUnits() throws {
        let half = try #require(PlanRace(isoDate: "2026-12-27", name: "Harbour Half", targetTime: 6900, targetPace: 327.1))
        let plans = [NextRunSnapshot.RacePlan(name: "Plan", races: [half])]
        let metric = NextRunSnapshot.Race.next(among: plans, at: Self.moment(10), calendar: Self.calendar, units: .metric)
        #expect(metric?.goal == "1:55:00")
        #expect(metric?.pace == "5:27 /km")
        let imperial = NextRunSnapshot.Race.next(among: plans, at: Self.moment(10), calendar: Self.calendar, units: .imperial)
        #expect(imperial?.pace == "8:46 /mi")
        // A race that says nothing of it carries nothing.
        let bare = NextRunSnapshot.Race.next(
            among: [.init(name: "Plan", races: [try day("2026-12-27")])], at: Self.moment(10), calendar: Self.calendar
        )
        #expect(bare?.goal == nil)
        #expect(bare?.pace == nil)
    }

    @Test func theRaceCarriesItsPlansWeeks() throws {
        let read = try plan(#""end_date":"2027-01-17","races":[{"name":"Harbour Half","date":"2027-01-17","priority":"A"}]"#)
        let racing = NextRunSnapshot.RacePlan(read, calendar: Self.calendar)
        let weeks = NextRunSnapshot.PlanWeeks(year: 2026, month: 11, day: 2, count: 11)
        #expect(racing.weeks == weeks)
        #expect(NextRunSnapshot.Race.next(among: [racing], at: Self.moment(10), calendar: Self.calendar)?.plan == weeks)
        // A plan without an end date has weeks without a count.
        #expect(NextRunSnapshot.RacePlan(try plan(), calendar: Self.calendar).weeks?.count == nil)
    }

    @Test func thePlansWeekCountsSevenDaysFromItsStart() throws {
        let weeks = NextRunSnapshot.PlanWeeks(year: 2026, month: 12, day: 14, count: 5)
        #expect(weeks.week(at: Self.moment(13, 23, 59), calendar: Self.calendar) == nil)
        #expect(weeks.week(at: Self.moment(14, 0, 5), calendar: Self.calendar) == 1)
        #expect(weeks.week(at: Self.moment(20, 23, 59), calendar: Self.calendar) == 1)
        #expect(weeks.week(at: Self.moment(21, 0, 5), calendar: Self.calendar) == 2)
        // Past its last week a plan stays in its last; without an end it goes on.
        let february = try #require(Self.calendar.date(from: DateComponents(year: 2027, month: 2, day: 1, hour: 9)))
        #expect(weeks.week(at: february, calendar: Self.calendar) == 5)
        let open = NextRunSnapshot.PlanWeeks(year: 2026, month: 12, day: 14, count: nil)
        #expect(open.week(at: february, calendar: Self.calendar) == 8)
    }

    @Test func theGoalCardHasTheWeekOnlyOnceThePlanHasBegun() {
        var race = Self.race()
        race.plan = NextRunSnapshot.PlanWeeks(year: 2026, month: 12, day: 14, count: 5)
        #expect(RaceGoalCard(race: race, at: Self.moment(10), calendar: Self.calendar).isEmpty)
        let card = RaceGoalCard(race: race, at: Self.moment(21), calendar: Self.calendar)
        #expect(card.week != nil)
        #expect(card.goal == nil)
        #expect(card.pace == nil)
    }

    @Test func automaticShowsTheRacesOnTheWayAndOtherwiseTheGoal() {
        let later = [RaceCountdownLater(race: Self.race("Riverside 5K", day: 20), days: 3)]
        let card = RaceGoalCard(goal: "1:55:00", pace: nil, week: nil)
        let empty = RaceGoalCard(goal: nil, pace: nil, week: nil)
        #expect(RaceCountdownBeside.pick(.automatic, later: later, card: card) == .racesOnTheWay(later))
        #expect(RaceCountdownBeside.pick(.automatic, later: [], card: card) == .goal(card))
        #expect(RaceCountdownBeside.pick(.automatic, later: [], card: empty) == .nothing)
        #expect(RaceCountdownBeside.pick(.automatic, later: [], card: nil) == .nothing)
    }

    @Test func aChoiceShowsWhatWasChosenOrNothing() {
        let later = [RaceCountdownLater(race: Self.race("Riverside 5K", day: 20), days: 3)]
        let card = RaceGoalCard(goal: nil, pace: "5:27 /km", week: nil)
        let empty = RaceGoalCard(goal: nil, pace: nil, week: nil)
        #expect(RaceCountdownBeside.pick(.racesOnTheWay, later: later, card: card) == .racesOnTheWay(later))
        #expect(RaceCountdownBeside.pick(.racesOnTheWay, later: [], card: card) == .nothing)
        #expect(RaceCountdownBeside.pick(.raceGoal, later: later, card: card) == .goal(card))
        #expect(RaceCountdownBeside.pick(.raceGoal, later: later, card: empty) == .nothing)
    }

    @Test func besideTheCountFollowsTheSnapshotDayByDay() {
        var race = Self.race()
        race.goal = "50:00"
        let snapshot = NextRunSnapshot(runs: [], race: race)
        let goal = RaceGoalCard(goal: "50:00", pace: nil, week: nil)
        #expect(RaceCountdownBeside(.automatic, snapshot: snapshot, at: Self.moment(10), calendar: Self.calendar) == .goal(goal))
        #expect(RaceCountdownBeside(.automatic, snapshot: snapshot, at: Self.moment(27), calendar: Self.calendar) == .goal(goal))
        // After the race there is no race, and nothing beside it.
        #expect(RaceCountdownBeside(.automatic, snapshot: snapshot, at: Self.moment(28), calendar: Self.calendar) == .nothing)
        #expect(RaceCountdownBeside(.raceGoal, snapshot: nil, at: Self.moment(10), calendar: Self.calendar) == .nothing)
    }

    @Test func aRaceFromAnOlderBuildStillReads() throws {
        let json = #"{"name":"Harbour Half","year":2027,"month":2,"day":7}"#
        let race = try JSONDecoder().decode(NextRunSnapshot.Race.self, from: Data(json.utf8))
        #expect(race == NextRunSnapshot.Race(name: "Harbour Half", year: 2027, month: 2, day: 7))
        #expect(race.goal == nil)
        #expect(race.pace == nil)
        #expect(race.plan == nil)
    }
}
