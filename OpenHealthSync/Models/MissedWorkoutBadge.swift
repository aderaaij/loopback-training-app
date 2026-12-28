//
//  MissedWorkoutBadge.swift
//  OpenHealthSync
//
//  The number on the app's icon: how many missed workouts still wait for a
//  reason. The missed-workout banner asks about the same ones, so which
//  workouts those are is decided here for both.
//

import Foundation

nonisolated enum MissedWorkoutBadge {
    /// A session of the schedule, as far as this is about it.
    struct Session: Equatable, Sendable {
        let id: UUID
        let name: String
        /// Nil when its date can't be read, and then it is never missed.
        let date: Date?
        /// Ticked off on the watch, or a workout counts for it.
        let isDone: Bool
        /// Skipped on the server: by the athlete, by the coach, or because
        /// the plan went on after a setback and planned it again on another
        /// day. The watch may still hold it.
        var isSkipped = false
        /// The athlete may leave it out (`OptionalSession`).
        var isOptional = false

        var isStillToDo: Bool { !isDone && !isSkipped }
        /// Still to do, and planned to be done: an optional one that is left
        /// out was not missed.
        var canBeMissed: Bool { isStillToDo && !isOptional }
    }

    /// The sessions the server has as skipped, from what the phone last read
    /// of the plan and of the agenda.
    static func skipped(in plan: [PlanWorkout], and agenda: [CalendarEntry]) -> Set<UUID> {
        Set(plan.filter { $0.status == "skipped" }.map(\.id))
            .union(agenda.filter(\.isSkippedRun).compactMap(\.queueId))
    }

    /// The sessions of days before today that are still to do, were not
    /// optional and that no check-in covers, newest first. `isSettled` says
    /// whether one does: a reason given, or the banner waved away.
    static func missed(
        in sessions: [Session],
        now: Date,
        calendar: Calendar,
        isSettled: (UUID, Date) -> Bool
    ) -> [MissedWorkoutInfo] {
        let startOfToday = calendar.startOfDay(for: now)
        return sessions.compactMap { session in
            guard session.canBeMissed, let date = session.date, date < startOfToday,
                  !isSettled(session.id, date) else { return nil }
            return MissedWorkoutInfo(id: session.id, displayName: session.name, scheduledDate: date)
        }
        .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    /// The workouts the number on the icon counts. With the app open those
    /// are all the missed ones. With the app closed one can be settled, by a
    /// run that comes in late, but none is added: the watch may hold a run
    /// the phone hasn't been given yet, and nothing tells the phone so. The
    /// number then goes up late, and never for a run that was done.
    static func counted(missed: Set<UUID>, before: Set<UUID>, appIsOpen: Bool) -> Set<UUID> {
        appIsOpen ? missed : missed.intersection(before)
    }
}
