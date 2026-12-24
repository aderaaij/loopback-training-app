//
//  SkippedElsewhere.swift
//  OpenHealthSync
//
//  A planned run can be skipped without this phone: by the coach, or on
//  another phone. The server then stops offering it, and nothing tells the
//  phone to take it off the watch. This finds those runs. A run that is only
//  missing from what the server sent stays: it goes when the server says, in
//  an answer read for this, that it is skipped.
//

import Foundation
import WorkoutKit
import os

@MainActor
struct SkippedElsewhere {
    /// The server's agenda for the days from the one to the other, both
    /// "yyyy-MM-dd". Never the copy kept for offline.
    let agenda: (_ from: String, _ to: String) async throws -> [CalendarEntry]
    /// Sends the runs the server hasn't had: one of them can be a run of a
    /// session skipped since, which then counts as done.
    let sendRuns: () async -> Void
    /// Whether the watch ticked the session off, or a workout counts for it.
    let isDone: (UUID) async -> Bool
    /// Takes the session off the watch. False when it couldn't.
    let remove: (UUID) async -> Bool
    let turns: SessionTurns

    /// The sessions on the watch to ask the server about, with their day:
    /// still to do, planned for today or later, and not among those the
    /// server `expects`. One of an earlier day stays on the watch, like
    /// every session whose day has passed, and reads as skipped in the app.
    nonisolated static func toAskAbout(
        onWatch: [ScheduledWorkoutPlan],
        expected: Set<UUID>,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [UUID: Date] {
        let startOfToday = calendar.startOfDay(for: now)
        return onWatch.reduce(into: [:]) { found, scheduled in
            guard !scheduled.complete, !expected.contains(scheduled.plan.id),
                  let day = calendar.date(from: scheduled.date), day >= startOfToday else { return }
            found[scheduled.plan.id] = day
        }
    }

    /// Takes the skipped ones among `sessions` off the watch and returns how
    /// many went. Each is looked up once more when it is its turn: the
    /// athlete can have been changing it, or the coach have taken the skip
    /// back. Without an answer it stays.
    func takeOff(_ sessions: [UUID: Date], now: Date = Date(), calendar: Calendar = .current) async -> Int {
        guard let days = Self.days(around: sessions.values, now: now, calendar: calendar) else { return 0 }
        var removed = 0
        do {
            let skipped = try await agenda(days.from, days.to).filter { entry in
                entry.isSkippedRun && entry.queueId.map { sessions[$0] != nil } == true
            }
            guard !skipped.isEmpty, !SyncPositions.passIsOver else { return 0 }
            await sendRuns()

            for entry in skipped {
                guard let id = entry.queueId, !SyncPositions.passIsOver else { return removed }
                try await turns.run(id) {
                    let latest = try await agenda(entry.date, entry.date)
                    guard latest.contains(where: { $0.queueId == id && $0.isSkippedRun }),
                          !(await isDone(id)), !SyncPositions.passIsOver, await remove(id) else { return }
                    removed += 1
                    AppLog.scheduling.info("Took session \(id, privacy: .public) off the watch: it was skipped on the server")
                }
            }
        } catch {
            AppLog.sync.error("Couldn't ask which sessions are skipped: \(String(describing: error), privacy: .public)")
        }
        return removed
    }

    /// Two weeks either side of the sessions, since the server can have one
    /// on another day than the watch, and within the two years it gives at a
    /// time.
    private static func days(
        around sessions: some Collection<Date>, now: Date, calendar: Calendar
    ) -> (from: String, to: String)? {
        guard let last = sessions.max(),
              let from = calendar.date(byAdding: .day, value: -14, to: now),
              let to = calendar.date(byAdding: .day, value: 14, to: last),
              let limit = calendar.date(byAdding: .day, value: 700, to: from) else { return nil }
        let days = ScheduleDay.formatter(timeZone: calendar.timeZone)
        return (days.string(from: from), days.string(from: min(to, limit)))
    }
}
