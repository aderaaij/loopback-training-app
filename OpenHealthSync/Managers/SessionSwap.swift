//
//  SessionSwap.swift
//  OpenHealthSync
//
//  Puts another version of a session on the watch in place of the one that
//  is there, under the same id: a recorded run is matched to its session by
//  that id (Models/RecordedSession.swift).
//

import Foundation
import WorkoutKit

/// The part of WorkoutKit's schedule a swap needs.
nonisolated protocol SessionSchedule: Sendable {
    var scheduledWorkouts: [ScheduledWorkoutPlan] { get async }
    func schedule(_ workout: WorkoutPlan, at date: DateComponents) async
    func remove(_ workout: WorkoutPlan, at date: DateComponents) async
}

extension WorkoutScheduler: SessionSchedule {}

enum SessionSwap {
    /// The old version comes off first, so the schedule never holds both,
    /// and goes back on when the new one isn't taken. WorkoutKit doesn't say
    /// whether it did what it was asked, so the schedule is read after every
    /// step. `date` is the day the session was scheduled with, which a
    /// removal has to name.
    ///
    /// False when the watch doesn't have the new version afterwards. A
    /// session it has ticked off stays as it was run.
    static func replace(
        with plan: WorkoutPlan, at date: DateComponents?, in schedule: some SessionSchedule
    ) async -> Bool {
        func held() async -> ScheduledWorkoutPlan? {
            await schedule.scheduledWorkouts.first { $0.plan.id == plan.id }
        }
        guard let current = await held(), !current.complete else { return false }
        if current.plan.workout == plan.workout { return true }

        var day = date ?? current.date
        await schedule.remove(current.plan, at: day)
        if day != current.date, await held() != nil {
            day = current.date
            await schedule.remove(current.plan, at: day)
        }
        guard await held() == nil else { return false }

        await schedule.schedule(plan, at: day)
        if await held() != nil { return true }
        await schedule.schedule(current.plan, at: day)
        return false
    }
}
