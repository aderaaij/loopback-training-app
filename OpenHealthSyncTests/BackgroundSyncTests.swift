//
//  BackgroundSyncTests.swift
//  OpenHealthSyncTests
//
//  The kinds of Health data the app watches for are the ones the athlete
//  shares, from the moment that is decided.
//

import HealthKit
import Testing
@testable import OpenHealthSync

@MainActor
@Suite("Background sync")
struct BackgroundSyncTests {
    // Nothing is awaited between a call and the check after it, so no query
    // gets to answer in between.
    private let sync: BackgroundSyncManager = {
        let client = WorkoutAPIClient()
        return BackgroundSyncManager(
            workoutManager: WorkoutManager(apiClient: client),
            healthMetricsSyncer: HealthMetricsSyncer(apiClient: client)
        )
    }()

    @Test func watchesForWhatIsSharedRightAway() {
        sync.setUp(domains: [.training, .activity])
        #expect(sync.observedTypes == [
            HKObjectType.workoutType(), HKQuantityType(.workoutEffortScore),
            HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned),
        ])
        sync.tearDown()
    }

    @Test func aDomainSwitchedOffIsNoLongerWatched() {
        sync.setUp(domains: .all)
        sync.setUp(domains: [.training, .body])
        #expect(sync.observedTypes == [
            HKObjectType.workoutType(), HKQuantityType(.workoutEffortScore), HKQuantityType(.bodyMass),
        ])
        sync.tearDown()
    }

    @Test func nothingIsWatchedAfterSigningOut() {
        sync.setUp(domains: .all)
        sync.tearDown()
        #expect(sync.observedTypes.isEmpty)
        #expect(!sync.isActive)
    }
}
