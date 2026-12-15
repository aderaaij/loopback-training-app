//
//  CopyLastRunMessageIntent.swift
//  OpenHealthSync
//
//  "Copy Last Run Message": the sentence the run's Analysis card offers, for
//  the latest run, as a value a shortcut can pass on (Copy to Clipboard, then
//  Open App on the assistant the athlete uses). Run on its own it shows the
//  sentence, as the other answers do, so there is something to see and to
//  copy by hand. It follows the card's own rule and wording (`AnalysisAsk`):
//  a run, from the last 14 days, that the server holds and has no analysis
//  for yet. When the latest run doesn't qualify the action stops and says
//  why, so the shortcut never copies an explanation in place of the sentence.
//

import AppIntents
import Foundation

struct CopyLastRunMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Copy Last Run Message"
    static let description = IntentDescription(
        "Gives you the message that asks your AI coach to go through your latest run, for a shortcut to copy and send."
    )
    /// It reads the latest run from Health, which a locked phone can't.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }

        let run: WorkoutSummary?
        do {
            run = try await workoutManager.latestRun()
        } catch {
            throw LoopbackIntentError.healthUnreadable
        }
        guard let run else { throw LoopbackIntentError.noRunsInHealth }
        guard Date.now.timeIntervalSince(run.startDate) < AnalysisAsk.window else {
            throw LoopbackIntentError.analysisRunTooOld
        }
        // The coach reads the run from the server.
        try await workoutManager.requireOnServer(run)

        let context: WorkoutContext?
        do {
            context = try await withTimeLimit(10) {
                try await workoutManager.apiClient.fetchWorkoutContext(id: run.id)
            }
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }
        // The server answers 404 for a workout it doesn't hold, whatever the
        // phone remembers having sent.
        guard let context else { throw LoopbackIntentError.runNotOnServer }
        guard context.analysis == nil else { throw LoopbackIntentError.analysisAlreadyThere }
        guard AnalysisAsk.isOffered(
            activityType: run.activityType,
            started: run.startDate,
            awaitsAnalysis: context.awaitsAnalysis
        ) else {
            // What is left is a server that doesn't keep analyses.
            throw LoopbackIntentError.analysesNotKept
        }

        return answer(AnalysisAsk.sentence(started: run.startDate))
    }
}
