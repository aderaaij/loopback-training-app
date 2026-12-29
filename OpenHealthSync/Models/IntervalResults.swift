//
//  IntervalResults.swift
//  OpenHealthSync
//
//  What each step of a structured session came to in the run that did it:
//  the plan as the watch had it, held against the record the watch leaves of
//  every step it runs. Rows and nothing more: whether the run as a whole
//  matched its session is `PlanComparison`'s to say, and pace over a short
//  rep comes from GPS, too rough to pass a verdict on.
//
//  The server joins the same two in `backend/app/step_results.py`; the
//  numbering, the 98% from which a step is finished and what makes records
//  not fit are the same there. It has the session as the coach wrote it,
//  while the plan here has long steps already cut up for the distance alerts
//  (`WorkoutCompositionBuilder`), so here the pieces are found in the plan.
//
//  A step the watch itself marked as run to its goal is finished a little
//  under it too (`PlanComparison.isFinished`): a time step that ran its time
//  can be down a moment short.
//

import Foundation
import WorkoutKit

struct IntervalResults: Equatable {
    /// The record the watch leaves of one step.
    struct Record: Equatable {
        /// `part.repeat.step`, all counted from 0 (see `PlannedStep.keyPath`).
        var keyPath: String
        var distance: Double?   // meters
        var duration: Double    // seconds
        var heartRate: Double?  // average, bpm
        /// The watch's own word that the step ran to the goal it had
        /// (`RecordedRun.stepMetGoal`).
        var metGoal = false
    }

    enum State: Equatable {
        case done
        /// Started, and ended before its goal.
        case cutShort
        case notRun
    }

    /// One step of the session, repeats counted out.
    struct Row: Equatable {
        var role: PlannedStep.Role
        /// The session's part it is in: warmup, a block or cooldown.
        var part: Int
        /// Which of the block's steps of this role it is, and how many there
        /// are: 3 and 6 for the third rep of six.
        var number: Int
        var count: Int
        var goal: WorkoutGoal
        var target: (any WorkoutAlert)?
        var state: State
        /// Nil for a step that was not run.
        var result: Record?

        static func == (a: Row, b: Row) -> Bool {
            a.role == b.role && a.part == b.part && a.number == b.number && a.count == b.count
                && a.goal == b.goal && a.state == b.state && a.result == b.result
                && IntervalResults.isSame(a.target, b.target)
        }
    }

    var rows: [Row]

    /// How far past its goal a step may be recorded, a share plus so many
    /// meters or seconds: the watch moves on when a goal is reached.
    private static let overShare = 0.05
    private static let overMeters = 30.0
    private static let overSeconds = 5.0
    /// So many reps that all stopped this close together, short of the goal,
    /// stopped at another goal and not by hand.
    private static let sameFrom = 3
    private static let sameMeters = 15.0
    private static let sameSeconds = 2.0

    /// Nil when there is nothing to list: a session of one step, no records,
    /// or records that don't fit the session.
    ///
    /// `ranAsPlanned` says that this is the plan the watch kept with the
    /// workout. Any other version can have been edited since, so its goals
    /// have to agree with the records too.
    ///
    /// `alertEvery` is the distance the app is set to tap at now, in meters.
    init?(plan: CustomWorkout, records: [Record], ranAsPlanned: Bool, alertEvery: Double?) {
        let steps = Self.steps(of: plan, alertEvery: alertEvery)
        let records = Self.joined(records)
        guard steps.count > 1, !records.isEmpty else { return nil }

        // The records have to be the session's first steps, in order, with
        // none missing.
        let pieces = steps.flatMap(\.pieces)
        guard records.count <= pieces.count,
              zip(pieces, records).allSatisfy({ $0.keyPath == $1.keyPath }),
              ranAsPlanned || Self.goalsAgree(steps, records)
        else { return nil }

        var left = records[...]
        var rows: [Row] = []
        for step in steps {
            let own = Array(left.prefix(step.pieces.count))
            left = left.dropFirst(own.count)
            let result = own.isEmpty ? nil : Self.together(own)
            rows.append(Row(
                role: step.role, part: step.part, number: step.number, count: step.count,
                goal: step.goal, target: step.target,
                state: Self.state(of: result, goal: step.goal), result: result
            ))
        }
        self.rows = rows
    }

