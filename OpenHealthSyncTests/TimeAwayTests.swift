//
//  TimeAwayTests.swift
//  OpenHealthSyncTests
//
//  Days away told ahead of time: the note for the coach, what is suggested
//  for the runs on those days, and saving it all when half of it fails
//  (Models/TimeAway.swift, Managers/TimeAwayStore.swift).
//

import Foundation
import Synchronization
import Testing
@testable import OpenHealthSync

@Suite struct TimeAwayTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    /// A day of March 2027, which starts on a Monday.
    private static func day(_ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    private static func run(_ day: Int, plan: UUID? = nil, done: Bool = false) -> AwaySession {
        AwaySession(id: UUID(), name: "Easy \(day)", date: Self.day(day, hour: 7), planId: plan, isDone: done)
    }

    private static func agenda(
        _ sessions: [AwaySession], strength: Set<Date> = [], plans: [AwayAgenda.Plan] = [], races: [Int] = []
    ) -> AwayAgenda {
        AwayAgenda(
            sessions: sessions, strengthDays: strength, plans: plans,
            races: races.map { AwayAgenda.Race(day: day($0), name: nil) }, calendar: calendar
        )
    }

    private static func suggested(
        _ agenda: AwayAgenda, _ first: Int, _ last: Int, canRun: Bool = false, now: Date = day(1, hour: 9)
    ) -> [UUID: AwayChoice] {
        agenda.suggestions(from: day(first), to: day(last), canRun: canRun, now: now)
    }

    // MARK: Suggestions

    @Test func aWeekAwayMovesOneRunToEachSideAndSkipsTheRest() {
        let runs = [Self.run(6), Self.run(9), Self.run(11), Self.run(13), Self.run(16)]
        let choices = Self.suggested(Self.agenda(runs), 8, 14)
        #expect(choices == [runs[1].id: .move(Self.day(7)), runs[2].id: .skip, runs[3].id: .move(Self.day(15))])
    }

    @Test func whereTheyCanRunEverythingStays() {
        let runs = [Self.run(9), Self.run(11)]
        #expect(Self.suggested(Self.agenda(runs), 8, 14, canRun: true) == [runs[0].id: .keep, runs[1].id: .keep])
    }

    @Test func aSingleRunGoesToTheNearestSide() {
        let run = Self.run(13)
        #expect(Self.suggested(Self.agenda([run]), 12, 13) == [run.id: .move(Self.day(14))])
        // The day after is taken, the one before is as near as the next free.
        #expect(Self.suggested(Self.agenda([run, Self.run(14)]), 12, 13) == [run.id: .move(Self.day(11))])
    }

    @Test func aFullWeekLeavesNothingToMoveTo() {
        let runs = (2...20).map { Self.run($0) }
        let choices = Self.suggested(Self.agenda(runs), 9, 12)
        #expect(choices.count == 4)
        #expect(choices.values.allSatisfy { $0 == .skip })
    }

    @Test func noTwoRunsAreSuggestedOnOneDay() {
        let runs = [Self.run(5), Self.run(9), Self.run(10), Self.run(11), Self.run(14)]
        let moved = Self.suggested(Self.agenda(runs), 9, 11).values.compactMap { choice -> Date? in
            if case .move(let day) = choice { day } else { nil }
        }
        #expect(moved.count == 2)
        #expect(Set(moved).count == 2)
        #expect(Set(moved).isDisjoint(with: [Self.day(5), Self.day(14)]))
    }

    @Test func aDayOfStrengthTrainingComesLast() {
        let run = Self.run(9)
        let agenda = Self.agenda([run], strength: [Self.day(8)])
        #expect(Self.suggested(agenda, 9, 10) == [run.id: .move(Self.day(7))])
        #expect(agenda.hasStrength(from: Self.day(8), to: Self.day(10)))
        #expect(!agenda.hasStrength(from: Self.day(9), to: Self.day(10)))
    }

    // MARK: Today

    @Test func awayFromTodayOnNothingMovesBack() {
        let done = Self.run(8, done: true)
        let runs = [done, Self.run(9), Self.run(11)]
        let agenda = Self.agenda(runs)
        // Today's run is done, so it is not asked about.
        #expect(agenda.open(from: Self.day(8), to: Self.day(11)).map(\.id) == [runs[1].id, runs[2].id])
        let choices = Self.suggested(agenda, 8, 11, now: Self.day(8, hour: 20))
        #expect(choices == [runs[1].id: .skip, runs[2].id: .move(Self.day(12))])
    }

    @Test func todayCanBePickedButIsNotSuggested() {
        let run = Self.run(9)
        let agenda = Self.agenda([run])
        let now = Self.day(8, hour: 12)
        let free = agenda.freeDays(for: run, from: Self.day(9), to: Self.day(12), now: now)
        #expect(free.first == Self.day(8))
        #expect(Self.suggested(agenda, 9, 12, now: now) == [run.id: .skip])
    }

    @Test func aDoneRunStillTakesItsDay() {
        let run = Self.run(9)
        let agenda = Self.agenda([Self.run(8, done: true), run])
        #expect(!agenda.freeDays(for: run, from: Self.day(9), to: Self.day(10), now: Self.day(8)).contains(Self.day(8)))
    }

    // MARK: Races and plans

    @Test func aRaceIsLeftAloneAndNothingCrossesIt() {
        let race = Self.run(14), before = Self.run(12)
        let agenda = Self.agenda([before, race], races: [14])
        #expect(agenda.open(from: Self.day(11), to: Self.day(15)).map(\.id) == [before.id])
        #expect(agenda.races(from: Self.day(11), to: Self.day(15)).map(\.day) == [Self.day(14)])
        // The days after the race are not for the run before it.
        let free = agenda.freeDays(for: before, from: Self.day(11), to: Self.day(13), now: Self.day(1))
        #expect(free.max() == Self.day(10))
    }

    @Test func theDayBeforeARaceIsNotSuggested() {
        let run = Self.run(12)
        let agenda = Self.agenda([run, Self.run(10), Self.run(9)], races: [14])
        #expect(Self.suggested(agenda, 11, 12) == [run.id: .skip])
        #expect(agenda.freeDays(for: run, from: Self.day(11), to: Self.day(12), now: Self.day(1)).last == Self.day(13))
    }

    @Test func aRunStaysInsideItsOwnPlan() {
        let ending = AwayAgenda.Plan(id: UUID(), first: Self.day(1), last: Self.day(14))
        let next = AwayAgenda.Plan(id: UUID(), first: Self.day(15), last: nil)
        let lastRun = Self.run(13, plan: ending.id), firstRun = Self.run(15, plan: next.id)
        let agenda = Self.agenda([lastRun, firstRun], plans: [ending, next])
        // Away over the turn from one plan to the next.
        let choices = Self.suggested(agenda, 12, 16)
        #expect(choices == [lastRun.id: .move(Self.day(11)), firstRun.id: .move(Self.day(17))])
        #expect(agenda.freeDays(for: lastRun, from: Self.day(12), to: Self.day(13), now: Self.day(8)).max() == Self.day(14))
        #expect(agenda.freeDays(for: firstRun, from: Self.day(15), to: Self.day(16), now: Self.day(8)).min() == Self.day(17))
    }

    @Test func aRunOfOnePlanTakesTheDayFromTheOther() {
        let one = Self.run(9, plan: UUID()), other = Self.run(8, plan: UUID())
        let agenda = Self.agenda([one, other])
        #expect(Self.suggested(agenda, 9, 9) == [one.id: .move(Self.day(10))])
    }

    @Test func aRunIsNotMovedIntoAnotherTimeAway() {
        let told = TimeAway(first: SetbackDay(text: "2027-03-08"), last: SetbackDay(text: "2027-03-14"), canRun: false, text: nil)
        let runs = [Self.run(15), Self.run(16), Self.run(17)]
        let agenda = AwayAgenda(sessions: runs, trips: [told], calendar: Self.calendar)
        #expect(Self.suggested(agenda, 16, 16) == [runs[1].id: .move(Self.day(18))])
        let free = agenda.freeDays(for: runs[1], from: Self.day(16), to: Self.day(16), now: Self.day(1))
        #expect(Set(free).isDisjoint(with: (8...14).map { Self.day($0) }))
    }

    /// In these places the clocks go forward at midnight, on a day of the
    /// week before the trip.
    @Test(arguments: [("Atlantic/Azores", 28), ("Asia/Beirut", 28), ("Europe/Lisbon", 28)])
    func takenDaysAreTakenAfterTheClocksChange(_ zone: String, _ change: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        func noon(_ after: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: change + after, hour: 12)))
        }
        let runs = try (1...5).map { AwaySession(id: UUID(), name: "Easy", date: try noon($0), planId: nil, isDone: false) }
        let agenda = AwayAgenda(sessions: runs, calendar: calendar)
        let free = agenda.freeDays(for: runs[3], from: try noon(4), to: try noon(4), now: try noon(-10))
        #expect(free.allSatisfy { $0 == calendar.startOfDay(for: $0) })
        #expect(Set(free).isDisjoint(with: runs.map { calendar.startOfDay(for: $0.date) }))
        #expect(free.contains(calendar.startOfDay(for: try noon(0))))
    }

    // MARK: Changed since the sheet opened

    @Test func whatStillHoldsIsKeptWhenThePlansChanged() {
        let runs = (9...12).map { Self.run($0) }
        let choices: [UUID: AwayChoice] = [
            runs[0].id: .move(Self.day(7)), runs[1].id: .skip, runs[2].id: .skip, runs[3].id: .move(Self.day(14)),
        ]
        func review(_ sessions: [AwaySession], tried: Set<UUID> = []) -> AwayAgenda.Review {
            Self.agenda(sessions).review(
                choices, for: runs, tried: tried, suggested: [runs[3].id: .move(Self.day(15))],
                from: Self.day(9), to: Self.day(13), now: Self.day(1)
            )
        }
        #expect(review(runs) == AwayAgenda.Review(choices: choices))

        // The coach moved the second run out of the trip, put another run on
        // the day the last one was to go to, and a new one on the trip.
        let away = AwaySession(id: runs[1].id, name: "Easy", date: Self.day(17, hour: 7), planId: nil, isDone: false)
        let new = Self.run(10)
        let changed = review([runs[0], away, runs[2], runs[3], Self.run(14), new])
        #expect(changed.changed == [runs[1].id, runs[3].id, new.id])
        #expect(changed.landed.isEmpty)
        #expect(changed.choices == [
            runs[0].id: .move(Self.day(7)), runs[2].id: .skip, runs[3].id: .move(Self.day(15)), new.id: .keep,
        ])
    }

    @Test func aChangeWhoseAnswerWasLostIsNoChangeOfTheCoach() {
        let moved = Self.run(9), skipped = Self.run(10)
        let choices: [UUID: AwayChoice] = [moved.id: .move(Self.day(7)), skipped.id: .skip]
        let there = AwaySession(id: moved.id, name: "Easy", date: Self.day(7, hour: 7), planId: nil, isDone: false)
        func review(tried: Set<UUID>) -> AwayAgenda.Review {
            Self.agenda([there]).review(
                choices, for: [moved, skipped], tried: tried, suggested: [:], from: Self.day(9), to: Self.day(13), now: Self.day(1)
            )
        }
        #expect(review(tried: [moved.id, skipped.id]) == AwayAgenda.Review(choices: choices, landed: [moved, skipped]))
        #expect(review(tried: []).changed == [moved.id, skipped.id])
    }

    // MARK: From the server's agenda

    @Test func theAgendaIsReadFromTheServer() throws {
        let ids = (0..<4).map { _ in UUID() }
        func entry(_ date: String, _ kind: String, id: UUID?, status: String? = nil, completed: Bool = false) -> String {
            """
            {"date": "\(date)", "kind": "\(kind)", "title": "Easy", "completed": \(completed), "conflict": false,
             "status": \(status.map { "\"\($0)\"" } ?? "null"), "queueId": \(id.map { "\"\($0)\"" } ?? "null")}
            """
        }
        let json = "[" + [
            entry("2027-03-09", "run", id: ids[0], status: "synced"),
            entry("2027-03-10", "run", id: ids[1], status: "skipped"),
            entry("2027-03-11", "run", id: ids[2], status: "synced"),
            entry("2027-03-12", "run", id: ids[3], status: "completed", completed: true),
            entry("2027-03-12", "strength", id: nil),
        ].joined(separator: ",") + "]"
        let agenda = AwayAgenda(
            entries: try JSONDecoder().decode([CalendarEntry].self, from: Data(json.utf8)),
            times: [ids[0]: Self.day(9, hour: 18)], plans: [], done: [ids[2]], calendar: Self.calendar
        )
        // The skipped one is gone, the one the watch ticked off is done, and
        // one without a time of day is at noon.
        #expect(agenda.sessions.map(\.id) == [ids[0], ids[2], ids[3]])
        #expect(agenda.sessions.map(\.isDone) == [false, true, true])
        #expect(agenda.sessions.map(\.date) == [Self.day(9, hour: 18), Self.day(11, hour: 12), Self.day(12, hour: 12)])
        #expect(agenda.strengthDays == [Self.day(12)])
    }

    // MARK: The note

    @Test func theNoteReadsBackAsTheSameDays() throws {
        let away = TimeAway(
            first: SetbackDay(text: "2027-03-08"), last: SetbackDay(text: "2027-03-14"),
            canRun: false, text: " A cabin, no roads \n", token: "ab12cd34"
        )
        let sent = away.note
        #expect(sent.kind == "life_context")
        #expect(sent.summary == "Away from 2027-03-08 to 2027-03-14 (planned, not ill). No running there.")
        #expect(sent.body == "A cabin, no roads")
        #expect(sent.conversationId.count <= 64)
        #expect(try #require(sent.expiresAt) > away.last.date)

        // Also when the coach has reworded the summary since.
        let note = PlanNote(id: "1", kind: sent.kind, summary: "Cabin week", body: sent.body, importance: 3, conversationId: sent.conversationId)
        #expect(TimeAway(note: note) == away)
    }

    @Test(arguments: [nil, "ios-onboarding", "time-away:soon:2027-03-14:run:x", "time-away:2027-03-08"])
    func anotherNoteIsNotTimeAway(_ conversation: String?) {
        #expect(TimeAway(note: PlanNote(id: "1", kind: "life_context", summary: "Busy at work", body: nil, importance: 2, conversationId: conversation)) == nil)
    }

    @Test func theDatesLeaveTheYearOutOverNewYear() {
        let away = TimeAway(first: SetbackDay(text: "2026-12-27"), last: SetbackDay(text: "2027-01-02"), canRun: true, text: nil)
        #expect(away.dates.contains("27") && !away.dates.contains("2026") && !away.dates.contains("2027"))
    }

    @Test func daysThatTouchOverlap() {
        func away(_ first: String, _ last: String) -> TimeAway {
            TimeAway(first: SetbackDay(text: first), last: SetbackDay(text: last), canRun: true, text: nil)
        }
        let week = away("2027-03-08", "2027-03-14")
        #expect(week.overlaps(away("2027-03-14", "2027-03-20")))
        #expect(week.overlaps(away("2027-03-10", "2027-03-11")))
        #expect(!week.overlaps(away("2027-03-15", "2027-03-20")))
    }

    // MARK: Halfway failures

    @Test func tryingAgainOnlyDoesWhatIsLeft() async {
        let runs = [Self.run(9), Self.run(10), Self.run(11), Self.run(12)]
        let decided: [(session: AwaySession, choice: AwayChoice)] = [
            (runs[0], .move(Self.day(7))), (runs[1], .keep), (runs[2], .skip), (runs[3], .skip),
        ]
        let changes = AwayChanges()
        var told = 0
        var asked: [UUID] = []
        var isDown = true

        func attempt() async -> Bool {
            await changes.carryOut(decided) { told += 1 } change: { session, _ in
                asked.append(session.id)
                if isDown, session.id == runs[2].id { throw URLError(.timedOut) }
            }
        }
        #expect(await attempt() == false)
        // It stops at the first run that gets no answer.
        #expect(asked == [runs[0].id, runs[2].id])
        #expect(changes.done == [runs[0].id: .move(Self.day(7))])
        #expect(changes.hasSaved)

        isDown = false
        #expect(await attempt())
        #expect(told == 1)
        #expect(asked == [runs[0].id, runs[2].id, runs[2].id, runs[3].id])
        #expect(Set(changes.done.keys) == [runs[0].id, runs[2].id, runs[3].id])
    }

    @Test func aRunTheServerRefusesDoesNotHoldUpTheOthers() async {
        let runs = [Self.run(9), Self.run(10)]
        let changes = AwayChanges(toldCoach: true)
        let all = await changes.carryOut(runs.map { ($0, .skip) }) {
            Issue.record("The coach was told before")
        } change: { session, _ in
            if session.id == runs[0].id { throw WorkoutAPIError.serverError(422) }
        }
        #expect(!all)
        #expect(Set(changes.done.keys) == [runs[1].id])
    }

    @Test func nothingIsTouchedWhenTheCoachCannotBeTold() async {
        let changes = AwayChanges()
        let all = await changes.carryOut([(Self.run(9), .skip)]) {
            throw URLError(.cannotConnectToHost)
        } change: { _, _ in
            Issue.record("A run was changed")
        }
        #expect(!all)
        #expect(!changes.hasSaved)
    }

    /// The sheet was closed after an answer that got lost. The next one reads
    /// what is told, so the same days clash instead of being told twice.
    @MainActor @Test func aSheetOpenedAnewKnowsOfANoteThatLanded() async throws {
        let away = TimeAway(first: SetbackDay(text: "2027-03-08"), last: SetbackDay(text: "2027-03-14"), canRun: false, text: nil)
        let landed = Mutex(false)
        let note = """
            {"id": "1", "kind": "life_context", "summary": "Away", "body": null, "importance": 3, "conversationId": "\(away.id)"}
            """
        let server = try await LocalHTTPServer { request in
            if request.method == "POST" {
                landed.withLock { $0 = true }
                return .hangUp
            }
            if request.path.contains("calendar") {
                return .respond(status: 200, body: #"{"from": "2027-03-01", "to": "2027-03-31", "entries": []}"#)
            }
            let isThere = landed.withLock { $0 } && request.path.contains("plan-notes")
            return .respond(status: 200, body: isThere ? "[\(note)]" : "[]")
        }
        defer { server.stop() }
        let store = TimeAwayStore(apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))
        await #expect(throws: (any Error).self) { try await store.save(away) }
        #expect(store.periods.isEmpty)
        #expect(try await store.agenda(done: []).trips == [away])
        #expect(store.periods == [away])
    }

    @MainActor @Test func withoutAPlanOnlyDaysAlreadyToldAreShown() {
        let client = WorkoutAPIClient(baseURL: "http://127.0.0.1:9", apiKey: "made-up")
        let schedule = WorkoutScheduleManager(apiClient: client)
        let ahead = TimeAway(first: .today, last: .today, canRun: true, text: nil)
        let over = TimeAway(first: SetbackDay(text: "2020-03-08"), last: SetbackDay(text: "2020-03-14"), canRun: true, text: nil)
        #expect(!TimeAwayCard.isShown(schedule, TimeAwayStore(apiClient: client, periods: [over])))
        #expect(TimeAwayCard.isShown(schedule, TimeAwayStore(apiClient: client, periods: [ahead])))
    }

    /// The first try lands, but its answer is lost on the way.
    @Test func aNoteThatLandedIsNotWrittenTwice() async throws {
        let away = TimeAway(first: SetbackDay(text: "2027-03-08"), last: SetbackDay(text: "2027-03-14"), canRun: true, text: nil)
        let landed = Mutex(false)
        let note = """
            {"id": "1", "kind": "life_context", "summary": "Away", "body": null, "importance": 3, "conversationId": "\(away.id)"}
            """
        let server = try await LocalHTTPServer { request in
            landed.withLock { landed in
                switch request.method {
                case "GET":
                    return .respond(status: 200, body: landed ? "[\(note)]" : "[]")
                case "POST":
                    landed = true
                    return .hangUp
                default:
                    landed = false
                    return .respond(status: 204, body: "")
                }
            }
        }
        defer { server.stop() }
        let store = TimeAwayStore(apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))

        await #expect(throws: (any Error).self) { try await store.save(away) }
        #expect(store.periods.isEmpty)
        try await store.save(away)
        #expect(store.periods == [away])
        #expect(server.requests.filter { $0.method == "POST" }.count == 1)

        await store.load()
        #expect(store.periods == [away])
        try await store.remove(away)
        #expect(store.periods.isEmpty)
        #expect(server.requests.last?.method == "DELETE")
    }
}
