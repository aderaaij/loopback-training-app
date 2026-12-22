//
//  SameRouteTests.swift
//  OpenHealthSyncTests
//
//  Which runs count as the same route, which of them a run's page shows, and
//  what is read and kept to find them. Every route is made up, on open sea.
//

import Foundation
import HealthKit
import Synchronization
import Testing
@testable import OpenHealthSync

/// Routes drawn in meters around a spot in the ocean.
nonisolated enum MadeUpRoute {
    typealias Corner = (x: Double, y: Double)

    /// About 5 km around, with no side like another.
    static let loop: [Corner] = [(0, 0), (900, 0), (1300, 700), (900, 1500), (100, 1300), (-300, 600), (0, 0)]

    static func length(_ corners: [Corner]) -> Double {
        zip(corners, corners.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    /// The way from `start` meters along the corners on, a reading every 3
    /// meters. `seed` gives each run its own GPS error: up to 8 meters that
    /// come and go slowly, and 2 that don't.
    static func run(
        _ corners: [Corner], seed: UInt64 = 0, start: Double = 0, missing: ClosedRange<Double>? = nil,
        latitude: Double = 10, longitude: Double = -30, at date: Date = Date(timeIntervalSince1970: 1_780_000_000)
    ) -> [RoutePoint] {
        var state = seed &* 6_364_136_223_846_793_005 &+ 1
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 33) / Double(1 << 31)
        }
        let phase = seed == 0 ? 0 : random() * 6
        let error = seed == 0 ? 0.0 : 8.0, jitter = seed == 0 ? 0.0 : 2.0

        var points: [RoutePoint] = []
        var walked = 0.0
        for (a, b) in zip(corners, corners.dropFirst()) {
            let side = hypot(b.x - a.x, b.y - a.y)
            for step in stride(from: 0, to: side, by: 3) {
                let along = walked + step
                guard along >= start, !(missing?.contains(along) ?? false) else { continue }
                let x = a.x + (b.x - a.x) * step / side + error * sin(along / 200 + phase) + jitter * (random() - 0.5)
                let y = a.y + (b.y - a.y) * step / side + error * cos(along / 170 + phase) + jitter * (random() - 0.5)
                points.append(point(x, y, latitude, longitude, date.addingTimeInterval(along / 3)))
            }
            walked += side
        }
        return points
    }

    static func point(
        _ x: Double, _ y: Double, _ latitude: Double = 10, _ longitude: Double = -30,
        _ date: Date = Date(timeIntervalSince1970: 1_780_000_000)
    ) -> RoutePoint {
        RoutePoint(
            timestamp: date, latitude: latitude + y / 111_320,
            longitude: (longitude + x / (111_320 * cos(latitude * .pi / 180))).remainder(dividingBy: 360),
            altitude: 0, speed: 3, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5
        )
    }

    /// Laps of a track of 400 meters.
    static func track(laps: Double) -> [Corner] {
        let straight = 84.4, radius = 36.8
        let once: [Corner] = [(0, 0), (straight, 0)]
            + stride(from: -80.0, through: 80, by: 20).map {
                (straight + radius * cos($0 * .pi / 180), radius + radius * sin($0 * .pi / 180))
            }
            + [(straight, 2 * radius), (0, 2 * radius)]
            + stride(from: 100.0, through: 260, by: 20).map {
                (radius * cos($0 * .pi / 180), radius + radius * sin($0 * .pi / 180))
            }
        return (0..<Int(laps)).flatMap { _ in once } + [(0, 0)]
    }
}

@Suite("Same route")
struct SameRouteTests {
    private func isSame(_ a: [RoutePoint], _ b: [RoutePoint]) throws -> Bool {
        let first = try #require(RouteTrace(route: a)), second = try #require(RouteTrace(route: b))
        let answer = first.isSameRoute(as: second)
        #expect(second.isSameRoute(as: first) == answer)
        return answer
    }

    // MARK: Matching

    @Test func theSameLoopIsTheSameWhateverGPSMadeOfIt() throws {
        for seed in 1...20 as ClosedRange<UInt64> {
            #expect(try isSame(MadeUpRoute.run(MadeUpRoute.loop, seed: seed), MadeUpRoute.run(MadeUpRoute.loop, seed: seed + 100)))
        }
    }

