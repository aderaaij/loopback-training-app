//
//  RunFigures.swift
//  OpenHealthSync
//
//  What Health has of a run beside its length and its time: the average
//  heart rate, and how hard the athlete said it was. A briefing for the coach
//  reads them here as it is written. The phone's file has them too, but only
//  of the runs the app has been through since the sign-in, and a first
//  briefing is asked for before that.
//

import Foundation
import HealthKit

nonisolated struct RunFigures: Equatable, Sendable {
    /// The average, in beats per minute.
    var heartRate: Double?
    /// The athlete's own rating, 1 to 10.
    var effort: Double?

    /// Of the runs that began at `start` or later, by workout. A run Health
    /// has neither figure of is not in it. What can't be read, as on a locked
    /// phone, is left out without a word: the briefing then has what the
    /// phone's file knows.
    static func read(since start: Date, with extractor: WorkoutExtractor) async -> [UUID: RunFigures] {
        let window = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        async let ratings = try? extractor.ratings(of: window)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var all: [UUID: RunFigures] = [:]
        for run in await runs(window) {
            // The workout's own average, as Fitness shows it. A run another
            // app wrote can come without one: then the average its page shows.
            var rate = run.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: bpm)
            if rate == nil, let read = try? await extractor.averageHeartRate(run) { rate = Double(read) }
            if let rate, rate > 0 { all[run.uuid, default: RunFigures()].heartRate = rate }
        }
        for (id, effort) in await ratings ?? [:] { all[id, default: RunFigures()].effort = effort }
        return all
    }

    private static func runs(_ window: NSPredicate) async -> [HKWorkout] {
        let running = NSCompoundPredicate(andPredicateWithSubpredicates: [
            window, HKQuery.predicateForWorkouts(with: .running),
        ])
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(), predicate: running, limit: HKObjectQueryNoLimit, sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples as? [HKWorkout] ?? [])
            }
            HKHealthStore().execute(query)
        }
    }
}