    // MARK: - The records

    /// Two records of one step, one after the other, are one step.
    private static func joined(_ records: [Record]) -> [Record] {
        records.reduce(into: []) { result, record in
            if let last = result.last, last.keyPath == record.keyPath {
                result[result.count - 1] = together([last, record])
            } else {
                result.append(record)
            }
        }
    }

    /// Several records as one. The distance is unknown when part of it is,
    /// and the heart rate weighs each record by its time.
    private static func together(_ records: [Record]) -> Record {
        guard records.count > 1 else { return records[0] }
        let distances = records.compactMap(\.distance)
        let rated = records.filter { $0.heartRate != nil && $0.duration > 0 }
        let ratedSeconds = rated.reduce(0) { $0 + $1.duration }
        return Record(
            keyPath: records[0].keyPath,
            distance: distances.count == records.count ? distances.reduce(0, +) : nil,
            duration: records.reduce(0) { $0 + $1.duration },
            heartRate: ratedSeconds > 0
                ? rated.reduce(0) { $0 + ($1.heartRate ?? 0) * $1.duration } / ratedSeconds
                : nil,
            // The last of them is where the step ended.
            metGoal: records[records.count - 1].metGoal
        )
    }

    /// How much of a goal a record holds and how much was asked, in meters
    /// or seconds. Nil for a goal the record has no figure for.
    private static func amount(
        of goal: WorkoutGoal, in record: Record
    ) -> (done: Double, asked: Double, inMeters: Bool)? {
        switch goal {
        case .distance(let value, let unit):
            guard let distance = record.distance else { return nil }
            return (distance, Measurement(value: value, unit: unit).converted(to: .meters).value, true)
        case .time(let value, let unit):
            return (record.duration, Measurement(value: value, unit: unit).converted(to: .seconds).value, false)
        default:
            return nil
        }
    }

    /// Whether a record came to its goal; nil when that can't be said.
    private static func isFinished(_ record: Record, goal: WorkoutGoal) -> Bool? {
        amount(of: goal, in: record).map {
            PlanComparison.isFinished($0.done, of: $0.asked, inMeters: $0.inMeters, metGoal: record.metGoal)
        }
    }

    private static func state(of record: Record?, goal: WorkoutGoal) -> State {
        guard let record else { return .notRun }
        return (isFinished(record, goal: goal) ?? true) ? .done : .cutShort
    }

    /// Whether the records can be of steps with these goals: none ran past
    /// its goal, and the reps of a block didn't all stop at one shorter
    /// length, which is what a goal that was raised later looks like.
    private static func goalsAgree(_ steps: [Step], _ records: [Record]) -> Bool {
        /// A step's place in its block, whatever the repeat.
        struct Place: Hashable { var part: Substring?, step: Substring? }
        struct Reps { var ends: [Double] = []; var anyDone = false; var spread = 0.0 }
        var reps: [Place: Reps] = [:]

        let pieces = steps.flatMap { step in step.pieces.map { (role: step.role, piece: $0) } }
        for (index, (planned, record)) in zip(pieces, records).enumerated() {
            guard let ran = amount(of: planned.piece.goal, in: record) else { continue }
            if ran.done > ran.asked * (1 + overShare) + (ran.inMeters ? overMeters : overSeconds) { return false }

            // The run may have ended anywhere in the last one, and people do
            // cut their rests all at the same minute.
            guard index < records.count - 1, planned.role == .work else { continue }
            let key = planned.piece.keyPath.split(separator: ".")
            let place = Place(part: key.first, step: key.last)
            reps[place, default: Reps()].ends.append(ran.done)
            reps[place]?.spread = ran.inMeters ? sameMeters : sameSeconds
            if isFinished(record, goal: planned.piece.goal) == true { reps[place]?.anyDone = true }
        }
        return !reps.values.contains { place in
            guard !place.anyDone, place.ends.count >= sameFrom,
                  let shortest = place.ends.min(), let longest = place.ends.max() else { return false }
            return longest - shortest <= place.spread
        }
    }

