//
//  TreadmillRunTests.swift
//  OpenHealthSyncTests
//
//  A planned run moved to a treadmill: what the server is sent
//  (Models/TreadmillRun.swift), also when something else changes the session
//  at the same time (SessionTurns), what the watch gets of it
//  (WorkoutCompositionBuilder) and how it takes the old version's place
//  (Managers/SessionSwap.swift).
//

import Foundation
import HealthKit
import SwiftData
import Synchronization
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite("A run on a treadmill")
struct TreadmillRunTests {
    private let id = UUID(uuidString: "6E0B8E0C-3B0B-4B57-9A35-1B0E3B8E2A11")!

    private func composition(
        activity: String = "running", location: String = "outdoor",
        goal: String = #"{"type":"distance","value":1,"unit":"kilometers"}"#, alert: String = "null"
    ) throws -> QueuedWorkoutComposition {
        try WorkoutAPIClient.decoder.decode(QueuedWorkoutComposition.self, from: Data("""
        {"id":"\(id.uuidString)","displayName":"Repeats","activityType":"\(activity)","location":"\(location)",
         "scheduledDate":"2027-03-01T07:00:00Z",
         "warmup":{"goal":\(goal),"alert":\(alert)},
         "blocks":[{"iterations":3,"steps":[{"purpose":"work","goal":\(goal),"alert":\(alert)}]}],
         "cooldown":{"goal":\(goal),"alert":\(alert)}}
        """.utf8))
    }

    // MARK: What the watch gets

    private let pace = #"{"type":"speed","min":3,"max":3.3,"unit":"metersPerSecond"}"#
    private let cadence = #"{"type":"cadence","min":165,"max":180}"#

    @Test("What WorkoutKit offers a run indoors: distance, time, pace and heart rate, not cadence or power")
    func indoorSupport() {
        func goal(_ goal: WorkoutGoal) -> Bool {
            CustomWorkout.supportsGoal(goal, activity: .running, location: .indoor)
        }
        func alert(_ alert: any WorkoutAlert, _ location: HKWorkoutSessionLocationType = .indoor) -> Bool {
            CustomWorkout.supportsAlert(alert, activity: .running, location: location)
        }
        #expect(goal(.open) && goal(.distance(5, .kilometers)) && goal(.time(600, .seconds)))
        #expect(alert(.speed(3...3.3, unit: .metersPerSecond, metric: .current)))
        #expect(alert(.heartRate(130...150)) && alert(.heartRate(zone: 2)))
        #expect(!alert(.cadence(165...180)) && alert(.cadence(165...180), .outdoor))
        #expect(!alert(.power(200...250, unit: .watts)) && alert(.power(200...250, unit: .watts), .outdoor))
    }

    @Test("A session keeps its steps and pace indoors, and loses only a target the watch doesn't have there")
    func built() throws {
        let paced = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(location: "indoor", alert: pace))
        #expect(paced.location == .indoor)
        #expect(paced.blocks.first?.steps.first?.step.alert is SpeedRangeAlert)