    @Test func aStartTensOfMetersAlongIsTheSameRoute() throws {
        let once = MadeUpRoute.loop
        let whole = MadeUpRoute.run(once, seed: 1)
        // Starts late, and runs on past the start by as much.
        #expect(try isSame(whole, MadeUpRoute.run(once + [(70, 0)], seed: 2, start: 70)))
        #expect(try !isSame(whole, MadeUpRoute.run(once + [(600, 0)], seed: 2, start: 600)))
    }

    @Test func theOtherWayRoundIsAnotherRoute() throws {
        #expect(try !isSame(MadeUpRoute.run(MadeUpRoute.loop), MadeUpRoute.run(MadeUpRoute.loop.reversed())))
    }

    @Test func outAndBackMatchesItself() throws {
        let out: [MadeUpRoute.Corner] = [(0, 0), (1500, 200), (2500, 900)]
        let there = out + out.dropLast().reversed()
        #expect(try isSame(MadeUpRoute.run(there, seed: 1), MadeUpRoute.run(there, seed: 2)))
        // Turned back early, and went for the same distance somewhere else.
        let other: [MadeUpRoute.Corner] = [(0, 0), (1500, 200), (1000, 1300), (1500, 200), (0, 0)]
        #expect(try !isSame(MadeUpRoute.run(there), MadeUpRoute.run(other)))
    }

    @Test func aBitExtraIsAnotherRoute() throws {
        var longer = MadeUpRoute.loop
        // To the end of a side street and back: 300 meters on 5 km.
        let sideStreet: [MadeUpRoute.Corner] = [(500, 0), (500, -150), (500, 0)]
        longer.insert(contentsOf: sideStreet, at: 1)
        #expect(try !isSame(MadeUpRoute.run(MadeUpRoute.loop), MadeUpRoute.run(longer)))
    }

    @Test func sameStartAndLengthIsNotEnough() throws {
        // Mirrored: the same start, the same length, the same shape.
        let mirrored = MadeUpRoute.loop.map { (x: $0.x, y: -$0.y) }
        #expect(try !isSame(MadeUpRoute.run(MadeUpRoute.loop), MadeUpRoute.run(mirrored)))
    }

    @Test func theNextStreetIsAnotherRoute() throws {
        let block: [MadeUpRoute.Corner] = [(0, 0), (1200, 0), (1200, 1000), (0, 1000), (0, 0)]
        let nextStreet: [MadeUpRoute.Corner] = [(0, 0), (1200, 0), (1200, 940), (0, 940), (0, 0)]
        #expect(try !isSame(MadeUpRoute.run(block), MadeUpRoute.run(nextStreet)))
        let otherPavement: [MadeUpRoute.Corner] = [(0, 0), (1200, 0), (1200, 985), (0, 985), (0, 0)]
        #expect(try isSame(MadeUpRoute.run(block), MadeUpRoute.run(otherPavement)))
    }

    @Test func lapsOfATrackMatchByTheirNumber() throws {
        let laps = MadeUpRoute.track(laps: 25)
        #expect(abs(MadeUpRoute.length(laps) - 10_000) < 100)
        #expect(try isSame(MadeUpRoute.run(laps, seed: 1), MadeUpRoute.run(laps, seed: 2)))
        // The path can't tell one lap more. The distance does.
        #expect(!RouteTrace.equallyLong(10_000, 10_400))
        #expect(!RouteTrace.equallyLong(20_000, 20_400))
    }

    @Test func aGapIsAStraightLine() throws {
        let whole = MadeUpRoute.run(MadeUpRoute.loop, seed: 1)
        // On the first straight, and around the corner at 900 meters.
        #expect(try isSame(whole, MadeUpRoute.run(MadeUpRoute.loop, seed: 2, missing: 200...700)))
        #expect(try !isSame(whole, MadeUpRoute.run(MadeUpRoute.loop, seed: 2, missing: 600...1300)))
    }

    @Test func aStrayReadingIsForgiven() throws {
        var stray = MadeUpRoute.run(MadeUpRoute.loop, seed: 1)
        stray.insert(MadeUpRoute.point(300, 60), at: 100)
        #expect(try isSame(MadeUpRoute.run(MadeUpRoute.loop, seed: 2), stray))
    }

    @Test func aRouteThatIsHardlyOneHasNoPath() {
        #expect(RouteTrace(route: []) == nil)
        #expect(RouteTrace(route: MadeUpRoute.run([(0, 0), (900, 0)])) == nil)
        // Drifting on the spot.
        #expect(RouteTrace(route: (0..<4000).map { MadeUpRoute.point(Double($0 % 3), 0) }) == nil)
    }

