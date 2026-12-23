//
//  WorkoutCompositionBuilder.swift
//  OpenHealthSync
//
//  Translates the server's QueuedWorkoutComposition wire format into a
//  WorkoutKit CustomWorkout. Pure string→enum mapping with defensive
//  defaults: unknown values fall back (open goal, running, work purpose)
//  rather than failing, so an older app tolerates newer server vocabulary.
//

import Foundation
import WorkoutKit
import HealthKit

nonisolated enum WorkoutCompositionBuilder {

    /// With `alertEvery`, distance steps in the main part of the workout are
    /// cut into steps of that length, so the watch taps at each one. Warmup
    /// and cooldown can only be one step each, and a step with a time goal
    /// has no distance to cut, so those stay whole. `paceAlert` is what the
    /// watch holds against a pace target.
    static func buildCustomWorkout(
        from composition: QueuedWorkoutComposition,
        alertEvery: DistanceAlert.Interval? = nil,
        paceAlert: PaceAlert = .current
    ) throws -> CustomWorkout {
        let activity = mapActivityType(composition.activityType)
        let location = mapLocation(composition.location)
        func alert(_ source: CompositionAlert?) -> (any WorkoutAlert)? {
            mapAlert(source).flatMap { Self.supported($0, by: paceAlert, activity: activity, location: location) }
        }

        let warmup: WorkoutStep? = composition.warmup.map { step in
            WorkoutStep(goal: mapGoal(step.goal), alert: alert(step.alert))
        }

        let name = mainStepName(for: composition)
        let blocks: [IntervalBlock] = composition.blocks.flatMap { block in
            intervalBlocks(for: block, name: name, alertEvery: alertEvery, alert: alert)
        }

        let cooldown: WorkoutStep? = composition.cooldown.map { step in
            WorkoutStep(goal: mapGoal(step.goal), alert: alert(step.alert))
        }

        func supported(_ step: WorkoutStep) -> WorkoutStep {
            Self.supported(step, activity: activity, location: location)
        }
        return CustomWorkout(
            activity: activity,
            location: location,
            displayName: composition.displayName,
            warmup: warmup.map(supported),
            blocks: blocks.map { block in
                IntervalBlock(
                    steps: block.steps.map { IntervalStep($0.purpose, step: supported($0.step)) },
                    iterations: block.iterations
                )
            },
            cooldown: cooldown.map(supported)
        )
    }

    /// A step without what the watch can't do for this activity in this
    /// place: an unsupported goal becomes an open one, an unsupported target
    /// is left out. Running indoors has no cadence or power targets, and
    /// running anywhere no energy goals or power zones. With one of the last
    /// two WorkoutKit stops the app where the workout is built.
    private static func supported(
        _ step: WorkoutStep, activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType
    ) -> WorkoutStep {
        var step = step
        if !CustomWorkout.supportsGoal(step.goal, activity: activity, location: location) {
            step.goal = .open
        }
        if let alert = step.alert, !CustomWorkout.supportsAlert(alert, activity: activity, location: location) {
            step.alert = nil
        }
        return step
    }

    // MARK: - A Step's Name

    /// The longest name a step gets, in characters. The watch shows it on one
    /// line beside the run's figures, where a longer one would lose its end.
    static let longestStepName = 24

    /// The name of the session's main step: the session's title, when there
    /// is one step between warmup and cooldown and it is run once. Without a
    /// name the watch calls it "Work", also on an easy run. A session with
    /// more steps gets none: the server doesn't name them, and the title is
    /// the whole session's. A title too long for the watch is no name either:
    /// half a title says less than "Work" does.
    static func mainStepName(for composition: QueuedWorkoutComposition) -> String? {
        let blocks = composition.blocks.filter { !$0.steps.isEmpty }
        guard blocks.count == 1, blocks[0].iterations == 1, blocks[0].steps.count == 1 else { return nil }
        let title = composition.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= longestStepName, !title.contains(where: \.isNewline) else { return nil }
        return title
    }

    // MARK: - Distance Alerts

    private static func intervalBlocks(
        for block: CompositionBlock,
        name: String?,
        alertEvery: DistanceAlert.Interval?,
        alert: (CompositionAlert?) -> (any WorkoutAlert)?
    ) -> [IntervalBlock] {
        func step(_ source: CompositionIntervalStep, goal: WorkoutGoal? = nil) -> IntervalStep {
            IntervalStep(
                mapPurpose(source.purpose),
                step: WorkoutStep(goal: goal ?? mapGoal(source.goal), alert: alert(source.alert), displayName: name)
            )
        }
        func cut(_ source: CompositionIntervalStep) -> (full: Int, last: Double?)? {
            guard let alertEvery, source.goal.type == "distance", let value = source.goal.value else { return nil }
            let total = Measurement(value: value, unit: mapLengthUnit(source.goal.unit)).converted(to: .meters).value
            return DistanceAlert.cut(total: total, every: alertEvery.meters)
        }
        guard let alertEvery else {
            return [IntervalBlock(steps: block.steps.map { step($0) }, iterations: block.iterations)]
        }
        let every = WorkoutGoal.distance(alertEvery.value, alertEvery.unit)
        func lastGoal(_ meters: Double) -> WorkoutGoal {
            .distance(meters.rounded(), .meters)
        }

        // A plain run: one step, once. Repeating the short step reads better
        // on the watch ("3 of 8") than eight separate steps.
        if block.steps.count == 1, block.iterations == 1, let source = block.steps.first, let pieces = cut(source) {
            var result = [IntervalBlock(steps: [step(source, goal: every)], iterations: pieces.full)]
            if let last = pieces.last {
                result.append(IntervalBlock(steps: [step(source, goal: lastGoal(last))], iterations: 1))
            }
            return result
        }

        // Repeats can't nest, so inside a repeated block the pieces of a
        // long step follow each other.
        let steps: [IntervalStep] = block.steps.flatMap { source -> [IntervalStep] in
            guard let pieces = cut(source) else { return [step(source)] }
            var result = Array(repeating: step(source, goal: every), count: pieces.full)
            if let last = pieces.last {
                result.append(step(source, goal: lastGoal(last)))
            }
            return result
        }
        return [IntervalBlock(steps: steps, iterations: block.iterations)]
    }

    // MARK: - What the Watch Takes

    /// The alert, a pace target held against what the athlete chose. Where
    /// WorkoutKit doesn't take the average it stays on the current pace. One
    /// it takes in no form is left out, such as a pace on a walk: building
    /// the workout with it would stop the app.
    private static func supported(
        _ alert: any WorkoutAlert, by paceAlert: PaceAlert,
        activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType
    ) -> (any WorkoutAlert)? {
        var choices = [alert]
        if let pace = alert as? SpeedRangeAlert {
            choices.insert(SpeedRangeAlert(target: pace.target, metric: paceAlert.metric), at: 0)
        }
        return choices.first { CustomWorkout.supportsAlert($0, activity: activity, location: location) }
    }

    // MARK: - Mapping Helpers

    private static func mapGoal(_ goal: CompositionGoal) -> WorkoutGoal {
        switch goal.type {
        case "distance":
            guard let value = goal.value else { return .open }
            let unit = mapLengthUnit(goal.unit)
            return .distance(value, unit)
        case "time":
            guard let value = goal.value else { return .open }
            let unit = mapDurationUnit(goal.unit)
            return .time(value, unit)
        case "energy":
            guard let value = goal.value else { return .open }
            let unit = mapEnergyUnit(goal.unit)
            return .energy(value, unit)
        default:
            return .open
        }
    }

    private static func mapAlert(_ alert: CompositionAlert?) -> (any WorkoutAlert)? {
        guard let alert else { return nil }

        switch alert.type {
        case "speed":
            guard let (min, max) = bounds(alert) else { return nil }
            let unit = mapSpeedUnit(alert.unit)
            return SpeedRangeAlert(
                target: Measurement(value: min, unit: unit)...Measurement(value: max, unit: unit),
                metric: .current
            )
        case "heartRate":
            guard let (min, max) = bounds(alert) else { return nil }
            return HeartRateRangeAlert.heartRate(min...max)
        case "heartRateZone":
            guard let zone = alert.zone else { return nil }
            return HeartRateZoneAlert(zone: zone)
        case "cadence":
            guard let (min, max) = bounds(alert) else { return nil }
            return CadenceRangeAlert.cadence(min...max)
        case "power":
            guard let (min, max) = bounds(alert) else { return nil }
            return PowerRangeAlert.power(min...max, unit: .watts)
        case "powerZone":
            guard let zone = alert.zone else { return nil }
            return PowerZoneAlert.power(zone: zone)
        default:
            return nil
        }
    }

    /// A range alert's two ends, lowest first. The queue stores what it is
    /// sent, and a range written the wrong way round ("max": 2.9, "min": 3.3)
    /// would stop the app where the range is built.
    private static func bounds(_ alert: CompositionAlert) -> (Double, Double)? {
        guard let min = alert.min, let max = alert.max else { return nil }
        return (Swift.min(min, max), Swift.max(min, max))
    }

    private static func mapPurpose(_ purpose: String) -> IntervalStep.Purpose {
        switch purpose {
        case "work": return .work
        // "rest" is what older queue rows call it.
        case "recovery", "rest": return .recovery
        default: return .work
        }
    }

    private static func mapActivityType(_ type: String) -> HKWorkoutActivityType {
        switch type {
        case "running": return .running
        case "cycling": return .cycling
        case "walking": return .walking
        case "hiking": return .hiking
        case "swimming": return .swimming
        default: return .running
        }
    }

    private static func mapLocation(_ location: String) -> HKWorkoutSessionLocationType {
        switch location {
        case "outdoor": return .outdoor
        case "indoor": return .indoor
        default: return .unknown
        }
    }

    private static func mapLengthUnit(_ unit: String?) -> UnitLength {
        switch unit {
        case "meters": return .meters
        case "kilometers": return .kilometers
        case "miles": return .miles
        default: return .meters
        }
    }

    private static func mapDurationUnit(_ unit: String?) -> UnitDuration {
        switch unit {
        case "seconds": return .seconds
        case "minutes": return .minutes
        default: return .seconds
        }
    }

    private static func mapEnergyUnit(_ unit: String?) -> UnitEnergy {
        switch unit {
        case "kilocalories": return .kilocalories
        default: return .kilocalories
        }
    }

    private static func mapSpeedUnit(_ unit: String?) -> UnitSpeed {
        switch unit {
        case "metersPerSecond": return .metersPerSecond
        case "kilometersPerHour": return .kilometersPerHour
        default: return .metersPerSecond
        }
    }
}