        let outdoors = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(alert: cadence))
        #expect(outdoors.blocks.first?.steps.first?.step.alert is CadenceRangeAlert)
        #expect(outdoors.hasTargetsOnlyOutdoors)

        let indoors = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(location: "indoor", alert: cadence))
        #expect(indoors.blocks.map(\.iterations) == [3])
        #expect(indoors.blocks.first?.steps.first?.step == WorkoutStep(goal: .distance(1, .kilometers)))
        #expect(indoors.warmup?.alert == nil && indoors.cooldown?.alert == nil)
        #expect(!indoors.hasTargetsOnlyOutdoors)

        let power = #"{"type":"power","min":200,"max":250,"unit":"watts"}"#
        let withPower = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(location: "indoor", alert: power))
        #expect(withPower.blocks.first?.steps.first?.step == WorkoutStep(goal: .distance(1, .kilometers)))
        #expect(try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(alert: power)).hasTargetsOnlyOutdoors)
    }

    /// WorkoutKit stops the app on these, wherever the run is.
    @Test("An energy goal or a power zone on a run doesn't stop the app", arguments: ["outdoor", "indoor"])
    func neverSupported(location: String) throws {
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(
            location: location, goal: #"{"type":"energy","value":100,"unit":"kilocalories"}"#,
            alert: #"{"type":"powerZone","zone":2}"#
        ))
        #expect(workout.blocks.first?.steps.first?.step == WorkoutStep(goal: .open))
        #expect(workout.warmup?.goal == .open)
    }

    // MARK: The athlete's choice

    @Test("The coach's new version of a session stays on the treadmill; a ride with the same id doesn't")
    func survivesAnEdit() throws {
        #expect(try composition().asRun([id: true]).isIndoor)
        #expect(try !composition().asRun([:]).isIndoor)
        #expect(try !composition(activity: "cycling").asRun([id: true]).isIndoor)
        // Planned indoors by the coach, and taken outdoors by the athlete.
        #expect(try composition(location: "indoor").asRun([:]).isIndoor)
        #expect(try composition(location: "indoor").asRun([id: false]).location == "outdoor")
    }

    @Test("The choice is kept between launches and forgotten once the session is behind us")
    func stored() throws {
        let name = "TreadmillRunTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let other = UUID()

        var sessions = TreadmillSessions(defaults: defaults)
        sessions.set(id, true)
        sessions.set(other, true)
        #expect(TreadmillSessions(defaults: defaults).choices == [id: true, other: true])
        sessions.keep(only: [id])
        #expect(TreadmillSessions(defaults: defaults).choices == [id: true])
        sessions.set(id, false)
        #expect(TreadmillSessions(defaults: defaults).choices == [id: false])
        sessions.forget(id)
        #expect(TreadmillSessions(defaults: defaults).choices.isEmpty)
    }

    // MARK: The server's row

    /// As `PATCH /api/queue/{id}` answers: the session in it goes by another
    /// id, and has things in it this app doesn't know.
    private func row(status: String = "synced") -> String {
        """
        {"id":"\(id.uuidString.lowercased())","activity_type":"running","title":"Repeats","status":"\(status)",
         "scheduled_date":"2027-03-02T07:00:00Z","plan_id":null,
         "workout_data":{"id":"00000000-0000-4000-8000-000000000001","displayName":"Repeats","activityType":"running",
          "location":"outdoor","scheduledDate":"2027-03-01T07:00:00Z","surface":{"kind":"track","laps":[1,2.5,true,null]},
          "blocks":[{"iterations":1,"steps":[{"purpose":"work","goal":{"type":"distance","value":8.4,"unit":"kilometers"}}]}]}}
        """
    }

    @Test("Only where the run is done changes on the server")
    func sent() async throws {
        let answer = row()
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: answer) }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        let session = try await client.setSessionLocation(id: id, to: "indoor")

        #expect(session.id == id)
        #expect(session.isIndoor)
        let requests = server.requests
        #expect(requests.map(\.method) == ["PATCH", "PATCH"])
        #expect(Set(requests.map(\.path)) == ["/api/queue/\(id.uuidString)"])
        #expect(requests.first?.body == "{}")

        let sent = try JSONDecoder().decode([String: JSONValue].self, from: Data(try #require(requests.last).body.utf8))
        #expect(Set(sent.keys) == ["workoutData", "scheduledDate"])
        #expect(sent["scheduledDate"] == .string("2027-03-02T07:00:00Z"))
        guard case .object(var workout)? = sent["workoutData"],
              case .object(let before)? = try JSONDecoder().decode([String: JSONValue].self, from: Data(answer.utf8))["workout_data"]
        else {
            Issue.record("No session was sent")
            return
        }
        #expect(workout["location"] == .string("indoor"))
        workout["location"] = .string("outdoor")
        #expect(workout == before)
    }

    @Test("A session that is done or skipped is left alone", arguments: ["completed", "skipped"])
    func notStillToDo(status: String) async throws {
        let answer = row(status: status)
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: answer) }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        await #expect(throws: WorkoutAPIError.self) { try await client.setSessionLocation(id: id, to: "indoor") }
        #expect(server.requests.map(\.body) == ["{}"])
    }

    // MARK: Changes that meet

    /// One session in the queue of a server that does as v0.1.54 does with a
    /// change of its row, a move, and an edit of the coach's that the phone
    /// acknowledges.
    private final class Queue: Sendable {
        enum Write { case answers, savesAndHangsUp, hangsUp, savesAndGoesAway }
        struct State {
            var session: [String: JSONValue]
            var edit: [String: JSONValue]?
            var gone = false
        }
        let state: Mutex<State>
        let id: UUID
        let write: Write

        init(_ id: UUID, write: Write = .answers) {
            self.id = id
            self.write = write
            state = Mutex(State(session: Self.session(id, "Before", location: "outdoor")))
        }

        static func session(_ id: UUID, _ name: String, location: String) -> [String: JSONValue] {
            let step: JSONValue = .object(["purpose": .string("work"), "goal": .object(["type": .string("open")])])
            return [
                "id": .string(id.uuidString), "displayName": .string(name), "activityType": .string("running"),
                "location": .string(location), "scheduledDate": .string("2027-03-01T07:00:00Z"),
                "blocks": .array([.object(["iterations": .integer(1), "steps": .array([step])])]),
            ]
        }

        func coachEdits(location: String) {
            state.withLock {
                $0.edit = [
                    "id": .string(UUID().uuidString), "workoutId": .string(id.uuidString), "action": .string("edit"),
                    "composition": .object(Self.session(id, "After", location: location)),
                ]
            }
        }

        subscript(_ key: String) -> JSONValue? { state.withLock { $0.session[key] } }

        func answer(_ request: LocalHTTPServer.Request) -> LocalHTTPServer.Answer {
            func respond(_ value: JSONValue, after: Duration = .zero) -> LocalHTTPServer.Answer {
                let body = (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) }
                return .respond(status: 200, body: body ?? "", after: after)
            }
            let sent = (try? JSONDecoder().decode([String: JSONValue].self, from: Data(request.body.utf8))) ?? [:]
            return state.withLock { state in
                guard !state.gone else { return .hangUp }
                switch request.method {
                case "GET" where request.path.hasSuffix("/actions"):
                    return respond(.array(state.edit.map { [.object($0)] } ?? []))
                case "DELETE":
                    if case .object(let edited)? = state.edit?["composition"] { state.session = edited }
                    state.edit = nil
                    return respond(.object([:]))
                case "POST":
                    state.session["scheduledDate"] = sent["newDate"]
                    return respond(.object([:]))
                case "PATCH":
                    if case .object(let session)? = sent["workoutData"] {
                        if write != .hangsUp { state.session = session }
                        if write == .savesAndGoesAway { state.gone = true }
                        if write != .answers { return .hangUp }
                    }
                    let row: JSONValue = .object([
                        "id": .string(id.uuidString), "status": .string("synced"),
                        "scheduled_date": state.session["scheduledDate"] ?? .null, "workout_data": .object(state.session),
                    ])
                    return respond(row, after: .milliseconds(300))
                default:
                    return .respond(status: 404, body: "{}")
                }
            }
        }
    }

    @MainActor
    private func manager(on server: LocalHTTPServer) -> WorkoutScheduleManager {
        WorkoutScheduleManager(apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))
    }

    @MainActor
    private func forgetChoice(_ id: UUID) {
        var sessions = TreadmillSessions()
        sessions.forget(id)
    }

    /// The switch reads the session and writes it back whole.
    @MainActor
    @Test("An edit of the coach's taken up while the switch saves isn't overwritten")
    func editMeanwhile() async throws {
        let id = UUID()
        let queue = Queue(id)
        queue.coachEdits(location: "outdoor")
        let server = try await LocalHTTPServer { queue.answer($0) }
        defer { server.stop(); forgetChoice(id) }
        let manager = manager(on: server)

        let change = Task { try await manager.setTreadmill(true, forSession: id) }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await manager.syncEditsAndDeletes()
        _ = try await change.value

        #expect(queue["displayName"] == .string("After"))
        #expect(queue["location"] == .string("indoor"))
        let requests = server.requests
        let written = try #require(requests.firstIndex { $0.body.contains("workoutData") })
        #expect(try #require(requests.firstIndex { $0.method == "DELETE" }) > written)
    }

    @MainActor
    @Test("A run moved while the switch saves keeps its new day")
    func moveMeanwhile() async throws {
        let id = UUID()
        let queue = Queue(id)
        let server = try await LocalHTTPServer { queue.answer($0) }
        defer { server.stop(); forgetChoice(id) }
        let manager = manager(on: server)
        let container = try ModelContainer(
            for: WorkoutFeedback.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let info = MissedWorkoutInfo(id: id, displayName: "Before", scheduledDate: try composition().scheduledDate)

        let change = Task { try await manager.setTreadmill(true, forSession: id) }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        _ = try await manager.moveUpcoming(
            info, to: info.scheduledDate.addingTimeInterval(86_400), reason: .other, note: nil, skipping: [],
            modelContext: container.mainContext
        )
        _ = try await change.value

        #expect(queue["scheduledDate"] == .string("2027-03-02T07:00:00Z"))
        #expect(queue["location"] == .string("indoor"))
    }

    @MainActor
    @Test("Outdoors again stays so when the coach's edit was written while the run was indoors")
    func outdoorsAgain() async throws {
        let id = UUID()
        let queue = Queue(id)
        let server = try await LocalHTTPServer { queue.answer($0) }
        defer { server.stop(); forgetChoice(id) }
        let manager = manager(on: server)

        _ = try await manager.setTreadmill(true, forSession: id)
        queue.coachEdits(location: "indoor")
        _ = try await manager.setTreadmill(false, forSession: id)
        await manager.syncEditsAndDeletes()

        #expect(queue["displayName"] == .string("After"))
        #expect(queue["location"] == .string("outdoor"))
        #expect(manager.isOnTreadmill(id) == false)
    }

    @Test("A write without an answer is looked up: saved, not saved, or not known")
    func noAnswer() async throws {
        func change(_ write: Queue.Write) async throws -> QueuedWorkoutComposition {
            let queue = Queue(id, write: write)
            let server = try await LocalHTTPServer { queue.answer($0) }
            defer { server.stop() }
            return try await WorkoutAPIClient(baseURL: server.url, apiKey: "made-up").setSessionLocation(id: id, to: "indoor")
        }
        #expect(try await change(.savesAndHangsUp).isIndoor)
        await #expect(throws: URLError.self) { try await change(.hangsUp) }
        await #expect(throws: SessionLocationUnclear.self) { try await change(.savesAndGoesAway) }
    }

    @Test("A session that took long to read is read again before it is written")
    func readAgain() async throws {
        let queue = Queue(id)
        let server = try await LocalHTTPServer { queue.answer($0) }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        _ = try await client.setSessionLocation(id: id, to: "indoor", freshFor: .milliseconds(100))
        #expect(server.requests.map { $0.body == "{}" } == [true, true, true, false])
        // Nothing to change, so nothing is written over what is there.
        _ = try await client.setSessionLocation(id: id, to: "indoor")
        #expect(server.requests.count == 5)
    }

    @MainActor
    @Test("Changes to one session take turns, also after one that failed; another session doesn't wait")
    func turns() async throws {
        let turns = SessionTurns()
        var order: [String] = []
        let first = Task {
            try await turns.run(id) {
                order.append("first")
                try await Task.sleep(for: .milliseconds(200))
                order.append("first ends")
                throw CancellationError()
            }
        }
        while order.isEmpty { await Task.yield() }
        let second = Task { await turns.run(id) { order.append("second") } }
        let third = Task { await turns.run(id) { order.append("third") } }
        await turns.run(UUID()) { order.append("other") }
        await #expect(throws: CancellationError.self) { try await first.value }
        await second.value
        await third.value
        #expect(order == ["first", "other", "first ends", "second", "third"])
    }

    // MARK: On the watch

    /// A schedule that can turn a session away, and remembers the most
    /// versions of one it ever held.
    private final class Schedule: SessionSchedule {
        struct State {
            var sessions: [ScheduledWorkoutPlan]
            var refuses: HKWorkoutSessionLocationType?
            var most = 1
        }
        let state: Mutex<State>

        init(_ sessions: [ScheduledWorkoutPlan], refuses: HKWorkoutSessionLocationType? = nil) {
            state = Mutex(State(sessions: sessions, refuses: refuses))
        }

        var scheduledWorkouts: [ScheduledWorkoutPlan] { get async { state.withLock { $0.sessions } } }

        func schedule(_ workout: WorkoutPlan, at date: DateComponents) async {
            state.withLock { state in
                if case .custom(let custom) = workout.workout, custom.location == state.refuses { return }
                state.sessions.append(ScheduledWorkoutPlan(workout, date: date))
                state.most = max(state.most, state.sessions.count)
            }
        }

        func remove(_ workout: WorkoutPlan, at date: DateComponents) async {
            state.withLock { $0.sessions.removeAll { $0.plan.id == workout.id && $0.date == date } }
        }
    }

    private let day = DateComponents(year: 2027, month: 3, day: 1, hour: 7, minute: 0)

    private func plan(_ location: String) throws -> WorkoutPlan {
        WorkoutPlan(.custom(try WorkoutCompositionBuilder.buildCustomWorkout(from: composition(location: location))), id: id)
    }

    @Test("The indoor version takes the outdoor one's place, under the same id and on the same day")
    func swapped() async throws {
        let schedule = Schedule([ScheduledWorkoutPlan(try plan("outdoor"), date: day)])
        // The day the phone remembers is not always the one the watch has.
        let remembered = DateComponents(year: 2027, month: 2, day: 27, hour: 7, minute: 0)
        #expect(await SessionSwap.replace(with: try plan("indoor"), at: remembered, in: schedule))
        #expect(await schedule.scheduledWorkouts == [ScheduledWorkoutPlan(try plan("indoor"), date: day)])
        #expect(schedule.state.withLock { $0.most } == 1)
    }

    @Test("A watch that refuses the new version keeps the one it had")
    func refused() async throws {
        let before = ScheduledWorkoutPlan(try plan("outdoor"), date: day)
        let schedule = Schedule([before], refuses: .indoor)
        #expect(await !SessionSwap.replace(with: try plan("indoor"), at: day, in: schedule))
        #expect(await schedule.scheduledWorkouts == [before])
    }

    @Test("A session the watch ticked off stays as it was run, and one it doesn't have isn't added")
    func leftAlone() async throws {
        var done = ScheduledWorkoutPlan(try plan("outdoor"), date: day)
        done.complete = true
        let schedule = Schedule([done])
        #expect(await !SessionSwap.replace(with: try plan("indoor"), at: day, in: schedule))
        #expect(await schedule.scheduledWorkouts == [done])

        let empty = Schedule([])
        #expect(await !SessionSwap.replace(with: try plan("indoor"), at: day, in: empty))
        #expect(await empty.scheduledWorkouts.isEmpty)
    }
}