    @Test func theDateLineIsNoGap() throws {
        let there = MadeUpRoute.run(MadeUpRoute.loop, seed: 1, longitude: 179.995)
        #expect(there.contains { $0.longitude < 0 } && there.contains { $0.longitude > 0 })
        #expect(try isSame(there, MadeUpRoute.run(MadeUpRoute.loop, seed: 2, longitude: 179.995)))
        #expect(try #require(RouteTrace(route: there)).length < 6000)
    }

    @Test func equallyLongLeavesRoomForGPS() {
        #expect(RouteTrace.equallyLong(5000, 5150))
        #expect(!RouteTrace.equallyLong(5000, 5160))
        #expect(RouteTrace.equallyLong(10_000, 10_190))
        #expect(!RouteTrace.equallyLong(10_000, 10_250))
        #expect(RouteTrace.equallyLong(21_000, 21_350))
        #expect(!RouteTrace.equallyLong(21_000, 21_360))
    }

    /// Between tall buildings a path swings from side to side, and comes out
    /// longer than the way that was run.
    @Test func aRestlessGPSMakesNoOtherRoute() throws {
        let calm = MadeUpRoute.run(MadeUpRoute.loop)
        let restless = calm.indices.filter { $0.isMultiple(of: 14) }.enumerated().map { count, index in
            let off = count.isMultiple(of: 2) ? 8.0 : -8.0
            return RoutePoint(
                timestamp: calm[index].timestamp, latitude: calm[index].latitude + off / 111_320,
                longitude: calm[index].longitude + off / 111_320,
                altitude: 0, speed: 3, course: 0, horizontalAccuracy: 15, verticalAccuracy: 5
            )
        }
        let longer = try #require(RouteTrace(route: restless)).length / #require(RouteTrace(route: calm)).length
        #expect(longer > 1.055 && longer < 1.1)
        #expect(try isSame(calm, restless))
    }

    @Test func aPathSurvivesBeingKept() throws {
        let path = try #require(RouteTrace(route: MadeUpRoute.run(MadeUpRoute.loop, seed: 1)))
        let kept = try JSONDecoder().decode(RouteTrace.self, from: JSONEncoder().encode(path))
        #expect(kept == path && kept.isSameRoute(as: path))
    }

    // MARK: What is shown

    private let day = Date(timeIntervalSince1970: 1_780_000_000)

    private func run(_ daysAgo: Double, minutes: Double) -> SameRouteRuns.Run {
        SameRouteRuns.Run(id: UUID(), start: day.addingTimeInterval(-daysAgo * 86_400), duration: minutes * 60, distance: 5000)
    }

    @Test func thisRunIsPlacedAmongTheLatest() {
        let this = run(0, minutes: 26)
        let runs = SameRouteRuns(this: this, earlier: [run(7, minutes: 27), run(14, minutes: 25)], since: day)
        #expect(runs.shown.map(\.duration) == [25, 26, 27].map { $0 * 60 })
        #expect(runs.shown[1].id == this.id)
        #expect(!runs.leavesSomeOut)
    }

    @Test func aFastestFromLongerAgoIsAdded() {
        let earlier = (1...8).map { run(Double($0) * 7, minutes: 30 - Double($0) * 0.5) }
        let runs = SameRouteRuns(this: run(0, minutes: 40), earlier: earlier, since: day)
        #expect(runs.shown.count == 7)
        #expect(runs.shown.first?.id == earlier.last?.id)
        #expect(runs.leavesSomeOut)
    }

    @Test func theFirstToRunATimeStaysAhead() {
        let before = run(7, minutes: 25)
        let runs = SameRouteRuns(
            this: SameRouteRuns.Run(id: UUID(), start: day, duration: before.duration - 0.4 + 0.5, distance: 5000),
            earlier: [before], since: day
        )
        #expect(runs.shown.first?.id == before.id)
    }
}

// MARK: - Finding them

@Suite("Finding runs on the same route")
struct SameRouteFinderTests {
    /// Stands in for Health: made-up runs, and a count of the routes asked for.
    private final class Health: Sendable {
        struct State {
            var runs: [SameRouteFinder.Recorded] = []
            var routes: [UUID: [RoutePoint]] = [:]
            var asked: [UUID] = []
            var isClosed = false
            var onRoute: (@Sendable (UUID) -> Void)?
        }
        let state = Mutex(State())

