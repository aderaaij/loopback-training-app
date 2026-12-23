//
//  RacePacer.swift
//  OpenHealthSync
//
//  The session of a race day as Apple's Pacer: the race's distance in its
//  goal time, instead of the steps the coach wrote. Which session is the
//  race is a guess, by the day and the length, so the app only offers it and
//  the athlete switches it on.
//
//  The choice is kept on this phone, with the planned session, so that it
//  can be taken back without the server. The server keeps the session as the
//  coach wrote it and isn't told: it has no word for a pacer.
//

import Foundation
import HealthKit
import WorkoutKit

/// What the pacer is set to.
nonisolated struct RacePacer: Equatable, Sendable {
    let race: PlanRace
    /// Metres: the course as the plan has it, 21,097.5 for a half marathon.
    let distance: Double
    /// Seconds.
    let time: Double

    /// Nil for a race without a distance or a goal time, and for a goal
    /// nobody runs: a half marathon in "1:55" reads as under two minutes.
    init?(_ race: PlanRace) {
        guard let distance = race.distance, let time = race.targetTime,
              Self.plausiblePaces.contains(time / (distance / 1000)) else { return nil }
        self.race = race
        self.distance = distance
        self.time = time
    }

    /// Seconds per km.
    private static let plausiblePaces = 120.0...1200.0
    /// How far a session's length may be from the race's, as a share of it.
    private static let margin = 0.1

    /// The pacer to offer for a session on `day`: the race of that day, when
    /// it has a goal time and the session is about as long. Not for a run
    /// indoors, which is no race.
    static func offered(
        for session: CustomWorkout, on day: DateComponents, among races: [PlanRace], calendar: Calendar = .current
    ) -> RacePacer? {
        guard session.activity == .running, session.location != .indoor else { return nil }
        // The race's day is the server's, the session's the phone's.
        let day = calendar.gregorian(day)
        return races
            .filter { $0.year == day.year && $0.month == day.month && $0.day == day.day }
            .compactMap(RacePacer.init)
            .first { $0.isAboutAsLong(as: session) }
    }

    /// With the warm-up and the cooldown or without them: a coach writes the
    /// race either way. Time counts at the goal pace. A main part that is one
    /// open step has no length to hold against the race's, and is how a race
    /// without instructions is written.
    private func isAboutAsLong(as session: CustomWorkout) -> Bool {
        func meters(_ goal: WorkoutGoal) -> Double? {
            switch goal {
            case .distance(let value, let unit):
                Measurement(value: value, unit: unit).converted(to: .meters).value
            case .time(let value, let unit):
                Measurement(value: value, unit: unit).converted(to: .seconds).value * distance / time
            default:
                nil
            }
        }
        let steps = session.blocks.flatMap { block in block.steps.map { (goal: $0.step.goal, times: max(block.iterations, 1)) } }
        if steps.count == 1, steps[0].goal == .open { return true }

        var main = 0.0
        for step in steps {
            guard let length = meters(step.goal) else { return false }
            main += length * Double(step.times)
        }
        let around = [session.warmup, session.cooldown].compactMap { $0.flatMap { meters($0.goal) } }.reduce(0, +)
        return [main, main + around].contains { abs($0 - distance) <= distance * Self.margin }
    }

    /// The workout for the watch, its distance in the athlete's units.
    func workout(location: HKWorkoutSessionLocationType, units: DisplayUnits) -> PacerWorkout {
        PacerWorkout(
            activity: .running, location: location,
            distance: Measurement(value: distance, unit: UnitLength.meters)
                .converted(to: units == .imperial ? .miles : .kilometers),
            time: Measurement(value: time, unit: .seconds)
        )
    }
}

// MARK: - The athlete's choice

/// The sessions the athlete wants paced, on this phone.
nonisolated struct RacePacerSessions {
    struct Choice: Codable, Equatable {
        /// The race as it was last known, for as long as the plans haven't
        /// been read.
        var race: PlanRace
        /// The planned session, as WorkoutKit writes one down: a pacer has no
        /// name and no steps, so nothing else on the phone holds them.
        var planned: Data

        var session: CustomWorkout? {
            guard case .custom(let session)? = (try? WorkoutPlan(from: planned))?.workout else { return nil }
            return session
        }
    }

    private static let key = "racePacers"
    private let defaults: UserDefaults
    private(set) var choices: [UUID: Choice]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        choices = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([UUID: Choice].self, from: $0) } ?? [:]
    }

    /// The name of a session that is on the watch as a pacer.
    static func name(of id: UUID, defaults: UserDefaults = .standard) -> String? {
        RacePacerSessions(defaults: defaults).choices[id]?.session?.displayName
    }

    /// False when the session can't be written down, and then it must stay
    /// as it is: there would be no way back.
    mutating func set(_ id: UUID, race: PlanRace, planned session: CustomWorkout) -> Bool {
        guard let planned = try? WorkoutPlan(.custom(session), id: id).dataRepresentation else { return false }
        let choice = Choice(race: race, planned: planned)
        if choices[id] != choice {
            choices[id] = choice
            save()
        }
        return true
    }

    mutating func forget(_ id: UUID) {
        guard choices.removeValue(forKey: id) != nil else { return }
        save()
    }

    /// Forgets the sessions the phone no longer has.
    mutating func keep(only known: Set<UUID>) {
        guard !known.isSuperset(of: choices.keys) else { return }
        choices = choices.filter { known.contains($0.key) }
        save()
    }

    mutating func removeAll() {
        choices = [:]
        save()
    }

    /// The session as it goes on the watch on `day`: the pacer when the
    /// athlete chose it and the race is still that day's, the session itself
    /// otherwise. The choice stays either way, since the race and its session
    /// can be moved one after the other. `races` is nil while the plans
    /// haven't been read.
    mutating func version(
        of session: CustomWorkout, id: UUID, on day: DateComponents, races: [PlanRace]?, units: DisplayUnits
    ) -> WorkoutPlan {
        let planned = WorkoutPlan(.custom(session), id: id)
        guard let choice = choices[id] else { return planned }
        let pacer = RacePacer.offered(for: session, on: day, among: races ?? [choice.race])
        guard set(id, race: pacer?.race ?? choice.race, planned: session), let pacer else { return planned }
        return WorkoutPlan(.pacer(pacer.workout(location: session.location, units: units)), id: id)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(choices), forKey: Self.key)
    }
}

// MARK: - Telling versions apart

nonisolated extension WorkoutPlan.Workout {
    var isPacer: Bool {
        if case .pacer = self { true } else { false }
    }

    /// Whether the watch has to get `wanted` in place of this one: a pacer
    /// for the steps or the other way round, or another distance or time.
    /// The unit a distance is written in is no difference.
    func isPacedUnlike(_ wanted: WorkoutPlan.Workout) -> Bool {
        guard case .pacer(let mine) = self, case .pacer(let other) = wanted else { return isPacer != wanted.isPacer }
        return abs(mine.distance.converted(to: .meters).value - other.distance.converted(to: .meters).value) > 1
            || abs(mine.time.converted(to: .seconds).value - other.time.converted(to: .seconds).value) > 0.5
    }
}
