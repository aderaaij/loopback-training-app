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
import Synchronization

nonisolated enum SyncPositions {
    /// Written by `WorkoutManager` and `HealthMetricsSyncer`, each of which
    /// names its own. A new one belongs here too.
    static let keys = [
        // Workouts
        "sentWorkoutUUIDs",
        "workoutsOnServer",
        "workoutsAwaitingLateFigures",
        "workoutsFoundRunAsSession",
        "workoutsPlanUnanswered",
        "workoutsOwedAgain",
        "workoutHistorySent",
        "workoutRatingsSent",
        // Health data
        "healthMetricsLastSyncDate",
        "nutritionLastSyncDate",
        "nutritionHistoryOwed",
        "sleepSamplesAnchor",
        "sleepSyncStatus",
        "healthHistoryBackfillDone",
        "basalEnergyBackfillDone",
        "wristTemperatureBackfillAttempts",
        "healthHistorySent",
    ]

    // MARK: - Another account

    /// Another account signed in. On another server, or on one that may be
    /// another, the uploads start over, the history included.
    ///
    /// On the same server the account may be somebody else's, with days of
    /// its own that an upload from this phone would replace. It gets what is
    /// recorded from now on, and the athlete is asked about the rest
    /// (`EarlierDataQuestion`).
    static func startOver(_ change: AccountChange, now: Date = Date(), in defaults: UserDefaults = .standard) {
        guard change != .same else { return }
        round.withLock { round in
            round += 1
            forget(in: defaults)
            guard change == .otherAccount else { return }
            defaults.set(now, forKey: workoutsBeginKey)
            defaults.set(now, forKey: healthBeginsKey)
            defaults.set(true, forKey: "healthHistoryBackfillDone")
            defaults.set(true, forKey: "basalEnergyBackfillDone")
            defaults.set(3, forKey: "wristTemperatureBackfillAttempts")
        }
        defaults.set(change == .otherAccount, forKey: questionKey)
    }

    /// The athlete wants what was recorded before the sign-in sent as well.
    static func sendEverything(in defaults: UserDefaults = .standard) {
        round.withLock { _ in forget(in: defaults) }
    }

    private static func forget(in defaults: UserDefaults) {
        (keys + [workoutsBeginKey, healthBeginsKey]).forEach(defaults.removeObject)
    }

    // MARK: - From the sign-in on

    /// Set while the question about earlier data waits for its answer.
    static let questionKey = "earlierDataQuestionOpen"
    private static let workoutsBeginKey = "workoutUploadsBegin"
    private static let healthBeginsKey = "healthUploadsBegin"

    static func workoutMayGo(started: Date, in defaults: UserDefaults = .standard) -> Bool {
        started >= defaults.object(forKey: workoutsBeginKey) as? Date ?? .distantPast
    }

    static func sleepMayGo(started: Date, in defaults: UserDefaults = .standard) -> Bool {
        started >= defaults.object(forKey: healthBeginsKey) as? Date ?? .distantPast
    }

    /// Nothing recorded before this is to be sent. Nil when all of it may go.
    static func healthBegins(in defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: healthBeginsKey) as? Date
    }

    /// The first day whose totals may go, "yyyy-MM-dd": the one after the
    /// sign-in, since part of that day was before it. Empty, which comes
    /// before every day, when all of them may.
    static func firstDay(calendar: Calendar = .current, in defaults: UserDefaults = .standard) -> String {
        guard let begins = defaults.object(forKey: healthBeginsKey) as? Date,
              let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: begins))
        else { return "" }
        return ScheduleDay.formatter(timeZone: calendar.timeZone).string(from: next)
    }

    /// "Re-upload health history" was asked for, which means all of it.
    static func includeEarlierHealth(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: healthBeginsKey)
    }

    // MARK: - A pass that outlives its account

    /// Goes up when another account signs in. A sync still under way then was
    /// started for the one before: it may neither send what it read to the
    /// new account nor write down how far it got.
    private static let round = Mutex(0)
    @TaskLocal private static var startedIn: Int?

    /// Runs one sync, tied to the account it starts for.
    static func asOnePass<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ work: () async throws -> T
    ) async rethrows -> T {
        if startedIn != nil { return try await work() }
        return try await $startedIn.withValue(round.withLock { $0 }, operation: work, isolation: isolation)
    }

    static var passIsOver: Bool {
        round.withLock { round in startedIn.map { $0 != round } ?? false }
    }

    /// Checked and written in one go, so that a position can't land just
    /// after the positions were forgotten.
    static func write(_ value: Any, forKey key: String, in defaults: UserDefaults = .standard) {
        round.withLock { round in
            guard startedIn == nil || startedIn == round else { return }
            defaults.set(value, forKey: key)
        }
    }

    /// The same for a position that is let go of.
    static func remove(_ key: String, in defaults: UserDefaults = .standard) {
        round.withLock { round in
            guard startedIn == nil || startedIn == round else { return }
            defaults.removeObject(forKey: key)
        }
    }
}
