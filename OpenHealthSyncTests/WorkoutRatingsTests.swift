//
//  WorkoutRatingsTests.swift
//  OpenHealthSyncTests
//
//  Which workouts go to the server once more because the athlete rated them
//  after they were sent (Models/WorkoutRatings.swift).
//

import Foundation
import HealthKit
import Testing
@testable import OpenHealthSync

@Suite("Workout ratings")
struct WorkoutRatingsTests {
    private let strength = UUID(), run = UUID(), swim = UUID()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    private func sent(_ ratings: [UUID: Double?]) -> RatingsSent {
        var sent = RatingsSent()
        for (id, rating) in ratings { sent.note(rating, for: id) }
        return sent
    }

    // MARK: - What counts as an effort

    @Test("An effort from 1 to 10 is kept as it is", arguments: [1, 5.5, 10])
    func onTheScale(_ value: Double) {
        #expect(EffortScale.score(value) == value)
    }

    @Test("A figure off the scale is no effort", arguments: [0, 0.5, -1, 10.5, .nan, .infinity])
    func offTheScale(_ value: Double) {
        #expect(EffortScale.score(value) == nil)
    }

    @Test("No figure is no effort")
    func none() {
        #expect(EffortScale.score(nil) == nil)
    }

    // MARK: - Which go again

    @Test("A rating given after the workout was sent, and only that workout")
    func ratedLater() {
        let sent = sent([strength: nil, run: 6, swim: nil])
        #expect(sent.changed([strength, run, swim], inHealth: [strength: 7, run: 6]) == [strength])
    }

    @Test("Another rating than the workout went with")
    func changed() {
        #expect(sent([run: 6]).changed([run], inHealth: [run: 8]) == [run])
    }

    @Test("Once it has gone, it doesn't go again")
    func once() {
        var sent = sent([strength: nil])
        sent.note(7, for: strength)
        #expect(sent.changed([strength], inHealth: [strength: 7]).isEmpty)
    }

    @Test("What the server rounds to one decimal is the same rating")
    func rounded() {
        #expect(sent([run: 6.3]).changed([run], inHealth: [run: 6.33]).isEmpty)
    }

    @Test("A rating taken away, while others can be read")
    func takenAway() {
        #expect(sent([run: 6, swim: 4]).changed([run, swim], inHealth: [swim: 4]) == [run])
    }

    @Test("All ratings gone at once is Health not being shared, not the athlete taking them away")
    func notShared() {
        #expect(sent([run: 6, swim: 4]).changed([run, swim], inHealth: [:]).isEmpty)
    }

    @Test("A workout nothing is known of doesn't go")
    func unknown() {
        #expect(RatingsSent().changed([run], inHealth: [run: 6]).isEmpty)
    }

    // MARK: - Workouts sent before the app kept this

    @Test("After the update a recent workout goes only when the server lacks its rating")
    func firstPass() {
        var sent = RatingsSent()
        let ratings = [strength: 7.0, run: 6]
        sent.learn(
            [(strength, daysAgo(3)), (run, daysAgo(2)), (swim, daysAgo(1))],
            listed: [strength: Double?.none, run: 6, swim: Double?.none], inHealth: ratings, now: now
        )
        #expect(sent.changed([strength, run, swim], inHealth: ratings) == [strength])
    }

    @Test("After the update an old workout stays as it is, until its rating changes")
    func firstPassOld() {
        var sent = RatingsSent()
        sent.learn([(strength, daysAgo(60))], listed: [strength: Double?.none], inHealth: [strength: 7], now: now)
        #expect(sent.changed([strength], inHealth: [strength: 7]).isEmpty)
        #expect(sent.changed([strength], inHealth: [strength: 8]) == [strength])
    }

    @Test("A workout the server doesn't list stays as it is")
    func notListed() {
        var sent = RatingsSent()
        sent.learn([(run, daysAgo(1))], listed: [:], inHealth: [run: 6], now: now)
        #expect(sent.knows(run))
        #expect(sent.changed([run], inHealth: [run: 6]).isEmpty)
    }