    // MARK: - The session

    private struct Piece {
        var keyPath: String
        var goal: WorkoutGoal
    }

    private struct Step {
        var role: PlannedStep.Role
        var part: Int
        var number = 1
        var count = 1
        var goal: WorkoutGoal
        var target: (any WorkoutAlert)?
        /// The steps the watch had for it: one, or the pieces it was cut into
        /// for the distance alerts.
        var pieces: [Piece]
    }

    /// The session's blocks as the coach wrote them, with the pieces a long
    /// step was cut into for the distance alerts put together again.
    /// - Parameter alertEvery: The distance the app taps at now, in meters.
    static func wholeBlocks(of plan: CustomWorkout, alertEvery: Double?) -> [IntervalBlock] {
        let blocks = plan.blocks
        guard let every = alertDistance(in: blocks, current: alertEvery) else { return blocks }
        func step(_ source: IntervalStep, _ meters: Double) -> IntervalStep {
            var whole = source
            whole.step.goal = .distance(meters, .meters)
            return whole
        }
        var result: [IntervalBlock] = []
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            if let run = wholeRun(blocks[index...], every: every) {
                result.append(IntervalBlock(steps: [step(block.steps[0], run.meters)], iterations: 1))
                index += run.blocks
            } else {
                let steps = grouped(block.steps, every: every).map { group in
                    let source = block.steps[group.range.lowerBound]
                    return group.meters.map { step(source, $0) } ?? source
                }
                result.append(IntervalBlock(steps: steps, iterations: block.iterations))
                index += 1
            }
        }
        return result
    }

    /// The session's steps in the order they are run, pieces put together.
    private static func steps(of plan: CustomWorkout, alertEvery: Double?) -> [Step] {
        var steps: [Step] = []
        // Counts what the watch counts; a warmup or cooldown the plan lacks
        // takes no number.
        var part = 0
        func once(_ role: PlannedStep.Role, _ step: WorkoutStep?) {
            guard let step else { return }
            steps.append(Step(
                role: role, part: part, goal: step.goal, target: step.alert,
                pieces: [Piece(keyPath: "\(part).0.0", goal: step.goal)]
            ))
            part += 1
        }

        once(.warmup, plan.warmup)
        let blocks = plan.blocks
        let every = alertDistance(in: blocks, current: alertEvery)
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            var inBlock: [Step] = []
            var taken = 1
            if let every, let whole = wholeRun(blocks[index...], every: every) {
                // One long step, cut into a repeat of the alert's distance
                // and maybe a block with what was left.
                let source = block.steps[0]
                var pieces = (0..<block.iterations).map { Piece(keyPath: "\(part).\($0).0", goal: source.step.goal) }
                if whole.blocks == 2 {
                    pieces.append(Piece(keyPath: "\(part + 1).0.0", goal: blocks[index + 1].steps[0].step.goal))
                }
                inBlock.append(Step(
                    role: role(of: source), part: part,
                    goal: .distance(whole.meters, .meters), target: source.step.alert, pieces: pieces
                ))
                taken = whole.blocks
            } else {
                let groups = grouped(block.steps, every: every)
                for iteration in 0..<max(block.iterations, 0) {
                    for group in groups {
                        let source = block.steps[group.range.lowerBound]
                        inBlock.append(Step(
                            role: role(of: source), part: part,
                            goal: group.meters.map { .distance($0, .meters) } ?? source.step.goal,
                            target: source.step.alert,
                            pieces: group.range.map {
                                Piece(keyPath: "\(part).\(iteration).\($0)", goal: block.steps[$0].step.goal)
                            }
                        ))
                    }
                }
            }
            for role in [PlannedStep.Role.work, .recovery] {
                let own = inBlock.indices.filter { inBlock[$0].role == role }
                for (number, step) in own.enumerated() {
                    inBlock[step].number = number + 1
                    inBlock[step].count = own.count
                }
            }
            steps += inBlock
            part += taken
            index += taken
        }
        once(.cooldown, plan.cooldown)
        return steps
    }

    private static func role(of step: IntervalStep) -> PlannedStep.Role {
        step.purpose == .recovery ? .recovery : .work
    }

    // MARK: - Distance alerts

    /// A distance long steps may have been cut at.
    private struct Cut {
        var meters: Double
        /// It is the distance the app is set to tap at now.
        var isCurrent: Bool
    }

    /// Every distance the app can tap at, in meters (`DistanceAlert`).
    private static let alertDistances: [Double] = {
        let numbers = [1] + Array(DistanceAlert.customRange)
        return [UnitLength.kilometers, .miles].flatMap { unit in
            numbers.map { DistanceAlert.Interval(value: Double($0), unit: unit).meters }
        }
    }()

    /// The distance this session's long steps were cut at, or nil when none
    /// was. The plan doesn't say so, but a cut leaves its mark: the pieces
    /// are a distance the app offers, and no step is long enough to still be
    /// cut by it. Steps the coach wrote just like that, one kilometer after
    /// another at one target with no rest between, can't be told from pieces
    /// and are taken for one stretch, which is how they are run.
    private static func alertDistance(in blocks: [IntervalBlock], current: Double?) -> Cut? {
        let all = blocks.flatMap(\.steps).compactMap { meters($0) }
        let cuts = (current.map { [Cut(meters: $0, isCurrent: true)] } ?? [])
            + alertDistances.map { Cut(meters: $0, isCurrent: false) }
        return cuts.first { every in
            guard all.allSatisfy({ DistanceAlert.cut(total: $0, every: every.meters) == nil }) else { return false }
            return blocks.indices.contains { index in
                wholeRun(blocks[index...], every: every) != nil
                    || grouped(blocks[index].steps, every: every).contains { $0.meters != nil }
            }
        }
    }

    /// The length of the one long step these blocks begin with, and how many
    /// of them it takes up. Nil when they don't begin with one that was cut.
    private static func wholeRun(_ blocks: ArraySlice<IntervalBlock>, every: Cut) -> (meters: Double, blocks: Int)? {
        guard let first = blocks.first, first.steps.count == 1, first.iterations >= 1,
              isLength(first.steps[0], every.meters)
        else { return nil }
        if let second = blocks.dropFirst().first, second.steps.count == 1, second.iterations == 1,
           isAlike(first.steps[0], second.steps[0]), let last = meters(second.steps[0]),
           let whole = length(full: first.iterations, last: last, every: every) {
            return (whole, 2)
        }
        return length(full: first.iterations, last: nil, every: every).map { ($0, 1) }
    }

    /// A block's steps with the pieces of a cut one together: the range they
    /// take up, and the length of the whole when there is more than one.
    private static func grouped(_ steps: [IntervalStep], every: Cut?) -> [(range: Range<Int>, meters: Double?)] {
        var groups: [(range: Range<Int>, meters: Double?)] = []
        var start = 0
        while start < steps.count {
            var end = start + 1
            var whole: Double?
            if let every, isLength(steps[start], every.meters) {
                while end < steps.count, isAlike(steps[start], steps[end]), isLength(steps[end], every.meters) { end += 1 }
                if end < steps.count, isAlike(steps[start], steps[end]), let last = meters(steps[end]),
                   let withLast = length(full: end - start, last: last, every: every) {
                    whole = withLast
                    end += 1
                } else {
                    whole = length(full: end - start, last: nil, every: every)
                }
            }
            groups.append((start..<end, whole))
            start = end
        }
        return groups
    }

    /// What these pieces add up to, when the app cuts that length into just
    /// these pieces. One full piece and a rest is too little to go by: 5 km
    /// easy and then 3 km steady look the same. It counts only at the
    /// distance the app taps at now; after a change of that setting such a
    /// step shows as its two pieces, each with its own figures.
    private static func length(full: Int, last: Double?, every: Cut) -> Double? {
        guard full > 1 || every.isCurrent else { return nil }
        let total = Double(full) * every.meters + (last ?? 0)
        guard let cut = DistanceAlert.cut(total: total, every: every.meters),
              cut.full == full, (cut.last == nil) == (last == nil),
              abs((cut.last ?? 0) - (last ?? 0)) < 0.5
        else { return nil }
        return total
    }

    private static func meters(_ step: IntervalStep) -> Double? {
        guard case .distance(let value, let unit) = step.step.goal else { return nil }
        return Measurement(value: value, unit: unit).converted(to: .meters).value
    }

    private static func isLength(_ step: IntervalStep, _ length: Double) -> Bool {
        meters(step).map { abs($0 - length) < 0.5 } ?? false
    }

    private static func isAlike(_ a: IntervalStep, _ b: IntervalStep) -> Bool {
        a.purpose == b.purpose && isSame(a.step.alert, b.step.alert)
    }

    private static func isSame(_ a: (any WorkoutAlert)?, _ b: (any WorkoutAlert)?) -> Bool {
        a.map { AnyHashable($0) } == b.map { AnyHashable($0) }
    }
}

