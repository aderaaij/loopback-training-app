//
//  RunBriefing.swift
//  OpenHealthSync
//
//  A finished run in words, for the athlete to take to their assistant.
//  Without a server the coach can't look a run up, so the question brings
//  the run along: its figures, the session it was meant to be, its steps and
//  splits, and the weeks before it. No route and no place.
//
//  English with plain figures, whatever the phone's language and region: an
//  assistant reads it, and its first line asks for the answer in the
//  athlete's language. Lengths are in the athlete's units.
//

import Foundation
import WorkoutKit

nonisolated struct RunBriefing: Equatable, Sendable {
    /// The session the run counts for.
    struct Planned: Equatable, Sendable {
        var title: String
        /// The plan it is in.
        var plan: String?
        /// The day it was planned for.
        var day: Date?
        /// What the coach wrote with it.
        var note: String?
    }

    /// One step of the session, as planned and as run.
    struct Step: Equatable, Sendable {
        enum Outcome: Equatable, Sendable { case done, cutShort, notRun }

        /// What the watch held the step to.
        enum Target: Equatable, Sendable {
            /// Meters per second.
            case pace(slowest: Double, fastest: Double)
            /// Beats per minute.
            case heartRate(lowest: Double, highest: Double)
            case heartRateZone(Int)
            /// Steps per minute.
            case cadence(lowest: Double, highest: Double)
            /// Watts.
            case power(lowest: Double, highest: Double)
            case powerZone(Int)

            var isPace: Bool {
                if case .pace = self { true } else { false }
            }
        }

        var role: PlannedStep.Role
        /// Which of its kind it is and how many there are: 3 and 6 for the
        /// third rep of six.
        var number = 1
        var count = 1
        var goal: PlannedStep.Goal
        var target: Target?
        var outcome = Outcome.done
        var distance: Double?   // meters
        var duration: Double?   // seconds
        var heartRate: Double?  // average, bpm
    }

    /// One split, a kilometer or a mile long, or what was left at the end.
    struct Lap: Equatable, Sendable {
        var distance: Double    // meters
        var duration: Double    // seconds
        var heartRate: Double?  // average, bpm
        var up: Double?         // meters
        var down: Double?       // meters
    }

    enum Effort: Equatable, Sendable {
        /// What the athlete said it was, 1 to 10.
        case rated(Double)
        /// The watch's own estimate.
        case estimated(Double)
    }

    var started: Date
    var duration: TimeInterval
    var distance: Double?           // meters
    var averageHeartRate: Int?
    var highestHeartRate: Int?
    /// Meters climbed, as the watch recorded it.
    var climb: Double?
    /// Degrees Celsius outside.
    var temperature: Double?
    var effort: Effort?
    var planned: Planned?
    var steps: [Step] = []
    /// In the athlete's unit.
    var laps: [Lap] = []
    var zones: HeartRateZones?
    /// Seconds in zones 1 to 5.
    var timeInZones: [TimeInterval] = []
    /// Meters run in each whole week before the run's own, oldest first.
    var weeksBefore: [Double] = []
    /// The longest run in those weeks, in meters.
    var longestBefore: Double?

    /// How long a note of the coach's may be before it is cut.
    static let longestNote = 600

    // MARK: - The text

    /// - Parameters:
    ///   - miles: The athlete reads in miles.
    ///   - calendar: With the time zone the days and the clock are told in.
    ///   - language: The language to answer in, by its English name. Nil
    ///     for English.
    func text(miles: Bool, calendar: Calendar = .current, language: String? = nil) -> String {
        let write = BriefingWording(miles: miles, calendar: calendar)
        var parts = [["Go through this run with me.", language.map { "Answer in \($0)." }].compactMap { $0 }.joined(separator: " ")]
        parts.append(figures(write))
        if let planned { parts.append(session(planned, write)) }
        if !steps.isEmpty { parts.append(stepLines(write)) }
        parts.append(lapLines(write))
        if let line = zoneLine(write) { parts.append(line) }
        if let line = weekLine(write) { parts.append(line) }
        return parts.joined(separator: "\n\n")
    }

    private func figures(_ write: BriefingWording) -> String {
        var lines: [String] = []
        if let distance, distance > 0 {
            lines.append("Run on \(write.day(started)) at \(write.time(started)): \(write.length(distance)) in \(write.clock(duration)), \(write.pace(seconds: duration, meters: distance)).")
        } else {
            lines.append("Run on \(write.day(started)) at \(write.time(started)): \(write.clock(duration)), no distance recorded.")
        }
        if let averageHeartRate {
            lines.append(highestHeartRate.map { "Heart rate \(averageHeartRate) avg, \($0) max." } ?? "Heart rate \(averageHeartRate) avg.")
        }
        if let climb, climb >= 1 { lines.append("\(write.height(climb)) up.") }
        if let temperature { lines.append("\(write.temperature(temperature)) outside.") }
        switch effort {
        case .rated(let score): lines.append("Effort I gave it: \(write.number(score, decimals: 1)) of 10.")
        case .estimated(let score): lines.append("Effort the watch estimated: \(write.number(score, decimals: 1)) of 10.")
        case nil: break
        }
        return lines.joined(separator: " ")
    }

    private func session(_ planned: Planned, _ write: BriefingWording) -> String {
        var line = "Planned: \(Self.oneLine(planned.title))"
        if let plan = planned.plan.map({ Self.oneLine($0) }), !plan.isEmpty {
            line += ", from my plan \"\(plan)\""
        }
        if let day = planned.day, !write.calendar.isDate(day, inSameDayAs: started) {
            line += ", planned for \(write.day(day))"
        }
        line += "."
        if let note = planned.note.map({ Self.oneLine($0, atMost: Self.longestNote) }), !note.isEmpty {
            line += " " + note
        }
        return line
    }

    /// A step that had a length is told by its time and the other way
    /// round; both are given where the watch kept both. With them what the
    /// step was held to, and the pace it came to: the sum is not left to
    /// the reader. A recovery has a pace only where it was to keep one,
    /// since most are walked or stood through.
    private func stepLines(_ write: BriefingWording) -> String {
        let lines = steps.map { step in
            var name = Self.name(of: step.role)
            if step.count > 1 { name += " \(step.number) of \(step.count)" }
            switch step.goal {
            case .distance(let meters): name += ", \(write.stretch(meters))"
            case .time(let seconds): name += ", \(write.clock(seconds))"
            case .open: break
            }
            if let target = step.target.flatMap(write.target) { name += " \(target)" }
            guard step.outcome != .notRun, let duration = step.duration else { return "- \(name): not run" }
            var result = step.distance.map { "\(write.stretch($0)) in \(write.clock(duration))" } ?? write.clock(duration)
            if let distance = step.distance, distance > 0, duration > 0,
               step.role != .recovery || step.target?.isPace == true {
                result += ", \(write.pace(seconds: duration, meters: distance))"
            }
            if let heartRate = step.heartRate, heartRate > 0 { result += ", HR \(Int(heartRate.rounded()))" }
            if step.outcome == .cutShort { result += ", cut short" }
            return "- \(name): \(result)"
        }
        return (["Steps, planned and run (the length and the pace of a short step come from GPS and are rough):"] + lines).joined(separator: "\n")
    }

    private static func name(of role: PlannedStep.Role) -> String {
        switch role {
        case .warmup: "Warm-up"
        case .work: "Work"
        case .recovery: "Recovery"
        case .cooldown: "Cool-down"
        }
    }

    private func lapLines(_ write: BriefingWording) -> String {
        guard !laps.isEmpty else { return "No splits: the run has no route." }
        let lines = laps.enumerated().map { index, lap in
            // The last one is usually a leftover of a few hundred meters.
            var line = lap.distance >= write.unitMeters * 0.95 ? "\(index + 1): " : "\(index + 1), \(write.stretch(lap.distance)) long: "
            line += lap.distance > 0 ? write.pace(seconds: lap.duration, meters: lap.distance) : write.clock(lap.duration)
            if let heartRate = lap.heartRate, heartRate > 0 { line += ", HR \(Int(heartRate.rounded()))" }
            if lap.up != nil || lap.down != nil {
                line += ", +\(write.heightNumber(lap.up ?? 0)) -\(write.heightNumber(lap.down ?? 0)) \(write.heightUnit)"
            }
            return line
        }
        return (["Splits per \(write.unit):"] + lines).joined(separator: "\n")
    }

    private func zoneLine(_ write: BriefingWording) -> String? {
        guard let zones, timeInZones.count == HeartRateZones.count, timeInZones.contains(where: { $0 >= 1 }) else { return nil }
        let basis = switch zones.basis {
        case .health: "from Apple Health"
        case .estimated(let maximum): "estimated from a highest heart rate of \(maximum) that nobody measured"
        }
        let each = (1...HeartRateZones.count).map { "zone \($0) (\(zones.rangeText(zone: $0))) \(write.clock(timeInZones[$0 - 1]))" }
        return "Time in my heart-rate zones, \(basis): \(each.joined(separator: ", "))."
    }

    private func weekLine(_ write: BriefingWording) -> String? {
        guard !weeksBefore.isEmpty else { return nil }
        guard weeksBefore.contains(where: { $0 >= 1 }) else {
            return "No runs in Apple Health in the \(weeksBefore.count) weeks before this one."
        }
        let totals = weeksBefore.map { write.number($0 / write.unitMeters, decimals: 1) }.joined(separator: ", ")
        var line = "Running in the \(weeksBefore.count) weeks before this one, oldest first: \(totals) \(write.unit)."
        if let longestBefore, longestBefore >= 1 { line += " Longest run in them: \(write.length(longestBefore, decimals: 1))." }
        return line
    }

    /// Line breaks and runs of spaces as one space each, and no longer than
    /// asked.
    private static func oneLine(_ text: String, atMost limit: Int = 200) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > limit else { return line }
        return line.prefix(limit).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - The weeks before

    /// The meters run in each of the whole weeks before the week `run` is in,
    /// oldest first, and the longest run in them.
    static func weeks(
        before run: Date, among runs: [(start: Date, meters: Double)], calendar: Calendar, count: Int = 4
    ) -> (totals: [Double], longest: Double?) {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: run)?.start else { return ([], nil) }
        var totals: [Double] = []
        var longest = 0.0
        for back in stride(from: count, through: 1, by: -1) {
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { continue }
            let lengths = runs.filter { $0.start >= start && $0.start < end }.map(\.meters)
            totals.append(lengths.reduce(0, +))
            longest = max(longest, lengths.max() ?? 0)
        }
        return (totals, longest > 0 ? longest : nil)
    }

    /// The English name of a language, for the line that asks for the answer
    /// in it. Nil for English, which is what an assistant answers this in.
    static func language(of locale: Locale) -> String? {
        guard let code = locale.language.languageCode?.identifier, code != "en" else { return nil }
        return Locale(identifier: "en").localizedString(forLanguageCode: code)
    }
}

