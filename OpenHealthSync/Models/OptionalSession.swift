//
//  OptionalSession.swift
//  OpenHealthSync
//
//  A session the athlete may leave out. The coach plans it so (the server's
//  `optional` on a session, since Loopback Server 0.1.65). It is on the watch
//  like any other and counts like any other when it is done. Left undone it
//  is not a missed one: no banner, no number on the icon, no notification
//  and no question why (`MissedWorkoutBadge`), and the plan's bar has it
//  with the sessions that were let go (`PlanSessionProgress`).
//
//  Nothing about it is on the watch. The phone knows it from what it last
//  read of the plan and of the agenda, as it knows which sessions the server
//  has skipped.
//

import Foundation

nonisolated enum OptionalSession {
    /// The sessions the server has as optional, from what the phone last read
    /// of the plan and of the agenda.
    static func ids(in plan: [PlanWorkout], and agenda: [CalendarEntry]) -> Set<UUID> {
        Set(plan.filter(\.isOptional).map(\.id))
            .union(agenda.filter(\.isOptionalRun).compactMap(\.queueId))
    }

    /// On a small chip beside the session.
    static var label: String {
        String(
            localized: "session.optional",
            defaultValue: "Optional",
            comment: "Status chip on a planned session: the coach planned it as one you may leave out. One word."
        )
    }

    /// Under the session's name on its own page.
    static var note: String {
        String(
            localized: "Optional. If you leave it, it doesn't count as missed.",
            comment: "On the page of a planned session that the coach marked as optional."
        )
    }
}