// MARK: - In words

/// One row of the interval results, as the workout's page writes it.
struct IntervalWording {
    let row: IntervalResults.Row
    let units: DisplayUnits

    /// Slower than this, in meters per second, is standing around in a rest,
    /// and a pace of half an hour to the kilometer says nothing.
    private static let movingFrom = 0.8

    private var steps: StepWording { StepWording(units: units, isOnFoot: true) }

    /// "Work 3 of 6", "Recovery", "Warmup".
    var name: String {
        switch row.role {
        case .warmup:
            return String(localized: "Warmup")
        case .cooldown:
            return String(localized: "Cooldown")
        case .recovery:
            return String(localized: "step.recovery", defaultValue: "Recovery",
                          comment: "A step in an interval workout: the easy part between two hard ones.")
        case .work where row.count > 1:
            return String(
                localized: "Work \(row.number) of \(row.count)",
                comment: "A step in an interval workout, the hard part: which one it is and how many there are, as in Work 3 of 6."
            )
        case .work:
            return String(localized: "Work", comment: "A step in an interval workout: the hard part, as opposed to the recovery.")
        }
    }

    /// "800 m · Pace: 4:55 – 5:10 /km"
    var planned: String {
        [steps.goal(row.goal), row.target.map(steps.alert)].compactMap(\.self).joined(separator: " · ")
    }

