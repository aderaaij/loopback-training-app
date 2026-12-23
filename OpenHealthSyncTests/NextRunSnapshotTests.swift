//
//  NextRunSnapshotTests.swift
//  OpenHealthSyncTests
//
//  The Next Run widget's side of things that needs no phone: which run it
//  shows at a given moment, when it has to be drawn again, how it words a
//  day, when it matters most, the week ahead that the watch's complication
//  draws, how the app puts the snapshot together, a run's steps and the
//  session itself for the watch app, and the link a tap opens.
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
        length: String? = nil, figure: NextRunSnapshot.Figure? = nil,
        shoe: String? = nil, id: UUID = UUID()
    ) -> NextRunSnapshot.Run {
        NextRunSnapshot.Run(
            id: id, title: title,
            date: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute),
            length: length, figure: figure, shoe: shoe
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
        #expect(content == .next(.run(tempo), then: [.run(long), .run(easy)]))
    }

    @Test func aRunStaysTheNextOneForTheWholeOfItsDay() {
        let morning = Self.run("Tempo", day: 10, hour: 7, minute: 30)
        let later = Self.run("Long run", day: 15)
        let content = NextRunContent(
            NextRunSnapshot(runs: [morning, later]), at: Self.moment(10, 23, 59), calendar: Self.calendar
        )
        #expect(content == .next(.run(morning), then: [.run(later)]))
    }

    @Test func aDayThatHasGoneByMakesWayForTheNextRun() {
        let tempo = Self.run("Tempo", day: 10)
        let long = Self.run("Long run", day: 15)
        let content = NextRunContent(
            NextRunSnapshot(runs: [tempo, long]), at: Self.moment(11, 0, 0), calendar: Self.calendar
        )
        #expect(content == .next(.run(long), then: []))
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
        #expect(content == .next(.run(long), then: []))
    }

    // MARK: - Strength sessions

    private static func strength(_ title: String, day: Int) -> NextRunSnapshot.Strength {
        NextRunSnapshot.Strength(title: title, year: 2026, month: 3, day: day)
    }

    @Test func strengthSessionsStandAmongTheRunsByDay() {
        let tempo = Self.run("Tempo", day: 12), long = Self.run("Long run", day: 15)
        let legs = Self.strength("Legs", day: 11), upper = Self.strength("Upper body", day: 13)
        let snapshot = NextRunSnapshot(runs: [tempo, long], strength: [legs, upper])
        let content = NextRunContent(snapshot, at: Self.moment(10), calendar: Self.calendar)
        #expect(content == .next(.strength(legs), then: [.run(tempo), .strength(upper), .run(long)]))
        #expect(content.strengthOnTheDay(calendar: Self.calendar) == nil)
    }

    @Test func onADayWithBothTheRunComesFirst() {
        let tempo = Self.run("Tempo", day: 11, hour: 18), legs = Self.strength("Legs", day: 11)
        let content = NextRunContent(
            NextRunSnapshot(runs: [tempo], strength: [legs]), at: Self.moment(10), calendar: Self.calendar
        )
        #expect(content == .next(.run(tempo), then: [.strength(legs)]))
        #expect(content.strengthOnTheDay(calendar: Self.calendar) == .strength(legs))
    }

    @Test func strengthOnAnotherDayIsNotOnTheRunsDay() {
        let content = NextRunContent(
            NextRunSnapshot(runs: [Self.run("Tempo", day: 11)], strength: [Self.strength("Legs", day: 12)]),
            at: Self.moment(10), calendar: Self.calendar
        )
        #expect(content.strengthOnTheDay(calendar: Self.calendar) == nil)
    }

    @Test func aWeekWithOnlyStrengthIsNotAnEmptyOne() {
        let legs = Self.strength("Legs", day: 11)
        let snapshot = NextRunSnapshot(runs: [], strength: [legs])
        let now = Self.moment(10)
        #expect(NextRunContent(snapshot, at: now, calendar: Self.calendar) == .next(.strength(legs), then: []))
        #expect(NextRunContent(snapshot, at: Self.moment(12), calendar: Self.calendar) == .unknown)
        #expect(NextRunContent.turningPoints(for: snapshot, from: now, calendar: Self.calendar)
            == [now, Self.moment(11, 0), Self.moment(12, 0)])
    }

    @Test func theWeekAheadLightsRunsOnly() {
        let snapshot = NextRunSnapshot(
            runs: [Self.run("Tempo", day: 12), Self.run("Long run", day: 15)],
            strength: [Self.strength("Legs", day: 10), Self.strength("Upper body", day: 13)]
        )
        let now = Self.moment(10)
        let week = NextRunContent(snapshot, at: now, calendar: Self.calendar)
            .weekAhead(at: now, calendar: Self.calendar)
        #expect(week == [.rest, .rest, .nextRun, .rest, .rest, .run, .rest])
    }

    @Test func aStrengthSessionIsWordedByItsDayAndItsKind() {
        let legs = UpcomingSession.strength(Self.strength("Legs", day: 15))
        let now = Self.moment(10)
        #expect(NextRunWording.summary(of: legs, now: now, calendar: Self.calendar, locale: Self.british)
            == "Sun · \(String(localized: "Strength"))")
        #expect(NextRunWording.when(of: legs, now: now, calendar: Self.calendar, locale: Self.british) == "Sunday")
    }

    private static func entry(
        _ title: String, _ date: String, kind: ScheduleKind = .strength, completed: Bool = false
    ) -> CalendarEntry {
        CalendarEntry(
            date: date, kind: kind, title: title, activityType: nil, status: nil, planId: nil, planName: nil,
            routineId: nil, queueId: nil, plannedShoeId: nil, completed: completed, conflict: false
        )
    }

    @Test func theAgendaGivesTheStrengthSessionsStillToDo() {
        let ahead = NextRunSnapshot.Strength.ahead(in: [
            Self.entry("Upper body", "2026-03-13"),
            Self.entry("Legs", "2026-03-10"),
            Self.entry("Core", "2026-03-10", completed: true),
            Self.entry("Yesterday", "2026-03-09"),
            Self.entry("Tempo", "2026-03-11", kind: .run),
            Self.entry("Upper body", "2026-03-13"),
        ], at: Self.moment(10, 22), calendar: Self.calendar)
        #expect(ahead == [Self.strength("Legs", day: 10), Self.strength("Upper body", day: 13)])
    }

    private static func made(
        runs: Int, strength: [NextRunSnapshot.Strength], known: Bool = true, previous: NextRunSnapshot? = nil
    ) -> NextRunSnapshot {
        NextRunSnapshot.make(
            sessions: (0..<runs).map { session("Run", day: 10 + $0) }, listedSessions: [], plannedShoes: [:],
            shoeNames: nil, strength: strength, strengthKnown: known, previous: previous
        )
    }

    @Test func strengthStaysUntilTheAgendaHasBeenRead() {
        let before = NextRunSnapshot(runs: [], strength: [Self.strength("Legs", day: 11)])
        #expect(Self.made(runs: 1, strength: [], known: false, previous: before).strength == before.strength)
        #expect(Self.made(runs: 1, strength: [], previous: before).strength == nil)
    }

    @Test func strengthPastTheLastRunWrittenIsLeftOutWhenMoreRunsFollow() {
        let sessions = [Self.strength("Legs", day: 16), Self.strength("Upper body", day: 17)]
        #expect(Self.made(runs: NextRunSnapshot.limit + 2, strength: sessions).strength == [sessions[0]])
        #expect(Self.made(runs: 2, strength: sessions).strength == sessions)
    }

    @Test func aSnapshotFromBeforeStrengthStillReads() throws {
        let read = try JSONDecoder().decode(NextRunSnapshot.self, from: Data(#"{"runs": []}"#.utf8))
        #expect(read.strength == nil)
        let written = NextRunSnapshot(runs: [], strength: [Self.strength("Legs", day: 11)])
        #expect(try JSONDecoder().decode(NextRunSnapshot.self, from: JSONEncoder().encode(written)) == written)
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

    @Test func theShortestDayIsAWeekdayForTodayAndTomorrowToo() {
        let now = Self.moment(10)
        func shortest(_ day: Int) -> String {
            NextRunWording.shortestDay(
                of: Self.run("Tempo", day: day), now: now, calendar: Self.calendar, locale: Self.british
            )
        }
        #expect(shortest(10) == "Tue")
        #expect(shortest(11) == "Wed")
        #expect(shortest(15) == "Sun")
        // A week on, the weekday alone would name the wrong day.
        #expect(shortest(17) == "17 Mar")
    }

    @Test func aSummaryIsTheDayAndTheLength() {
        let now = Self.moment(10)
        let withLength = NextRunWording.summary(
            of: Self.run("Long run", day: 15, length: "18 km"),
            now: now, calendar: Self.calendar, locale: Self.british
        )
        let without = NextRunWording.summary(
            of: Self.run("Fartlek", day: 15), now: now, calendar: Self.calendar, locale: Self.british
        )
        #expect(withLength == "Sun · 18 km")
        #expect(without == "Sun")
    }

    @Test func theCircleIsSpokenInWords() {
        let now = Self.moment(10)
        func spoken(_ session: UpcomingSession) -> String {
            NextRunWording.spoken(session, now: now, calendar: Self.calendar, locale: Self.british)
        }
        let tomorrow = DayWording.standalone(String(localized: "tomorrow"))
        let timed = Self.run("Tempo", day: 11, hour: 7, minute: 30, length: "45 min")
        #expect(spoken(.run(timed)) == "Tempo, \(tomorrow), 07:30, 45 min")
        // Neither a time nor a length: nothing is left where they would be.
        #expect(spoken(.run(Self.run("Fartlek", day: 15))) == "Fartlek, Sunday")
        #expect(spoken(.strength(Self.strength("Legs", day: 11)))
            == "Legs, \(tomorrow), \(String(localized: "Strength"))")
    }

    // MARK: - A place in a Smart Stack

    @Test func theDayOfARunMattersMost() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 12)])
        func relevance(on day: Int, _ hour: Int = 9) -> Float {
            let now = Self.moment(day, hour)
            return NextRunContent(snapshot, at: now, calendar: Self.calendar)
                .relevance(at: now, calendar: Self.calendar)
        }
        #expect(relevance(on: 12) == 1)
        #expect(relevance(on: 12, 23) == 1)
        #expect(relevance(on: 11) < 1)
        #expect(relevance(on: 11) > 0)
    }

    @Test func withNoRunToShowThereIsNothingToBringUp() {
        let now = Self.moment(10)
        let nothingPlanned = NextRunContent(NextRunSnapshot(runs: []), at: now, calendar: Self.calendar)
        let unknown = NextRunContent(nil, at: now, calendar: Self.calendar)
        #expect(nothingPlanned.relevance(at: now, calendar: Self.calendar) == 0)
        #expect(unknown.relevance(at: now, calendar: Self.calendar) == 0)
    }

    // MARK: - When the watch's Smart Stack brings it up

    private static func times(_ snapshot: NextRunSnapshot?, from now: Date) -> [NextRunContent.SmartStackTime] {
        NextRunContent.smartStackTimes(for: snapshot, from: now, calendar: calendar)
    }

    @Test func aRunWithATimeMattersAroundThatTime() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 11, hour: 18, minute: 30)])
        #expect(Self.times(snapshot, from: Self.moment(10)) == [
            .init(interval: DateInterval(start: Self.moment(11, 17, 30), end: Self.moment(11, 19, 30)), isPlannedTime: true),
        ])
    }

    @Test func aRunWithoutATimeMattersInTheMorningOfItsDay() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Easy run", day: 11)])
        #expect(Self.times(snapshot, from: Self.moment(10)) == [
            .init(interval: DateInterval(start: Self.moment(11, 6), end: Self.moment(11, 10)), isPlannedTime: false),
        ])
    }

    @Test func everyRunAheadHasItsTime() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 11, hour: 7), Self.run("Long run", day: 15)])
        #expect(Self.times(snapshot, from: Self.moment(10)).map(\.interval.start) == [Self.moment(11, 6), Self.moment(15, 6)])
    }

    @Test func aTimeStaysUntilItIsOverAndIsThenLeftOut() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 11, hour: 7)])
        #expect(Self.times(snapshot, from: Self.moment(11, 7, 59)).count == 1)
        #expect(Self.times(snapshot, from: Self.moment(11, 8)).isEmpty)

        let easy = NextRunSnapshot(runs: [Self.run("Easy run", day: 11)])
        #expect(Self.times(easy, from: Self.moment(11, 9, 59)).count == 1)
        #expect(Self.times(easy, from: Self.moment(11, 10)).isEmpty)
    }

    @Test func aRunSoonAfterMidnightMattersFromTheEveningBefore() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Night run", day: 11, hour: 0, minute: 30)])
        #expect(Self.times(snapshot, from: Self.moment(10)).first?.interval.start == Self.moment(10, 23, 30))
    }

    /// The clocks go forward in Lisbon on 29 March 2026.
    @Test func theMorningIsTheClocksOnTheDayTheClocksChange() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Long run", day: 29)])
        #expect(Self.times(snapshot, from: Self.moment(28)).first?.interval
            == DateInterval(start: Self.moment(29, 6), end: Self.moment(29, 10)))
    }

    @Test func withoutARunNoTimeMatters() {
        #expect(Self.times(nil, from: Self.moment(10)).isEmpty)
        #expect(Self.times(NextRunSnapshot(runs: []), from: Self.moment(10)).isEmpty)
        #expect(Self.times(NextRunSnapshot(runs: [], strength: [Self.strength("Legs", day: 11)]), from: Self.moment(10)).isEmpty)
    }

    // MARK: - The week ahead

    @Test func theWeekAheadStartsTodayAndLightsTheDaysWithARun() {
        let snapshot = NextRunSnapshot(runs: [
            Self.run("Tempo", day: 11), Self.run("Easy run", day: 13), Self.run("Long run", day: 15),
        ])
        let now = Self.moment(10)
        let week = NextRunContent(snapshot, at: now, calendar: Self.calendar)
            .weekAhead(at: now, calendar: Self.calendar)
        #expect(week == [.rest, .nextRun, .rest, .run, .rest, .run, .rest])
    }

    @Test func aRunTodayIsTheFirstLight() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Tempo", day: 10), Self.run("Long run", day: 15)])
        let now = Self.moment(10, 22)
        let week = NextRunContent(snapshot, at: now, calendar: Self.calendar)
            .weekAhead(at: now, calendar: Self.calendar)
        #expect(week.first == .nextRun)
        #expect(week[5] == .run)
    }

    @Test func aRunMoreThanAWeekOffIsNotInTheWeekAhead() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Long run", day: 17)])
        let now = Self.moment(10)
        let week = NextRunContent(snapshot, at: now, calendar: Self.calendar)
            .weekAhead(at: now, calendar: Self.calendar)
        #expect(week == Array(repeating: .rest, count: 7))
    }

    @Test func twoRunsOnOneDayAreOneLight() {
        let snapshot = NextRunSnapshot(runs: [Self.run("Easy run", day: 12), Self.run("Drills", day: 12)])
        let now = Self.moment(10)
        let week = NextRunContent(snapshot, at: now, calendar: Self.calendar)
            .weekAhead(at: now, calendar: Self.calendar)
        #expect(week == [.rest, .rest, .nextRun, .rest, .rest, .rest, .rest])
    }

    @Test func withNoRunToShowTheWeekAheadIsDark() {
        let now = Self.moment(10)
        let week = NextRunContent(nil, at: now, calendar: Self.calendar)
            .weekAhead(at: now, calendar: Self.calendar)
        #expect(week == Array(repeating: .rest, count: 7))
    }

    // MARK: - A length as a figure and its unit

    @MainActor @Test func aDistanceIsItsNumberAndItsUnit() {
        let long = PlannedAmount.distance(meters: 18_000)
        #expect(long.figure(units: .metric, locale: Self.british) == .init(value: "18", unit: "km"))
        #expect(long.figure(units: .imperial, locale: Self.british) == .init(value: "11.2", unit: "mi"))
        let odd = PlannedAmount.distance(meters: 9_500)
        #expect(odd.figure(units: .metric, locale: Self.british) == .init(value: "9.5", unit: "km"))
        #expect(odd.figure(units: .metric, locale: Locale(identifier: "nl_NL")) == .init(value: "9,5", unit: "km"))
    }

    @MainActor @Test func aTimeUnderAnHourIsItsMinutes() {
        let figure = PlannedAmount.time(seconds: 45 * 60).figure(units: .metric, locale: Self.british)
        #expect(figure.value == "45")
        #expect(figure.unit == "min")
    }

    @MainActor @Test func fromAnHourOnATimeIsWrittenWithAColon() {
        let figure = PlannedAmount.time(seconds: 75 * 60).figure(units: .metric, locale: Self.british)
        #expect(figure.value == "1:15")
        #expect(!figure.unit.isEmpty)
        #expect(figure.unit != "min")
        // Seconds short of the hour are still the hour.
        let nearly = PlannedAmount.time(seconds: 59 * 60 + 40).figure(units: .metric, locale: Self.british)
        #expect(nearly.value == "1:00")
    }

    @Test func theFigureIsWrittenWithTheRun() {
        var session = Self.session("Tempo", day: 11)
        session.figure = NextRunSnapshot.Figure(value: "45", unit: "min")
        let snapshot = NextRunSnapshot.make(
            sessions: [session], listedSessions: [], plannedShoes: [:], shoeNames: nil, previous: nil
        )
        #expect(snapshot.runs.first?.figure == NextRunSnapshot.Figure(value: "45", unit: "min"))
    }

    @Test func aSnapshotWrittenBeforeTheFigureStillReads() throws {
        let json = """
        {"runs": [{"id": "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11", "title": "Tempo",
                   "year": 2026, "month": 3, "day": 11, "length": "45 min"}]}
        """
        let snapshot = try JSONDecoder().decode(NextRunSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.runs.first?.length == "45 min")
        #expect(snapshot.runs.first?.figure == nil)
    }

    // MARK: - For the watch app: a run's steps and the session itself

    private static let steps = [
        NextRunSnapshot.Block(times: 1, steps: [.init(kind: .warmup, goal: "10 min")]),
        NextRunSnapshot.Block(times: 4, steps: [
            .init(kind: .work, goal: "400 m", target: "Pace: 4:10 – 4:25 /km"),
            .init(kind: .recovery, goal: "1 min, 30 sec"),
        ]),
        NextRunSnapshot.Block(times: 1, steps: [.init(kind: .cooldown, goal: "10 min")]),
    ]
    /// Stands in for a session as WorkoutKit writes one down.
    private static let workout = Data("a made-up session".utf8)

    @Test func aRunIsTodayOnItsDayOnly() {
        let tempo = Self.run("Tempo", day: 11, hour: 18, minute: 0)
        #expect(!tempo.isToday(at: Self.moment(10, 23, 59), calendar: Self.calendar))
        #expect(tempo.isToday(at: Self.moment(11, 0, 0), calendar: Self.calendar))
        // After its time of day too: it is still to do.
        #expect(tempo.isToday(at: Self.moment(11, 23, 59), calendar: Self.calendar))
        #expect(!tempo.isToday(at: Self.moment(12, 0, 0), calendar: Self.calendar))
    }

    @Test func theStepsAndTheSessionAreWrittenWithTheRun() {
        var session = Self.session("Intervals", day: 11)
        session.steps = Self.steps
        session.workout = Self.workout
        let snapshot = NextRunSnapshot.make(
            sessions: [session, Self.session("Easy run", day: 12)],
            listedSessions: [], plannedShoes: [:], shoeNames: nil, previous: nil
        )
        #expect(snapshot.runs[0].steps == Self.steps)
        #expect(snapshot.runs[0].workout == Self.workout)
        #expect(snapshot.runs[1].steps == nil)
        #expect(snapshot.runs[1].workout == nil)
    }

    @Test func theStepsAndTheSessionAreReadAsTheyWereWritten() throws {
        var run = Self.run("Intervals", day: 11)
        run.steps = Self.steps
        run.workout = Self.workout
        let snapshot = NextRunSnapshot(runs: [run])
        let read = try JSONDecoder().decode(NextRunSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(read == snapshot)
    }

    @Test func aSnapshotWrittenBeforeTheStepsStillReads() throws {
        let json = """
        {"runs": [{"id": "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11", "title": "Tempo",
                   "year": 2026, "month": 3, "day": 11, "length": "45 min",
                   "figure": {"value": "45", "unit": "min"}}]}
        """
        let snapshot = try JSONDecoder().decode(NextRunSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.runs.first?.figure?.value == "45")
        #expect(snapshot.runs.first?.steps == nil)
        #expect(snapshot.runs.first?.workout == nil)
    }

    @Test func aKindOfStepThisBuildDoesNotKnowIsDrawnAsWork() throws {
        // A newer phone app may know more kinds than an older watch app.
        let json = """
        {"runs": [{"id": "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11", "title": "Hills",
                   "year": 2026, "month": 3, "day": 11,
                   "steps": [{"times": 6, "steps": [{"kind": "uphill", "goal": "200 m"},
                                                    {"kind": "recovery", "goal": "Open"}]}]}]}
        """
        let snapshot = try JSONDecoder().decode(NextRunSnapshot.self, from: Data(json.utf8))
        let block = try #require(snapshot.runs.first?.steps?.first)
        #expect(block.times == 6)
        #expect(block.steps.map(\.kind) == [.work, .recovery])
        #expect(block.steps.map(\.goal) == ["200 m", "Open"])
    }

    @Test func withoutTheSessionsTheRunsAndTheirStepsStay() {
        var intervals = Self.run("Intervals", day: 11, length: "5 km")
        intervals.steps = Self.steps
        intervals.workout = Self.workout
        var easy = Self.run("Easy run", day: 12, length: "45 min")
        easy.workout = Self.workout
        let slim = NextRunSnapshot(runs: [intervals, easy]).withoutWorkouts

        #expect(slim.runs.map(\.workout) == [nil, nil])
        #expect(slim.runs.map(\.title) == ["Intervals", "Easy run"])
        #expect(slim.runs.map(\.length) == ["5 km", "45 min"])
        #expect(slim.runs[0].steps == Self.steps)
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
            Self.run("Long run", day: 15, length: "18 km", figure: .init(value: "18", unit: "km")),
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
