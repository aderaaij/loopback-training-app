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
    /// The day after, from which a plan that goes on has its new sessions.
    static let tuesday = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5))!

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

    /// Takes a made-up plan with a session on each of the days. One with
    /// the first day of the plan the phone has is that plan going on.
    @discardableResult
    func take(days: [String], name: String = "Made-up plan", start: String = "2027-01-04") async throws -> PlanFile {
        let text = PlanFileFixtures.plan(days: days, name: name, start: start)
        guard case .plan(let plan) = PlanFile.read(text, today: Phone.monday, calendar: Phone.calendar) else {
            throw CancellationError()
        }
        try await store.take(plan: plan.plan, sessions: plan.sessions, now: Phone.monday, from: Phone.tuesday)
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
private func upload(_ run: UUID, session: UUID?, day: String = "2027-01-05", metres: Double = 5000) -> Data {
    var body: [String: Any] = [
        "id": run.uuidString, "activityType": "running", "source": "made up",
        "startDate": "\(day)T07:00:00Z", "endDate": "\(day)T07:30:00Z", "duration": 1800, "totalDistance": metres,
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
        // The race of its goals is listed as a server lists it, for the
        // widget, the goal line and the race day's pacer.
        let race = try #require(PlanRace(
            isoDate: "2027-01-31", name: "Meadow 10K", isMain: true, distance: 10_000, targetTime: 3_300, targetPace: 330
        ))
        #expect(plans.first?.races == [race])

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

    @Test("Trends: the runs counted per month and per week, from what was kept of each")
    func trends() async throws {
        let phone = Phone()
        defer { phone.close() }
        for (day, metres) in [("2027-01-05", 5000.0), ("2027-01-07", 8000), ("2026-12-30", 10_000)] {
            _ = try await phone.client.send(data: upload(UUID(), session: nil, day: day, metres: metres))
        }

        let months = try await phone.client.fetchWorkoutSummary(period: "month", activityType: "running")
        #expect(months.map { String($0.period.prefix(10)) } == ["2027-01-01", "2026-12-01"])
        #expect(months.map(\.count) == [2, 1])
        #expect(months.first?.totalDistance == 13_000)
        #expect(months.first?.avgDistance == 6500)
        #expect(months.first?.totalDuration == 3600)
        #expect(months.first?.periodStart != nil)

        // A week starts on Monday, as a server counts it.
        let weeks = try await phone.client.fetchWorkoutSummary(period: "week")
        #expect(weeks.map { String($0.period.prefix(10)) } == ["2027-01-04", "2026-12-28"])
        #expect(try await phone.client.fetchWorkoutSummary(period: "month", activityType: "cycling").isEmpty)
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
        try await phone.take(days: ["2027-01-06", "2027-01-08"], name: "Second plan", start: "2027-01-05")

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
        try await phone.take(days: ["2027-01-08"], name: "Second plan", start: "2027-01-05")

        let plans = try await phone.client.fetchAllPlans()
        #expect(plans.map(\.name) == ["Made-up plan", "Second plan"])
        #expect(plans.map(\.status) == ["archived", "active"])
        #expect(plans.first?.progress?.runsTotal == 1)
    }

    @Test("A plan with the first day of the one the phone has is that plan going on")
    func planGoesOn() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05", "2027-01-07", "2027-01-10"])
        let first = try #require(try await phone.putOnWatch().first)
        try await phone.client.markPlanWorkoutCompleted(id: first.id)

        // The coach sends the next sessions, and one for a day that is past.
        let text = PlanFileFixtures.plan(days: ["2027-01-04", "2027-01-08", "2027-01-12"], name: "Made-up plan, changed")
        guard case .plan(let file) = PlanFile.read(text, today: Phone.monday, calendar: Phone.calendar) else {
            throw CancellationError()
        }
        let before = try await phone.store.read()
        let said = before.taking(plan: file.plan, sessions: file.sessions, now: Phone.monday, from: Phone.tuesday)
        #expect(said == PhoneStore.Taking(goesOn: true, added: 2, replaced: 2, leftOut: 1))
        // Asking what it would do changes nothing.
        #expect(try await phone.store.read().sessions.count == 3)

        let did = try await phone.store.take(plan: file.plan, sessions: file.sessions, now: Phone.monday, from: Phone.tuesday)
        #expect(did == said)
        // The same plan under its new name, with what was run of it.
        #expect(try await phone.store.read().plans.map(\.id) == before.plans.map(\.id))
        let plans = try await phone.client.fetchAllPlans()
        #expect(plans.map(\.name) == ["Made-up plan, changed"])
        #expect(plans.first?.progress?.runsCompleted == 1)
        #expect(plans.first?.progress?.runsTotal == 3)
        // The two that were to come leave the watch, and the new ones wait for it.
        #expect(try await phone.client.fetchPendingActions().count == 2)
        #expect(try await phone.client.fetchQueue().map(\.displayName) == ["Easy 2", "Easy 3"])
    }

    @Test("A session goes to the treadmill and back, with its day and its steps as they were")
    func treadmill() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05"])
        let session = try #require(try await phone.putOnWatch().first)

        let indoors = try await phone.client.setSessionLocation(id: session.id, to: "indoor")
        #expect(indoors.id == session.id)
        #expect(indoors.location == "indoor")
        let kept = try #require(try await phone.client.fetchScheduledQueue(from: Phone.monday).first)
        #expect(kept.location == "indoor")
        #expect(kept.scheduledDate == session.scheduledDate)
        #expect(kept.displayName == session.displayName)
        #expect(kept.blocks.count == session.blocks.count)

        #expect(try await phone.client.setSessionLocation(id: session.id, to: "outdoor").location == "outdoor")
        #expect(try await phone.store.read().sessions.first?.composition.location == "outdoor")
    }

    @Test("A plan that is over is closed, and what was said about it waits for the next briefing")
    func closeAPlan() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05"])
        let session = try #require(try await phone.putOnWatch().first)
        try await phone.client.markPlanWorkoutCompleted(id: session.id)
        let plan = try #require(try await phone.client.fetchActivePlans().first)

        let closed = try await phone.client.completePlan(id: plan.id, feedback: " Loved the long runs. ", rating: 4)
        #expect(closed.plan.status == "completed")
        #expect(closed.nextPlan == nil)
        #expect(try await phone.client.fetchActivePlans().isEmpty)
        let notes = try await phone.store.read().notes ?? []
        #expect(notes.map(\.summary) == ["Finished the plan \"Made-up plan\", rated 4 of 5"])
        #expect(notes.first?.body == "Loved the long runs.")
        #expect(PlanBriefing.told(notes, at: Phone.monday) == ["Finished the plan \"Made-up plan\", rated 4 of 5. Loved the long runs."])

        // Closed already: as a server answers a plan another device closed.
        await #expect(throws: WorkoutAPIError.self) {
            try await phone.client.completePlan(id: plan.id, feedback: nil, rating: nil)
        }
        #expect(try await phone.store.read().notes?.count == 1)
    }

    @Test("Why a run differed from its session is kept with the run, through its next upload")
    func runThatDiffered() async throws {
        let phone = Phone()
        defer { phone.close() }
        try await phone.take(days: ["2027-01-05"])
        let session = try #require(try await phone.putOnWatch().first)
        let run = UUID()
        _ = try await phone.client.send(data: upload(run, session: session.id, metres: 3000))

        let short = PlanDeviation(kind: .shorter, measure: .distance, planned: 5000, actual: 3000, estimated: false)
        // The comparison first, then the athlete's answer.
        let noted = try await phone.client.sendPlanDeviation(
            workoutId: run, deviation: short, sessionName: "Easy 1", reason: nil, note: nil
        )
        #expect(noted?.deviation == short)
        #expect(noted?.reason == nil)
        let answered = try await phone.client.sendPlanDeviation(
            workoutId: run, deviation: short, sessionName: "Easy 1", reason: "tired", note: "Heavy legs"
        )
        #expect(answered?.reason == "tired")

        // The run goes again, and the comparison after it: the answer stays.
        _ = try await phone.client.send(data: upload(run, session: session.id, metres: 3000))
        let again = try await phone.client.sendPlanDeviation(
            workoutId: run, deviation: short, sessionName: "Easy 1", reason: nil, note: nil
        )
        #expect(again?.reason == "tired")
        #expect(again?.note == "Heavy legs")
        #expect(try await phone.client.fetchWorkoutContext(id: run)?.planDeviation?.reason == "tired")

        // Something else differs now: the old answer was about the other thing.
        let long = PlanDeviation(kind: .longer, measure: .distance, planned: 5000, actual: 7000, estimated: false)
        #expect(try await phone.client.sendPlanDeviation(
            workoutId: run, deviation: long, sessionName: "Easy 1", reason: nil, note: nil
        )?.reason == nil)

        // It matches after all.
        try await phone.client.deletePlanDeviation(workoutId: run)
        #expect(try await phone.store.read().runs.first?.deviation == nil)

        // A run that counts for no session has nothing to differ from.
        let free = UUID()
        _ = try await phone.client.send(data: upload(free, session: nil))
        #expect(try await phone.client.sendPlanDeviation(
            workoutId: free, deviation: short, sessionName: "Easy 1", reason: nil, note: nil
        ) == nil)
    }

    @Test("A route it doesn't have is one an older server doesn't have")
    func unknownRoute() async throws {
        let phone = Phone()
        defer { phone.close() }
        #expect(try await phone.client.fetchMetricsUsual() == nil)
        #expect(try await phone.client.fetchDataCoverage() == nil)
        await #expect(throws: WorkoutAPIError.self) { try await phone.client.fetchShoes() }
    }

    @MainActor
    @Test("The first questions' answers are saved, and answered again they are the same notes")
    func firstQuestions() async throws {
        let phone = Phone()
        defer { phone.close() }
        let model = OnboardingModel(
            apiClient: phone.client, healthMetricsSyncer: HealthMetricsSyncer(apiClient: phone.client),
            sharingOnly: false, asksWhatToShare: false
        )
        model.goal = .halfMarathon
        model.thirtyMin = .yes
        model.toggleInjury(.achilles)
        model.selectedDays = [2, 4, 7]
        model.trainTime = .morning

        await model.seedNotes(mondayFirst: true)
        #expect(model.writeState == .success)
        let kept = try await phone.client.fetchPlanNotes(conversationId: "ios-onboarding")
        #expect(Set(kept.map(\.summary)) == [
            "Goal: half marathon — no target date yet (set in app onboarding)",
            "Says they can run 30 min continuously (app onboarding)",
            "Injury history: achilles",
            "Available to train Tue/Thu/Sun, prefers mornings (app onboarding)",
        ])
        // The weightiest first, as a server lists them.
        #expect(kept.map(\.importance) == [3, 3, 2, 2])

        // Gone through again with another goal: reworded, not doubled.
        model.goal = .tenK
        await model.seedNotes(mondayFirst: true)
        #expect(model.writeState == .success)
        let again = try await phone.client.fetchPlanNotes(conversationId: "ios-onboarding")
        #expect(again.count == 4)
        let goal = again.first { $0.kind == "decision" }
        #expect(goal?.summary == "Goal: 10K — no target date yet (set in app onboarding)")
        #expect(goal?.body == "Playbook goal: 10k.")
        #expect(goal?.id == kept.first { $0.kind == "decision" }?.id)
        // A note changed without a body keeps the one it had.
        let reworded = try await phone.client.updatePlanNote(
            id: try #require(goal?.id), PlanNoteUpdate(summary: "Goal: 10K on 2027-05-02 (set in app onboarding)", body: nil)
        )
        #expect(reworded.body == "Playbook goal: 10k.")

        // The next launch reads them from the file.
        #expect(try await PhoneStore(file: phone.file).read().notes?.count == 4)
    }

    @MainActor
    @Test("Time away is kept once, read back by the app, and can be taken back")
    func timeAway() async throws {
        let phone = Phone()
        defer { phone.close() }
        let trip = TimeAway(
            first: SetbackDay(text: "2027-01-11"), last: SetbackDay(text: "2027-01-17"), canRun: false,
            text: "Made-up trip", token: "made-up"
        )
        let away = TimeAwayStore(apiClient: phone.client)
        try await away.save(trip)
        // Tried again after an answer that got lost: not written twice.
        try await TimeAwayStore(apiClient: phone.client).save(trip)
        #expect(try await phone.client.fetchPlanNotes(kind: "life_context").count == 1)
        #expect(try await phone.client.fetchPlanNotes(kind: "decision").isEmpty)

        let nextLaunch = TimeAwayStore(apiClient: phone.client)
        await nextLaunch.load()
        #expect(nextLaunch.periods == [trip])

        // One that is over is no longer listed.
        try await phone.client.createPlanNote(PlanNoteCreate(
            kind: "life_context", summary: "Away on 2026-12-01 (planned, not ill). No running there.", body: nil,
            importance: 3, conversationId: "made-up-and-over", expiresAt: Phone.monday.addingTimeInterval(-86_400)
        ))
        #expect(try await phone.client.fetchPlanNotes(conversationId: "made-up-and-over").isEmpty)
        #expect(try await phone.client.fetchPlanNotes(kind: "life_context").count == 1)

        try await nextLaunch.remove(trip)
        #expect(nextLaunch.periods.isEmpty)
        #expect(try await phone.client.fetchPlanNotes(kind: "life_context").isEmpty)
        // Already gone is what was asked for.
        let note = try await phone.client.createPlanNote(trip.note)
        try await phone.client.deletePlanNote(id: note.id)
        try await phone.client.deletePlanNote(id: note.id)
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

    @Test("A file from before the notes were kept still reads, and takes one")
    func beforeNotes() async throws {
        let file = place()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let account = try await PhoneStore(file: file).read().account
        var old = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(old["notes"] == nil)
        old["consent"] = ["workouts"]
        try JSONSerialization.data(withJSONObject: old).write(to: file)

        let store = PhoneStore(file: file)
        #expect(try await store.read().account == account)
        #expect(try await store.read().notes == nil)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        try await store.change {
            $0.notes = ($0.notes ?? []) + [PhoneStore.Note(kind: "decision", summary: "Made up", importance: 2, written: at)]
        }
        #expect(try await PhoneStore(file: file).read().notes?.map(\.summary) == ["Made up"])
        #expect(try await PhoneStore(file: file).read().consent == ["workouts"])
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
