//
//  SyncPositionsTests.swift
//  OpenHealthSyncTests
//
//  What the uploads start from after another account signed in, and that a
//  sync from before the change leaves nothing behind (Models/SyncPositions.swift).
//

import Foundation
import SwiftData
import Testing
@testable import OpenHealthSync

/// One at a time: what counts as the current account is shared.
@Suite("Sync positions", .serialized)
struct SyncPositionsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 9 March 2027, 18:00 UTC.
    private var signIn: Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: 9, hour: 18))!
    }

    private func used() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "SyncPositionsTests-\(UUID().uuidString)")!
        for key in SyncPositions.keys { defaults.set(["a"], forKey: key) }
        defaults.set(3, forKey: DataConsent.appStorageKey)
        return defaults
    }

    @Test("Another server starts over, history included, and settings stay")
    func otherServer() {
        let defaults = used()
        SyncPositions.startOver(.otherServer, now: signIn, in: defaults)

        for key in SyncPositions.keys { #expect(defaults.object(forKey: key) == nil, "\(key)") }
        #expect(defaults.integer(forKey: DataConsent.appStorageKey) == 3)
        #expect(SyncPositions.workoutMayGo(started: .distantPast, in: defaults))
        #expect(SyncPositions.sleepMayGo(started: .distantPast, in: defaults))
        #expect(SyncPositions.firstDay(calendar: calendar, in: defaults) <= "2000-01-01")
        #expect(!defaults.bool(forKey: SyncPositions.questionKey))
    }

    @Test("Another account on the same server gets nothing from before the sign-in, and a question")
    func otherAccount() {
        let defaults = used()
        SyncPositions.startOver(.otherAccount, now: signIn, in: defaults)

        // No push of the history, by any of its three ways in.
        #expect(defaults.bool(forKey: "healthHistoryBackfillDone"))
        #expect(defaults.bool(forKey: "basalEnergyBackfillDone"))
        #expect(defaults.integer(forKey: "wristTemperatureBackfillAttempts") == 3)
        // Nor what the rolling sync would reach back for.
        #expect(!SyncPositions.workoutMayGo(started: signIn - 1, in: defaults))
        #expect(SyncPositions.workoutMayGo(started: signIn, in: defaults))
        #expect(!SyncPositions.sleepMayGo(started: signIn - 1, in: defaults))
        #expect(SyncPositions.firstDay(calendar: calendar, in: defaults) == "2027-03-10")
        #expect(defaults.object(forKey: "sentWorkoutUUIDs") == nil)
        #expect(defaults.bool(forKey: SyncPositions.questionKey))
    }

    @Test("Asked to, everything goes after all")
    func sendEverything() {
        let defaults = used()
        SyncPositions.startOver(.otherAccount, now: signIn, in: defaults)
        SyncPositions.sendEverything(in: defaults)

        #expect(!defaults.bool(forKey: "healthHistoryBackfillDone"))
        #expect(SyncPositions.workoutMayGo(started: .distantPast, in: defaults))
        #expect(SyncPositions.firstDay(calendar: calendar, in: defaults).isEmpty)
    }

    @Test("Signing back in changes nothing")
    func same() {
        let defaults = used()
        SyncPositions.startOver(.same, now: signIn, in: defaults)
        #expect(defaults.stringArray(forKey: "sentWorkoutUUIDs") == ["a"])
    }

    @Test("A sync from before the change neither sends nor writes how far it got")
    func lateSync() async throws {
        let defaults = used()
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: "[]") }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")

        await SyncPositions.asOnePass {
            SyncPositions.write("before", forKey: "sleepSamplesAnchor", in: defaults)
            #expect(defaults.string(forKey: "sleepSamplesAnchor") == "before")

            // The account changes between two of its requests.
            SyncPositions.startOver(.otherServer, now: signIn, in: defaults)

            #expect(SyncPositions.passIsOver)
            await #expect(throws: CancellationError.self) { try await client.send(data: Data("{}".utf8)) }
            SyncPositions.write("after", forKey: "sleepSamplesAnchor", in: defaults)
            // Also from inside a child task, as the uploads run in.
            await withTaskGroup(of: Void.self) { group in
                group.addTask { SyncPositions.write("child", forKey: "sleepSamplesAnchor", in: defaults) }
            }
        }
        #expect(server.requests.isEmpty)
        #expect(defaults.object(forKey: "sleepSamplesAnchor") == nil)

        // The next one is the new account's.
        await SyncPositions.asOnePass {
            #expect(!SyncPositions.passIsOver)
            SyncPositions.write("new", forKey: "sleepSamplesAnchor", in: defaults)
        }
        #expect(defaults.string(forKey: "sleepSamplesAnchor") == "new")
    }

    /// The account changes while the server still owes the answer to the
    /// first request with `method`, the way signing in does it.
    private func changeAccount(of client: WorkoutAPIClient, on server: LocalHTTPServer, during method: String) async throws {
        while !server.requests.contains(where: { $0.method == method }) { try await Task.sleep(for: .milliseconds(10)) }
        await client.endSession()
        SyncPositions.startOver(.otherAccount, now: signIn, in: used())
        await client.configure(baseURL: URL(string: server.url)!, alternativeURL: nil, apiKey: "second")
    }

    @MainActor
    @Test("Check-ins that wait to be sent don't go to the next account's coach")
    func lateCheckIns() async throws {
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: "{}", after: .milliseconds(400)) }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "first")
        let container = try ModelContainer(
            for: WorkoutFeedback.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        for name in ["Easy", "Long"] {
            container.mainContext.insert(WorkoutFeedback(
                workoutId: UUID(), workoutName: name, scheduledDate: signIn, reason: .other, action: .skip
            ))
        }

        let service = FeedbackSyncService(apiClient: client, turns: SessionTurns())
        let sync = Task { await service.syncUnsyncedFeedback(modelContext: container.mainContext) }
        try await changeAccount(of: client, on: server, during: "POST")
        await sync.value

        #expect(server.requests.map(\.token) == ["first"])
    }

    @MainActor
    @Test("Runs that wait to go to the watch stop when another account signs in")
    func lateRuns() async throws {
        func run(_ name: String) -> String {
            let distance = #"{"type":"distance","value":5,"unit":"kilometers"}"#
            return """
            {"id":"\(UUID().uuidString)","displayName":"\(name)","activityType":"running","location":"outdoor",
             "scheduledDate":"2027-03-12T07:00:00Z",
             "blocks":[{"iterations":1,"steps":[{"purpose":"work","goal":\(distance)}]}]}
            """
        }
        let queue = "[\(run("Easy")),\(run("Long"))]"
        let server = try await LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/workouts/queue"): .respond(status: 200, body: queue)
            case ("PATCH", _): .respond(status: 200, body: "{}", after: .milliseconds(400))
            default: .respond(status: 200, body: "[]")
            }
        }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "first")
        let manager = WorkoutScheduleManager(apiClient: client)

        let sync = Task { await manager.autoSync() }
        try await changeAccount(of: client, on: server, during: "PATCH")
        manager.reset()
        await sync.value

        #expect(server.requests.filter { $0.method == "PATCH" }.count == 1)
        #expect(server.requests.allSatisfy { $0.token == "first" })
        // Left as it was, or the new account's sync would not start.
        #expect(manager.refreshState == .idle)
    }

    /// The schedule's syncs take turns, and one asked for during another
    /// joins it. The new account's must not join the last one's.
    @MainActor
    @Test("The new account's first sync doesn't wait for the last one's")
    func ownSync() async throws {
        let server = try await LocalHTTPServer { request in
            .respond(status: 200, body: "[]", after: .milliseconds(request.token == "first" ? 1500 : 0))
        }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "first")
        let manager = WorkoutScheduleManager(apiClient: client)

        let old = Task { await manager.autoSync() }
        try await changeAccount(of: client, on: server, during: "GET")
        manager.reset()
        await manager.autoSync()

        #expect(server.requests.contains { $0.token == "second" && $0.path == "/api/workouts/queue" })
        #expect(server.requests.filter { $0.token == "first" }.count == 1)
        await old.value
    }

    @Test("What may be another server gets everything, without a question")
    func sameNameElsewhere() {
        let defaults = used()
        SyncPositions.startOver(.sameNameElsewhere, now: signIn, in: defaults)
        #expect(defaults.object(forKey: "sentWorkoutUUIDs") == nil)
        #expect(SyncPositions.workoutMayGo(started: .distantPast, in: defaults))
        #expect(!defaults.bool(forKey: SyncPositions.questionKey))
    }
}
