//
//  CoachNote.swift
//  OpenHealthSync
//
//  What the coach wrote with a planned session: why it is in the plan and how
//  to run it. The server sends it as the session's description, with the
//  plan's workouts and with the context of a finished one.
//

import Foundation

enum CoachNote {
    /// The note as a screen shows it: nil when there is nothing to read.
    static func shown(_ description: String?) -> String? {
        guard let text = description?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    /// The note on one session, found by its id among a plan's workouts.
    static func note(forSession id: UUID, in workouts: [PlanWorkout]) -> String? {
        shown(workouts.first { $0.id == id }?.description)
    }

    /// The plan whose workouts have to be read for a session's note: nil when
    /// the session is in the main running plan, whose workouts the app
    /// already holds, and when the agenda knows of no plan for it.
    static func otherPlan(forSession id: UUID, entries: [CalendarEntry], mainPlan: UUID?) -> UUID? {
        guard let plan = entries.first(where: { $0.kind == .run && $0.queueId == id })?.planId,
              plan != mainPlan else { return nil }
        return plan
    }
}
