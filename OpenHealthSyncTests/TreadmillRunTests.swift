//
//  TreadmillRunTests.swift
//  OpenHealthSyncTests
//
//  A planned run moved to a treadmill: what the server is sent
//  (Models/TreadmillRun.swift), what the watch gets of it
//  (WorkoutCompositionBuilder) and how it takes the old version's place
//  (Managers/SessionSwap.swift).
//

import Foundation
import HealthKit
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
        #expect(try composition().asRun(onTreadmill: [id]).isIndoor)
        #expect(try !composition().asRun(onTreadmill: []).isIndoor)
        #expect(try !composition(activity: "cycling").asRun(onTreadmill: [id]).isIndoor)
        // Planned indoors by the coach.
        #expect(try composition(location: "indoor").asRun(onTreadmill: []).isIndoor)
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
        #expect(TreadmillSessions(defaults: defaults).ids == [id, other])
        sessions.keep(only: [id])
        #expect(TreadmillSessions(defaults: defaults).ids == [id])
        sessions.set(id, false)
        #expect(TreadmillSessions(defaults: defaults).ids.isEmpty)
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
