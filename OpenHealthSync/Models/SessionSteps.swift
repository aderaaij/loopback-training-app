//
//  SessionSteps.swift
//  OpenHealthSync
//
//  A planned session's goals and targets in words: "10 min", "400 m",
//  "Pace: 4:05–4:20 /km". The session's own screen writes them this way
//  (`ScheduledWorkoutDetailView`), and the Next Run snapshot carries the
//  same words to the watch app, which can't read the athlete's units.
//

import Foundation
import HealthKit
import WorkoutKit

/// How a session's goals and targets are put into words.
struct StepWording {
    let units: DisplayUnits
    /// Running, walking and hiking targets are paces; everything else is a
    /// speed.
    let isOnFoot: Bool

    static func isOnFoot(_ activity: HKWorkoutActivityType) -> Bool {
        [.running, .walking, .hiking].contains(activity)
    }

    func goal(_ goal: WorkoutGoal) -> String {
        switch goal {
        case .open:
            return String(
                localized: "goal.open",
                defaultValue: "Open",
                comment: "A workout step with no set distance or time: it lasts until the athlete moves on."
            )
        case .distance(let value, let unit):
            return measurement(Measurement(value: value, unit: unit))
        case .time(let value, let unit):
            return duration(Measurement(value: value, unit: unit))
        case .energy(let value, let unit):
            return measurement(Measurement(value: value, unit: unit))
        case .poolSwimDistanceWithTime(let distance, let time):
            return String(
                localized: "\(measurement(distance)) in \(duration(time))",
                comment: "A pool swim goal: the first placeholder is a distance, the second the time to swim it in."
            )
        @unknown default:
            return String(localized: "Unknown", comment: "A workout goal of a kind this version of the app doesn't know.")
        }
    }

    /// Durations arrive from WorkoutKit in seconds; render them in the largest
    /// sensible units ("20 min", "1 hr, 15 min") instead of "1,200 sec".
    func duration(_ measurement: Measurement<UnitDuration>) -> String {
        let seconds = measurement.converted(to: .seconds).value
        return self.seconds(seconds).isEmpty ? self.measurement(measurement) : self.seconds(seconds)
    }

    func seconds(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .short
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: seconds) ?? ""
    }

    func measurement<T: Dimension>(_ measurement: Measurement<T>) -> String {
        // Distances authored in km or miles follow the unit preference;
        // everything else is shown as written.
        if let length = measurement as? Measurement<UnitLength> {
            let preferred = units.preferred(length)
            if preferred.unit != length.unit { return self.measurement(preferred) }
        }
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .providedUnit
        // The formatter keeps its own locale, the reader's, so the decimal
        // mark follows the region like every other figure in the app
        // ("0,62 mi" beside "3,96 mi" on a Dutch phone).
        // Distances get two decimals, like completed runs: at one, a mile
        // figure is too coarse (1200 m would read 0.7 mi, not 0.75).
        formatter.numberFormatter.maximumFractionDigits = measurement is Measurement<UnitLength> ? 2 : 1
        return formatter.string(from: measurement)
    }

    /// WorkoutKit counts heart rate and cadence in a unit of its own, which
    /// a formatter writes as "count/min".
    private func perMinute(_ measurement: Measurement<UnitFrequency>) -> String {
        measurement.converted(to: WorkoutAlertMetric.countPerMinute).value.formatted(upTo: 0)
    }

    func alert(_ alert: any WorkoutAlert) -> String {
        if let speedAlert = alert as? SpeedRangeAlert {
            // The watch stores the target as a speed, and m/s means nothing
            // to anyone. On foot it reads as a pace; otherwise as km/h or mph.
            let lower = speedAlert.target.lowerBound.converted(to: .metersPerSecond).value
            let upper = speedAlert.target.upperBound.converted(to: .metersPerSecond).value
            return isOnFoot
                ? String(localized: "Pace: \(units.paceRange(metersPerSecond: lower, upper))")
                : String(localized: "Speed: \(units.speedRange(metersPerSecond: lower, upper))")
        } else if let hrAlert = alert as? HeartRateRangeAlert {
            let lower = perMinute(hrAlert.target.lowerBound)
            let upper = "\(perMinute(hrAlert.target.upperBound)) \(UnitLabel.bpm)"
            return String(
                localized: "HR: \(lower) – \(upper)",
                comment: "A heart rate target on a workout step. HR is short for heart rate; the placeholders are the lowest and highest rate."
            )
        } else if let hrZone = alert as? HeartRateZoneAlert {
            return String(
                localized: "HR Zone \(hrZone.zone)",
                comment: "A heart rate zone target on a workout step. HR is short for heart rate; the placeholder is the zone's number."
            )
        } else if let cadenceAlert = alert as? CadenceRangeAlert {
            let lower = perMinute(cadenceAlert.target.lowerBound)
            let upper = "\(perMinute(cadenceAlert.target.upperBound))/\(UnitLabel.minutes)"
            return String(
                localized: "Cadence: \(lower) – \(upper)",
                comment: "A cadence target on a workout step: the placeholders are the lowest and highest steps per minute."
            )
        } else if let powerAlert = alert as? PowerRangeAlert {
            let lower = powerAlert.target.lowerBound
            let upper = powerAlert.target.upperBound
            return String(
                localized: "Power: \(measurement(lower)) – \(measurement(upper))",
                comment: "A power target on a workout step: the placeholders are the lowest and highest power, in watts."
            )
        } else if let powerZone = alert as? PowerZoneAlert {
            return String(
                localized: "Power Zone \(powerZone.zone)",
                comment: "A power zone target on a workout step; the placeholder is the zone's number."
            )
        }
        return String(localized: "Alert active", comment: "A workout step has a target of a kind the app can't describe.")
    }
}

