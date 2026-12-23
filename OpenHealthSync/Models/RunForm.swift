//
//  RunForm.swift
//  OpenHealthSync
//
//  How a run was run: cadence, ground contact time, vertical oscillation,
//  stride length and power, each next to the athlete's own usual on earlier
//  runs at about the same pace. Nothing here asks Apple Health for anything.
//
//  It describes and does not judge, as the recovery trends do. Form changes
//  with pace, hills and ground, and which way is better for whom is not in
//  these numbers: no value here is called good, and none is a warning.
//
//  An earlier run counts when all of this holds:
//
//  - Its average pace is within 5 percent of this run's. A stride gets longer
//    about as much as a run gets faster, so a wider band would mostly show
//    the pace.
//  - It was on a treadmill if this one was, and outdoors if this one was.
//  - The same maker's app recorded it: two makes of watch measure a ground
//    contact differently.
//  - Its average pace stands for it. That of an interval session is a pace at
//    which hardly any of it was run. The steps the watch noted tell; a run
//    without steps is taken to be even.
//

import Foundation

nonisolated struct RunForm: Equatable, Sendable {
    enum Metric: CaseIterable, Sendable {
        case cadence              // steps/min
        case groundContact        // milliseconds
        case verticalOscillation  // centimeters
        case strideLength         // meters
        case power                // watts

        /// What a run's average can be. Outside it something is missing: a
        /// run with the steps of its first ten minutes only has a cadence
        /// slower than a stroll.
        fileprivate var possible: ClosedRange<Double> {
            switch self {
            case .cadence: 80...260
            case .groundContact: 80...600
            case .verticalOscillation: 1...30
            case .strideLength: 0.2...3
            case .power: 20...1000
            }
        }
    }

    /// The averages of one run. A figure that was not measured is absent.
    struct Figures: Equatable, Sendable {
        private var values: [Metric: Double] = [:]

        init(_ values: [Metric: Double] = [:]) {
            for (metric, value) in values { self[metric] = value }
        }

        subscript(metric: Metric) -> Double? {
            get { values[metric] }
            set { values[metric] = newValue.flatMap { metric.possible.contains($0) ? $0 : nil } }
        }

        var isEmpty: Bool { values.isEmpty }
        var metrics: Set<Metric> { Set(values.keys) }

        func only(_ metrics: Set<Metric>) -> Figures {
            Figures(values.filter { metrics.contains($0.key) })
        }

        /// What is missing here, from `other`.
        func filled(from other: Figures) -> Figures {
            Figures(values.merging(other.values) { own, _ in own })
        }
    }

    struct Run: Equatable, Sendable, Identifiable {
        /// A part of a run, as the watch noted it.
        struct Step: Equatable, Sendable {
            let duration: TimeInterval
            /// Meters; nil when Health has none for it.
            let distance: Double?
        }

        let id: UUID
        let start: Date
        let end: Date
        /// Without the pauses.
        let duration: TimeInterval
        /// Meters.
        let distance: Double
        let isIndoor: Bool
        /// Whose app recorded it, see `recorder(ofApp:)`.
        let recorder: String
        var steps: [Step] = []

        /// Seconds per kilometer; nil without a distance.
        var pace: Double? {
            distance > 0 && duration > 0 ? duration / (distance / 1000) : nil
        }

        /// Whether two thirds of the run went at about its average pace.
        /// A run cut into kilometers by the distance alerts has steps too, and
        /// those are all alike, so having steps says nothing by itself.
        var keepsOnePace: Bool {
            guard steps.count > 1, steps.contains(where: { ($0.distance ?? 0) > 0 }), distance > 0, duration > 0 else {
                return true
            }
            let average = distance / duration
            let total = steps.reduce(0) { $0 + $1.duration }
            let near = steps.filter {
                guard $0.duration > 0, let distance = $0.distance else { return false }
                return abs(distance / $0.duration / average - 1) <= 0.1
            }.reduce(0) { $0 + $1.duration }
            return near >= total * 2 / 3
        }

        /// Every Apple Watch is an app of its own to Health
        /// ("com.apple.health." and an id), and a new watch should not start
        /// the athlete's usual over.
        static func recorder(ofApp bundleIdentifier: String) -> String {
            bundleIdentifier.hasPrefix("com.apple.health") ? "com.apple.health" : bundleIdentifier
        }
    }

    /// Where most of the earlier runs lay: the median minus and plus the
    /// standard deviation, the same usual the server gives the recovery
    /// trends. About one ordinary run in three lies outside it.
    struct Usual: Equatable, Sendable {
        /// Fewer runs than this say more about those runs than about a usual.
        static let fewestRuns = 5

        let low: Double
        let high: Double

        init?(_ values: [Double]) {
            guard values.count >= Self.fewestRuns else { return nil }
            let sorted = values.sorted()
            let half = sorted.count / 2
            let median = sorted.count.isMultiple(of: 2) ? (sorted[half - 1] + sorted[half]) / 2 : sorted[half]
            let mean = values.reduce(0, +) / Double(values.count)
            let spread = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
            low = median - spread
            high = median + spread
        }
    }

    /// What the usual rests on, or why there is none.
    enum Basis: Equatable, Sendable {
        case runs(Int)
        case tooFew(Int)
        /// The run was done in steps at different paces.
        case changingPace
        case noPace
    }

    struct Row: Equatable, Sendable, Identifiable {
        let metric: Metric
        let value: Double
        /// Nil when too few of the earlier runs have this figure.
        let usual: Usual?
        var id: Metric { metric }
    }

    /// The figures this run has, never empty.
    let rows: [Row]
    let basis: Basis
    let isIndoor: Bool
    /// Seconds per kilometer of the runs that count.
    let paces: ClosedRange<Double>?
    /// Runs from before this moment were not looked at.
    let since: Date
    /// Whether that is because Health shares nothing older.
    let isLimited: Bool

    /// Nil for a run without any of the figures.
    init?(of run: Run, figures: Figures, earlier: [Figures], since: Date, isLimited: Bool = false) {
        guard !figures.isEmpty else { return nil }
        let measured = Metric.allCases.compactMap { metric in
            figures[metric].map { (metric: metric, value: $0, before: earlier.compactMap { $0[metric] }) }
        }
        rows = measured.map { Row(metric: $0.metric, value: $0.value, usual: Usual($0.before)) }
        if run.pace == nil {
            basis = .noPace
        } else if !run.keepsOnePace {
            basis = .changingPace
        } else if rows.contains(where: { $0.usual != nil }) {
            basis = .runs(earlier.count { !$0.metrics.isDisjoint(with: figures.metrics) })
        } else {
            basis = .tooFew(measured.map(\.before.count).max() ?? 0)
        }
        isIndoor = run.isIndoor
        paces = Self.paces(like: run)
        self.since = since
        self.isLimited = isLimited
    }

    // MARK: - Which runs count

    /// How far a pace may lie from this run's, as a share of it.
    private static let paceShare = 0.05
    /// Shorter is a warmup or a run that was started by mistake.
    private static let shortest: Double = 1000

    /// How far back a usual goes. Form changes over a season, with fitness
    /// and with shoes.
    static func start(for run: Run, calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: -3, to: run.start) ?? run.start
    }

    static func paces(like run: Run) -> ClosedRange<Double>? {
        run.pace.map { $0 * (1 - paceShare)...$0 * (1 + paceShare) }
    }

    /// Those of `runs` that this one can be held against. None when its own
    /// average pace doesn't stand for it.
    static func similar(to run: Run, among runs: [Run]) -> [Run] {
        guard run.keepsOnePace, let paces = paces(like: run) else { return [] }
        return runs.filter { other in
            other.id != run.id && other.end <= run.start
                && other.isIndoor == run.isIndoor && other.recorder == run.recorder
                && other.distance >= shortest
                && other.pace.map(paces.contains) == true && other.keepsOnePace
        }
    }
}

