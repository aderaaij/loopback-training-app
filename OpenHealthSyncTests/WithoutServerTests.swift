//
//  WithoutServerTests.swift
//  OpenHealthSyncTests
//
//  The phone in a server's place (WithoutServer/): the app's own client asks,
//  and the answers come from a file. No network and no server.
//

import Foundation
import Testing
@testable import OpenHealthSync

/// A phone of its own for one test, at an address of its own.
private nonisolated struct Phone {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }()
    /// Monday 4 January 2027, the day the made-up plans start.
    static let monday = calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!

    let host = "phone-\(UUID().uuidString.lowercased()).invalid"
    let file = FileManager.default.temporaryDirectory.appending(path: "without-server-\(UUID().uuidString)/store.json")
    let store: PhoneStore
    let client: WorkoutAPIClient

    var address: String { "https://\(host)" }

    init() {
        let store = PhoneStore(file: file)
        let routes = PhoneRoutes(store: store, now: { Phone.monday }, timeZone: Phone.calendar.timeZone)
        StandInServer.register(StandInServer(
            host: host,
            answer: { try await routes.answer($0) },
            forget: { try? await store.delete() }
        ))
        self.store = store
        client = WorkoutAPIClient(baseURL: "https://\(host)", apiKey: "made-up")
    }

    func close() {
        StandInServer.remove(host: host)
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    /// Takes a made-up plan with a session on each of the days.
    @discardableResult
    func take(days: [String], name: String = "Made-up plan") async throws -> PlanFile {
        let text = PlanFileFixtures.plan(days: days, name: name)
        guard case .plan(let plan) = PlanFile.read(text, today: Phone.monday, calendar: Phone.calendar) else {
            throw CancellationError()
        }
        try await store.replace(plan: plan.plan, sessions: plan.sessions, now: Phone.monday)
        return plan
    }

    /// Has the sessions that wait put on the watch, as the app reports it.
    @discardableResult
    func putOnWatch() async throws -> [QueuedWorkoutComposition] {
        let waiting = try await client.fetchQueue()
        for session in waiting { try await client.updateQueueItemStatus(id: session.id, status: "synced") }
        return waiting
    }
}

/// A run as the app sends it, with a sample the phone has no business keeping.
private func upload(_ run: UUID, session: UUID?) -> Data {
    var body: [String: Any] = [
        "id": run.uuidString, "activityType": "running", "source": "made up",
        "startDate": "2027-01-05T07:00:00Z", "endDate": "2027-01-05T07:30:00Z", "duration": 1800, "totalDistance": 5000,
        "heartRate": [["timestamp": "2027-01-05T07:00:00Z", "value": 140]],
    ]
    if let session { body["planWorkoutId"] = session.uuidString }
    return try! JSONSerialization.data(withJSONObject: body)
}

@Suite("The phone in a server's place")
struct WithoutServerTests {
    @Test("Signing in: the version the app asks for, and an account that stays the same")
    func signIn() async throws {
        let phone = Phone()
        defer { phone.close() }

        let health = try await phone.client.fetchHealth()
        #expect(ServerCompatibility.evaluate(health.health.semanticVersion) == .compatible)
        try await phone.client.checkConnection()

        let account = try await phone.client.fetchMe().user.id
        // The next launch reads the same file.
        #expect(try await PhoneStore(file: phone.file).read().account.uuidString == account)
        // Nobody chose what to share yet, so the app asks.
        #expect(try await phone.client.fetchDataConsent()?.choice == nil)
    }

    @Test("A plan's sessions wait for the watch, and are listed for a phone that lost them")
    func toTheWatch() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05", "2027-01-07", "2027-01-10"])

        let waiting = try await phone.putOnWatch()
        #expect(waiting.map(\.displayName) == ["Easy 1", "Easy 2", "Easy 3"])
        #expect(waiting.first?.blocks.first?.steps.first?.goal.unit == "kilometers")
        #expect(waiting.first?.blocks.first?.steps.first?.alert?.zone == 2)

