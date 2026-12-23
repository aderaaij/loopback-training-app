//
//  RunFormReader.swift
//  OpenHealthSync
//
//  Reads a run's form, and that of the earlier runs it is held against, from
//  Apple Health. The averages a workout carries with it come for free. For a
//  figure it carries none of, Health is asked to work out the average of the
//  run's samples, which takes a query each: only the runs at a similar pace
//  are asked for that, and once.
//

import Foundation
import HealthKit

actor RunFormReader {
    /// What the runs are read from: Health, or made-up runs in a test.
    nonisolated struct Source: Sendable {
        var run: @Sendable (_ id: UUID) async throws -> Recorded?
        /// The runs that began in a stretch of time.
        var runs: @Sendable (_ during: DateInterval) async throws -> [Recorded]
        /// Averages worked out from a run's samples.
        var averages: @Sendable (_ run: UUID, _ metrics: Set<RunForm.Metric>) async throws -> RunForm.Figures
        /// From when on Health shares all of this; nil without a limit.
        var sharedFrom: @Sendable () async throws -> Date?
    }

    nonisolated struct Recorded: Sendable {
        let run: RunForm.Run
        /// What the workout carries with it.
        let figures: RunForm.Figures
    }

    private static let atOnce = 3

    private let source: Source
    /// What came out of a run's samples, and what they were asked for. Kept
    /// for as long as the app runs, and not written down.
    private var known: [UUID: (figures: RunForm.Figures, asked: Set<RunForm.Metric>)] = [:]

    init(source: Source) {
        self.source = source
    }

    /// The figures the athlete shares. A cadence is made of steps, which go
    /// with Daily activity.
    static func metrics(sharing shared: DataDomains = DataConsent.current) -> Set<RunForm.Metric> {
        Set(RunForm.Metric.allCases.filter { $0 != .cadence || shared.contains(.activity) })
    }

    /// Nil for a run without any of the figures. Throws when Health was
    /// closed, as on a locked phone, or when the page that asked is gone.
    ///
    /// `reach` is how far back the app reads workouts (Settings → Sync), nil
    /// for all the way.
    func form(
        of id: UUID, metrics: Set<RunForm.Metric> = RunFormReader.metrics(),
        reach: Date? = WorkoutHistoryWindow.current.startDate(), calendar: Calendar = .current, now: Date = Date()
    ) async throws -> RunForm? {
        guard let this = try await source.run(id) else { return nil }
        let run = this.run
        let figures = try await self.figures(of: this, metrics, now: now)
        guard !figures.isEmpty else { return nil }

        var since = max(RunForm.start(for: run, calendar: calendar), reach ?? .distantPast)
        var isLimited = false
        if let limit = try await source.sharedFrom(), limit > since {
            since = limit
            isLimited = true
        }
        guard run.pace != nil, run.keepsOnePace, since < run.start else {
            return RunForm(of: run, figures: figures, earlier: [], since: min(since, run.start), isLimited: isLimited)
        }

        let all = try await source.runs(DateInterval(start: since, end: run.start))
        let similar = Set(RunForm.similar(to: run, among: all.map(\.run)).map(\.id))
        var earlier: [RunForm.Figures] = []
        try await withThrowingTaskGroup(of: RunForm.Figures.self) { group in
            var waiting = all.filter { similar.contains($0.run.id) }.makeIterator()
            func readNext() {
                guard let next = waiting.next() else { return }
                group.addTask { try await self.figures(of: next, metrics, now: now) }
            }
            for _ in 0..<Self.atOnce { readNext() }
            for try await figures in group {
                try Task.checkCancellation()
                earlier.append(figures)
                readNext()
            }
        }
        try Task.checkCancellation()
        return RunForm(of: run, figures: figures, earlier: earlier, since: since, isLimited: isLimited)
    }

    private func figures(
        of recorded: Recorded, _ metrics: Set<RunForm.Metric>, now: Date
    ) async throws -> RunForm.Figures {
        let id = recorded.run.id
        let before = known[id] ?? (RunForm.Figures(), [])
        let carried = recorded.figures.filled(from: before.figures)
        // Asked for once, and what wasn't there then won't come.
        let missing = metrics.subtracting(carried.metrics).subtracting(before.asked)
        guard !missing.isEmpty else { return carried.only(metrics) }

        let all = carried.filled(from: try await source.averages(id, missing))
        // The watch can hand over the samples of a fresh run after the run.
        if !all.isEmpty, now.timeIntervalSince(recorded.run.end) > 86_400 {
            known[id] = (all, before.asked.union(missing))
        }
        return all.only(metrics)
    }
}

