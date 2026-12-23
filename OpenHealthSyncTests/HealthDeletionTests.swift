//
//  HealthDeletionTests.swift
//  OpenHealthSyncTests
//
//  What was deleted in Apple Health, on its way to the server
//  (Models/HealthRecordIndex.swift, Managers/HealthDeletionSync.swift).
//  Every sample and reading here is made up.
//

import Foundation
import HealthKit
import Synchronization
import Testing
@testable import OpenHealthSync

private let now = Date(timeIntervalSince1970: 1_800_000_000) // 15 January 2027, 08:00 UTC
private let amsterdam = TimeZone(identifier: "Europe/Amsterdam")!
private let auckland = TimeZone(identifier: "Pacific/Auckland")!
private let anchor = Data([1])

private func sleep(_ hoursAgo: Double, stage: String = "core", source: String = "made.up") -> SleepSamplePayload {
    let start = now.addingTimeInterval(-hoursAgo * 3600)
    return SleepSamplePayload(start: start, end: start.addingTimeInterval(1800), stage: stage, source: source)
}

@Suite("What was deleted in Health")
struct HealthRecordIndexTests {
    private let one = UUID(), two = UUID()
    private func figure(_ date: String) -> HealthRecordIndex.Figure { .init(value: .weight, date: date) }

    @Test("The first read only fills the list")
    func firstRead() {
        var index = HealthRecordIndex()
        index.noteSleep(added: [one: sleep(5)], deleted: [two], anchor: anchor)
        index.note(.weight, added: [one: now], deleted: [two], anchor: anchor, in: amsterdam)
        #expect(index.waitingSleep.isEmpty)
        #expect(index.waitingValues.isEmpty)
        #expect(index.sleepAnchor == anchor)
        #expect(index.anchor(for: .weight) == anchor)
        #expect(index.anchor(for: .vo2Max) == nil)
    }

    @Test("A deleted sample is known by what it was")
    func deletedSleep() {
        var index = HealthRecordIndex()
        index.noteSleep(added: [one: sleep(5), two: sleep(6)], deleted: [], anchor: anchor)
        index.noteSleep(added: [:], deleted: [one, UUID()], anchor: anchor)
        #expect(index.waitingSleep == [sleep(5)])
        #expect(Array(index.sleep.keys) == [two])
    }

    @Test("A sample whose double is still there, or comes with it, stays on the server")
    func sameSampleAnotherId() {
        var index = HealthRecordIndex()
        index.noteSleep(added: [one: sleep(5)], deleted: [], anchor: anchor)
        index.noteSleep(added: [two: sleep(5)], deleted: [one], anchor: anchor)
        #expect(index.waitingSleep.isEmpty)

        // Taken out in one read, and put back in the next.
        index.noteSleep(added: [:], deleted: [two], anchor: anchor)
        #expect(index.waitingSleep == [sleep(5)])
        index.noteSleep(added: [UUID(): sleep(5)], deleted: [], anchor: anchor)
        #expect(index.waitingSleep.isEmpty)
    }

    @Test("What this account never got from the phone is not taken from it")
    func beforeTheSignIn() {
        var index = HealthRecordIndex()
        index.noteSleep(added: [one: sleep(5)], deleted: [], anchor: anchor)
        index.noteSleep(added: [:], deleted: [one], anchor: anchor, mayGo: { _ in false })
        #expect(index.waitingSleep.isEmpty)

        index.note(.weight, added: [one: now], deleted: [], anchor: anchor, in: amsterdam)
        index.note(.weight, added: [:], deleted: [one], anchor: anchor, in: amsterdam, mayGo: { $0 > "2027-01-15" })
        #expect(index.waitingValues.isEmpty)
        #expect(index.values.isEmpty)
    }

    @Test("A day keeps the zone it was filed in")
    func zone() {
        var index = HealthRecordIndex()
        let evening = now.addingTimeInterval(8 * 3600) // 17:00 in Amsterdam, the 16th in Auckland
        index.note(.weight, added: [one: evening], deleted: [], anchor: anchor, in: auckland)
        index.note(.weight, added: [:], deleted: [one], anchor: anchor, in: amsterdam)
        #expect(index.waitingFigures(phone: amsterdam) == [figure("2027-01-16"): [amsterdam, auckland]])
        #expect(index.waitingFigures(phone: auckland) == [figure("2027-01-16"): [auckland]])
    }