// MARK: - In one line

extension StepWording {
    /// What a session consists of, in one line: "Warmup · 6 × 3 min ·
    /// Cooldown". The recoveries between the reps are left to the session's
    /// own screen, unless a block has nothing else. Nil when there is nothing
    /// to say, or for a kind of workout the app doesn't take apart. The watch
    /// has a long step in pieces for the distance alerts, every `alertEvery`
    /// meters; here it is one length again, or an easy run reads as intervals.
    func outline(_ workout: WorkoutPlan.Workout, alertEvery: Double? = nil) -> String? {
        switch workout {
        case .custom(let custom):
            var parts: [String] = []
            if custom.warmup != nil { parts.append(String(localized: "Warmup")) }
            for block in IntervalResults.wholeBlocks(of: custom, alertEvery: alertEvery) where !block.steps.isEmpty {
                let work = block.steps.filter { $0.purpose == .work }
                let steps = work.isEmpty ? block.steps : work
                let round = steps.map { goal($0.step.goal) }.joined(separator: " + ")
                parts.append(block.iterations > 1
                    ? "\(block.iterations) × " + (steps.count > 1 ? "(\(round))" : round)
                    : round)
            }
            if custom.cooldown != nil { parts.append(String(localized: "Cooldown")) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .goal(let single):
            return goal(single.goal)
        case .pacer:
            return workout.snapshotPacer(units: units)
        default:
            return nil
        }
    }

    /// The time the whole session takes, where it can be told. The least a
    /// session takes is left out: beside "Warmup · 8 km · Cooldown", "≥ 15
    /// min" reads as the length of the run.
    func wholeLength(_ workout: WorkoutPlan.Workout) -> String? {
        guard case .custom(let custom) = workout, let length = SessionLength(custom),
              length.certainty != .atLeast else { return nil }
        return self.length(length)
    }
}

// MARK: - For the snapshot

extension WorkoutPlan.Workout {
    /// The session's parts for the Next Run snapshot, in the order they are
    /// run. Nil for a session with nothing to list: a run of one length, or
    /// a kind of workout the app doesn't take apart.
    func snapshotSteps(units: DisplayUnits) -> [NextRunSnapshot.Block]? {
        guard case .custom(let custom) = self else { return nil }
        let wording = StepWording(units: units, isOnFoot: StepWording.isOnFoot(custom.activity))
        func step(_ kind: NextRunSnapshot.Step.Kind, _ step: WorkoutStep) -> NextRunSnapshot.Step {
            NextRunSnapshot.Step(kind: kind, goal: wording.goal(step.goal), target: step.alert.map(wording.alert))
        }

        var blocks: [NextRunSnapshot.Block] = []
        if let warmup = custom.warmup {
            blocks.append(NextRunSnapshot.Block(times: 1, steps: [step(.warmup, warmup)]))
        }
        for block in custom.blocks where !block.steps.isEmpty {
            blocks.append(NextRunSnapshot.Block(
                times: max(block.iterations, 1),
                steps: block.steps.map { step($0.purpose == .work ? .work : .recovery, $0.step) }
            ))
        }
        if let cooldown = custom.cooldown {
            blocks.append(NextRunSnapshot.Block(times: 1, steps: [step(.cooldown, cooldown)]))
        }
        return blocks.isEmpty ? nil : blocks
    }

    /// What a pacer is set to, for the watch app: "1:55:00 · 5:27 /km". Nil
    /// for any other session.
    func snapshotPacer(units: DisplayUnits) -> String? {
        guard case .pacer(let pacer) = self else { return nil }
        let seconds = pacer.time.converted(to: .seconds).value
        let pace = units.pace(duration: seconds, meters: pacer.distance.converted(to: .meters).value)
        return "\(DurationText.stopwatch(seconds)) · \(pace)"
    }
}