    @Test("What was noted when a workout went is not overwritten by the server's list")
    func keepsWhatIsKnown() {
        var sent = sent([run: 6])
        sent.learn([(run, daysAgo(1))], listed: [run: 3], inHealth: [run: 6], now: now)
        #expect(sent.changed([run], inHealth: [run: 6]).isEmpty)
    }

    @Test("Kept between launches, a workout without a rating too")
    func kept() {
        let defaults = UserDefaults(suiteName: "WorkoutRatingsTests-\(UUID().uuidString)")!
        let before = sent([run: 6.5, swim: nil])
        before.save(in: defaults)
        #expect(RatingsSent(in: defaults) == before)
    }

    // MARK: - Never with less

    /// A workout as `GET /api/workouts/{id}` answers, with made-up values.
    private func answer(data: String, vo2Max: String = "null") -> Data {
        Data("""
        {"id": "\(run)", "activity_type": "running", "plan_workout_id": "\(strength)", "total_distance": 5000.0,
         "total_energy_burned": null, "effort_score": null, "vo2_max": \(vo2Max), "data": \(data)}
        """.utf8)
    }

    private func upload(_ recorded: Set<RecordedKind>) -> WorkoutUpload {
        WorkoutUpload(body: Data(), effortScore: 7, recorded: recorded)
    }