// MARK: - In words

/// Where a figure lies from the usual, going by the figures as they are
/// written, so that a "168" is never above "165 – 168".
nonisolated enum UsualStanding: Equatable, Sendable {
    case below, within, above
}

@MainActor
extension RunForm.Metric {
    var title: String {
        switch self {
        case .cadence: String(localized: "Cadence", comment: "The name of a measurement: steps per minute while running.")
        case .groundContact: String(localized: "Ground contact time", comment: "The name of a measurement of running form, as Apple's Fitness app has it.")
        case .verticalOscillation: String(localized: "Vertical oscillation", comment: "The name of a measurement of running form, as Apple's Fitness app has it.")
        case .strideLength: String(localized: "Stride length", comment: "The name of a measurement of running form, as Apple's Fitness app has it.")
        case .power: String(localized: "Running power", comment: "The name of a measurement, as Apple's Fitness app has it.")
        }
    }

    /// For a runner who doesn't know the term.
    var explanation: String {
        switch self {
        case .cadence: String(localized: "How many steps you take in a minute, counting both feet. Walking in the run counts too.", comment: "Explains cadence.")
        case .groundContact: String(localized: "How long a foot stays on the ground with each step.", comment: "Explains ground contact time.")
        case .verticalOscillation: String(localized: "How far your body moves up and down with each step.", comment: "Explains vertical oscillation.")
        case .strideLength: String(localized: "How far you get from one step to the next.", comment: "Explains stride length.")
        case .power: String(localized: "An estimate of the work you do to run, in watts.", comment: "Explains running power.")
        }
    }

    func unit(_ units: DisplayUnits) -> String {
        switch self {
        case .cadence: String(localized: "spm", comment: "Unit after a cadence: steps per minute, abbreviated as in Apple's Fitness app.")
        case .groundContact: "ms"
        case .verticalOscillation: units == .imperial ? "in" : "cm"
        case .strideLength: units == .imperial ? "ft" : "m"
        case .power: "W"
        }
    }

