//
//  HealthHistoryAccess.swift
//  OpenHealthSync
//
//  Asks Health how far back the athlete lets the app read. What follows from
//  the answer is in `Models/HealthHistoryLimits.swift`.
//

import Foundation
import HealthKit
import os

nonisolated struct HealthHistoryAccess: Sendable {
    let healthStore: HKHealthStore

    /// The limits on `types`: none before iOS 27, where there was no such
    /// choice. Throws when Health is closed. After any other failure the
    /// limits last noted are used, so that a day they cut is not sent.
    func limits(on types: Set<HKSampleType>, noted: HealthHistorySent) async throws -> HealthHistoryLimits {
        guard #available(iOS 27.0, *), !types.isEmpty else { return HealthHistoryLimits() }
        do {
            let dates = try await healthStore.earliestAuthorizedSampleDate(for: types)
            return HealthHistoryLimits(earliest: Dictionary(uniqueKeysWithValues: dates.map { ($0.key.identifier, $0.value) }))
        } catch where TryAgainLater.healthWasClosed(error) {
            throw error
        } catch {
            AppLog.health.error("Limits on Health history not read: \(String(describing: error), privacy: .public)")
            return HealthHistoryLimits(earliest: noted.back)
        }
    }

    /// Those of `types` that have a sample in their stretch.
    func readable(_ types: Set<HKSampleType>, in stretches: [String: DateInterval]) async -> Set<String> {
        var found: Set<String> = []
        for type in types {
            guard let stretch = stretches[type.identifier] else { continue }
            if await hasSample(of: type, in: stretch) { found.insert(type.identifier) }
        }
        return found
    }

    /// An app can always read what it wrote itself, so that says nothing.
    private func hasSample(of type: HKSampleType, in stretch: DateInterval) async -> Bool {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: stretch.start, end: stretch.end),
            NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default())),
        ])
        return await withCheckedContinuation { continuation in
            healthStore.execute(HKSampleQuery(
                sampleType: type, predicate: predicate, limit: 1, sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples?.isEmpty == false)
            })
        }
    }
}