    @Test("What to do about a day that lost a reading")
    func decisions() {
        var index = HealthRecordIndex()
        index.note(.weight, added: [one: now, two: now], deleted: [], anchor: anchor, in: amsterdam)
        index.note(.weight, added: [:], deleted: [one], anchor: anchor, in: amsterdam)
        let day = figure("2027-01-15")

        #expect(index.decide(day, readings: [.found(70)]) == .send(70))
        #expect(index.decide(day, readings: [.nothing, .found(70)]) == .send(70))
        #expect(index.decide(day, readings: [.closed]) == .wait)
        #expect(index.decide(day, readings: [.nothing, .closed]) == .wait)
        #expect(index.decide(day, readings: []) == .wait)
        // Another reading is on the list and Health shows none: permission off.
        #expect(index.decide(day, readings: [.nothing]) == .wait)

        index.note(.weight, added: [:], deleted: [two], anchor: anchor, in: amsterdam)
        #expect(index.decide(day, readings: [.nothing, .nothing]) == .clear)
        // One of another kind on that day is no reason to wait.
        index.note(.leanMass, added: [UUID(): now], deleted: [], anchor: anchor, in: amsterdam)
        #expect(index.decide(day, readings: [.nothing]) == .clear)
    }

    @Test("A reading put back on an emptied day is sent, however old the day")
    func putBack() {
        var index = HealthRecordIndex()
        index.note(.weight, added: [one: now], deleted: [], anchor: anchor, in: amsterdam)
        index.note(.weight, added: [:], deleted: [one], anchor: anchor, in: amsterdam)
        index.settle(sent: [], cleared: [figure("2027-01-15")])
        #expect(index.waitingValues.isEmpty)
        index.note(.weight, added: [two: now], deleted: [], anchor: anchor, in: amsterdam)
        #expect(index.waitingValues.map(\.figure) == [figure("2027-01-15")])
        #expect(index.emptied.isEmpty)
    }

    @Test("Only what is shared is kept")
    func consent() {
        var index = HealthRecordIndex()
        index.noteSleep(added: [one: sleep(5)], deleted: [], anchor: anchor)
        index.note(.weight, added: [one: now], deleted: [], anchor: anchor, in: amsterdam)
        var body = index
        body.keep(only: [.training, .body])
        #expect(body.sleep.isEmpty && body.sleepAnchor == nil && body.values.count == 1)
        index.keep(only: [.training, .recovery])
        #expect(index.values.isEmpty && index.anchor(for: .weight) == nil && index.sleep.count == 1)
    }

    @Test("What is too long ago goes, sleep first")
    func reach() {
        var index = HealthRecordIndex()
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        index.noteSleep(added: [one: sleep(24 * 80), two: sleep(24 * 100)], deleted: [], anchor: anchor)
        index.note(.weight, added: [one: ago(100), two: ago(400)], deleted: [], anchor: anchor, in: amsterdam)
        index.forget(before: now)
        #expect(Array(index.sleep.keys) == [one])
        #expect(Array(index.values.keys) == [one])
    }

    @Test("A server that doesn't know deletions is asked again hours later")
    func pause() {
        var index = HealthRecordIndex()
        #expect(index.mayAsk(at: now))
        index.serverKnowsDeletions(false, at: now)
        #expect(!index.mayAsk(at: now.addingTimeInterval(3600)))
        #expect(index.mayAsk(at: now.addingTimeInterval(6 * 3600)))
        // The clock was days ahead when that was written down.
        #expect(index.mayAsk(at: now.addingTimeInterval(-86_400)))
        index.serverKnowsDeletions(true, at: now)
        #expect(index.mayAsk(at: now))
    }

