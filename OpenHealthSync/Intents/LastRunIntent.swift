//
//  LastRunIntent.swift
//  OpenHealthSync
//
//  "How was my last run?" Read straight from Health on the phone: the latest
//  run, whether or not it has reached the server yet.
//

import AppIntents
import Foundation

struct LastRunIntent: AppIntent {
    static let title: LocalizedStringResource = "Last Run"
    static let description = IntentDescription("Tells you the distance, time and pace of your most recent run.")
    /// Health can't be read while the phone is locked, so the system asks
    /// for it to be unlocked first.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager

    /// The sentence comes back as a value as well as spoken, so a shortcut can
    /// pass it on: "Speak Text" has nothing to read from an action that only
    /// answers in a dialog.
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

        let units = DisplayUnits.current
        let day = IntentPhrasing.whenPast(run.startDate)
        let time = IntentPhrasing.duration(run.duration)
        guard let meters = run.distance, meters > 0 else {
            return answer(String(
                localized: "Your last run was \(day): \(time).",
                comment: "Siri's answer about the latest run when it has no distance. First placeholder: the day, as 'today', 'yesterday' or 'on Thursday'. Second: how long it took, as '44:10'."
            ))
        }
        let pace = units.paceNumber(duration: run.duration, meters: meters)
        return answer(String(
            localized: "Your last run was \(day): \(units.distance(meters: meters)) in \(time), at \(pace) per \(units.distanceUnit).",
            comment: "Siri's answer about the latest run. In order: the day ('today', 'yesterday', 'on Thursday'), the distance ('8.42 km'), the time ('44:10'), the pace ('5:15') and the pace's unit ('km' or 'mi')."
        ))
    }
}
