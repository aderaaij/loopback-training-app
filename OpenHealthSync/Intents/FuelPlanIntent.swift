//
//  FuelPlanIntent.swift
//  OpenHealthSync
//
//  "What's the fuel plan for my next run": reads out the fuelling plan on
//  the next planned session, the one its screen shows. The sentence is also
//  the intent's value, so a shortcut can pass it on to "Speak Text" or
//  "Show Result" without Siri having to say it.
//
//  Fuelling goes to the coach under Nutrition, so nothing is read for an
//  athlete who doesn't share that. It reads the server, not Health, so a
//  locked phone is enough.
//

import AppIntents
import Foundation

struct FuelPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Run Fuel Plan"
    static let description = IntentDescription(
        "Tells you the fuelling plan on your next planned run, and returns it as text."
    )

    @Dependency private var session: SessionStore
    @Dependency private var scheduleManager: WorkoutScheduleManager
    @Dependency private var fuelStore: FuelStore

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }
        guard DataConsent.current.contains(.nutrition) else { throw LoopbackIntentError.fuellingNotShared }

        try await scheduleManager.loadScheduleForAction()
        guard let next = scheduleManager.upcomingWorkouts.lazy.compactMap({ PlannedRunEntity($0) }).first else {
            return answer("You have no runs planned.")
        }

        let plan: SessionFuel?
        do {
            plan = try await withTimeLimit(10) { try await fuelStore.loadSessionFuel(sessionId: next.id) }
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }

        let when = IntentPhrasing.when(next.date)
        guard let plan, !plan.entries.isEmpty else {
            return answer("There's no fuel plan on \(next.name) \(when).")
        }
        return answer("For \(next.name) \(when): \(Self.spoken(plan)).")
    }

    private func answer(_ sentence: String) -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        .result(value: sentence, dialog: IntentDialog(stringLiteral: sentence))
    }

    /// "a gel at 5 km, a gel at 10 km and 500 ml of drink; 60 g carbs at 60 g an hour".
    /// Placed items come first in running order, then what has no place.
    private static func spoken(_ plan: SessionFuel) -> String {
        let units = DisplayUnits.current
        let placed = plan.entries
            .filter { $0.atDistance != nil }
            .sorted { ($0.atDistance ?? 0) < ($1.atDistance ?? 0) }
        let unplaced = plan.entries.filter { $0.atDistance == nil }

        var items: [String] = placed.map { entry in
            "\(entry.name) at \(units.distance(meters: entry.atDistance ?? 0))"
        }
        items += unplaced.map { entry in
            if let ml = entry.volumeMl, ml > 0 { return "\(FuelFormat.volume(ml)) of \(entry.name)" }
            return entry.name
        }

        var sentence = items.formatted(.list(type: .and))
        if let totals = totals(plan.summary) { sentence += "; \(totals)" }
        return sentence
    }

    /// "60 g carbs at 60 g an hour and 100 mg caffeine"; nil when there are no figures.
    private static func totals(_ summary: FuelSummary) -> String? {
        var parts: [String] = []
        if summary.carbsG > 0 {
            let rate = summary.carbsPerHourG.map { " at \(FuelFormat.number($0)) g an hour" } ?? ""
            parts.append("\(FuelFormat.number(summary.carbsG)) g carbs\(rate)")
        }
        if summary.caffeineMg > 0 { parts.append("\(FuelFormat.number(summary.caffeineMg)) mg caffeine") }
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and))
    }
}
