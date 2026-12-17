//
//  RecordedSession.swift
//  OpenHealthSync
//
//  The session a workout was run as, read from the plan WorkoutKit keeps
//  with the workout (`HKWorkout.workoutPlan`). The Workout app keeps the
//  plan it ran under the id the phone scheduled it with, which is the
//  session's id. That says which session a run was, however it was started
//  and on whichever day.
//
//  It matters most for a run opened from the watch app's button: the Workout
//  app runs the session handed to it but does not tick it off on the watch's
//  schedule, so the tick the phone otherwise goes by never comes, and a run
//  done on another day than planned is out of reach of the planned time
//  (tried on a watch, December 2026).
//

import Foundation

enum RecordedSession {
    /// How far back a workout that was sent counting for no session is
    /// looked at again.
    static let lookBack: TimeInterval = 14 * 24 * 3600

    /// The session a workout counts for by the plan it was run from: the
    /// plan's id when that is one of our sessions and no other workout
    /// counts for it yet. A second go at a session that is done already
    /// doesn't take it over.
    static func session(
        ranAs planId: UUID?,
        workout: UUID,
        isSession: (UUID) -> Bool,
        countedWorkout: (UUID) -> UUID?
    ) -> UUID? {
        guard let planId, isSession(planId) else { return nil }
        if let other = countedWorkout(planId), other != workout {
            return nil
        }
        return planId
    }

    /// The workouts worth asking for their plan again: sent, counting for no
    /// session, from the last two weeks, and not found to be a session's
    /// before. Once found is enough: if the athlete then unlinks the two,
    /// sending the workout again on every pass would undo that.
    static func worthAskingAgain(
        _ workouts: [WorkoutSummary],
        sent: Set<String>,
        counted: Set<UUID>,
        found: Set<String>,
        now: Date
    ) -> [UUID] {
        let since = now.addingTimeInterval(-lookBack)
        return workouts
            .filter {
                sent.contains($0.id.uuidString)
                    && !counted.contains($0.id)
                    && !found.contains($0.id.uuidString)
                    && $0.startDate > since
            }
            .map(\.id)
    }
}