    /// The pace, or the time for a step without one. "Not run" for a step the
    /// run never got to.
    var result: String {
        guard let result = row.result else {
            return String(localized: "Not run", comment: "On a step of an interval workout that the run never got to.")
        }
        return pace ?? DurationText.exact(result.duration)
    }

    /// What the plan and the pace don't say yet: the time over a set
    /// distance, the distance in a set time, and the average heart rate.
    var detail: String? {
        guard let result = row.result else { return nil }
        var parts: [String] = []
        let isDone = row.state == .done
        if let distance = result.distance, distance > 0 {
            if case .distance = row.goal, isDone, pace != nil {} else { parts.append(length(distance)) }
        }
        if pace != nil {
            if case .time = row.goal, isDone {} else { parts.append(DurationText.exact(result.duration)) }
        }
        if let heartRate = result.heartRate, heartRate > 0 {
            parts.append("\(Int(heartRate.rounded())) \(UnitLabel.bpm)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var pace: String? {
        guard let result = row.result, let distance = result.distance, result.duration > 0,
              distance / result.duration >= Self.movingFrom
        else { return nil }
        return units.pace(duration: result.duration, meters: distance)
    }

    /// Under a kilometer in meters, as reps are written. In miles only beside
    /// a goal that is in meters itself.
    private func length(_ meters: Double) -> String {
        var goalInMeters = false
        if case .distance(let value, .meters) = row.goal, value < 1000 { goalInMeters = true }
        guard meters < 1000, units == .metric || goalInMeters else { return units.distance(meters: meters) }
        return steps.measurement(Measurement(value: meters.rounded(), unit: UnitLength.meters))
    }
}
