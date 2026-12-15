//
//  FuelPlanIntent.swift
//  OpenHealthSync
//
//  "What's the fuel plan for my next run": reads out the fuelling plan on
//  the next planned session, the one its screen shows. If the server doesn't
//  answer it reads the last copy the phone saved. The sentence is also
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
            return answer(String(localized: "You have no runs planned."))
        }

        // Mid-run the server may not answer, which is when this is asked. The
        // last plan the phone saw does as well: a plan rarely changes between
        // the evening before and the run, and the sentence says it's a copy.
        // With a copy at hand the server gets a few seconds, not ten: a
        // runner is waiting on the answer.
        let saved = await fuelStore.cachedSessionFuel(sessionId: next.id)
        let plan: SessionFuel?
        var fromPhone = false
        do {
            plan = try await withTimeLimit(saved == nil ? 10 : 4) {
                try await fuelStore.loadSessionFuel(sessionId: next.id)
            }
        } catch {
            guard let saved else { throw LoopbackIntentError.fuelPlanUnavailable }
            plan = saved
            fromPhone = true
        }

        let when = IntentPhrasing.when(next.date)
        guard let plan, !plan.entries.isEmpty else {
            return answer(String(
                localized: "There's no fuel plan on \(next.name) \(when).",
                comment: "Siri's answer. First placeholder: the run's name. Second: when it is planned, as 'tomorrow at 08:00' or 'on Sunday'."
            ))
        }

        let items = Self.items(plan.entries)
        let reading: String
        if let totals = Self.totals(plan.summary) {
            reading = String(
                localized: "For \(next.name) \(when): \(items); \(totals).",
                comment: "Siri reading out a fuel plan. In order: the run's name, when it is planned ('tomorrow at 08:00'), what to take as a list ('Gel at 5 km, Gel at 10 km and 500 ml of Drink') and the totals ('60 g carbs and 100 mg caffeine')."
            )
        } else {
            reading = String(
                localized: "For \(next.name) \(when): \(items).",
                comment: "Siri reading out a fuel plan. In order: the run's name, when it is planned ('tomorrow at 08:00') and what to take as a list ('Gel at 5 km, Gel at 10 km and 500 ml of Drink')."
            )
        }
        guard fromPhone else { return answer(reading) }
        let copy = String(localized: "Your server didn't answer, so this is the plan saved on your iPhone.")
        return answer("\(copy) \(reading)")
    }

    /// "Gel at 5 km, Gel at 10 km and 500 ml of Drink". Placed items come
    /// first in running order, then what has no place. Confirm Last Run's
    /// Fuel Plan says a plan the same way.
    @MainActor
    static func items(_ entries: [FuelEntry]) -> String {
        let units = DisplayUnits.current
        let placed = entries
            .filter { $0.atDistance != nil }
            .sorted { ($0.atDistance ?? 0) < ($1.atDistance ?? 0) }
        let unplaced = entries.filter { $0.atDistance == nil }

        var items: [String] = placed.map { entry in
            // As the fuel card writes a position: "5 km", not "5.00 km".
            let position = FuelFormat.number(units.distanceValue(meters: entry.atDistance ?? 0))
            return String(
                localized: "\(entry.name) at \(position) \(units.distanceUnit)",
                comment: "Spoken by Siri, inside a list: something to take at a point in a run, as 'Gel at 5 km'. In order: the product's name, the distance and its unit ('km' or 'mi')."
            )
        }
        items += unplaced.map { entry in
            guard let ml = entry.volumeMl, ml > 0 else { return entry.name }
            return String(
                localized: "\(FuelFormat.volume(ml)) of \(entry.name)",
                comment: "Spoken by Siri, inside a list: an amount of a drink, as '500 ml of Sports Drink'. First placeholder: the volume. Second: the product's name."
            )
        }
        return items.formatted(.list(type: .and))
    }

    /// "60 g carbs and 100 mg caffeine"; nil when there are no figures. No rate
    /// per hour: the server works that out only for a finished workout.
    private static func totals(_ summary: FuelSummary) -> String? {
        var parts: [String] = []
        if summary.carbsG > 0 {
            parts.append(String(localized: "\(FuelFormat.number(summary.carbsG)) g carbs"))
        }
        if summary.caffeineMg > 0 {
            parts.append(String(localized: "\(FuelFormat.number(summary.caffeineMg)) mg caffeine"))
        }
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and))
    }
}