        #expect(try await phone.client.fetchQueue().isEmpty)
        #expect(try await phone.client.fetchScheduledQueue(from: Phone.monday).map(\.id) == waiting.map(\.id))
    }

    @Test("The plan's card, its sessions and the agenda")
    func plan() async throws {
        let phone = Phone()
        defer { phone.close() }
        let taken = try await phone.take(days: ["2027-01-05", "2027-01-07", "2027-01-10"])

        let plans = try await phone.client.fetchActivePlans()
        #expect(plans.map(\.name) == ["Made-up plan"])
        #expect(plans.first?.id == taken.plan.id)
        #expect(plans.first?.progress?.runsTotal == 3)
        #expect(plans.first?.metadata?.phases?.map(\.name) == ["Base"])
        #expect(plans.first?.isFinishable == false)

        #expect(try await phone.client.fetchPlanWorkouts(planId: taken.plan.id).count == 3)
        #expect(try await phone.client.fetchScheduleCalendar(from: "2027-01-04", to: "2027-01-31", keepsCopy: false).entries.count == 3)
        #expect(try await phone.client.fetchScheduleCalendar(from: "2027-01-06", to: "2027-01-08", keepsCopy: false).entries.count == 1)
    }

    @Test("A run comes back with its session and ticks it off, and its samples are not kept")
    func run() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05", "2027-01-07"])
        let session = try #require(try await phone.putOnWatch().first)

        let run = UUID()
        #expect(try await phone.client.send(data: upload(run, session: session.id))?.planWorkoutId == session.id)
        try await phone.client.markPlanWorkoutCompleted(id: session.id)

        #expect(try await phone.client.fetchWorkoutPlanLinks().first?.planWorkoutId == session.id)
        #expect(try await phone.client.fetchActivePlans().first?.progress?.runsCompleted == 1)
        let context = try await phone.client.fetchWorkoutContext(id: run)
        #expect(context?.queueItem?.status == "completed")
        // No analysis is offered: there is no coach behind this address.
        #expect(context?.awaitsAnalysis == false)

        let kept = try String(contentsOf: phone.file, encoding: .utf8)
        #expect(!kept.contains("timestamp"))
        #expect(!kept.contains("made up"))
    }

    @Test("A session that was skipped, and one that was moved")
    func skipAndMove() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05", "2027-01-07"])
        let sessions = try await phone.putOnWatch()
        let later = sessions[1].scheduledDate.addingTimeInterval(86_400)

        func answer(_ session: QueuedWorkoutComposition, _ action: String, to day: Date? = nil) -> WorkoutFeedbackPayload {
            WorkoutFeedbackPayload(
                id: UUID(), workoutId: session.id, workoutName: session.displayName, scheduledDate: session.scheduledDate,
                detectedAt: Phone.monday, acknowledgedAt: Phone.monday, reason: "other", reasonNote: nil,
                action: action, newDate: day, dismissed: false
            )
        }
        try await phone.client.submitFeedback(answer(sessions[0], "skip"))
        try await phone.client.submitFeedback(answer(sessions[1], "move", to: later))

        let left = try await phone.client.fetchScheduledQueue(from: Phone.monday)
        #expect(left.map(\.id) == [sessions[1].id])
        #expect(left.first?.scheduledDate == later)
        let agenda = try await phone.client.fetchScheduleCalendar(from: "2027-01-04", to: "2027-01-31", keepsCopy: false)
        #expect(agenda.entries.filter(\.isSkippedRun).count == 1)
    }

    @Test("A new plan takes the place of the one before, whose sessions leave the watch")
    func newPlan() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05", "2027-01-07", "2027-01-10"])
        try await phone.putOnWatch()
        try await phone.take(days: ["2027-01-06", "2027-01-08"], name: "Second plan")

        let actions = try await phone.client.fetchPendingActions()
        #expect(actions.count == 3)
        #expect(actions.allSatisfy { $0.action == "delete" })
        for action in actions { try await phone.client.acknowledgePendingAction(id: action.id) }
        #expect(try await phone.client.fetchPendingActions().isEmpty)
        #expect(try await phone.client.fetchQueue().count == 2)
        // Nothing was run of the first plan, so nothing of it is kept.
        #expect(try await phone.client.fetchAllPlans().map(\.name) == ["Second plan"])
        #expect(try await phone.store.read().sessions.count == 2)
    }

    @Test("A plan something was run of is put away with it")
    func planWithARun() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05", "2027-01-07"])
        let first = try #require(try await phone.putOnWatch().first)
        try await phone.client.markPlanWorkoutCompleted(id: first.id)
        try await phone.take(days: ["2027-01-08"], name: "Second plan")

        let plans = try await phone.client.fetchAllPlans()
        #expect(plans.map(\.name) == ["Made-up plan", "Second plan"])
        #expect(plans.map(\.status) == ["archived", "active"])
        #expect(plans.first?.progress?.runsTotal == 1)
    }

    @Test("A route it doesn't have is one an older server doesn't have")
    func unknownRoute() async throws {
        let phone = Phone()
        defer { phone.close() }
        #expect(try await phone.client.fetchMetricsUsual() == nil)
        #expect(try await phone.client.fetchDataCoverage() == nil)
        await #expect(throws: WorkoutAPIError.self) { try await phone.client.fetchShoes() }
    }

    @Test("The app answers for its own address and for no other")
    func address() {
        let phone = Phone()
        #expect(StandInServer.isAddress(phone.address))
        #expect(StandInServer.isAddress("https://\(phone.host.uppercased())/api/health"))
        #expect(!StandInServer.isAddress("https://runs.example.com"))
        #expect(!StandInServer.isAddress(""))
        phone.close()
        #expect(!StandInServer.isAddress(phone.address))
    }

    @Test("To the phone from a server, and back, is another server: the uploads start over")
    func accountChange() {
        let phone = Phone()
        defer { phone.close() }
        let server = AccountChange.Account(id: "a", username: "robin", serverURL: "https://runs.example.com")
        let here = AccountChange.Account(id: "one", username: "on-this-phone", serverURL: phone.address)
        #expect(AccountChange.from(server, to: here) == .otherServer)
        #expect(AccountChange.from(here, to: server) == .otherServer)
        #expect(AccountChange.from(here, to: here) == .same)
        // Signed out and begun again: what the phone kept is gone, so the
        // watch is cleared as for another server.
        let again = AccountChange.Account(id: "two", username: "on-this-phone", serverURL: phone.address)
        #expect(AccountChange.from(here, to: again) == .otherServer)
    }

    @Test("Signing out deletes what the phone kept")
    func signOut() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05"])
        let account = try await phone.client.fetchMe().user.id
        #expect(FileManager.default.fileExists(atPath: phone.file.path))

        StandInServer.signedOut(of: phone.address)
        // It goes by itself: give it a moment.
        for _ in 0..<200 where FileManager.default.fileExists(atPath: phone.file.path) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!FileManager.default.fileExists(atPath: phone.file.path))

        #expect(try await phone.client.fetchMe().user.id != account)
        #expect(try await phone.client.fetchQueue().isEmpty)
    }
}

@Suite("What the phone keeps in a server's place")
struct PhoneStoreTests {
    private func place() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "without-server-\(UUID().uuidString)/store.json")
    }

    @Test("A file that can't be read is an error, and is left as it is")
    func unreadable() async throws {
        let file = place()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a store".utf8).write(to: file)

        let store = PhoneStore(file: file)
        await #expect(throws: (any Error).self) { try await store.read() }
        await #expect(throws: (any Error).self) { try await store.change { $0.consent = [] } }
        #expect(try Data(contentsOf: file) == Data("not a store".utf8))
    }

    @Test("One written by a later build is left alone")
    func newer() async throws {
        let file = place()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try await PhoneStore(file: file).change { $0.version = PhoneStore.version + 1 }

        await #expect(throws: PhoneStore.Failure.newer(PhoneStore.version + 1)) {
            try await PhoneStore(file: file).read()
        }
    }
}
