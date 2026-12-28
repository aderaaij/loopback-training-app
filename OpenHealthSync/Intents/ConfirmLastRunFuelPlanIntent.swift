//
//  ConfirmLastRunFuelPlanIntent.swift
//  OpenHealthSync
//
//  "Confirm Last Run's Fuel Plan": says what the fuelling plan on the latest
//  run was, asks whether it was taken and, on a yes, records it as taken, the
//  run screen's "Log as planned". A run's fuel log stays empty until someone
//  logs it, so a yes has to write it or the question would change nothing.
//
//  Fuel is all it asks about, and it is named for that. The pair needs no
//  question: a pair planned on the session counts as checked when the run
//  takes it, and Set Last Run Shoes changes it.
//
//  The answer is also a value (`FuelPlanOutcome`), so a shortcut can branch
//  on it with an If: say more only when the plan was not taken as it stood.
//
//  Fuelling goes to the coach under Nutrition, so nothing is read or logged
//  for an athlete who doesn't share that.
//

import AppIntents
import Foundation

/// How the latest run compared with its fuelling plan, for a shortcut to
/// branch on.
enum FuelPlanOutcome: String, AppEnum {
    /// The fuelling plan was taken, and has now been logged as such.
    case asPlanned
    /// The athlete said it was not as planned. Nothing was logged.
    case notAsPlanned
    /// The run's session had no fuelling plan, or the run counts for no session.
    case nothingPlanned
    /// What was taken is already logged on the run, so nothing was asked or changed.
    case alreadyLogged

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Fuel Plan Outcome")

    static let caseDisplayRepresentations: [FuelPlanOutcome: DisplayRepresentation] = [
        .asPlanned: "As planned",
        .notAsPlanned: "Not as planned",
        .nothingPlanned: "Nothing planned",
        .alreadyLogged: "Already logged",
    ]
}

struct ConfirmLastRunFuelPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "Confirm Last Run's Fuel Plan"
    static let description = IntentDescription(
        "Asks whether you took the fuelling plan on your latest run. If you did, it is logged as taken. Returns how it went, so a shortcut can act on it."
    )
    /// It reads the latest run from Health, which a locked phone can't.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager
    @Dependency private var fuelStore: FuelStore

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<FuelPlanOutcome> & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }
        guard StandInServer.hasServer else { throw LoopbackIntentError.needsServer }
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
        try await workoutManager.requireOnServer(run)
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
                dialog: "\(String(localized: "There was no fuel plan on your run \(day).", comment: "Siri, when asked to confirm the fuel plan of the latest run and its session had no fuelling plan, or the run counts for no session. The placeholder is the day of the run, as 'today', 'yesterday' or 'on Thursday'."))"
            )
        }
        guard fuel.entries.isEmpty else {
            return .result(
                value: .alreadyLogged,
                dialog: "\(String(localized: "Your run \(day) already has its fuel logged, so nothing changed.", comment: "Siri, when asked to confirm the fuel plan of the latest run and what was taken is already logged. The placeholder is the day of the run, as 'today', 'yesterday' or 'on Thursday'."))"
            )
        }

        // What the plan was, as Next Run Fuel Plan reads it out: the question
        // is often heard, not read, and "as planned" only means something to
        // an athlete who is told what was planned.
        let plan = FuelPlanIntent.items(fuel.planned)
        let yes = IntentChoiceOption(title: "Yes, as planned")
        let no = IntentChoiceOption(title: "No, it was different")
        let question = String(
            localized: "The fuel plan on your run \(day) was \(plan). Did you take it as planned?",
            comment: "Siri's question about the latest run. First placeholder: the day of the run, as 'today', 'yesterday' or 'on Thursday'. Second: what the plan had, as a list ('Gel at 5 km, Gel at 10 km and 500 ml of Drink')."
        )
        let choice = try await requestChoice(between: [yes, no], dialog: "\(question)")

        guard choice == yes else {
            return .result(
                value: .notAsPlanned,
                dialog: "\(String(localized: "Not as planned, so nothing was logged. You can log what you took on the run in Loopback.", comment: "Siri, after the athlete said the fuel plan of the latest run was not taken as planned."))"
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
