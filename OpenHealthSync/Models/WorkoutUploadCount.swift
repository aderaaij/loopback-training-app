//
//  WorkoutUploadCount.swift
//  OpenHealthSync
//
//  How many of the workouts that are to go to the server this phone has
//  written down as sent: the line under Settings → Sync → Workouts.
//
//  It is the phone's own record, the one the mark on a workout goes by, and
//  not an answer from the server. A workout is in it once the server took
//  it, or was found to have it already. The record is empty after a
//  reinstall and when another account signs in, so the count starts over
//  then, and it knows nothing of what became of a workout on the server
//  afterwards.
//

import Foundation

nonisolated struct WorkoutUploadCount: Equatable, Sendable {
    /// The workouts in the history window that an upload pass sends.
    let total: Int
    /// Those of them that are marked as sent.
    let sent: Int

    /// - Parameters:
    ///   - workouts: The list the app shows, which is without the copies of
    ///     a session, each by its id and its start.
    ///   - sent: The ids marked as sent. One that isn't in the list, from
    ///     before a history window that was made shorter or deleted from
    ///     Health since, is not counted: `sent` never passes `total`.
    ///   - sharedFrom: Where the workouts Apple Health shares begin. The
    ///     workout that was under way at that moment is in the list and is
    ///     never sent.
    init(
        of workouts: [(id: UUID, started: Date)],
        sent: Set<String>,
        sharedFrom: Date = .distantPast,
        in defaults: UserDefaults = .standard
    ) {
        // What `WorkoutManager.extractNewWorkoutsOnce` takes for sending. A
        // workout that began before the sign-in to an account that gets
        // nothing from earlier is not to go either.
        let toGo = workouts.filter {
            $0.started >= sharedFrom && SyncPositions.workoutMayGo(started: $0.started, in: defaults)
        }
        total = toGo.count
        self.sent = toGo.count { sent.contains($0.id.uuidString) }
    }
}
