//
//  MissedDayTests.swift
//  OpenHealthSyncTests
//
//  The history of missed workouts: what the phone has together with what only
//  the server has (Models/MissedDay.swift), and reading the server's part
//  (Managers/MissedDayStore.swift).
//

import Foundation
import SwiftData
import Testing
@testable import OpenHealthSync

@MainActor
@Suite("The history of missed workouts")
struct MissedDayTests {
    private let lisbon: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }()
    private let run = UUID()

    private func time(_ day: Int, _ hour: Int) -> Date {
        lisbon.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    private func onPhone(
        _ run: UUID, day: Int, filed: Date, reason: MissedWorkoutReason = .busy, synced: Bool = true
    ) -> WorkoutFeedback {
        let checkIn = WorkoutFeedback(
            workoutId: run, workoutName: "Easy", scheduledDate: time(day, 7),
            reason: reason, action: .skip, calendar: lisbon
        )
        checkIn.detectedAt = filed
        checkIn.acknowledgedAt = filed
        checkIn.synced = synced
        return checkIn
    }

    private func onServer(
        _ run: UUID, id: UUID = UUID(), day: Int, filed: Date,
        reason: String = "tired", action: String = "skip", note: String? = nil, dismissed: Bool = false
    ) -> WorkoutFeedbackPayload {
        WorkoutFeedbackPayload(
            id: id, workoutId: run, workoutName: "Easy", scheduledDate: time(day, 7), detectedAt: filed,
            acknowledgedAt: filed, reason: reason, reasonNote: note, action: action, newDate: nil, dismissed: dismissed
        )
    }

    private func history(
        _ phone: [WorkoutFeedback], _ server: [WorkoutFeedbackPayload], waiting: [MissedWorkoutInfo] = []
    ) -> [MissedDay] {
        MissedDay.history(phone: phone, server: server, waiting: waiting, calendar: lisbon)
    }

    @Test("A phone with nothing shows what the server has, newest first")
    func emptyPhone() {
        let days = history([], [
            onServer(UUID(), day: 2, filed: time(3, 9), reason: "other", note: "Moving house"),
            onServer(UUID(), day: 8, filed: time(9, 9), dismissed: true),
        ])
        #expect(days.map(\.scheduledDate) == [time(8, 7), time(2, 7)])
        #expect(days.map(\.dismissed) == [true, false])
        #expect(days.last?.reason == .other)
        #expect(days.last?.action == .skip)
        #expect(days.last?.note == "Moving house")
    }

    /// The server keeps whole seconds, and "sick" as "other" when it was too
    /// old to know it.
    @Test("What was sent from here is there once, as the phone has it")
    func sameCheckIn() {
        let mine = onPhone(run, day: 2, filed: time(3, 9).addingTimeInterval(0.7), reason: .sick)
        let days = history([mine], [
            onServer(run, id: mine.id, day: 2, filed: time(3, 9), reason: "other", note: "Sick"),
        ])
        #expect(days.map(\.reason) == [.sick])
    }

    @Test("The reason and the decision after it have an id each, and are one missed run")
    func anotherId() {
        let reason = onPhone(run, day: 2, filed: time(3, 9))
        let decision = onPhone(run, day: 2, filed: time(3, 10))
        let days = history([reason, decision], [onServer(run, id: reason.id, day: 2, filed: time(3, 10))])
        #expect(days.map(\.id) == [MissedDay(decision).id])
    }

    /// The server's row keeps its first id, so here the ids say "the same"
    /// about two different days.
    @Test("Moved, and missed again on another phone, is two missed days")
    func sameIdOnAnotherDay() {
        let first = onPhone(run, day: 2, filed: time(3, 9))
        let days = history([first], [onServer(run, id: first.id, day: 4, filed: time(5, 9))])
        #expect(days.map(\.scheduledDate) == [time(4, 7), time(2, 7)])
        #expect(Set(days.map(\.id)).count == 2)
    }

    @Test("A later answer from another phone holds, but not over one still to be sent")
    func laterElsewhere() {
        let later = onServer(run, day: 2, filed: time(6, 9), reason: "weather")
        #expect(history([onPhone(run, day: 2, filed: time(3, 9))], [later]).map(\.reason) == [.weather])
        #expect(history([onPhone(run, day: 2, filed: time(3, 9), synced: false)], [later]).map(\.reason) == [.busy])
    }

    @Test("A run moved or skipped before its day was not missed")
    func aheadOfTime() {
        #expect(history([], [onServer(run, day: 8, filed: time(7, 20), action: "move")]).isEmpty)
    }

    @Test("A run the app is asking about is not counted twice")
    func waiting() {
        let info = MissedWorkoutInfo(id: run, displayName: "Easy", scheduledDate: time(2, 7))
        #expect(history([], [onServer(run, day: 2, filed: time(3, 9))], waiting: [info]).isEmpty)
        #expect(history([], [onServer(run, day: 1, filed: time(2, 9))], waiting: [info]).count == 1)
    }

    @Test("A reason or an action this build doesn't know stays in the list")
    func unknownValues() {
        let days = history([], [onServer(run, day: 2, filed: time(3, 9), reason: "asteroid", action: "swap")])
        #expect(days.map(\.reasonText) == ["asteroid"])
        #expect(days.first?.reason == nil)
        #expect(days.first?.action == nil)
    }

    // MARK: - Reading the server's part

    private static let row = """
    {"id":"\(UUID())","workoutId":"\(UUID())","workoutName":"Long run","scheduledDate":"2027-03-07T07:00:00Z",
     "detectedAt":"2027-03-08T09:00:00Z","acknowledgedAt":null,"reason":"asteroid","reasonNote":null,
     "action":"skip","newDate":null,"dismissed":false}
    """

    @Test("Reads the most the server gives, and one bad entry doesn't cost the others")
    func reading() async throws {
        let body = "[\(Self.row),{\"id\":\"nonsense\"}]"
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: body) }
        defer { server.stop() }
        let store = MissedDayStore(apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))
        await store.load()
        #expect(store.checkIns.map(\.workoutName) == ["Long run"])
        #expect(store.loadState == .loaded)
        #expect(server.requests.map(\.path) == ["/api/workouts/feedback?limit=100"])
        #expect(server.requests.map(\.method) == ["GET"])
    }

    @Test("A server that fails takes nothing away")
    func failing() async throws {
        let body = "[\(Self.row)]"
        let server = try await LocalHTTPServer { request in
            .respond(status: request.token == "works" ? 200 : 422, body: request.token == "works" ? body : "{}")
        }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "fails")
        let store = MissedDayStore(apiClient: client)
        await store.load()
        #expect(store.loadState == .failed)

        await client.configure(baseURL: URL(string: server.url)!, alternativeURL: nil, apiKey: "works")
        await store.load()
        await client.configure(baseURL: URL(string: server.url)!, alternativeURL: nil, apiKey: "fails")
        await store.load()
        #expect(store.checkIns.count == 1)
        #expect(store.loadState == .loaded)

        store.reset()
        #expect(store.checkIns.isEmpty)
    }

    @Test("An answer that comes in after the account changed is dropped")
    func lateAnswer() async throws {
        let body = "[\(Self.row)]"
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: body, after: .milliseconds(300)) }
        defer { server.stop() }
        let store = MissedDayStore(apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))
        let load = Task { await store.load() }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        store.reset()
        await load.value
        #expect(store.checkIns.isEmpty)
        #expect(store.loadState == .loading)
    }
}
