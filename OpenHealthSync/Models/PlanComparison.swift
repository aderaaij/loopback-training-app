//
//  PlanComparison.swift
//  OpenHealthSync
//
//  Whether a recorded run matches the session it counts for, and if not,
//  how: cut short, carried on after the last step, or run some other way.
//
//  The comparison is made on the phone, against the plan as the watch ran
//  it. The watch leaves one record per planned step on the workout, keyed
//  by the step's place in the plan, and nothing at all for running that
//  went on after the last step: that part only shows in the workout's
//  totals. So a short run is read from the steps, a long one from what the
//  totals hold beyond them.
//
//  Foundation only, so it can be run on its own. `PlanComparison+Health`
//  builds the two inputs from WorkoutKit and HealthKit.
//

import Foundation

// MARK: - What was planned

/// One step of a session as the watch runs it, repeats counted out.
nonisolated struct PlannedStep: Sendable, Equatable {
    enum Role: String, Sendable {
        case warmup, work, recovery, cooldown
    }

    enum Goal: Sendable, Equatable {
        case distance(Double)   // meters
        case time(Double)       // seconds
        /// Runs until the athlete moves on. Energy goals count as open too:
        /// there is no telling how far or long one is.
        case open
    }

    /// The step's place in the plan, the way the watch writes it on the
    /// step's record: `part.repeat.step`, all counted from 0. A part is the
    /// warmup, a block or the cooldown, in that order, leaving out a warmup
    /// or cooldown the plan doesn't have.
    var keyPath: String
    var role: Role
    var goal: Goal
    /// The slow end of the step's pace target, in meters per second.
    var minSpeed: Double?
}

nonisolated struct PlannedSession: Sendable, Equatable {
    /// Every step in the order it is run.
    var steps: [PlannedStep]
}

// MARK: - What was recorded

nonisolated struct RecordedStep: Sendable, Equatable {
    var keyPath: String
    var distance: Double?   // meters
    var duration: Double    // seconds
    /// The watch's own word that the step ran to the goal it had. It leaves
    /// that off a step that was ended by hand, and off the one the workout
    /// ended in.
    var metGoal = false
}

nonisolated struct RecordedRun: Sendable, Equatable {
    /// The whole workout, in meters. Nil when it has no distance.
    var distance: Double?
    /// The whole workout, in seconds, pauses left out.
    var duration: Double
    /// One per planned step the watch started. Empty when the workout was
    /// not run from a plan, or was recorded by something other than the
    /// watch's own Workout app.
    var steps: [RecordedStep]
    /// Clock time between the end of the last step and the end of the
    /// workout. Nil without steps.
    var tailSeconds: Double?
    /// Recorded by the Workout app on Apple Watch. Only then does a workout
    /// without step records mean the plan was not followed; another watch
    /// or app never writes them.
    var recordedOnWatch: Bool
    /// Run indoors, on a treadmill: the distance is the watch's estimate.
    var indoor = false
}

// MARK: - The difference

nonisolated struct PlanDeviation: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable {
        case shorter, longer, different
    }

    enum Difference: String, Codable, Sendable {
        /// The workout has none of the session's steps.
        case structure
        /// The steps were run, most of the paced ones well under target.
        case pace
    }

    enum Measure: String, Codable, Sendable {
        case distance, time
    }

    var kind: Kind
    /// Set for `.different` only.
    var difference: Difference?
    /// What `planned` and `actual` are in: meters or seconds.
    var measure: Measure
    /// What the session's steps add up to.
    var planned: Double
    /// How much of that was done for a short run; the whole run otherwise.
    var actual: Double
    /// The session mixes distance and time steps, so its distance steps
    /// were turned into time at this run's average pace.
    var estimated: Bool
    /// Steps in the session, and how many were finished. Nil without step
    /// records.
    var stepsPlanned: Int?
    var stepsCompleted: Int?
}

// MARK: - Comparing

