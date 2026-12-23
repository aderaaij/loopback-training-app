//
//  TimeAwayStore.swift
//  OpenHealthSync
//
//  The time away the athlete has told about (Models/TimeAway.swift). It is
//  kept on the server, as notes for the coach, and nowhere on the phone. Also
//  carries out what was chosen for the runs on those days, one by one, and
//  remembers what went through so that trying again does nothing twice.
//

import Foundation
import os

@MainActor
@Observable
final class TimeAwayStore {
    private(set) var periods: [TimeAway]
    private let apiClient: WorkoutAPIClient

    init(apiClient: WorkoutAPIClient, periods: [TimeAway] = []) {
        self.apiClient = apiClient
        self.periods = periods
    }

    /// The ones that aren't over, soonest first.
    var ahead: [TimeAway] { periods.filter { $0.last >= .today } }

    /// A failure keeps what is already shown.
    func load() async {
        do {
            _ = try await read()
        } catch {
            AppLog.sync.error("Failed to load time away: \(String(describing: error), privacy: .public)")
        }
    }

    private func read() async throws -> [TimeAway] {
        try await SyncPositions.asOnePass {
            let notes = try await apiClient.fetchPlanNotes(kind: "life_context")
            guard !SyncPositions.passIsOver else { throw CancellationError() }
            periods = Self.sorted(notes.compactMap(TimeAway.init(note:)))
            return periods
        }
    }

    private static func sorted(_ periods: [TimeAway]) -> [TimeAway] {
        periods.sorted { ($0.first, $0.id) < ($1.first, $1.id) }
    }

    /// Tells the coach. The server takes every note as a new one, and an
    /// answer that got lost may have been a yes, so it is asked first.
    func save(_ away: TimeAway) async throws {
        if try await apiClient.fetchPlanNotes(conversationId: away.id).isEmpty {
            try await apiClient.createPlanNote(away.note)
        }
        guard !SyncPositions.passIsOver else { throw CancellationError() }
        if !periods.contains(where: { $0.id == away.id }) {
            periods = Self.sorted(periods + [away])
        }
    }

    func remove(_ away: TimeAway) async throws {
        try await SyncPositions.asOnePass {
            for note in try await apiClient.fetchPlanNotes(conversationId: away.id) {
                try await apiClient.deletePlanNote(id: note.id)
            }
            guard !SyncPositions.passIsOver else { return }
            periods.removeAll { $0.id == away.id }
        }
    }

    /// What is planned from today to a week past the furthest day that can be
    /// picked. From the server, not the watch: the watch holds only the
    /// nearest runs of a long plan. The time away is read along with it: a
    /// note whose answer was lost is there, and must not be written again.
    func agenda(done: Set<UUID>, now: Date = Date(), calendar: Calendar = .current) async throws -> AwayAgenda {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: TimeAway.daysAhead + 8, to: today) ?? today
        let days = ScheduleDay.formatter(timeZone: calendar.timeZone)
        async let entries = apiClient.fetchScheduleCalendar(from: days.string(from: today), to: days.string(from: end), keepsCopy: false).entries
        async let onWatch = apiClient.fetchScheduledQueue(from: today)
        async let waiting = apiClient.fetchQueue()
        async let plans = apiClient.fetchAllPlans()
        let trips = try await read()

        let times = try await (onWatch + waiting).map { ($0.id, $0.scheduledDate) }
        return try await AwayAgenda(
            entries: entries,
            times: Dictionary(times, uniquingKeysWith: { first, _ in first }),
            plans: plans.filter { !$0.isStrength && [.current, .upcoming].contains($0.lifecycle) },
            trips: trips,
            done: done,
            calendar: calendar
        )
    }

    /// The signed-in account changed: the list belongs to the previous one.
    func reset() {
        periods = []
    }
}

// MARK: - Carrying it out

/// One time through the note and the chosen changes, and again after a
/// failure: what the server has is not sent a second time.
@MainActor
@Observable
final class AwayChanges {
    /// The dates have gone to the server, or may have.
    private(set) var hasStarted = false
    private(set) var toldCoach: Bool
    private(set) var done: [UUID: AwayChoice] = [:]
    /// Runs a change was sent for. One that failed may have reached the
    /// server all the same.
    private(set) var tried: Set<UUID> = []

    /// - Parameter toldCoach: the time away is already on the server, and only
    ///   the runs are decided about.
    init(toldCoach: Bool = false) {
        self.toldCoach = toldCoach
    }

    var hasSaved: Bool { hasStarted && (toldCoach || !done.isEmpty) }

    /// The coach has changed these since, so they are decided about anew.
    func reopen(_ sessions: Set<UUID>) {
        tried.subtract(sessions)
    }

    /// Returns whether everything went through. The note goes first: if only
    /// one thing lands, it is what the coach needs to know.
    func carryOut(
        _ changes: [(session: AwaySession, choice: AwayChoice)],
        tellCoach: () async throws -> Void,
        change: (AwaySession, AwayChoice) async throws -> Void
    ) async -> Bool {
        await SyncPositions.asOnePass {
            hasStarted = true
            if !toldCoach {
                do {
                    try await tellCoach()
                    toldCoach = true
                } catch {
                    AppLog.sync.error("Failed to save time away: \(String(describing: error), privacy: .public)")
                    return false
                }
            }
            var all = true
            for (session, choice) in changes where choice != .keep && done[session.id] == nil {
                guard !SyncPositions.passIsOver else { return false }
                tried.insert(session.id)
                do {
                    try await change(session, choice)
                    done[session.id] = choice
                } catch {
                    AppLog.scheduling.error("Failed to change \(session.id, privacy: .public) for time away: \(String(describing: error), privacy: .public)")
                    all = false
                    // A run the server refuses says nothing about the next
                    // one; a server that doesn't answer does.
                    guard case WorkoutAPIError.serverError = error else { return false }
                }
            }
            return all
        }
    }
}
