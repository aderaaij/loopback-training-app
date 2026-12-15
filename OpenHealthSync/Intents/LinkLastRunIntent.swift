//
//  LinkLastRunIntent.swift
//  OpenHealthSync
//
//  "Link Last Run to Its Session": counts the latest run in Health for a
//  planned session, the choice the run's own screen offers under "Count for a
//  planned session". The app already links a run by itself when exactly one
//  session fits (`WorkoutManager.findPlanWorkoutId`), so this is for the
//  other cases: several fit, or none does. A run that already counts for a
//  session is left as it is and the answer names the session.
//
//  The sessions offered are the screen's own (`linkableSessions(near:)`):
//  every session without a run, nearest to the run first, whatever its day
//  or kind.
//

import AppIntents
import Foundation
import WorkoutKit

// MARK: - A session, as Siri and Shortcuts see it

struct LinkableSessionEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Planned Session")
    static let defaultQuery = LinkableSessionQuery()

    let id: UUID

    @Property(title: "Name")
    var name: String

    /// "Wed 9 Dec, 18:00 · Missed"
    let detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: .init(systemName: "applewatch"))
    }

    init(_ session: LinkableSession) {
        let day = session.date?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            ?? String(localized: "No date", comment: "Shown in place of a date for a planned session that has none.")
        // The plain stored value first: `name` is a property wrapper, and
        // setting it before every stored property has a value doesn't compile.
        detail = "\(day) · \(session.state.label)"
        id = session.id
        name = session.title
    }
}

struct LinkableSessionQuery: EntityStringQuery {
    @Dependency private var scheduleManager: WorkoutScheduleManager

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [LinkableSessionEntity] {
        await sessions().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [LinkableSessionEntity] {
        await sessions().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [LinkableSessionEntity] {
        await sessions()
    }

    /// The sessions without a run, nearest to now first.
    @MainActor
    private func sessions() async -> [LinkableSessionEntity] {
        await scheduleManager.loadSessionsForLinking()
        return scheduleManager.linkableSessions(near: .now).map(LinkableSessionEntity.init)
    }
}

extension WorkoutScheduleManager {
    /// What the list of sessions is made from: the active plan's runs, the
    /// watch's schedule and which run counts for which. Each is worth a few
    /// seconds, no more; whatever has already been loaded stays.
    func loadSessionsForLinking() async {
        _ = try? await withTimeLimit(6) { await self.loadActivePlan() }
        try? await loadScheduleForAction()
    }
}

// MARK: - The action

struct LinkLastRunIntent: AppIntent {
    static let title: LocalizedStringResource = "Link Last Run to Its Session"
    static let description = IntentDescription(
        "Counts your latest run for one of your planned sessions. Use it when Loopback couldn't tell which session the run was."
    )
    /// It reads the latest run from Health, which a locked phone can't.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(
        title: "Session",
        description: "The planned session the run counts for. Leave empty to choose from the open sessions."
    )
    var plannedSession: LinkableSessionEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Count the last run for \(\.$plannedSession)")
    }

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager
    @Dependency private var scheduleManager: WorkoutScheduleManager

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }

        let run: WorkoutSummary?
        do {
            run = try await workoutManager.latestRun()
        } catch {
            throw LoopbackIntentError.healthUnreadable
        }
        guard let run else {
            return answer(String(localized: "There are no runs in Health yet."))
        }
        // The link is made on the run as the server has it. A run sent from
        // here is matched as the app matches any run it sends, so when one
        // session fits it already counts for it by the next line.
        try await workoutManager.requireOnServer(run)

        await scheduleManager.loadSessionsForLinking()

        if let counted = scheduleManager.sessionCounted(for: run.id) {
            return answer(Self.alreadyCounted(run: run, sessionId: counted, in: scheduleManager))
        }

        let open = scheduleManager.linkableSessions(near: run.startDate)
        guard !open.isEmpty else {
            // No session to offer is only an answer when the server gave the
            // links just now. Without them the list is whatever the phone
            // had kept, which on a first launch offline is nothing at all.
            guard scheduleManager.didFetchSessionLinks else { throw LoopbackIntentError.serverUnreachable }
            return answer(String(localized: "Every planned session already has a run, so there is nothing to count this one for."))
        }
        let picked: LinkableSessionEntity
        if let plannedSession {
            picked = plannedSession
        } else {
            picked = try await $plannedSession.requestDisambiguation(
                among: open.map(LinkableSessionEntity.init),
                dialog: "Which session did this run count for?"
            )
        }
        guard let chosen = open.first(where: { $0.id == picked.id }) else {
            throw LoopbackIntentError.sessionNotOpen
        }

        do {
            _ = try await withTimeLimit(15) {
                try await scheduleManager.setPlanLink(workoutId: run.id, sessionId: chosen.id)
            }
        } catch WorkoutAPIError.serverError(let code) where code == 404 || code == 405 {
            // The server answered and said no: it doesn't hold the run or the
            // session, or is too old to link them. The run's own screen says
            // the same (`linkFailureMessage`).
            throw LoopbackIntentError.linkRefused
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }

        return answer(String(
            localized: "Your run \(IntentPhrasing.whenPast(run.startDate)) now counts for \(chosen.title).",
            comment: "Siri, after counting the latest run for a planned session. First placeholder: the day of the run, as 'today', 'yesterday' or 'on Thursday'. Second: the name of the session."
        ))
    }

    /// The run is already linked, by the app or by hand: nothing changes.
    @MainActor
    private static func alreadyCounted(run: WorkoutSummary, sessionId: UUID, in manager: WorkoutScheduleManager) -> String {
        let name = manager.planWorkouts.first { $0.id == sessionId }?.title
            ?? manager.scheduledWorkouts.first { $0.plan.id == sessionId }?.plan.displayTitle
        guard let name else {
            return String(localized: "Your run \(IntentPhrasing.whenPast(run.startDate)) already counts for a planned session.")
        }
        return String(
            localized: "Your run \(IntentPhrasing.whenPast(run.startDate)) already counts for \(name).",
            comment: "Siri, when the latest run is already linked to a planned session. First placeholder: the day of the run, as 'today', 'yesterday' or 'on Thursday'. Second: the name of the session."
        )
    }
}
