//
//  SameRouteFinder.swift
//  OpenHealthSync
//
//  Finds the earlier runs on the route of a finished one, in Apple Health and
//  on the phone. Health hands out a route slowly, so a run is only asked for
//  its route when it is about as long, and the path that comes out of it is
//  kept, to be read once.
//

import Foundation
import HealthKit
import Synchronization

actor SameRouteFinder {
    /// What the runs are read from: Health, or made-up runs in a test.
    nonisolated struct Source: Sendable {
        /// The runs outdoors since a day, newest first.
        var runs: @Sendable (_ since: Date) async throws -> [Recorded]
        var route: @Sendable (_ run: UUID) async throws -> [RoutePoint]
        var averageHeartRate: @Sendable (_ run: UUID) async throws -> Int?
    }

    nonisolated struct Recorded: Sendable {
        let id: UUID
        let start: Date
        let end: Date
        let duration: TimeInterval
        let distance: Double
    }

    private static let atOnce = 3

    private let source: Source
    private let store: SameRouteStore
    /// Not written down, unlike the paths.
    private var heartRates: [UUID: Int] = [:]

    init(source: Source, store: SameRouteStore) {
        self.source = source
        self.store = store
    }

    /// How far back to look: as far as the app reads workouts (Settings →
    /// Sync), and never more than two years.
    static func reach(window: WorkoutHistoryWindow = .current, now: Date = Date()) -> Date {
        [window.startDate(now: now), WorkoutHistoryWindow.twoYears.startDate(now: now)].compactMap(\.self).max() ?? now
    }

    /// Throws when Health was closed, as on a locked phone, or when the page
    /// that asked is gone. The paths read by then are kept.
    func runs(like run: DetailedWorkout, since: Date = SameRouteFinder.reach(), now: Date = Date()) async throws -> SameRouteRuns {
        let this = SameRouteRuns.Run(
            id: run.id, start: run.startDate, duration: run.duration,
            distance: run.totalDistance ?? 0, heartRate: run.heartRate?.averageHeartRate
        )
        guard let path = run.route.flatMap(RouteTrace.init(route:)), this.distance > 0 else {
            return SameRouteRuns(this: this, earlier: [], since: since)
        }

        let session = store.session
        let all = try await source.runs(since)
        // One that overlaps this run is the same run from another app.
        let earlier = all.filter {
            $0.end <= this.start && RouteTrace.equallyLong($0.distance, this.distance)
        }

        var paths = store.read()
        var fresh: [UUID: RouteTrace] = [:]
        if path.covers(this.distance, endedAt: run.endDate, now: now) { fresh[this.id] = path }
        defer { store.keep(fresh, among: Set(all.map(\.id)), session: session) }

        try await withThrowingTaskGroup(of: (Recorded, RouteTrace?).self) { group in
            var waiting = earlier.filter { paths[$0.id] == nil }.makeIterator()
            func readNext() {
                guard let next = waiting.next() else { return }
                group.addTask { [source] in
                    let route = try await TryAgainLater.unlessClosed { try await source.route(next.id) }
                    return (next, route.flatMap(RouteTrace.init(route:)))
                }
            }
            for _ in 0..<Self.atOnce { readNext() }
            for try await (read, path) in group {
                try Task.checkCancellation()
                paths[read.id] = path
                // One without a route yet, or with a part of it, is asked
                // again: the rest can still come in from the watch.
                if let path, path.covers(read.distance, endedAt: read.end, now: now) { fresh[read.id] = path }
                readNext()
            }
        }
        try Task.checkCancellation()

        var found = SameRouteRuns(
            this: this,
            earlier: earlier.filter { paths[$0.id]?.isSameRoute(as: path) ?? false }.map {
                SameRouteRuns.Run(id: $0.id, start: $0.start, duration: $0.duration, distance: $0.distance)
            },
            since: since
        )
        for run in found.shown where run.id != this.id && heartRates[run.id] == nil {
            heartRates[run.id] = try await TryAgainLater.unlessClosed {
                try await self.source.averageHeartRate(run.id)
            } ?? nil
        }
        found.note(heartRates: heartRates)
        return found
    }
}

// MARK: - Apple Health

nonisolated extension SameRouteFinder.Source {
    static func health(_ extractor: WorkoutExtractor) -> Self {
        let health = HKHealthStore()

        @Sendable func workouts(_ predicate: NSPredicate) async throws -> [HKWorkout] {
            try await HKSampleQueryDescriptor(
                predicates: [.workout(predicate)],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
            ).result(for: health)
        }

        return Self(
            runs: { since in
                let found = try await workouts(NSCompoundPredicate(andPredicateWithSubpredicates: [
                    HKQuery.predicateForWorkouts(with: .running),
                    HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate),
                ]))
                return WorkoutManager.deduplicateWorkouts(found).compactMap { workout in
                    guard workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool != true,
                          let distance = (workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()
                            ?? workout.totalDistance)?.doubleValue(for: .meter())
                    else { return nil }
                    return SameRouteFinder.Recorded(
                        id: workout.uuid, start: workout.startDate, end: workout.endDate,
                        duration: workout.duration, distance: distance
                    )
                }
            },
            route: { id in
                guard let workout = try await workouts(HKQuery.predicateForObject(with: id)).first else { return [] }
                return try await extractor.fetchRoute(workout)
            },
            averageHeartRate: { id in
                guard let workout = try await workouts(HKQuery.predicateForObject(with: id)).first else { return nil }
                return try await extractor.averageHeartRate(workout)
            }
        )
    }
}

// MARK: - What is kept

/// The paths of runs that were compared, in one file. They say where the
/// athlete runs, so the file is locked with the phone, stays out of backups
/// (it is in the caches folder), goes nowhere, and is deleted on sign-out.
/// Without it the paths are read from Health again.
nonisolated final class SameRouteStore: Sendable {
    static let shared = SameRouteStore(
        fileURL: URL.cachesDirectory.appendingPathComponent("route-paths.json")
    )

    private struct Kept: Codable {
        /// Goes up when a path is worked out differently.
        static let current = 1
        var version = Kept.current
        var paths: [UUID: RouteTrace] = [:]
    }

    private let fileURL: URL
    /// Counts the sign-outs, so that a search cut off by one doesn't write
    /// its paths back.
    private let signOuts = Mutex(0)

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    var session: Int { signOuts.withLock { $0 } }

    func read() -> [UUID: RouteTrace] {
        guard let data = try? Data(contentsOf: fileURL),
              let kept = try? JSONDecoder().decode(Kept.self, from: data), kept.version == Kept.current
        else { return [:] }
        return kept.paths
    }

    /// Adds `paths`, and drops those of runs that are no longer among the
    /// ones to compare with: deleted in Health, or too long ago.
    func keep(_ paths: [UUID: RouteTrace], among runs: Set<UUID>, session: Int) {
        signOuts.withLock { current in
            guard current == session else { return }
            let before = read()
            let after = before.merging(paths) { $1 }.filter { runs.contains($0.key) }
            guard after != before, let data = try? JSONEncoder().encode(Kept(paths: after)) else { return }
            try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        }
    }

    func clear() {
        signOuts.withLock {
            $0 += 1
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
