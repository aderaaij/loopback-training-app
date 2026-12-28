//
//  SetLastRunShoesIntent.swift
//  OpenHealthSync
//
//  "Set Last Run Shoes": puts one of the athlete's pairs on the latest run in
//  Health, the pair the run's own screen shows. Setting a pair is also how
//  the athlete confirms it (`ShoeStore.assign`), so a run that was given the
//  default pair automatically stops being asked about once this has run.
//

import AppIntents
import Foundation

// MARK: - A pair, as Siri and Shortcuts see it

struct ShoeEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Shoes")
    static let defaultQuery = ShoeQuery()

    let id: UUID

    @Property(title: "Name")
    var name: String

    /// "412 km", or "412 / 800 km" for a pair with a target.
    let detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: .init(systemName: "shoe"))
    }

    @MainActor
    init(_ shoe: Shoe) {
        let units = DisplayUnits.current
        func whole(_ meters: Double) -> String { String(Int(units.distanceValue(meters: meters).rounded())) }
        // The plain stored value first: `name` is a property wrapper, and
        // setting it before every stored property has a value doesn't compile.
        if let target = shoe.targetDistance {
            detail = "\(whole(shoe.distance)) / \(whole(target)) \(units.distanceUnit)"
        } else {
            detail = "\(whole(shoe.distance)) \(units.distanceUnit)"
        }
        id = shoe.id
        name = shoe.name
    }
}

struct ShoeQuery: EntityStringQuery {
    @Dependency private var shoeStore: ShoeStore

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ShoeEntity] {
        await pairs().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ShoeEntity] {
        await pairs().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ShoeEntity] {
        await pairs()
    }

    /// The pairs in use, as the run's own screen offers them: a retired pair
    /// takes no more runs. Empty while the server can't be reached.
    @MainActor
    private func pairs() async -> [ShoeEntity] {
        _ = try? await withTimeLimit(5) { await shoeStore.load() }
        return shoeStore.inUse.map(ShoeEntity.init)
    }
}

// MARK: - The action

struct SetLastRunShoesIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Last Run Shoes"
    static let description = IntentDescription(
        "Puts one of your pairs of shoes on your latest run, and counts it as checked."
    )
    /// It reads the latest run from Health, which a locked phone can't.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Shoes", description: "One of the pairs saved under Shoes in Loopback's settings.")
    var shoe: ShoeEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Put \(\.$shoe) on the last run")
    }

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager
    @Dependency private var shoeStore: ShoeStore

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }
        guard StandInServer.hasServer else { throw LoopbackIntentError.needsServer }

        _ = try? await withTimeLimit(8) { await shoeStore.load() }
        guard shoeStore.loadState == .loaded else { throw LoopbackIntentError.serverUnreachable }
        guard !shoeStore.inUse.isEmpty else {
            return answer(String(localized: "You have no shoes saved yet. Add a pair under Shoes in Loopback's settings."))
        }
        let picked: ShoeEntity
        if let shoe {
            picked = shoe
        } else {
            picked = try await $shoe.requestDisambiguation(
                among: shoeStore.inUse.map(ShoeEntity.init),
                dialog: "Which shoes did you wear?"
            )
        }
        guard let chosen = shoeStore.inUse.first(where: { $0.id == picked.id }) else {
            throw LoopbackIntentError.shoeNotFound
        }

        let run: WorkoutSummary?
        do {
            run = try await workoutManager.latestRun()
        } catch {
            throw LoopbackIntentError.healthUnreadable
        }
        guard let run else {
            return answer(String(localized: "There are no runs in Health yet."))
        }
        // The pair hangs on the run as the server has it.
        try await workoutManager.requireOnServer(run)

        do {
            try await withTimeLimit(15) {
                try await shoeStore.assign(shoeId: chosen.id, toWorkout: run.id)
            }
        } catch WorkoutAPIError.serverError(404) {
            // The pair was in the list the server gave a moment ago, so it is
            // the run the server doesn't hold, whatever the phone remembers
            // having sent.
            throw LoopbackIntentError.runNotOnServer
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }

        return answer(String(
            localized: "Your run \(IntentPhrasing.whenPast(run.startDate)) is now on \(chosen.name).",
            comment: "Siri, after putting a pair of shoes on the latest run. First placeholder: the day of the run, as 'today', 'yesterday' or 'on Thursday'. Second: the name of the pair."
        ))
    }
}