        var source: SameRouteFinder.Source {
            SameRouteFinder.Source(
                runs: { since in self.state.withLock { $0.runs.filter { $0.start >= since } } },
                route: { id in
                    let (route, hook) = try self.state.withLock { state in
                        if state.isClosed { throw HKError(.errorDatabaseInaccessible) }
                        state.asked.append(id)
                        return (state.routes[id] ?? [], state.onRoute)
                    }
                    hook?(id)
                    return route
                },
                averageHeartRate: { _ in 150 }
            )
        }

        func add(daysAgo: Double, distance: Double = 5000, route: [RoutePoint]) -> UUID {
            let id = UUID()
            let start = SameRouteFinderTests.now.addingTimeInterval(-daysAgo * 86_400)
            state.withLock {
                $0.runs.append(.init(id: id, start: start, end: start.addingTimeInterval(1800), duration: 1700, distance: distance))
                $0.runs.sort { $0.start > $1.start }
                $0.routes[id] = route
            }
            return id
        }

        func takeAsked() -> Set<UUID> {
            state.withLock { state in
                defer { state.asked = [] }
                return Set(state.asked)
            }
        }
    }

    nonisolated private static let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let since = SameRouteFinderTests.now.addingTimeInterval(-300 * 86_400)
    private let health = Health()
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let loop = MadeUpRoute.run(MadeUpRoute.loop, seed: 1)

    private func detailed(_ id: UUID, route: [RoutePoint]?, distance: Double = 5000) -> DetailedWorkout {
        DetailedWorkout(
            id: id, planWorkoutId: nil, activityType: "running", startDate: Self.now, endDate: Self.now.addingTimeInterval(1800),
            duration: 1650, totalDistance: distance, totalEnergyBurned: nil, source: "test", sourceName: nil, route: route,
            heartRate: [TimeSeries(timestamp: Self.now, value: 140), TimeSeries(timestamp: Self.now, value: 145)],
            cadence: nil, power: nil, speed: nil, strideLength: nil, verticalOscillation: nil, groundContactTime: nil,
            splits: nil, activities: nil, events: nil, metadata: nil, effortScore: nil, estimatedEffortScore: nil,
            endHeartRate: nil, heartRateAfter1Min: nil, heartRateAfter2Min: nil, vo2Max: nil
        )
    }

    @Test func onlyRunsAboutAsLongAreAskedForTheirRouteAndOnce() async throws {
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        let same = health.add(daysAgo: 7, route: MadeUpRoute.run(MadeUpRoute.loop, seed: 2))
        let other = health.add(daysAgo: 8, route: MadeUpRoute.run(MadeUpRoute.loop.reversed(), seed: 3))
        _ = health.add(daysAgo: 9, distance: 8000, route: loop)
        _ = health.add(daysAgo: 400, route: loop)
        let this = health.add(daysAgo: 0, route: loop)
        // The same run, from another app.
        _ = health.add(daysAgo: 0.001, route: loop)

        let found = try await SameRouteFinder(source: health.source, store: store).runs(like: detailed(this, route: loop), since: since)
        #expect(found.earlier.map(\.id) == [same])
        #expect(found.earlier.first?.heartRate == 150)
        #expect(found.this.heartRate == 143)
        #expect(health.takeAsked() == [same, other])

        // Another launch: what was kept will do.
        let again = try await SameRouteFinder(source: health.source, store: store).runs(like: detailed(this, route: loop), since: since)
        #expect(again == found)
        #expect(health.takeAsked().isEmpty)
        #expect(Set(store.read().keys) == [same, other, this])
    }

    @Test func aRouteThatWasNotInYetIsAskedForAgain() async throws {
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        let finder = SameRouteFinder(source: health.source, store: store)
        let before = health.add(daysAgo: 7, route: [])
        let this = health.add(daysAgo: 0, route: loop)
        #expect(try await finder.runs(like: detailed(this, route: nil), since: since).earlier.isEmpty)
        #expect(try await finder.runs(like: detailed(this, route: loop), since: since).earlier.isEmpty)

        health.state.withLock { $0.routes[before] = Array(loop.prefix(loop.count / 2)) }
        #expect(try await finder.runs(like: detailed(this, route: loop), since: since).earlier.isEmpty)
        #expect(store.read()[before] == nil)

        health.state.withLock { $0.routes[before] = loop }
        #expect(try await finder.runs(like: detailed(this, route: loop), since: since).earlier.map(\.id) == [before])
    }