// MARK: - Apple Health

nonisolated extension RunForm.Metric {
    var healthType: HKQuantityType {
        switch self {
        case .cadence: HKQuantityType(.stepCount)
        case .groundContact: HKQuantityType(.runningGroundContactTime)
        case .verticalOscillation: HKQuantityType(.runningVerticalOscillation)
        case .strideLength: HKQuantityType(.runningStrideLength)
        case .power: HKQuantityType(.runningPower)
        }
    }

    /// Health has no cadence of a run, only its steps.
    var healthOption: HKStatisticsOptions { self == .cadence ? .cumulativeSum : .discreteAverage }

    /// `duration` is that of the run without its pauses.
    func average(_ statistics: HKStatistics, duration: TimeInterval) -> Double? {
        switch self {
        case .cadence:
            guard duration > 0 else { return nil }
            return statistics.sumQuantity().map { $0.doubleValue(for: .count()) / (duration / 60) }
        case .groundContact: return statistics.averageQuantity()?.doubleValue(for: .secondUnit(with: .milli))
        case .verticalOscillation: return statistics.averageQuantity()?.doubleValue(for: .meterUnit(with: .centi))
        case .strideLength: return statistics.averageQuantity()?.doubleValue(for: .meter())
        case .power: return statistics.averageQuantity()?.doubleValue(for: .watt())
        }
    }
}

nonisolated extension RunFormReader.Recorded {
    init(_ workout: HKWorkout) {
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        run = RunForm.Run(
            id: workout.uuid, start: workout.startDate, end: workout.endDate, duration: workout.duration,
            distance: (workout.statistics(for: distanceType)?.sumQuantity() ?? workout.totalDistance)?
                .doubleValue(for: .meter()) ?? 0,
            isIndoor: workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool == true,
            recorder: RunForm.Run.recorder(ofApp: workout.sourceRevision.source.bundleIdentifier),
            steps: workout.workoutActivities.map {
                RunForm.Run.Step(
                    duration: $0.duration,
                    distance: $0.statistics(for: distanceType)?.sumQuantity()?.doubleValue(for: .meter())
                )
            }
        )
        var figures = RunForm.Figures()
        for metric in RunForm.Metric.allCases {
            figures[metric] = workout.statistics(for: metric.healthType)
                .flatMap { metric.average($0, duration: workout.duration) }
        }
        self.figures = figures
    }
}

nonisolated extension RunFormReader.Source {
    static func health() -> Self {
        let health = HKHealthStore()

        @Sendable func workouts(_ predicate: NSPredicate) async throws -> [HKWorkout] {
            try await HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: []).result(for: health)
        }

        return Self(
            run: { id in
                try await workouts(HKQuery.predicateForObject(with: id)).first.map(RunFormReader.Recorded.init)
            },
            runs: { during in
                // Not cleared of runs that are in Health twice: the copy is
                // from another app, and those don't count here anyway.
                try await workouts(NSCompoundPredicate(andPredicateWithSubpredicates: [
                    HKQuery.predicateForWorkouts(with: .running),
                    HKQuery.predicateForSamples(withStart: during.start, end: during.end, options: .strictStartDate),
                ])).map(RunFormReader.Recorded.init)
            },
            averages: { id, metrics in
                guard let workout = try await workouts(HKQuery.predicateForObject(with: id)).first else { return RunForm.Figures() }
                var figures = RunForm.Figures()
                for metric in metrics {
                    let query = HKStatisticsQueryDescriptor(
                        predicate: .quantitySample(type: metric.healthType, predicate: HKQuery.predicateForObjects(from: workout)),
                        options: metric.healthOption
                    )
                    // A kind of data without samples is an error to Health.
                    let statistics = try await TryAgainLater.unlessClosed { try await query.result(for: health) } ?? nil
                    figures[metric] = statistics.flatMap { metric.average($0, duration: workout.duration) }
                }
                return figures
            },
            sharedFrom: {
                let types: Set<HKSampleType> = [
                    HKWorkoutType.workoutType(), HKQuantityType(.runningGroundContactTime),
                    HKQuantityType(.runningVerticalOscillation), HKQuantityType(.runningStrideLength),
                    HKQuantityType(.runningPower),
                ]
                return try await HealthHistoryAccess(healthStore: health)
                    .limits(on: types, noted: HealthHistorySent()).earliest.values.max()
            }
        )
    }
}