// MARK: - Figures in words

/// Plain figures: a point for the decimals and no grouping, so that the text
/// is the same on every phone.
nonisolated struct BriefingWording {
    let miles: Bool
    let calendar: Calendar

    var unit: String { miles ? "mi" : "km" }
    var unitMeters: Double { miles ? 1609.344 : 1000 }
    var heightUnit: String { miles ? "ft" : "m" }

    /// Without the zeros at the end: 12.1 and 24, not 12.10 and 24.0.
    func number(_ value: Double, decimals: Int) -> String {
        var text = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
        guard text.contains(".") else { return text }
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    func length(_ meters: Double, decimals: Int = 2) -> String {
        "\(number(meters / unitMeters, decimals: decimals)) \(unit)"
    }

    /// A length that can be short: in meters under a kilometer.
    func stretch(_ meters: Double) -> String {
        if !miles, meters < 1000 { return "\(Int(meters.rounded())) m" }
        return length(meters)
    }

    /// As a stopwatch shows it, the last second not rounded up: the run's own
    /// page cuts a time off too, and the two should agree.
    func clock(_ seconds: Double) -> String {
        let whole = seconds.isFinite ? max(Int(seconds), 0) : 0
        let (hours, minutes, rest) = (whole / 3600, whole % 3600 / 60, whole % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// Rounded, as the app writes a pace everywhere.
    func pace(seconds: Double, meters: Double) -> String {
        "\(clock((seconds / (meters / unitMeters)).rounded()))/\(unit)"
    }

    /// From a speed range, the faster end first: the way a runner reads a
    /// target, where the watch keeps it as a speed.
    func paceRange(slowest: Double, fastest: Double) -> String? {
        let (slow, fast) = (min(slowest, fastest), max(slowest, fastest))
        guard slow > 0, fast.isFinite else { return nil }
        let (quick, easy) = (clock((unitMeters / fast).rounded()), clock((unitMeters / slow).rounded()))
        return quick == easy ? "\(quick)/\(unit)" : "\(quick)–\(easy)/\(unit)"
    }

    /// What a step was held to, to stand behind its length: "at
    /// 4:55–5:10/km", "in heart-rate zone 2". Nil for a pace that is none.
    func target(_ target: RunBriefing.Step.Target) -> String? {
        func range(_ low: Double, _ high: Double) -> String {
            let (low, high) = (Int(min(low, high).rounded()), Int(max(low, high).rounded()))
            return low == high ? "\(low)" : "\(low)–\(high)"
        }
        switch target {
        case .pace(let slowest, let fastest):
            return paceRange(slowest: slowest, fastest: fastest).map { "at \($0)" }
        case .heartRate(let lowest, let highest): return "at HR \(range(lowest, highest))"
        case .heartRateZone(let zone): return "in heart-rate zone \(zone)"
        case .cadence(let lowest, let highest): return "at \(range(lowest, highest)) steps/min"
        case .power(let lowest, let highest): return "at \(range(lowest, highest)) W"
        case .powerZone(let zone): return "in power zone \(zone)"
        }
    }

    func heightNumber(_ meters: Double) -> String {
        String(Int((miles ? meters / 0.3048 : meters).rounded()))
    }

    func height(_ meters: Double) -> String { "\(heightNumber(meters)) \(heightUnit)" }

    /// Fahrenheit beside miles, as on the run's own page.
    func temperature(_ celsius: Double) -> String {
        miles ? "\(Int((celsius * 9 / 5 + 32).rounded())) °F" : "\(Int(celsius.rounded())) °C"
    }

    func day(_ date: Date) -> String { formatted(date, as: "EEE d MMM yyyy") }
    func time(_ date: Date) -> String { formatted(date, as: "HH:mm") }
    /// As a plan file writes a day.
    func isoDay(_ date: Date) -> String { formatted(date, as: "yyyy-MM-dd") }
    func weekday(_ date: Date) -> String { formatted(date, as: "EEEE") }
    func shortWeekday(_ date: Date) -> String { formatted(date, as: "EEE") }

    /// The start of a day written as a plan file writes one. Nil for a
    /// text that isn't a day.
    func date(isoDay text: String) -> Date? {
        formatter("yyyy-MM-dd").date(from: text)
    }

    private func formatted(_ date: Date, as format: String) -> String {
        formatter(format).string(from: date)
    }

    private func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }
}

// MARK: - From a run's page

@MainActor extension RunBriefing {
    /// What a run's page has read of the run, as the text takes it.
    /// - Parameters:
    ///   - context: The session it counts for, as the phone keeps it.
    ///   - workouts: The athlete's workouts, for the weeks before this run.
    init(
        summary: WorkoutSummary, detailed: DetailedWorkout?, heartRate: HeartRateProfile?,
        intervals: IntervalResults?, context: WorkoutContext?, workouts: [WorkoutSummary],
        miles: Bool, calendar: Calendar = .current
    ) {
        let beats = detailed?.heartRate?.map(\.value).filter { $0 > 0 } ?? []
        let earlier = Self.weeks(
            before: summary.startDate,
            among: workouts
                .filter { $0.activityType == "running" && $0.id != summary.id }
                .map { (start: $0.startDate, meters: $0.distance ?? 0) },
            calendar: calendar
        )
        // The session's name stands for a run, not for one swapped for
        // another kind of activity: as on the run's page.
        let session = context?.queueItem.flatMap { item -> Planned? in
            guard let title = item.title, !title.isEmpty,
                  item.activityType == nil || item.activityType == summary.activityType else { return nil }
            return Planned(
                title: title, plan: context?.plan?.name,
                day: parseServerDate(item.scheduledDate), note: item.description
            )
        }
        self.init(
            started: summary.startDate,
            duration: detailed?.duration ?? summary.duration,
            distance: detailed?.totalDistance ?? summary.distance,
            averageHeartRate: detailed?.heartRate?.averageHeartRate,
            // Cut off, as beside the heart-rate chart on the run's page.
            highestHeartRate: beats.max().map { Int($0) },
            climb: detailed.flatMap(RunShareRun.elevationGain),
            temperature: RunWeather(metadata: detailed?.metadata)?.temperature?.converted(to: .celsius).value,
            // What the athlete said before what the watch guessed.
            effort: detailed?.effortScore.map(Effort.rated) ?? detailed?.estimatedEffortScore.map(Effort.estimated),
            planned: session,
            steps: (intervals?.rows ?? []).map { Step($0) },
            laps: ((miles ? detailed?.mileSplits : detailed?.splits) ?? []).map {
                Lap(distance: $0.distance, duration: $0.duration, heartRate: $0.averageHeartRate,
                    up: $0.elevationGain, down: $0.elevationLoss)
            },
            zones: heartRate?.zones,
            timeInZones: heartRate?.timeInZones ?? [],
            weeksBefore: earlier.totals,
            longestBefore: earlier.longest
        )
    }
}

@MainActor extension RunBriefing.Step {
    /// A step as the run's page holds it.
    init(_ row: IntervalResults.Row) {
        let goal: PlannedStep.Goal = switch row.goal {
        case .distance(let value, let unit): .distance(Measurement(value: value, unit: unit).converted(to: .meters).value)
        case .time(let value, let unit): .time(Measurement(value: value, unit: unit).converted(to: .seconds).value)
        default: .open
        }
        let outcome: Outcome = switch row.state {
        case .done: .done
        case .cutShort: .cutShort
        case .notRun: .notRun
        }
        self.init(
            role: row.role, number: row.number, count: row.count, goal: goal,
            target: row.target.flatMap { Target($0) }, outcome: outcome,
            distance: row.result?.distance, duration: row.result?.duration, heartRate: row.result?.heartRate
        )
    }
}

@MainActor extension RunBriefing.Step.Target {
    /// A target of the watch's, as the session's own screen reads one
    /// (`StepWording.alert`). Nil for a kind that screen can't describe
    /// either.
    init?(_ alert: any WorkoutAlert) {
        func perMinute(_ range: ClosedRange<Measurement<UnitFrequency>>) -> (Double, Double) {
            (range.lowerBound.converted(to: WorkoutAlertMetric.countPerMinute).value,
             range.upperBound.converted(to: WorkoutAlertMetric.countPerMinute).value)
        }
        if let alert = alert as? SpeedRangeAlert {
            self = .pace(
                slowest: alert.target.lowerBound.converted(to: .metersPerSecond).value,
                fastest: alert.target.upperBound.converted(to: .metersPerSecond).value
            )
        } else if let alert = alert as? HeartRateRangeAlert {
            let (lowest, highest) = perMinute(alert.target)
            self = .heartRate(lowest: lowest, highest: highest)
        } else if let alert = alert as? HeartRateZoneAlert {
            self = .heartRateZone(alert.zone)
        } else if let alert = alert as? CadenceRangeAlert {
            let (lowest, highest) = perMinute(alert.target)
            self = .cadence(lowest: lowest, highest: highest)
        } else if let alert = alert as? PowerRangeAlert {
            self = .power(
                lowest: alert.target.lowerBound.converted(to: .watts).value,
                highest: alert.target.upperBound.converted(to: .watts).value
            )
        } else if let alert = alert as? PowerZoneAlert {
            self = .powerZone(alert.zone)
        } else {
            return nil
        }
    }
}