    @Test("A day's figure is worked out as the upload does")
    func figures() {
        let kilos = [71.0, 70].map { HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: $0) }
        #expect(HealthRecordIndex.Value.weight.figure(of: kilos) == 70)
        #expect(HealthRecordIndex.Value.weight.figure(of: []) == nil)
        let fat = [HKQuantity(unit: .percent(), doubleValue: 0.25)]
        #expect(HealthRecordIndex.Value.bodyFat.figure(of: fat) == 25)
        let vo2 = [44.0, 46].map { HKQuantity(unit: HKUnit(from: "ml/kg*min"), doubleValue: $0) }
        #expect(abs((HealthRecordIndex.Value.vo2Max.figure(of: vo2) ?? 0) - 45) < 0.001)
    }

    @Test("A correction names a column or gives it a value, never both")
    func corrections() throws {
        let rows = DailyHealthMetrics.corrections(
            sent: [.init(value: .weight, date: "2027-01-14"): 70, .init(value: .vo2Max, date: "2027-01-15"): 45],
            cleared: [.init(value: .leanMass, date: "2027-01-14"), .init(value: .bodyFat, date: "2027-01-14")]
        )
        let json = try #require(try JSONSerialization.jsonObject(
            with: WorkoutAPIClient.encoder.encode(HealthMetricsBulkPayload(metrics: rows))
        ) as? NSDictionary)
        #expect(json == ["metrics": [
            ["date": "2027-01-14", "weight": 70, "clear": ["body_fat_percentage", "lean_body_mass"]],
            ["date": "2027-01-15", "vo2_max": 45],
        ]])
    }

    @Test("An ordinary upload doesn't mention deletions")
    func plainUpload() throws {
        let data = try WorkoutAPIClient.encoder.encode(
            SleepSamplesUploadPayload(timezone: "Europe/Amsterdam", samples: [sleep(5)])
        )
        #expect(!String(decoding: data, as: UTF8.self).contains("deleted"))
    }
}

// MARK: - The whole way

/// Health as a test wants it: what the next read reports, and what is there.
nonisolated private final class MadeUpHealth: Sendable {
    struct State {
        var sleep: (added: [UUID: SleepSamplePayload], deleted: [UUID]) = ([:], [])
        var weights: (added: [UUID: Date], deleted: [UUID]) = ([:], [])
        var there: Set<SleepSamplePayload> = []
        var weight: Double?
        var locked = false
        var reads = 0
    }
    let state = Mutex(State())

    var source: HealthDeletionSync.Source {
        @Sendable func open<T>(_ read: (inout State) -> T) throws -> T {
            try state.withLock { state in
                if state.locked { throw HKError(.errorDatabaseInaccessible) }
                state.reads += 1
                return read(&state)
            }
        }
        return .init(
            sleep: { _, _ in try open { state in
                defer { state.sleep = ([:], []) }
                return .init(added: state.sleep.added, deleted: state.sleep.deleted, anchor: Data([1]))
            } },
            values: { value, _, _ in try open { state in
                guard value == .weight else { return .init(added: [:], deleted: [], anchor: Data([1])) }
                defer { state.weights = ([:], []) }
                return .init(added: state.weights.added, deleted: state.weights.deleted, anchor: Data([1]))
            } },
            sleepBetween: { _, _ in try open { $0.there } },
            reading: { _, _ in try open { $0.weight } }
        )
    }
}

@Suite("Passing on deletions")
struct HealthDeletionSyncTests {
    private let health = MadeUpHealth()
    private let store = HealthRecordStore(
        fileURL: URL.temporaryDirectory.appendingPathComponent("health-records-\(UUID().uuidString).plist")
    )
    private let night = UUID(), scale = UUID()

