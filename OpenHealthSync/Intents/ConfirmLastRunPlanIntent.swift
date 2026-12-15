//
//  ConfirmLastRunPlanIntent.swift
//  OpenHealthSync
//
//  "Confirm Last Run's Plan": asks whether the latest run went as the plan
//  said and, on a yes, records the fuelling plan as taken, the run screen's
//  "Log as planned". A run's fuel log stays empty until someone logs it, so
//  a yes has to write it or the question would change nothing.
//
//  The pair needs no question: a pair planned on the session counts as
//  checked when the run takes it, so there is nothing to confirm there.
//
//  The answer is also a value (`PlanOutcome`), so a shortcut can branch on it
//  with an If: say more only when the run was not as planned.
//
//  Fuelling goes to the coach under Nutrition, so nothing is read or logged
//  for an athlete who doesn't share that.
//

import AppIntents
import Foundation

/// How the latest run compared with its plan, for a shortcut to branch on.
enum PlanOutcome: String, AppEnum {
    /// The fuelling plan was taken, and has now been logged as such.
    case asPlanned
    /// The athlete said it was not as planned. Nothing was logged.
    case notAsPlanned
    /// The run's session had no fuelling plan, or the run counts for no session.
    case nothingPlanned
    /// What was taken is already logged on the run, so nothing was asked or changed.
    case alreadyLogged

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Plan Outcome")

    static let caseDisplayRepresentations: [PlanOutcome: DisplayRepresentation] = [
        .asPlanned: "As planned",
        .notAsPlanned: "Not as planned",
        .nothingPlanned: "Nothing planned",
        .alreadyLogged: "Already logged",
    ]
}

struct ConfirmLastRunPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "Confirm Last Run's Plan"
    static let description = IntentDescription(
        "Asks whether your latest run went as planned. If it did, your fuelling plan is logged as taken. Returns how it went, so a shortcut can act on it."
    )
    /// It reads the latest run from Health, which a locked phone can't.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager
    @Dependency private var fuelStore: FuelStore

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<PlanOutcome> & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }
        guard DataConsent.current.contains(.nutrition) else { throw LoopbackIntentError.fuellingNotShared }

        let run: WorkoutSummary?
        do {
            run = try await workoutManager.latestRun()
        } catch {
            throw LoopbackIntentError.healthUnreadable
        }
        guard let run else {
            return .result(value: .nothingPlanned, dialog: "There are no runs in Health yet.")
        }
        // The log hangs on the run as the server has it.
        guard workoutManager.hasSentWorkout(run.id) else { throw LoopbackIntentError.runNotOnServer }
        let day = IntentPhrasing.whenPast(run.startDate)

        let fuel: WorkoutFuel
        do {
            let loaded = try await withTimeLimit(10) { try await fuelStore.loadWorkoutFuel(workoutId: run.id) }
            guard let loaded else { throw LoopbackIntentError.runNotOnServer }
            fuel = loaded
        } catch let error as LoopbackIntentError {
            throw error
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }

        guard !fuel.planned.isEmpty else {
            return .result(
                value: .nothingPlanned,
                dialog: "\(String(localized: "There was no fuel plan on your run \(day).", comment: "Siri, when asked to confirm the plan of the latest run and its session had no fuelling plan, or the run counts for no session. The placeholder is the day of the run, as 'today', 'yesterday' or 'on Thursday'."))"
            )
        }
        guard fuel.entries.isEmpty else {
            return .result(
                value: .alreadyLogged,
                dialog: "\(String(localized: "Your run \(day) already has its fuel logged, so nothing changed.", comment: "Siri, when asked to confirm the plan of the latest run and what was taken is already logged. The placeholder is the day of the run, as 'today', 'yesterday' or 'on Thursday'."))"
            )
        }

        let plan = FuelFormat.summary(fuel.plannedSummary ?? fuel.summary) ?? ""
        let yes = IntentChoiceOption(title: "Yes, as planned")
        let no = IntentChoiceOption(title: "No, it was different")
        let question = String(
            localized: "Did you take your fuel plan on your run \(day)? \(plan)",
            comment: "Siri's question about the latest run. First placeholder: the day of the run, as 'today', 'yesterday' or 'on Thursday'. Second: the plan's totals, as '60 g carbs · 500 ml'."
        )
        let choice = try await requestChoice(between: [yes, no], dialog: "\(question)")

        guard choice == yes else {
            return .result(
                value: .notAsPlanned,
                dialog: "\(String(localized: "Not as planned, so nothing was logged. You can log what you took on the run in Loopback.", comment: "Siri, after the athlete said the latest run was not as planned."))"
            )
        }

        do {
            _ = try await withTimeLimit(15) {
                try await fuelStore.setWorkoutFuel(workoutId: run.id, entries: fuel.planned.map(\.draft))
            }
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }
        return .result(
            value: .asPlanned,
            dialog: "\(String(localized: "Logged your fuel plan on your run \(day).", comment: "Siri, after logging the fuel plan as taken. The placeholder is the day of the run, as 'today', 'yesterday' or 'on Thursday'."))"
        )
    }
}