    @Test("What the server has of a workout, empty series and missing figures aside")
    func onServer() throws {
        let there = try #require(WorkoutOnServer(answer: answer(
            data: #"{"heartRate": [{"value": 140}], "route": [{"latitude": 1}], "power": [], "speed": null, "sourceName": "Watch"}"#
        )))
        #expect(there.planWorkoutId == strength)
        #expect(there.recorded == [.heartRate, .route, .distance])
        #expect(WorkoutOnServer(answer: Data("[]".utf8)) == nil)
    }

    @Test("A workout whose heart rate is no longer shared doesn't go again")
    func neverWithLess() throws {
        let there = try #require(WorkoutOnServer(answer: answer(data: #"{"heartRate": [{"value": 140}]}"#)))
        #expect(!there.isKept(by: upload([.distance]), sharing: .all))
        #expect(there.isKept(by: upload([.distance, .heartRate]), sharing: .all))
        // More than the server has is fine.
        #expect(there.isKept(by: upload([.distance, .heartRate, .route]), sharing: .all))
    }

    @Test("The VO2 max is only missed while Body is shared")
    func bodyNotShared() throws {
        let there = try #require(WorkoutOnServer(answer: answer(data: "{}", vo2Max: "48.5")))
        #expect(!there.isKept(by: upload([.distance]), sharing: .all))
        #expect(there.isKept(by: upload([.distance]), sharing: [.training, .activity]))
    }

    @Test("The cadence is only missed while Daily activity is shared")
    func activityNotShared() throws {
        let there = try #require(WorkoutOnServer(answer: answer(
            data: #"{"cadence": [{"value": 170}], "heartRate": [{"value": 140}]}"#
        )))
        let without = upload([.distance, .heartRate])
        #expect(!there.isKept(by: without, sharing: .all))
        #expect(!there.isKept(by: without, sharing: [.training, .activity]))
        #expect(there.isKept(by: without, sharing: [.training, .body]))
        // Anything else that would go missing still holds it back.
        #expect(!there.isKept(by: upload([.distance]), sharing: .required))
    }

    @Test("A workout that went without its cadence can go again with it")
    func activitySharedLater() throws {
        let there = try #require(WorkoutOnServer(answer: answer(data: "{}")))
        #expect(there.isKept(by: upload([.distance, .cadence]), sharing: .all))
    }

    @Test("What is read for a workout from another domain, only while that one is shared")
    func readForAWorkout() {
        let steps = HKQuantityType(.stepCount), vo2Max = HKQuantityType(.vo2Max)
        let training = DataDomains.training.sampleTypes
        #expect(DataDomains.required.workoutSampleTypes == training)
        #expect(DataDomains([.training, .activity]).workoutSampleTypes == training.union([steps]))
        #expect(DataDomains([.training, .body]).workoutSampleTypes == training.union([vo2Max]))
        #expect(DataDomains.all.workoutSampleTypes == training.union([steps, vo2Max]))
    }

    @Test("What an upload carries, by the names the server keeps it under")
    func carried() {
        let start = daysAgo(1)
        let workout = DetailedWorkout(
            id: run, planWorkoutId: nil, activityType: "running", startDate: start, endDate: now, duration: 1800,
            totalDistance: 5000, totalEnergyBurned: nil, source: "test", sourceName: nil, route: nil,
            heartRate: [TimeSeries(timestamp: start, value: 140)], cadence: [], power: nil, speed: nil,
            strideLength: nil, verticalOscillation: nil, groundContactTime: nil, splits: nil, activities: nil,
            events: nil, metadata: nil, effortScore: 7, estimatedEffortScore: 5, endHeartRate: nil,
            heartRateAfter1Min: nil, heartRateAfter2Min: nil, vo2Max: nil
        )
        #expect(workout.recorded == [.distance, .heartRate])
    }

    @Test("A workout deleted on the server is not there; a server out of order is not that")
    func fromServer() async throws {
        let body = String(decoding: answer(data: "{}"), as: UTF8.self)
        let there = try await LocalHTTPServer { _ in .respond(status: 200, body: body) }
        let gone = try await LocalHTTPServer { _ in .respond(status: 404, body: "{}") }
        let broken = try await LocalHTTPServer { _ in .respond(status: 500, body: "{}") }
        defer { [there, gone, broken].forEach { $0.stop() } }

        func client(_ server: LocalHTTPServer) -> WorkoutAPIClient { WorkoutAPIClient(baseURL: server.url, apiKey: "made-up") }
        #expect(try await client(there).fetchWorkout(id: run)?.recorded == [.distance])
        #expect(try await client(gone).fetchWorkout(id: run) == nil)
        await #expect(throws: WorkoutAPIError.self) { try await client(broken).fetchWorkout(id: run) }
    }

    @Test("An upload that lacks what the server has is held back; one the server doesn't have goes")
    func heldBack() async throws {
        let body = String(decoding: answer(data: #"{"heartRate": [{"value": 140}], "route": [{"latitude": 1}]}"#), as: UTF8.self)
        let there = try await LocalHTTPServer { _ in .respond(status: 200, body: body) }
        let gone = try await LocalHTTPServer { _ in .respond(status: 404, body: "{}") }
        let broken = try await LocalHTTPServer { _ in .respond(status: 500, body: "{}") }
        defer { [there, gone, broken].forEach { $0.stop() } }
        func client(_ server: LocalHTTPServer) -> WorkoutAPIClient { WorkoutAPIClient(baseURL: server.url, apiKey: "made-up") }

        // Reinstalled, and this time without sharing routes.
        let noRoute = upload([.distance, .heartRate])
        #expect(try await client(there).hasMore(of: run, than: noRoute, sharing: .all))
        #expect(try await !client(there).hasMore(of: run, than: upload([.distance, .heartRate, .route]), sharing: .all))
        #expect(try await !client(gone).hasMore(of: run, than: noRoute, sharing: .all))
        // Not known is not the same as nothing there.
        await #expect(throws: WorkoutAPIError.self) {
            _ = try await client(broken).hasMore(of: run, than: noRoute, sharing: .all)
        }

        // One that has everything needn't be asked about.
        let asked = there.requests.count
        #expect(try await !client(there).hasMore(of: run, than: upload(Set(RecordedKind.allCases)), sharing: .all))
        #expect(there.requests.count == asked)
    }

    @Test("The server's list says which workouts went without a rating")
    func list() throws {
        let row = #"{"id": "\#(UUID())", "plan_workout_id": null, "plan_link_manual": false, "effort_score": RATING}"#
        let rows = try ["6.5", "null"].map {
            try JSONDecoder().decode(WorkoutPlanLink.self, from: Data(row.replacingOccurrences(of: "RATING", with: $0).utf8))
        }
        #expect(rows.map(\.effortScore) == [6.5, nil])
    }
}
