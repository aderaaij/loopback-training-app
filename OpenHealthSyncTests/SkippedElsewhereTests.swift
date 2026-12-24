//
//  SkippedElsewhereTests.swift
//  OpenHealthSyncTests
//
//  Which runs leave the watch because they were skipped without this phone
//  (Models/SkippedElsewhere.swift). The removal itself needs WorkoutKit's
//  schedule, which the simulator doesn't give.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@MainActor
@Suite("Skipped elsewhere")
struct SkippedElsewhereTests {
    private nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }()

    private nonisolated static func moment(_ day: Int, _ hour: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    private nonisolated static let now = moment(10, 12)

    private nonisolated static func entry(
        _ id: UUID?, _ status: String, day: String = "2027-03-12", kind: ScheduleKind = .run
    ) -> CalendarEntry {
        CalendarEntry(
            date: day, kind: kind, title: "Easy Run", activityType: nil, status: status, planId: nil, planName: nil,
            routineId: nil, queueId: id, plannedShoeId: nil, completed: status == "completed", conflict: false
        )
    }

    /// A server and a watch, as far as this goes.
    private final class World {
        var agenda: [CalendarEntry] = []
        var isAway = false
        var onWatch: Set<UUID>
        var done: Set<UUID> = []
        var asked: [String] = []
        var runsSent = 0
        /// Happens before the question with this number is answered.
        var before: [Int: () -> Void] = [:]
        var whileSending: () -> Void = {}
        let turns = SessionTurns()

        init(onWatch: Set<UUID>) { self.onWatch = onWatch }

        func takeOff(day: Int = 12) async -> Int {
            await SkippedElsewhere(
                agenda: { from, to in
                    self.asked.append("\(from) \(to)")
                    self.before[self.asked.count]?()
                    if self.isAway { throw URLError(.notConnectedToInternet) }
                    return self.agenda.filter { from <= $0.date && $0.date <= to }
                },
                sendRuns: {
                    self.runsSent += 1
                    self.whileSending()
                },
                isDone: { self.done.contains($0) },
                remove: { self.onWatch.remove($0) != nil },
                turns: turns
            ).takeOff(
                Dictionary(uniqueKeysWithValues: onWatch.map { ($0, moment(day)) }), now: now, calendar: calendar
            )
        }
    }

    // MARK: Which to ask about

    @Test("The server is asked about open runs from today on that it doesn't expect")
    func toAskAbout() {
        func scheduled(_ day: Int, hour: Int = 7, complete: Bool = false) -> ScheduledWorkoutPlan {
            var scheduled = ScheduledWorkoutPlan(
                WorkoutPlan(.goal(SingleGoalWorkout(activity: .running, goal: .open))),
                date: DateComponents(year: 2027, month: 3, day: day, hour: hour)
            )
            scheduled.complete = complete
            return scheduled
        }
        let yesterday = scheduled(9), thisMorning = scheduled(10), done = scheduled(10, complete: true)
        let expected = scheduled(11), ahead = scheduled(12)

        let found = SkippedElsewhere.toAskAbout(
            onWatch: [yesterday, thisMorning, done, expected, ahead],
            expected: [expected.plan.id], now: Self.now, calendar: Self.calendar
        )
        #expect(found == [thisMorning.plan.id: Self.moment(10), ahead.plan.id: Self.moment(12)])
    }

    @Test("With nothing to ask about, nothing is asked")
    func nothingToAsk() async {
        let world = World(onWatch: [])
        #expect(await world.takeOff() == 0)
        #expect(world.asked.isEmpty)
    }

    // MARK: Which go

    @Test("A run the server has as skipped leaves the watch, after the runs are sent")
    func skipped() async {
        let id = UUID(), other = UUID()
        let world = World(onWatch: [id, other])
        world.agenda = [Self.entry(id, "skipped"), Self.entry(other, "synced")]
        #expect(await world.takeOff() == 1)
        #expect(world.onWatch == [other])
        #expect(world.runsSent == 1)
        #expect(world.asked == ["2027-02-24 2027-03-26", "2027-03-12 2027-03-12"])
    }

    @Test("One the server has on another day goes too")
    func otherDay() async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, "skipped", day: "2027-03-15")]
        #expect(await world.takeOff() == 1)
    }

    @Test("Any other status stays", arguments: ["pending", "fetched", "synced", "completed", "paused"])
    func otherStatus(_ status: String) async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, status)]
        #expect(await world.takeOff() == 0)
        #expect(world.onWatch == [id])
        #expect(world.runsSent == 0)
    }

    @Test("One the server doesn't name stays, whatever else is skipped")
    func absent() async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [
            Self.entry(UUID(), "skipped"), Self.entry(nil, "skipped"), Self.entry(id, "skipped", kind: .strength),
        ]
        #expect(await world.takeOff() == 0)
        #expect(world.onWatch == [id])
        #expect(world.asked.count == 1)
    }

    @Test("A session years ahead doesn't ask for more days than the server gives")
    func farAhead() async {
        let world = World(onWatch: [UUID()])
        _ = await world.takeOff(day: 2000)
        #expect(world.asked == ["2027-02-24 2029-01-24"])
    }

    // MARK: What happens meanwhile

    @Test("Without an answer, to the first question or the second, it stays", arguments: [1, 2])
    func noAnswer(_ question: Int) async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, "skipped")]
        world.before[question] = { world.isAway = true }
        #expect(await world.takeOff() == 0)
        #expect(world.onWatch == [id])
    }

    @Test("A run of it that was still to be sent keeps it")
    func runComesIn() async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, "skipped")]
        world.whileSending = { world.agenda = [Self.entry(id, "completed")] }
        #expect(await world.takeOff() == 0)
        #expect(world.onWatch == [id])
    }

    @Test("One that was done on the watch or that a workout counts for stays")
    func done() async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, "skipped")]
        world.before[2] = { world.done = [id] }
        #expect(await world.takeOff() == 0)
        #expect(world.onWatch == [id])
    }

    @Test("A change under way on the same session goes first, and the server is asked again after it")
    func waitsItsTurn() async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, "skipped")]

        let (moments, moment) = AsyncStream.makeStream(of: Void.self)
        var isUnderWay = false
        let change = Task {
            await world.turns.run(id) {
                isUnderWay = true
                for await _ in moments {}
                world.agenda = [Self.entry(id, "synced", day: "2027-03-13")]
            }
        }
        while !isUnderWay { await Task.yield() }
        let pass = Task { await world.takeOff() }
        while world.runsSent == 0 { await Task.yield() }
        for _ in 0..<20 { await Task.yield() }
        #expect(world.asked.count == 1)
        moment.finish()

        #expect(await pass.value == 0)
        await change.value
        #expect(world.asked.count == 2)
        #expect(world.onWatch == [id])
    }

    @Test("Nothing leaves the watch once another account has signed in", arguments: [1, 2])
    func otherAccount(_ question: Int) async {
        let id = UUID()
        let world = World(onWatch: [id])
        world.agenda = [Self.entry(id, "skipped")]
        let defaults = UserDefaults(suiteName: "SkippedElsewhereTests-\(UUID().uuidString)")!
        world.before[question] = { SyncPositions.startOver(.otherServer, in: defaults) }
        let removed = await SyncPositions.asOnePass { await world.takeOff() }
        #expect(removed == 0)
        #expect(world.onWatch == [id])
    }

    // MARK: The server's words

    @Test("The agenda as the server writes it, and a server that fails")
    func server() async throws {
        let id = UUID()
        let body = """
        {"from":"2027-02-24","to":"2027-03-26","entries":[{"date":"2027-03-12","kind":"run","title":"Easy Run",
         "activityType":"running","status":"skipped","planId":null,"planName":null,"routineId":null,
         "queueId":"\(id.uuidString.lowercased())","plannedShoeId":null,"workoutId":null,"completed":false,"conflict":false}]}
        """
        for (status, expected) in [(200, 1), (500, 0)] {
            let server = try await LocalHTTPServer { _ in .respond(status: status, body: body) }
            defer { server.stop() }
            let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
            let removed = await SkippedElsewhere(
                agenda: { try await client.fetchScheduleCalendar(from: $0, to: $1, keepsCopy: false).entries },
                sendRuns: {}, isDone: { _ in false }, remove: { $0 == id }, turns: SessionTurns()
            ).takeOff([id: Self.moment(12)], now: Self.now, calendar: Self.calendar)
            #expect(removed == expected)
        }
    }
}
