//
//  BackgroundSyncManager.swift
//  OpenHealthSync
//
//  Created by Claude on 04/04/2026.
//

import Foundation
import Observation
import HealthKit
import os

/// Registers HealthKit background delivery observers so that new workouts
/// and health data trigger automatic extraction and upload to the Training API.
@MainActor
@Observable
class BackgroundSyncManager {
    var isActive: Bool { !observers.isEmpty }
    private let healthStore = HKHealthStore()
    private let workoutManager: WorkoutManager
    private let healthMetricsSyncer: HealthMetricsSyncer

    private var observers: [HKSampleType: HKObserverQuery] = [:]
    /// The kinds of data iOS has been told to wake the app for.
    private var delivered: Set<HKSampleType> = []
    /// The newest round of telling iOS, which waits for the one before it: a
    /// domain switched off and on again must not end with the two crossed.
    private var telling: Task<Void, Never>?

    init(workoutManager: WorkoutManager, healthMetricsSyncer: HealthMetricsSyncer) {
        self.workoutManager = workoutManager
        self.healthMetricsSyncer = healthMetricsSyncer
    }

    /// Registers observer queries and enables background delivery for the
    /// consented domains only — iOS should never wake us for data the athlete
    /// hasn't shared, since the sync path would discard it anyway.
    ///
    /// The queries are running when this returns. iOS can start the app in the
    /// background only to hand over a workout, and gives it to the queries that
    /// are there as the app comes up, with no screen drawn.
    ///
    /// Safe to call repeatedly. Call it again whenever consent changes: only
    /// what differs is stopped or started. `restart` starts all of them anew,
    /// for when the athlete has just been asked for permission: a query from
    /// before the answer stays silent.
    func setUp(domains: DataDomains, restart: Bool = false) {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        let wanted = Set(domains.elements.flatMap { $0.observedTypes.map(\.type) })
        for type in Array(observers.keys) where restart || !wanted.contains(type) {
            stopObserver(for: type)
        }

        var frequencies: [HKSampleType: HKUpdateFrequency] = [:]
        for domain in domains.elements {
            for (type, frequency) in domain.observedTypes {
                frequencies[type] = frequency
                guard observers[type] == nil else { continue }
                // Workouts and their ratings drive extraction; everything else
                // drives the metrics pass, which re-reads its whole window and
                // so doesn't care which type woke it.
                let isWorkout = domain == .training
                startObserver(for: type) { [weak self] in
                    guard let self else { return }
                    if isWorkout {
                        AppLog.health.info("Workouts updated (\(type.identifier, privacy: .public)), extracting")
                        await self.workoutManager.extractNewWorkouts()
                        // A rating settles no session, and Health reports one
                        // several times over.
                        if type == HKObjectType.workoutType() {
                            await self.workoutManager.scheduleManager?.rereadAfterWorkoutSync()
                        }
                    } else {
                        AppLog.health.info("Health data updated (\(type.identifier, privacy: .public)), syncing metrics")
                        try? await self.healthMetricsSyncer.syncMetrics()
                        // Health answers, so a run that came in while it
                        // didn't can go now.
                        if await self.workoutManager.finishInterruptedUploads() {
                            await self.workoutManager.scheduleManager?.rereadAfterWorkoutSync()
                        }
                    }
                }
            }
        }

        tellSystem(frequencies)

        AppLog.health.info("Registered \(self.observers.count) background observers for \(domains.wireValues.joined(separator: ", "), privacy: .public)")
    }

    /// Stops every live observer and hands background delivery back to iOS.
    /// Withdrawing consent and signing out have to reach this far: a
    /// still-registered observer keeps waking the app for data it no longer has
    /// any right to read, or to send.
    func tearDown() {
        for type in Array(observers.keys) { stopObserver(for: type) }
        tellSystem([:])
    }

    /// What is being watched for, for the tests.
    var observedTypes: Set<HKSampleType> { Set(observers.keys) }

    // MARK: - Private

    private func startObserver(
        for sampleType: HKSampleType,
        handler: @escaping @Sendable () async -> Void
    ) {
        let query = HKObserverQuery(sampleType: sampleType, predicate: nil) { [weak self] query, completionHandler, error in
            if let error {
                AppLog.health.error("Observer error for \(sampleType.identifier, privacy: .public): \(String(describing: error), privacy: .public)")
                completionHandler()
                // The athlete was never asked for this kind of data. Out of
                // the list, so that the next `setUp` starts it again. After
                // any other error, a locked phone for one, the query lives on.
                if (error as? HKError)?.code == .errorAuthorizationNotDetermined {
                    Task { @MainActor [weak self] in self?.forget(query, for: sampleType) }
                }
                return
            }

            Task {
                await handler()
                completionHandler()
            }
        }

        healthStore.execute(query)
        observers[sampleType] = query
    }

    private func stopObserver(for sampleType: HKSampleType) {
        guard let query = observers.removeValue(forKey: sampleType) else { return }
        healthStore.stop(query)
    }

    private func forget(_ query: HKObserverQuery, for sampleType: HKSampleType) {
        guard observers[sampleType] === query else { return }
        stopObserver(for: sampleType)
    }

    /// Has iOS wake the app for these kinds of data and for no others.
    private func tellSystem(_ frequencies: [HKSampleType: HKUpdateFrequency]) {
        let before = telling
        telling = Task {
            await before?.value
            for type in delivered where frequencies[type] == nil {
                try? await healthStore.disableBackgroundDelivery(for: type)
                delivered.remove(type)
            }
            for (type, frequency) in frequencies where !delivered.contains(type) {
                do {
                    try await healthStore.enableBackgroundDelivery(for: type, frequency: frequency)
                    delivered.insert(type)
                } catch {
                    // Tried again by the next `setUp`; until then the observer
                    // works while the app is running.
                    AppLog.health.error("Failed to enable background delivery for \(type.identifier, privacy: .public): \(String(describing: error), privacy: .public)")
                }
            }
        }
    }
}