    private static let knows: @Sendable (LocalHTTPServer.Request) -> LocalHTTPServer.Answer = { request in
        request.path.contains("sleep")
            ? .respond(status: 200, body: #"{"received":0,"stored":0,"deleted":1,"days_updated":["2027-01-15"]}"#)
            : .respond(status: 200, body: #"{"upserted":1,"cleared":1}"#)
    }
    private static let old: @Sendable (LocalHTTPServer.Request) -> LocalHTTPServer.Answer = { request in
        request.path.contains("sleep")
            ? .respond(status: 422, body: #"{"detail":[]}"#)
            : .respond(status: 200, body: #"{"upserted":1}"#)
    }

    private func sync(_ server: LocalHTTPServer) -> HealthDeletionSync {
        HealthDeletionSync(
            source: health.source, store: store, apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        )
    }

    private func fill() {
        health.state.withLock {
            $0.sleep = ([night: sleep(5)], [])
            $0.weights = ([scale: now], [])
        }
    }

    private func delete() {
        health.state.withLock {
            $0.sleep = ([:], [night])
            $0.weights = ([:], [scale])
        }
    }

    @Test("Deleted sleep and a deleted weight leave the server, once")
    func deleted() async throws {
        let server = try await LocalHTTPServer(Self.knows)
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        #expect(server.requests.isEmpty)

        delete()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        #expect(server.requests.map(\.path) == ["/api/health/sleep/samples", "/api/health/metrics"])
        let sent = try server.requests.map {
            try #require(try JSONSerialization.jsonObject(with: Data($0.body.utf8)) as? NSDictionary)
        }
        #expect(sent.first == [
            "timezone": "Europe/Amsterdam", "samples": [],
            "deleted": [["start": "2027-01-15T03:00:00Z", "end": "2027-01-15T03:30:00Z", "stage": "core", "source": "made.up"]],
        ])
        #expect(sent.last == ["metrics": [["date": "2027-01-15", "clear": ["weight"]]]])

        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        #expect(server.requests.count == 2)
    }

    @Test("A weight doesn't go when Body is switched off while the sleep is on its way")
    func switchedOffMeanwhile() async throws {
        let shared = Mutex(DataDomains.all)
        let server = try await LocalHTTPServer { request in
            shared.withLock { $0 = [.training, .recovery] }
            return Self.knows(request)
        }
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        delete()
        await #expect(throws: CancellationError.self) {
            try await sync.run(domains: .all, shared: { shared.withLock { $0 } }, timeZone: amsterdam, now: now)
        }
        #expect(server.requests.map(\.path) == ["/api/health/sleep/samples"])
    }

    @Test("What Health holds back is not taken for deleted, and goes once it is shared")
    func heldBack() async throws {
        let server = try await LocalHTTPServer(Self.knows)
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        delete()
        // The limit falls after the sleep, in the day of the weight.
        var limits = HealthHistoryLimits()
        let types: Set = [HKCategoryType(.sleepAnalysis).identifier, HKQuantityType(.bodyMass).identifier]
        limits.update(types, with: HealthHistoryLimits(earliest: Dictionary(uniqueKeysWithValues: types.map {
            ($0, now.addingTimeInterval(-3600))
        })))
        try await sync.run(domains: .all, limits: limits, timeZone: amsterdam, now: now)
        #expect(server.requests.isEmpty)
        #expect(try store.read().waitingSleep.count == 1)
        #expect(try store.read().waitingValues.count == 1)

        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        #expect(server.requests.map(\.path) == ["/api/health/sleep/samples", "/api/health/metrics"])
    }

    @Test("With another reading left, the day gets that one")
    func anotherReading() async throws {
        let server = try await LocalHTTPServer(Self.old)
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: [.body], timeZone: amsterdam, now: now)
        delete()
        health.state.withLock { $0.weight = 70 }
        try await sync.run(domains: [.body], timeZone: amsterdam, now: now)
        #expect(server.requests.count == 1)
        let body = try #require(server.requests.first).body
        let sent = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? NSDictionary)
        #expect(sent == ["metrics": [["date": "2027-01-15", "weight": 70]]])
        // Any server can take a value.
        #expect(try store.read().waitingValues.isEmpty)
    }

    @Test("The same sample still in Health is not reported")
    func stillThere() async throws {
        let server = try await LocalHTTPServer(Self.knows)
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: [.recovery], timeZone: amsterdam, now: now)
        delete()
        health.state.withLock { $0.there = [sleep(5)] }
        try await sync.run(domains: [.recovery], timeZone: amsterdam, now: now)
        #expect(server.requests.isEmpty)
        #expect(try store.read().waitingSleep.isEmpty)
    }

    @Test("An older server is asked now and then, and gets it once it is updated")
    func olderServer() async throws {
        let updated = Mutex(false)
        let server = try await LocalHTTPServer { updated.withLock { $0 } ? Self.knows($0) : Self.old($0) }
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        delete()
        for minutes in [0.0, 10, 60, 300] {
            try await sync.run(domains: .all, timeZone: amsterdam, now: now.addingTimeInterval(minutes * 60))
        }
        // Sleep was refused, and the weight did not even try.
        #expect(server.requests.map(\.path) == ["/api/health/sleep/samples"])

        updated.withLock { $0 = true }
        try await sync.run(domains: .all, timeZone: amsterdam, now: now.addingTimeInterval(7 * 3600))
        #expect(server.requests.count == 3)
        #expect(try store.read().waitingSleep.isEmpty)
        #expect(try store.read().waitingValues.isEmpty)
    }

    @Test("An older server that ignores a cleared weight doesn't count as having done it")
    func ignoredClear() async throws {
        let server = try await LocalHTTPServer(Self.old)
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: [.body], timeZone: amsterdam, now: now)
        delete()
        for _ in 0..<3 { try await sync.run(domains: [.body], timeZone: amsterdam, now: now) }
        #expect(server.requests.count == 1)
        #expect(try store.read().waitingValues.count == 1)
    }

    @Test("Nothing is lost when the server is away, and sleep doesn't hold up a weight")
    func serverAway() async throws {
        let broken = Mutex(true)
        let server = try await LocalHTTPServer { request in
            broken.withLock { $0 } && request.path.contains("sleep") ? .respond(status: 500, body: "") : Self.knows(request)
        }
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        delete()
        await #expect(throws: WorkoutAPIError.self) {
            try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        }
        #expect(try store.read().waitingSleep.count == 1)
        #expect(try store.read().waitingValues.isEmpty)

        broken.withLock { $0 = false }
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        #expect(try store.read().waitingSleep.isEmpty)
    }

    @Test("A locked phone changes nothing")
    func locked() async throws {
        let server = try await LocalHTTPServer(Self.knows)
        defer { server.stop(); store.clear() }
        let sync = sync(server)
        fill()
        try await sync.run(domains: .all, timeZone: amsterdam, now: now)
        let before = try store.read()
        health.state.withLock { $0.locked = true }
        await #expect(throws: HKError.self) { try await sync.run(domains: .all, timeZone: amsterdam, now: now) }
        #expect(try store.read() == before)
        #expect(server.requests.isEmpty)
    }

    @Test("A kind of data that is not shared is not read")
    func notShared() async throws {
        let server = try await LocalHTTPServer(Self.knows)
        defer { server.stop(); store.clear() }
        try await sync(server).run(domains: [.training, .activity, .nutrition], timeZone: amsterdam, now: now)
        #expect(health.state.withLock { $0.reads } == 0)
        #expect(try store.read() == HealthRecordIndex())
    }

    @Test("The list goes on sign-out, and a sync from before doesn't write it back")
    func signOut() throws {
        var index = HealthRecordIndex()
        index.noteSleep(added: [night: sleep(5)], deleted: [], anchor: Data([1]))
        let session = store.session
        try store.write(index, session: session)
        #expect(try store.read() == index)
        store.clear()
        #expect(try store.read() == HealthRecordIndex())
        #expect(throws: CancellationError.self) { try store.write(index, session: session) }
        #expect(try store.read() == HealthRecordIndex())
    }

    @Test("Three months of sleep stay a small file")
    func size() throws {
        let file = URL.temporaryDirectory.appendingPathComponent("health-records-\(UUID().uuidString).plist")
        let store = HealthRecordStore(fileURL: file)
        defer { store.clear() }
        var index = HealthRecordIndex()
        let samples = (0..<3600).map { (UUID(), sleep(Double($0) * 0.6, stage: ["rem", "core", "deep"][$0 % 3])) }
        index.noteSleep(added: Dictionary(uniqueKeysWithValues: samples), deleted: [], anchor: Data([1]))
        let weights = (0..<1500).map { (UUID(), now.addingTimeInterval(-Double($0) * 21_000)) }
        index.note(.weight, added: Dictionary(uniqueKeysWithValues: weights), deleted: [], anchor: Data([1]), in: amsterdam)
        try store.write(index, session: store.session)
        let size = try #require(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        print("health-records size: \(size)")
        #expect(size < 1_000_000)
        #expect(try store.read() == index)
    }
}