    private func decimals(_ units: DisplayUnits) -> Int {
        switch self {
        case .cadence, .groundContact, .power: 0
        case .verticalOscillation: units == .imperial ? 2 : 1
        case .strideLength: 2
        }
    }

    /// In the unit it is written in, with nothing past the last decimal.
    func shown(_ value: Double, units: DisplayUnits) -> Double {
        let converted: Double = switch self {
        case .verticalOscillation where units == .imperial: value / 2.54
        case .strideLength where units == .imperial: value / 0.3048
        default: value
        }
        let scale = pow(10, Double(decimals(units)))
        return (converted * scale).rounded() / scale
    }

    func number(_ value: Double, units: DisplayUnits) -> String {
        shown(value, units: units).formatted(decimals: decimals(units))
    }

    /// "165 – 171 spm"
    func range(_ usual: RunForm.Usual, units: DisplayUnits) -> String {
        "\(number(usual.low, units: units)) – \(number(usual.high, units: units)) \(unit(units))"
    }
}

@MainActor
extension RunForm.Row {
    func standing(units: DisplayUnits) -> UsualStanding? {
        guard let usual else { return nil }
        let value = metric.shown(value, units: units)
        if value < metric.shown(usual.low, units: units) { return .below }
        return value > metric.shown(usual.high, units: units) ? .above : .within
    }

    /// The figures as written, like the words beside it.
    func track(units: DisplayUnits) -> UsualTrack? {
        guard let usual else { return nil }
        return UsualTrack(low: metric.shown(usual.low, units: units), high: metric.shown(usual.high, units: units),
                          recent: metric.shown(value, units: units))
    }

    /// Nil without a usual.
    func note(units: DisplayUnits) -> String? {
        guard let usual, let standing = standing(units: units) else { return nil }
        let range = metric.range(usual, units: units)
        switch standing {
        case .below:
            return String(localized: "Below your usual \(range)", comment: "Under a figure of a run that is lower than the athlete's own usual range. It states where the figure lies, neither good nor bad. The placeholder is a range with its unit, as in 165 – 171 spm.")
        case .within:
            return String(localized: "Within your usual \(range)", comment: "Under a figure of a run that lies in the athlete's own usual range. The placeholder is a range with its unit, as in 165 – 171 spm.")
        case .above:
            return String(localized: "Above your usual \(range)", comment: "Under a figure of a run that is higher than the athlete's own usual range. It states where the figure lies, neither good nor bad. The placeholder is a range with its unit, as in 165 – 171 spm.")
        }
    }
}

@MainActor
extension RunForm {
    /// What the usual ranges rest on, or why there are none.
    func basisNote(units: DisplayUnits) -> String {
        let day = since.formatted(date: .long, time: .omitted)
        // Kept on one line, which would otherwise end at the "/" of "/km".
        let pace = paces.map { units.paceRange(metersPerSecond: 1000 / $0.upperBound, 1000 / $0.lowerBound) }?
            .replacing(" /", with: "\u{A0}/\u{2060}") ?? ""
        let fewest = Usual.fewestRuns
        switch basis {
        case .runs(let count):
            return isIndoor
                ? String(localized: "Your usual is where most of your last \(count) treadmill runs at \(pace) lay, counted from \(day) up to this run.",
                         comment: "Under the running form of a run on a treadmill. The placeholders are a number of at least 5, a pace range as in 5:14 – 5:46 /km, and a date written out.")
                : String(localized: "Your usual is where most of your last \(count) outdoor runs at \(pace) lay, counted from \(day) up to this run.",
                         comment: "Under the running form of a run outdoors. The placeholders are a number of at least 5, a pace range as in 5:14 – 5:46 /km, and a date written out.")
        case .tooFew(let count):
            return isIndoor
                ? String(localized: "No usual range: that takes \(fewest) treadmill runs at \(pace) from \(day) up to this run. Found: \(count).",
                         comment: "Under the running form of a run on a treadmill. The placeholders are the number 5, a pace range as in 5:14 – 5:46 /km, a date written out, and how many such runs there are.")
                : String(localized: "No usual range: that takes \(fewest) outdoor runs at \(pace) from \(day) up to this run. Found: \(count).",
                         comment: "Under the running form of a run outdoors. The placeholders are the number 5, a pace range as in 5:14 – 5:46 /km, a date written out, and how many such runs there are.")
        case .changingPace:
            return String(localized: "No usual range: this run was done in steps at different paces, so its averages say little next to those of other runs.",
                          comment: "Under the running form of an interval session.")
        case .noPace:
            return String(localized: "No usual range: without a distance there is no pace to find similar runs by.",
                          comment: "Under the running form of a run that has no distance.")
        }
    }
}
