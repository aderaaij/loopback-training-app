//
//  WorkoutExtractor.swift
//  OpenHealthSync
//
//  Created by Arden de Raaij on 14/03/2026.
//

import Foundation
import HealthKit
import CoreLocation
import Synchronization

actor WorkoutExtractor {
    private let healthStore = HKHealthStore()

    /// Max route points to send. Points beyond this are downsampled evenly.
    private let maxRoutePoints = 2000
    /// Max time series samples per metric. Longer workouts get downsampled.
    private let maxTimeSeriesSamples = 1800

    // MARK: - Main Extraction

    /// Throws when Health can't be read, as on a locked phone: a workout
    /// without its heart rate must not pass for one that has none.
    func extractWorkout(_ workout: HKWorkout, planWorkoutId: UUID? = nil) async throws -> DetailedWorkout {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let mps = HKUnit.meter().unitDivided(by: .second())

        // Fetch all data concurrently
        async let routePoints = TryAgainLater.unlessClosed { try await self.fetchRoute(workout) }
        async let heartRateData = readTimeSeries(workout, .heartRate, unit: bpm)
        async let cadenceData = TryAgainLater.unlessClosed { try await self.fetchCadence(workout) } ?? nil
        async let powerData = readTimeSeries(workout, .runningPower, unit: .watt())
        async let speedData = readTimeSeries(workout, .runningSpeed, unit: mps)
        async let strideLengthData = readTimeSeries(workout, .runningStrideLength, unit: .meter())
        async let vertOscData = readTimeSeries(
            workout, .runningVerticalOscillation, unit: .meterUnit(with: .centi)
        )
        async let gctData = readTimeSeries(
            workout, .runningGroundContactTime, unit: .secondUnit(with: .milli)
        )
        async let effortScore = rating(of: workout)
        async let estimatedEffortScore = fetchEstimatedEffort(workout)

        async let aroundEndHeartRate = TryAgainLater.unlessClosed {
            try await self.fetchHeartRate(
                from: workout.endDate.addingTimeInterval(-30),
                to: workout.endDate.addingTimeInterval(150), unit: bpm
            )
        }
        async let vo2MaxEstimate = fetchVO2Max(for: workout)

        let route = try await routePoints
        let hr = try await heartRateData
        let cad = try await cadenceData
        let pwr = try await powerData
        let spd = try await speedData
        let stride = try await strideLengthData
        let vertOsc = try await vertOscData
        let gct = try await gctData
        let rpe = try await effortScore
        let estRpe = try await estimatedEffortScore
        let endHr = try await aroundEndHeartRate ?? []
        let vo2Max = try await vo2MaxEstimate

        let activities = extractActivities(workout)
        let events = extractEvents(workout)

        // Compute splits from full-resolution data before downsampling. Pause
        // intervals are subtracted so split pace/averages stay consistent with
        // workout.duration, which excludes paused time.
        let pauses = pauseIntervals(events: events, workoutEnd: workout.endDate)
        // Health keeps the distance of a ride and a swim apart from that
        // of a run. The total covers a kind of distance the app may not
        // read by itself, and is what the workout lists show.
        let distance = (workout.statistics(for: RecordedRun.distanceType(for: workout.workoutActivityType))?.sumQuantity()
            ?? workout.totalDistance)?.doubleValue(for: .meter())
        // The watch marks a run's kilometers and miles itself (`SplitMarks`).
        // Its marks are read only where its own Workout app recorded the
        // run, since another app's segments can be anything. And only with a
        // route: a run without one has no splits, as before, because the
        // server takes a run's fastest stretches from them, which the
        // distance of a treadmill run is not good enough for.
        let marked = workout.workoutActivityType == .running
            && workout.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple.health")
            && route?.isEmpty == false
        let marks = marked ? Self.splitMarks(among: events) : []
        let splits = self.splits(
            marks: marks, start: workout.startDate, distance: distance,
            route: route ?? [], heartRate: hr, cadence: cad, power: pwr,
            pauses: pauses
        )
        let mileSplits = self.splits(
            marks: marks, start: workout.startDate, distance: distance,
            route: route ?? [], heartRate: hr, cadence: cad, power: pwr,
            pauses: pauses, every: 1609.344
        )

        let recovery = HeartRateRecovery.measure(
            samples: endHr, workoutEnd: workout.endDate, pauses: pauses
        )

        // Downsample for the JSON payload
        let dsRoute = downsampleRoute(route)
        let dsHr = downsampleTimeSeries(hr)
        let dsCad = downsampleTimeSeries(cad)
        let dsPwr = downsampleTimeSeries(pwr)
        let dsSpd = downsampleTimeSeries(spd)
        let dsStride = downsampleTimeSeries(stride)
        let dsVertOsc = downsampleTimeSeries(vertOsc)
        let dsGct = downsampleTimeSeries(gct)

        // Map HK metadata to [String: String]
        var metadataDict: [String: String]?
        if let meta = workout.metadata {
            metadataDict = meta.reduce(into: [:]) { result, pair in
                result[pair.key] = "\(pair.value)"
            }
        }

        let activityType = WorkoutManager.activityTypeName(workout.workoutActivityType)

        return DetailedWorkout(
            id: workout.uuid,
            planWorkoutId: planWorkoutId,
            activityType: activityType,
            startDate: workout.startDate,
            endDate: workout.endDate,
            duration: workout.duration,
            totalDistance: distance,
            totalEnergyBurned: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
            source: workout.sourceRevision.source.bundleIdentifier,
            sourceName: workout.sourceRevision.source.name,
            route: nilIfEmpty(dsRoute),
            heartRate: nilIfEmpty(dsHr),
            cadence: nilIfEmpty(dsCad),
            power: nilIfEmpty(dsPwr),
            speed: nilIfEmpty(dsSpd),
            strideLength: nilIfEmpty(dsStride),
            verticalOscillation: nilIfEmpty(dsVertOsc),
            groundContactTime: nilIfEmpty(dsGct),
            splits: splits?.isEmpty == true ? nil : splits,
            activities: activities?.isEmpty == true ? nil : activities,
            events: events?.isEmpty == true ? nil : events,
            metadata: metadataDict,
            effortScore: rpe,
            estimatedEffortScore: estRpe,
            endHeartRate: recovery?.atEnd,
            heartRateAfter1Min: recovery?.afterOneMinute,
            heartRateAfter2Min: recovery?.afterTwoMinutes,
            vo2Max: vo2Max,
            mileSplits: mileSplits?.isEmpty == true ? nil : mileSplits
        )
    }

    /// The workout as the server is sent it. Encoded here and not by the
    /// caller, because a workout is thousands of samples and the caller is on
    /// the main actor.
    func upload(of workout: HKWorkout, planWorkoutId: UUID?) async throws -> WorkoutUpload {
        let detailed = try await extractWorkout(workout, planWorkoutId: planWorkoutId)
        let body = try autoreleasepool {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(detailed)
        }
        return WorkoutUpload(body: body, effortScore: detailed.effortScore, recorded: detailed.recorded)
    }

    // MARK: - After the Workout

    /// Heart rate between two instants, whether or not it belongs to a
    /// workout. The watch keeps measuring for a few minutes after a workout
    /// ends, and those samples are saved to Health on their own.
    private func fetchHeartRate(from start: Date, to end: Date, unit: HKUnit) async throws -> [TimeSeries] {
        let type = HKQuantityType(.heartRate)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let samples = try await fetchSamples(type: type, predicate: predicate)
        // A series sample that overlaps the window expands to readings
        // outside it as well.
        return try await timeSeries(from: samples, type: type, unit: unit)
            .filter { $0.timestamp >= start && $0.timestamp <= end }
    }

    /// The VO2 max estimate Health recorded for this workout, or nil. Health
    /// stores the estimate as a sample of its own with no link to the workout,
    /// so it is matched by time: the newest one dated between the start and a
    /// few minutes after the end. Not every workout produces one.
    ///
    /// VO2 max is a `body` figure. An athlete who keeps that category to
    /// themselves does not have it read or sent here either.
    private func fetchVO2Max(for workout: HKWorkout) async throws -> Double? {
        guard DataConsent.current.contains(.body) else { return nil }
        let predicate = HKQuery.predicateForSamples(
            withStart: workout.startDate,
            end: workout.endDate.addingTimeInterval(5 * 60),
            options: .strictStartDate
        )
        let samples = try await TryAgainLater.unlessClosed {
            try await self.fetchSamples(type: HKQuantityType(.vo2Max), predicate: predicate)
        }
        return (samples?.last as? HKQuantitySample)?
            .quantity.doubleValue(for: HKUnit(from: "ml/kg*min"))
    }

    // MARK: - A File of the Run

    /// The route with every point Health has, unlike the one of
    /// `extractWorkout`, which is thinned out for the server. Nil without one.
    func runTrack(of workout: HKWorkout) async throws -> RunTrack? {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        async let points = fetchRoute(workout)
        async let beats = readTimeSeries(workout, .heartRate, unit: bpm)
        async let steps = TryAgainLater.unlessClosed {
            try await self.fetchSamples(for: workout, type: HKQuantityType(.stepCount))
        }

        let route = try await points
        let heartRate = try await beats ?? []
        let stepsPerMinute = (try await steps ?? []).compactMap { sample -> RunTrack.Reading? in
            let minutes = sample.endDate.timeIntervalSince(sample.startDate) / 60
            guard minutes > 0, let sample = sample as? HKQuantitySample else { return nil }
            return RunTrack.Reading(
                start: sample.startDate, end: sample.endDate,
                value: sample.quantity.doubleValue(for: .count()) / minutes
            )
        }
        return RunTrack(
            route: route,
            heartRate: heartRate.map { RunTrack.Reading(start: $0.timestamp, end: $0.timestamp, value: $0.value) },
            stepsPerMinute: stepsPerMinute,
            pauses: pauseIntervals(events: extractEvents(workout), workoutEnd: workout.endDate)
        )
    }

    // MARK: - Heart Rate Zones

    /// A workout's heart rate against its zones, for the screen only. Health
    /// keeps the zones a workout was recorded with from iOS 27 on; an older
    /// workout gets the zones the athlete has now, and a phone that knows
    /// neither an estimate.
    func heartRateProfile(of workout: HKWorkout, detailed: DetailedWorkout) async -> HeartRateProfile? {
        guard let samples = detailed.heartRate,
              let highest = samples.map(\.value).max() else { return nil }
        let type = HKQuantityType(.heartRate)
        var zones: HeartRateZones?
        var times: [TimeInterval]?

        if #available(iOS 27.0, *) {
            if let group = workout.zoneGroup(for: type), let own = Self.zones(group.configuration) {
                zones = own
                times = group.zoneDurations
                    .sorted { $0.zone.index < $1.zone.index }
                    .map(\.duration)
            } else if let current = try? await healthStore.preferredWorkoutZoneConfiguration(for: type) {
                zones = Self.zones(current)
            }
        }

        return HeartRateProfile(
            samples: samples, start: workout.startDate, end: workout.endDate,
            pauses: pauseIntervals(events: detailed.events, workoutEnd: workout.endDate),
            zones: zones ?? .estimated(highestReading: highest), recordedTimes: times
        )
    }

    // MARK: - The Route to Explore

    /// Made here and not by the caller, because a long run is thousands of
    /// readings and the caller is on the main actor.
    func routeProfile(of detailed: DetailedWorkout) -> RouteProfile {
        RouteProfile(
            route: detailed.route ?? [], heartRate: detailed.heartRate ?? [],
            start: detailed.startDate, end: detailed.endDate,
            pauses: pauseIntervals(events: detailed.events, workoutEnd: detailed.endDate),
            totalDistance: detailed.totalDistance
        )
    }

    /// Nil when they aren't five, which is what the app has colours and names for.
    @available(iOS 27.0, *)
    private static func zones(_ configuration: HKWorkoutZoneConfiguration) -> HeartRateZones? {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let sorted = configuration.zones.sorted { $0.index < $1.index }
        return HeartRateZones(
            lowerBounds: sorted.dropFirst().compactMap { $0.minimum?.doubleValue(for: bpm) },
            basis: .health
        )
    }

    /// The average its page shows, without reading the rest of the workout.
    func averageHeartRate(_ workout: HKWorkout) async throws -> Int? {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        return try await downsampleTimeSeries(readTimeSeries(workout, .heartRate, unit: bpm))?.averageHeartRate
    }

    // MARK: - Effort Score

    /// How hard the athlete said the workout was, from 1 to 10. Nil when they
    /// didn't say, or when Health holds a figure off that scale (`EffortScale`).
    func rating(of workout: HKWorkout) async throws -> Double? {
        try await TryAgainLater.unlessClosed {
            try await self.ratings(of: HKQuery.predicateForObject(with: workout.uuid))[workout.uuid]
        } ?? nil
    }

    /// The athlete's ratings of the workouts that match, by workout. One
    /// without a rating isn't in it. One that was rated twice has the later
    /// rating: Health picks it, since two ratings of a workout can carry the
    /// same dates.
    func ratings(of workouts: NSPredicate?) async throws -> [UUID: Double] {
        // The query goes on after its first answer, until it is stopped.
        let answered = Mutex(false)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKWorkoutEffortRelationshipQuery(
                predicate: workouts, anchor: nil, options: .mostRelevant
            ) { [healthStore] query, relationships, _, error in
                guard !answered.withLock({ let was = $0; $0 = true; return was }) else { return }
                healthStore.stop(query)
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var ratings: [UUID: Double] = [:]
                // One with an activity rates a part of the workout.
                for relationship in relationships ?? [] where relationship.activity == nil {
                    let samples = (relationship.samples ?? []).compactMap { $0 as? HKQuantitySample }
                    // The most relevant is the watch's estimate when there
                    // is no rating.
                    guard let rating = samples.last(where: { $0.quantityType == HKQuantityType(.workoutEffortScore) }),
                          let score = EffortScale.score(rating.quantity.doubleValue(for: .appleEffortScore()))
                    else { continue }
                    ratings[relationship.workout.uuid] = score
                }
                continuation.resume(returning: ratings)
            }
            healthStore.execute(query)
        }
    }

    /// The watch's own estimate of the effort, which it makes for some kinds
    /// of workout.
    private func fetchEstimatedEffort(_ workout: HKWorkout) async throws -> Double? {
        let predicate = HKQuery.predicateForWorkoutEffortSamplesRelated(workout: workout, activity: nil)
        let samples = try await TryAgainLater.unlessClosed {
            try await self.fetchSamples(type: HKQuantityType(.estimatedWorkoutEffortScore), predicate: predicate)
        }
        return EffortScale.score((samples?.last as? HKQuantitySample)?.quantity.doubleValue(for: .appleEffortScore()))
    }

    private func nilIfEmpty(_ array: [TimeSeries]?) -> [TimeSeries]? {
        guard let arr = array, !arr.isEmpty else { return nil }
        return arr
    }

    private func nilIfEmpty(_ array: [RoutePoint]?) -> [RoutePoint]? {
        guard let arr = array, !arr.isEmpty else { return nil }
        return arr
    }

    // MARK: - Downsampling

    /// Evenly downsample route points, always keeping first and last.
    private func downsampleRoute(_ points: [RoutePoint]?) -> [RoutePoint]? {
        guard let points, points.count > maxRoutePoints else { return points }
        return evenlySubsample(points, target: maxRoutePoints)
    }

    /// Evenly downsample time series, always keeping first and last.
    private func downsampleTimeSeries(_ series: [TimeSeries]?) -> [TimeSeries]? {
        guard let series, series.count > maxTimeSeriesSamples else { return series }
        return evenlySubsample(series, target: maxTimeSeriesSamples)
    }

    /// Picks `target` evenly spaced elements from `array`, always including
    /// the first and last element for correct time bounds.
    private func evenlySubsample<T>(_ array: [T], target: Int) -> [T] {
        guard array.count > target, target >= 2 else { return array }
        var result: [T] = []
        result.reserveCapacity(target)
        let step = Double(array.count - 1) / Double(target - 1)
        for i in 0..<target {
            let index = Int((Double(i) * step).rounded())
            result.append(array[index])
        }
        return result
    }

    // MARK: - Route

    func fetchRoute(_ workout: HKWorkout) async throws -> [RoutePoint] {
        let routeType = HKSeriesType.workoutRoute()
        let samples = try await fetchSamples(for: workout, type: routeType)

        // Oldest first. A workout can have its route in more than one piece.
        var pieces: [[RoutePoint]] = []
        for case let route as HKWorkoutRoute in samples {
            let descriptor = HKWorkoutRouteQueryDescriptor(route)
            var points: [RoutePoint] = []

            for try await location in descriptor.results(for: healthStore) {
                points.append(RoutePoint(
                    timestamp: location.timestamp,
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    altitude: location.altitude,
                    speed: location.speed,
                    course: location.course,
                    horizontalAccuracy: location.horizontalAccuracy,
                    verticalAccuracy: location.verticalAccuracy
                ))
            }
            pieces.append(points)
        }

        return Self.joined(pieces)
    }

    /// One line out of the pieces of a route, oldest first. Two pieces that
    /// cover the same minutes would have the line jump back and forth and
    /// count that stretch twice, so a later piece only adds what comes after
    /// the ones before it.
    static func joined(_ pieces: [[RoutePoint]]) -> [RoutePoint] {
        pieces.reduce(into: []) { route, piece in
            guard let end = route.last?.timestamp else {
                route = piece
                return
            }
            route.append(contentsOf: piece.drop { $0.timestamp <= end })
        }
    }

    // MARK: - Cadence (steps/min from stepCount)

    /// Nil while the athlete doesn't share Daily activity. A cadence is made
    /// of steps, which belong to it, so they are not read or sent here either.
    /// The average in each split is worked out from this, so it stays out too.
    private func fetchCadence(_ workout: HKWorkout) async throws -> [TimeSeries]? {
        guard DataConsent.current.contains(.activity) else { return nil }
        let stepType = HKQuantityType(.stepCount)
        let samples = try await fetchSamples(for: workout, type: stepType)
        var result: [TimeSeries] = []

        for sample in samples {
            guard let qs = sample as? HKQuantitySample else { continue }
            let steps = qs.quantity.doubleValue(for: .count())
            let duration = qs.endDate.timeIntervalSince(qs.startDate)
            guard duration > 0 else { continue }
            let stepsPerMin = (steps / duration) * 60.0
            result.append(TimeSeries(
                timestamp: qs.startDate,
                value: stepsPerMin
            ))
        }

        return result.sorted { $0.timestamp < $1.timestamp }
    }

    // MARK: - Time Series

    /// One of the workout's series, or nil when Health has none to give.
    private func readTimeSeries(
        _ workout: HKWorkout,
        _ type: HKQuantityTypeIdentifier,
        unit: HKUnit
    ) async throws -> [TimeSeries]? {
        try await TryAgainLater.unlessClosed {
            try await self.fetchTimeSeries(workout, type: HKQuantityType(type), unit: unit)
        }
    }

    private func fetchTimeSeries(
        _ workout: HKWorkout,
        type: HKQuantityType,
        unit: HKUnit
    ) async throws -> [TimeSeries] {
        let samples = try await fetchSamples(for: workout, type: type)
        return try await timeSeries(from: samples, type: type, unit: unit)
    }

    private func timeSeries(
        from samples: [HKSample],
        type: HKQuantityType,
        unit: HKUnit
    ) async throws -> [TimeSeries] {
        var result: [TimeSeries] = []

        for sample in samples {
            guard let quantitySample = sample as? HKQuantitySample else { continue }

            if quantitySample.count > 1 {
                // Expand series data
                let seriesEntries = try await expandSeries(
                    sample: quantitySample, type: type, unit: unit
                )
                result.append(contentsOf: seriesEntries)
            } else {
                result.append(TimeSeries(
                    timestamp: quantitySample.startDate,
                    value: quantitySample.quantity.doubleValue(for: unit)
                ))
            }
        }

        return result.sorted { $0.timestamp < $1.timestamp }
    }

    private func expandSeries(
        sample: HKQuantitySample,
        type: HKQuantityType,
        unit: HKUnit
    ) async throws -> [TimeSeries] {
        let objectPredicate = HKQuery.predicateForObject(with: sample.uuid)
        let predicate = HKSamplePredicate.quantitySample(
            type: type, predicate: objectPredicate
        )
        let descriptor = HKQuantitySeriesSampleQueryDescriptor(
            predicate: predicate,
            options: .orderByQuantitySampleStartDate
        )

        var entries: [TimeSeries] = []
        for try await entry in descriptor.results(for: healthStore) {
            entries.append(TimeSeries(
                timestamp: entry.dateInterval.start,
                value: entry.quantity.doubleValue(for: unit)
            ))
        }
        return entries
    }

    // MARK: - Pause Intervals

    /// Wall-clock intervals during which the workout was paused, from paired
    /// pause/resume and motionPaused/motionResumed events. Auto-pause stops
    /// Apple's duration clock just like a manual pause, so both pairs count.
    /// pauseOrResumeRequest is a button press, not a state change, and is
    /// ignored. An unmatched trailing pause runs to the workout's end.
    func pauseIntervals(events: [WorkoutEventData]?, workoutEnd: Date) -> [DateInterval] {
        guard let events, !events.isEmpty else { return [] }

        var intervals: [DateInterval] = []
        var manualStart: Date?
        var motionStart: Date?

        for event in events.sorted(by: { $0.startDate < $1.startDate }) {
            switch event.type {
            case "pause":
                if manualStart == nil { manualStart = event.startDate }
            case "resume":
                if let start = manualStart, event.startDate > start {
                    intervals.append(DateInterval(start: start, end: event.startDate))
                }
                manualStart = nil
            case "motionPaused":
                if motionStart == nil { motionStart = event.startDate }
            case "motionResumed":
                if let start = motionStart, event.startDate > start {
                    intervals.append(DateInterval(start: start, end: event.startDate))
                }
                motionStart = nil
            default:
                break
            }
        }

        if let start = manualStart, workoutEnd > start {
            intervals.append(DateInterval(start: start, end: workoutEnd))
        }
        if let start = motionStart, workoutEnd > start {
            intervals.append(DateInterval(start: start, end: workoutEnd))
        }

        return mergeIntervals(intervals)
    }

    /// Merges overlapping or touching intervals (a manual pause inside an
    /// auto-pause must not be counted twice).
    private func mergeIntervals(_ intervals: [DateInterval]) -> [DateInterval] {
        guard intervals.count > 1 else { return intervals }
        let sorted = intervals.sorted { $0.start < $1.start }
        var merged = [sorted[0]]
        for interval in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(
                    start: last.start, end: max(last.end, interval.end)
                )
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    /// Total overlap of [start, end] with the pause intervals.
    private func pausedDuration(from start: Date, to end: Date, pauses: [DateInterval]) -> TimeInterval {
        pauses.reduce(0) { total, pause in
            let overlap = min(end, pause.end).timeIntervalSince(max(start, pause.start))
            return total + max(0, overlap)
        }
    }

    // MARK: - Splits

    /// The marks among a workout's events that can be the watch's own for
    /// its splits.
    nonisolated static func splitMarks(among events: [WorkoutEventData]?) -> [DateInterval] {
        (events ?? [])
            .filter { $0.type == "segment" && $0.endDate >= $0.startDate }
            .map { DateInterval(start: $0.startDate, end: $0.endDate) }
    }

    /// A run's splits: the watch's own where its marks say, cut from the
    /// route where they don't.
    func splits(
        marks: [DateInterval],
        start: Date,
        distance: Double?,
        route: [RoutePoint],
        heartRate: [TimeSeries]?,
        cadence: [TimeSeries]?,
        power: [TimeSeries]?,
        pauses: [DateInterval] = [],
        every splitDistance: Double = 1000 // meters
    ) -> [Split]? {
        markedSplits(
            marks: marks, start: start, distance: distance, route: route,
            heartRate: heartRate, cadence: cadence, power: power, pauses: pauses, every: splitDistance
        ) ?? computeSplits(
            route: route, heartRate: heartRate, cadence: cadence, power: power, pauses: pauses, every: splitDistance
        )
    }

    /// The splits as the watch marked them (`SplitMarks`): each a whole
    /// kilometer or mile of the distance the watch measured, on the clock
    /// from one mark to the next. Nil when its marks don't say.
    func markedSplits(
        marks: [DateInterval],
        start: Date,
        distance: Double?,
        route: [RoutePoint],
        heartRate: [TimeSeries]?,
        cadence: [TimeSeries]?,
        power: [TimeSeries]?,
        pauses: [DateInterval] = [],
        every splitDistance: Double = 1000 // meters
    ) -> [Split]? {
        guard let distance,
              let marked = SplitMarks.marks(every: splitDistance, among: marks, start: start, distance: distance)
        else { return nil }

        let climbs = RouteClimb.moves(along: route.map(\.altitude))
        /// The last point of the route at or before a moment, -1 when the
        /// route begins after it.
        func point(atOrBefore date: Date) -> Int {
            var low = 0, high = route.count
            while low < high {
                let middle = (low + high) / 2
                if route[middle].timestamp <= date { low = middle + 1 } else { high = middle }
            }
            return low - 1
        }

        var splits: [Split] = []
        for (index, mark) in marked.enumerated() {
            // The remainder only when it is a stretch worth a line, as
            // with the route.
            if index == marked.count - 1, mark.meters <= 50 { continue }
            splits.append(buildSplit(
                index: splits.count + 1,
                from: mark.start,
                to: mark.end,
                distance: mark.meters,
                climb: RouteClimb.total(of: climbs, after: point(atOrBefore: mark.start), through: point(atOrBefore: mark.end)),
                heartRate: heartRate,
                cadence: cadence,
                power: power,
                pauses: pauses
            ))
        }
        return splits.isEmpty ? nil : splits
    }

    /// The splits cut from the route, every so many meters of its length.
    func computeSplits(
        route: [RoutePoint],
        heartRate: [TimeSeries]?,
        cadence: [TimeSeries]?,
        power: [TimeSeries]?,
        pauses: [DateInterval] = [],
        every splitDistance: Double = 1000 // meters
    ) -> [Split]? {
        guard route.count >= 2 else { return nil }

        let climbs = RouteClimb.moves(along: route.map(\.altitude))
        var splits: [Split] = []
        var splitStartIndex = 0
        var accumulatedDistance: Double = 0

        for i in 1..<route.count {
            let prev = CLLocation(latitude: route[i - 1].latitude, longitude: route[i - 1].longitude)
            let curr = CLLocation(latitude: route[i].latitude, longitude: route[i].longitude)
            accumulatedDistance += curr.distance(from: prev)

            if accumulatedDistance >= splitDistance {
                let split = buildSplit(
                    index: splits.count + 1,
                    from: route[splitStartIndex].timestamp,
                    to: route[i].timestamp,
                    distance: accumulatedDistance,
                    climb: RouteClimb.total(of: climbs, after: splitStartIndex, through: i),
                    heartRate: heartRate,
                    cadence: cadence,
                    power: power,
                    pauses: pauses
                )
                splits.append(split)
                accumulatedDistance = 0
                splitStartIndex = i
            }
        }

        // Final partial split (only if meaningful distance)
        if accumulatedDistance > 50 {
            let split = buildSplit(
                index: splits.count + 1,
                from: route[splitStartIndex].timestamp,
                to: route[route.count - 1].timestamp,
                distance: accumulatedDistance,
                climb: RouteClimb.total(of: climbs, after: splitStartIndex, through: route.count - 1),
                heartRate: heartRate,
                cadence: cadence,
                power: power,
                pauses: pauses
            )
            splits.append(split)
        }

        return splits
    }

    private func buildSplit(
        index: Int,
        from splitStart: Date,
        to splitEnd: Date,
        distance: Double,
        climb: (up: Double, down: Double),
        heartRate: [TimeSeries]?,
        cadence: [TimeSeries]?,
        power: [TimeSeries]?,
        pauses: [DateInterval]
    ) -> Split {
        // Moving time, not wall-clock: paused time inside the split would
        // otherwise inflate its duration and pace (startDate/endDate stay
        // wall-clock bounds for charts).
        let paused = pausedDuration(from: splitStart, to: splitEnd, pauses: pauses)
        let duration = max(0, splitEnd.timeIntervalSince(splitStart) - paused)
        let pace = distance > 0 ? duration / (distance / 1000) : 0

        // The moves in height that were completed in this split. Not every
        // change between two points: the heights waver (`RouteClimb`).
        let (elevGain, elevLoss) = climb

        return Split(
            index: index,
            distance: distance,
            duration: duration,
            pace: pace,
            averageHeartRate: averageTimeSeries(heartRate, from: splitStart, to: splitEnd, excluding: pauses),
            averageCadence: averageTimeSeries(cadence, from: splitStart, to: splitEnd, excluding: pauses),
            averagePower: averageTimeSeries(power, from: splitStart, to: splitEnd, excluding: pauses),
            elevationGain: elevGain > 0 ? elevGain : nil,
            elevationLoss: elevLoss > 0 ? elevLoss : nil,
            startDate: splitStart,
            endDate: splitEnd
        )
    }

    private func averageTimeSeries(
        _ series: [TimeSeries]?,
        from start: Date,
        to end: Date,
        excluding pauses: [DateInterval] = []
    ) -> Double? {
        guard let data = series else { return nil }
        // HR keeps sampling through a pause (recovering values), so paused
        // samples must not drag the split average below the running value.
        let inRange = data.filter { sample in
            sample.timestamp >= start && sample.timestamp <= end
                && !pauses.contains { $0.contains(sample.timestamp) }
        }
        guard !inRange.isEmpty else { return nil }
        return inRange.reduce(0.0) { $0 + $1.value } / Double(inRange.count)
    }

    // MARK: - Activities (intervals / multisport segments)

    func extractActivities(_ workout: HKWorkout) -> [WorkoutActivityData]? {
        let activities = workout.workoutActivities
        guard !activities.isEmpty else { return nil }

        let bpm = HKUnit.count().unitDivided(by: .minute())

        return activities.compactMap { activity in
            guard let endDate = activity.endDate else { return nil }

            let distance = activity.statistics(for: RecordedRun.distanceType(for: activity.workoutConfiguration.activityType))?
                .sumQuantity()?.doubleValue(for: .meter())
            let energy = activity.statistics(for: HKQuantityType(.activeEnergyBurned))?
                .sumQuantity()?.doubleValue(for: .kilocalorie())
            let avgHR = activity.statistics(for: HKQuantityType(.heartRate))?
                .averageQuantity()?.doubleValue(for: bpm)

            let activityType = WorkoutManager.activityTypeName(activity.workoutConfiguration.activityType)

            // Extract events scoped to this activity
            let activityEvents: [WorkoutEventData]? = activity.workoutEvents.isEmpty ? nil :
                activity.workoutEvents.map { event in
                    let typeName: String
                    switch event.type {
                    case .pause: typeName = "pause"
                    case .resume: typeName = "resume"
                    case .lap: typeName = "lap"
                    case .segment: typeName = "segment"
                    case .marker: typeName = "marker"
                    case .motionPaused: typeName = "motionPaused"
                    case .motionResumed: typeName = "motionResumed"
                    case .pauseOrResumeRequest: typeName = "pauseOrResumeRequest"
                    @unknown default: typeName = "unknown"
                    }
                    var metaDict: [String: String]?
                    if let meta = event.metadata {
                        metaDict = meta.reduce(into: [:]) { r, p in r[p.key] = "\(p.value)" }
                    }
                    return WorkoutEventData(
                        type: typeName,
                        startDate: event.dateInterval.start,
                        endDate: event.dateInterval.end,
                        metadata: metaDict
                    )
                }

            // Activity-level metadata
            var metaDict: [String: String]?
            if let meta = activity.metadata {
                metaDict = meta.reduce(into: [:]) { r, p in r[p.key] = "\(p.value)" }
            }

            return WorkoutActivityData(
                activityType: activityType,
                startDate: activity.startDate,
                endDate: endDate,
                duration: activity.duration,
                totalDistance: distance,
                totalEnergyBurned: energy,
                averageHeartRate: avgHR,
                events: activityEvents,
                metadata: metaDict
            )
        }
    }

    // MARK: - Events

    func extractEvents(_ workout: HKWorkout) -> [WorkoutEventData]? {
        guard let events = workout.workoutEvents, !events.isEmpty else { return nil }

        return events.map { event in
            let typeName: String
            switch event.type {
            case .pause: typeName = "pause"
            case .resume: typeName = "resume"
            case .lap: typeName = "lap"
            case .segment: typeName = "segment"
            case .marker: typeName = "marker"
            case .motionPaused: typeName = "motionPaused"
            case .motionResumed: typeName = "motionResumed"
            case .pauseOrResumeRequest: typeName = "pauseOrResumeRequest"
            @unknown default: typeName = "unknown"
            }

            var metaDict: [String: String]?
            if let meta = event.metadata {
                metaDict = meta.reduce(into: [:]) { result, pair in
                    result[pair.key] = "\(pair.value)"
                }
            }

            return WorkoutEventData(
                type: typeName,
                startDate: event.dateInterval.start,
                endDate: event.dateInterval.end,
                metadata: metaDict
            )
        }
    }

    // MARK: - Helpers

    private func fetchSamples(for workout: HKWorkout, type: HKSampleType) async throws -> [HKSample] {
        try await fetchSamples(type: type, predicate: HKQuery.predicateForObjects(from: workout))
    }

    /// Samples of one type matching a predicate, oldest first.
    private func fetchSamples(
        type: HKSampleType,
        predicate: NSPredicate
    ) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let sort = NSSortDescriptor(
                key: HKSampleSortIdentifierStartDate, ascending: true
            )
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            self.healthStore.execute(query)
        }
    }
}
