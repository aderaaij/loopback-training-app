//
//  SyncPositions.swift
//  OpenHealthSync
//
//  How far the uploads have got: which workouts went, up to which day the
//  health data did, which history pushes are done. All of it is about one
//  account on one server. Kept for the next one, it would have the app hold
//  back everything it had already sent to the first.
//

import Foundation

nonisolated enum SyncPositions {
    /// Written by `WorkoutManager` and `HealthMetricsSyncer`, each of which
    /// names its own. A new one belongs here too.
    static let keys = [
        // Workouts
        "sentWorkoutUUIDs",
        "workoutsAwaitingLateFigures",
        "workoutsFoundRunAsSession",
        "workoutsOwedAgain",
        // Health data
        "healthMetricsLastSyncDate",
        "nutritionLastSyncDate",
        "nutritionHistoryOwed",
        "sleepSamplesAnchor",
        "sleepSyncStatus",
        "healthHistoryBackfillDone",
        "basalEnergyBackfillDone",
        "wristTemperatureBackfillAttempts",
    ]

    static func forget(in defaults: UserDefaults = .standard) {
        keys.forEach(defaults.removeObject)
    }

    /// Whether signing in leads somewhere else than the last session did. The
    /// address and the name of that one are kept through a sign-out. Without a
    /// name for the new account, only the address can tell.
    ///
    /// The same server under another address counts as another one. That costs
    /// an upload the server recognises and changes nothing by, where the other
    /// mistake would leave a server without the athlete's history.
    static func belongElsewhere(
        previousURL: String?, previousUsername: String?,
        url: String, username: String?
    ) -> Bool {
        guard let previousURL, !previousURL.isEmpty else { return true }
        if !SessionStore.sameAddress(previousURL, url) { return true }
        guard let username, let previousUsername, !previousUsername.isEmpty else { return false }
        return username.caseInsensitiveCompare(previousUsername) != .orderedSame
    }
}