    /// Most of a route can be in while its last piece is still on the watch.
    @Test func aRouteWhoseEndComesInLaterIsReadAgain() async throws {
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        let finder = SameRouteFinder(source: health.source, store: store)
        let distance = MadeUpRoute.length(MadeUpRoute.loop)
        let part = Array(loop.prefix(loop.count * 93 / 100))
        let before = health.add(daysAgo: 0.5, distance: distance, route: part)
        let this = health.add(daysAgo: 0, distance: distance, route: loop)
        let run = detailed(this, route: loop, distance: distance)
        #expect(try await finder.runs(like: run, since: since, now: run.endDate).earlier.isEmpty)
        #expect(store.read()[before] == nil)

        health.state.withLock { $0.routes[before] = loop }
        #expect(try await finder.runs(like: run, since: since, now: run.endDate).earlier.map(\.id) == [before])

        // Days later nothing more comes in, and it is read once.
        let short = health.add(daysAgo: 5, distance: distance, route: part)
        _ = try await finder.runs(like: run, since: since, now: run.endDate)
        #expect(store.read()[short] != nil)
    }

    @Test func aDamagedFileIsReadAnew() async throws {
        try Data(#"{"version":1,"paths":["#.utf8).write(to: file)
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        let before = health.add(daysAgo: 7, route: loop)
        let this = health.add(daysAgo: 0, route: loop)
        let found = try await SameRouteFinder(source: health.source, store: store).runs(like: detailed(this, route: loop), since: since)
        #expect(found.earlier.map(\.id) == [before])
        #expect(Set(store.read().keys) == [before, this])
    }

    @Test func aRunDeletedInHealthIsForgotten() async throws {
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        let finder = SameRouteFinder(source: health.source, store: store)
        let before = health.add(daysAgo: 7, route: loop)
        let this = health.add(daysAgo: 0, route: loop)
        _ = try await finder.runs(like: detailed(this, route: loop), since: since)
        #expect(store.read()[before] != nil)

        health.state.withLock { $0.runs.removeAll { $0.id == before } }
        #expect(try await finder.runs(like: detailed(this, route: loop), since: since).earlier.isEmpty)
        #expect(Set(store.read().keys) == [this])
    }

    @Test func aLockedPhoneIsNotAPhoneWithoutRuns() async throws {
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        _ = health.add(daysAgo: 7, route: loop)
        let this = health.add(daysAgo: 0, route: loop)
        health.state.withLock { $0.isClosed = true }
        await #expect(throws: (any Error).self) {
            try await SameRouteFinder(source: health.source, store: store).runs(like: detailed(this, route: loop), since: since)
        }
    }

    @Test func aClosedPageStopsTheReadingAndKeepsWhatWasRead() async throws {
        let store = SameRouteStore(fileURL: file)
        defer { store.clear() }
        for day in 1...40 { _ = health.add(daysAgo: Double(day), route: loop) }
        let this = health.add(daysAgo: 0, route: loop)
        let run = detailed(this, route: loop)
        let search = Mutex<Task<SameRouteRuns, any Error>?>(nil)
        health.state.withLock { state in
            state.onRoute = { _ in
                if self.health.state.withLock({ $0.asked.count }) >= 10 { search.withLock { $0?.cancel() } }
            }
        }
        let finder = SameRouteFinder(source: health.source, store: store)
        let task = search.withLock { held in
            let task = Task { try await finder.runs(like: run, since: since) }
            held = task
            return task
        }
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(health.takeAsked().count < 20)
        #expect(store.read().count > 1)
    }

    @Test func nothingIsWrittenBackAfterASignOut() async throws {
        let store = SameRouteStore(fileURL: file)
        _ = health.add(daysAgo: 7, route: loop)
        let this = health.add(daysAgo: 0, route: loop)
        health.state.withLock { $0.onRoute = { _ in store.clear() } }
        _ = try await SameRouteFinder(source: health.source, store: store).runs(like: detailed(this, route: loop), since: since)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func itLooksAsFarBackAsTheAppReadsAndNoFurtherThanTwoYears() {
        let reach = { SameRouteFinder.reach(window: $0, now: Self.now) }
        #expect(reach(.sixMonths) == WorkoutHistoryWindow.sixMonths.startDate(now: Self.now))
        #expect(reach(.everything) == WorkoutHistoryWindow.twoYears.startDate(now: Self.now))
    }
}