nonisolated enum PlanComparison {
    /// Less of the session than this is a short run. A run that ends a few
    /// seconds into its cooldown's last minute is not.
    static let shortBelow = 0.9
    /// A step counts as finished from here. The watch records a finished
    /// distance step a little over its goal and a time step on it, but not
    /// always: a short step that ran its time can be down a fraction of a
    /// second under it, which is more than this leaves of twenty seconds.
    static let stepDoneFrom = 0.98
    /// So a step the watch marked as run to its goal (`RecordedStep.metGoal`)
    /// is finished when it is down this close under it. No further: the
    /// mark is about the goal the watch had, and a session can have been
    /// changed since.
    static let metGoalWithinSeconds = 2.0
    static let metGoalWithinMeters = 15.0

    /// Whether a step that came to so much of what it asked, both in meters
    /// or both in seconds, was finished.
    static func isFinished(_ ran: Double, of asked: Double, inMeters: Bool, metGoal: Bool) -> Bool {
        if ran >= asked * stepDoneFrom { return true }
        return metGoal && ran >= asked - (inMeters ? metGoalWithinMeters : metGoalWithinSeconds)
    }
    /// Running on after the session counts once it lasts this share of the
    /// session's time, but never under five minutes and never needing more
    /// than ten: a lap around the block to round off the kilometers is not
    /// worth a question, an extra ten minutes is, however long the run.
    static let longShare = 0.10
    static let longAtLeast = 300.0
    static let longAtMost = 600.0
    /// On a treadmill the watch works the distance out from the arm's swing,
    /// and the treadmill counts its own. An athlete who goes by the
    /// treadmill stops or runs on by the difference, so a session with
    /// distance steps is only called shorter or longer from this share on,
    /// and no pace is held against its target.
    static let treadmillMargin = 0.25
    /// What came after the last step counts as running at this share of the
    /// speed held during the steps. Slower is a walk.
    static let runningFrom = 0.6
    /// A paced step run slower than this share of the slow end of its
    /// target was not run at that pace.
    static let slowBelow = 0.9
    /// A paced step is judged once at least this much of it was run.
    static let paceJudgedFrom = 0.5

    /// How many seconds of running beyond a session of this length make
    /// the run a longer one.
    static func longAfter(sessionSeconds: Double) -> Double {
        min(max(sessionSeconds * longShare, longAtLeast), longAtMost)
    }

    /// Nil when the run matches the session, or when there is nothing to
    /// hold it against: a session of open steps only, or a workout without
    /// the figure the session is measured in.
    static func compare(plan: PlannedSession, run: RecordedRun) -> PlanDeviation? {
        let measurable = plan.steps.filter { $0.goal != .open }
        guard !measurable.isEmpty else { return nil }
        let hasOpenStep = measurable.count < plan.steps.count

        let allDistance = measurable.allSatisfy { if case .distance = $0.goal { true } else { false } }
        let allTime = measurable.allSatisfy { if case .time = $0.goal { true } else { false } }
        let measure: PlanDeviation.Measure = allDistance ? .distance : .time
        let estimated = !allDistance && !allTime
        let byEstimate = run.indoor && !allTime
        let shortBelow = byEstimate ? 1 - treadmillMargin : shortBelow
        func longAfter(sessionSeconds: Double) -> Double {
            byEstimate
                ? max(sessionSeconds * treadmillMargin, longAtLeast)
                : Self.longAfter(sessionSeconds: sessionSeconds)
        }

        // Seconds per meter over the whole run, to put a distance step on
        // the same scale as the time steps around it.
        var secondsPerMeter: Double?
        if let distance = run.distance, distance > 0, run.duration > 0 {
            secondsPerMeter = run.duration / distance
        }
        if estimated, secondsPerMeter == nil { return nil }

        /// A goal in the session's measure.
        func size(_ goal: PlannedStep.Goal) -> Double {
            switch (goal, measure) {
            case (.distance(let meters), .distance): meters
            case (.distance(let meters), .time): meters * (secondsPerMeter ?? 0)
            case (.time(let seconds), _): seconds
            case (.open, _): 0
            }
        }

        let planned = measurable.reduce(0) { $0 + size($1.goal) }
        guard planned > 0 else { return nil }

        func deviation(
            _ kind: PlanDeviation.Kind,
            _ difference: PlanDeviation.Difference? = nil,
            actual: Double,
            stepsCompleted: Int? = nil
        ) -> PlanDeviation {
            PlanDeviation(
                kind: kind, difference: difference, measure: measure,
                planned: planned, actual: actual, estimated: estimated,
                stepsPlanned: stepsCompleted == nil ? nil : plan.steps.count,
                stepsCompleted: stepsCompleted
            )
        }

        /// The whole run in the session's measure.
        let runTotal: Double? = measure == .distance ? run.distance : run.duration
        /// The session's length in time, whatever it is measured in: a
        /// distance session takes what this run's average pace makes of it.
        /// "Longer" is always judged in minutes.
        let sessionSeconds: Double? = measure == .time ? planned : secondsPerMeter.map { planned * $0 }

        // MARK: Without step records: totals only

        guard !run.steps.isEmpty else {
            guard let runTotal else { return nil }
            if runTotal / planned < shortBelow {
                return deviation(.shorter, actual: runTotal)
            }
            // Intervals that the watch has no steps for were not run with
            // it. A plain run is a plain run either way.
            if run.recordedOnWatch, plan.steps.contains(where: { $0.role == .recovery }) {
                return deviation(.different, .structure, actual: runTotal)
            }
            if !hasOpenStep, let sessionSeconds {
                let over = runTotal - planned
                let overSeconds = measure == .time ? over : over * (secondsPerMeter ?? 0)
                if overSeconds >= longAfter(sessionSeconds: sessionSeconds) {
                    return deviation(.longer, actual: runTotal)
                }
            }
            return nil
        }

        // MARK: With step records

        // A step's record, by its place in the plan. Two records for one
        // place are added up.
        var recorded: [String: RecordedStep] = [:]
        for step in run.steps {
            if var existing = recorded[step.keyPath] {
                existing.duration += step.duration
                if let more = step.distance { existing.distance = (existing.distance ?? 0) + more }
                // The last of them is where the step ended.
                existing.metGoal = step.metGoal
                recorded[step.keyPath] = existing
            } else {
                recorded[step.keyPath] = step
            }
        }

        /// How much of a step's goal was run, from 0 to 1. Nil for an open
        /// step, which has no goal to fall short of.
        func fraction(of step: PlannedStep) -> Double? {
            let record = recorded[step.keyPath]
            switch step.goal {
            case .distance(let meters):
                return meters > 0 ? min(1, (record?.distance ?? 0) / meters) : nil
            case .time(let seconds):
                return seconds > 0 ? min(1, (record?.duration ?? 0) / seconds) : nil
            case .open:
                return nil
            }
        }

        /// Whether a step with a goal was run to it.
        func finished(_ step: PlannedStep) -> Bool {
            guard let record = recorded[step.keyPath] else { return false }
            switch step.goal {
            case .distance(let meters):
                return Self.isFinished(record.distance ?? 0, of: meters, inMeters: true, metGoal: record.metGoal)
            case .time(let seconds):
                return Self.isFinished(record.duration, of: seconds, inMeters: false, metGoal: record.metGoal)
            case .open:
                return true
            }
        }

        var done = 0.0
        var stepsCompleted = 0
        for step in plan.steps {
            if let fraction = fraction(of: step) {
                done += fraction * size(step.goal)
                if finished(step) { stepsCompleted += 1 }
            } else if recorded[step.keyPath] != nil {
                // An open step counts once it was started.
                stepsCompleted += 1
            }
        }

        if done / planned < shortBelow {
            return deviation(.shorter, actual: done, stepsCompleted: stepsCompleted)
        }

        // The steps were run. Were the paced ones run at their pace?
        let paced = plan.steps.filter { step in
            guard step.role == .work, step.minSpeed != nil,
                  let record = recorded[step.keyPath], record.duration > 0, record.distance != nil,
                  (fraction(of: step) ?? 0) >= paceJudgedFrom
            else { return false }
            return true
        }
        let slow = paced.filter { step in
            guard let record = recorded[step.keyPath], let distance = record.distance, let target = step.minSpeed
            else { return false }
            return distance / record.duration < target * slowBelow
        }
        if !run.indoor, !paced.isEmpty, slow.count * 2 > paced.count {
            return deviation(.different, .pace, actual: runTotal ?? done, stepsCompleted: stepsCompleted)
        }

        // What the workout holds beyond its steps is running that went on
        // after the last one. With an open step in the session there is no
        // "after": the plan itself has no end.
        guard !hasOpenStep else { return nil }

        let stepSeconds = run.steps.reduce(0) { $0 + $1.duration }
        let extraSeconds = min(run.duration - stepSeconds, run.tailSeconds ?? .infinity)

        var extraMeters: Double?
        var stepMeters: Double?
        if let total = run.distance, run.steps.allSatisfy({ $0.distance != nil }) {
            let inSteps = run.steps.reduce(0) { $0 + ($1.distance ?? 0) }
            stepMeters = inSteps
            extraMeters = total - inSteps
        }

        guard let sessionSeconds, let runTotal,
              extraSeconds >= longAfter(sessionSeconds: sessionSeconds)
        else { return nil }

        // Was it running? Only answerable with both a distance and a time.
        if let extraMeters, let stepMeters, extraSeconds > 0, stepSeconds > 0, stepMeters > 0 {
            let speedAfter = extraMeters / extraSeconds
            let speedDuring = stepMeters / stepSeconds
            if speedAfter < speedDuring * runningFrom { return nil }
        }

        return deviation(.longer, actual: runTotal, stepsCompleted: stepsCompleted)
    }
}
