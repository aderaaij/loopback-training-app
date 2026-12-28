//
//  WorkoutRatings.swift
//  OpenHealthSync
//
//  The athlete can say how hard a workout was, from 1 to 10, hours or days
//  after it, on the watch or in the Fitness app. The workout is on the server
//  by then, so it has to go once more. This file holds which ones do; reading
//  Health and sending is up to `Managers/WorkoutManager.swift`.
//
//  It is about the rating the athlete gave. The watch's own estimate goes with
//  every upload as well, apart from the rating, and the server goes by the
//  rating when there is one.
//

import Foundation

/// An effort as the app and the server know one: from 1 to 10. Health can
/// hold a 0 for a workout, as the athlete's rating or as the watch's
/// estimate, and the server refuses the whole workout that comes with one. A
/// figure outside the scale is no effort.
nonisolated enum EffortScale {
    static let range: ClosedRange<Double> = 1...10

    static func score(_ value: Double?) -> Double? {
        guard let value, range.contains(value) else { return nil }
        return value
    }
}

/// The rating each workout on the server went with, by its id.
nonisolated struct RatingsSent: Equatable, Sendable {
    /// Zero for a workout that went without one: ratings begin at 1. A
    /// workout that isn't in here went before the app kept this.
    private(set) var byWorkout: [String: Double] = [:]

    /// How old a workout from before the app kept this may be to go again for
    /// its rating. The server holds the last week against the four before it.
    static let catchUpFor: TimeInterval = 35 * 86_400

    mutating func note(_ rating: Double?, for id: UUID) {
        byWorkout[id.uuidString] = rating ?? 0
    }

    func knows(_ id: UUID) -> Bool { byWorkout[id.uuidString] != nil }

    /// Fills in the workouts that went before the app kept this. For a recent
    /// one the server says what it has, so that only one that lacks its rating
    /// goes again. An older one, or one the server didn't list, counts as sent
    /// with the rating Health has now, and goes again only when that changes.
    /// `listed` holds every workout the server named, rated or not.
    mutating func learn(
        _ workouts: [(id: UUID, started: Date)],
        listed: [UUID: Double?], inHealth ratings: [UUID: Double], now: Date
    ) {
        for (id, started) in workouts where !knows(id) {
            if started > now.addingTimeInterval(-Self.catchUpFor), let onServer = listed[id] {
                note(onServer, for: id)
            } else {
                note(ratings[id], for: id)
            }
        }
    }

    /// Those of `ids` whose rating in Health is new or another one than they
    /// went with, or was taken away.
    ///
    /// Health doesn't say when it may not be read: every rating is then just
    /// gone. So one that is gone counts as taken away only while the rating of
    /// some other workout can be read.
    func changed(_ ids: [UUID], inHealth ratings: [UUID: Double]) -> Set<UUID> {
        Set(ids.filter { id in
            guard let sent = byWorkout[id.uuidString] else { return false }
            // The server keeps one decimal.
            guard let rating = ratings[id] else { return sent > 0 && !ratings.isEmpty }
            return abs(rating - sent) >= 0.05
        })
    }

    // MARK: - Kept between launches

    private static let key = "workoutRatingsSent"

    init() {}

    init(in defaults: UserDefaults) {
        byWorkout = defaults.dictionary(forKey: Self.key) as? [String: Double] ?? [:]
    }

    /// Goes through `SyncPositions`: it is about one account on one server.
    func save(in defaults: UserDefaults = .standard) {
        guard self != Self(in: defaults) else { return }
        SyncPositions.write(byWorkout, forKey: Self.key, in: defaults)
    }
}

/// What of a workout can go missing when it is sent again long after it was
/// recorded, because the athlete no longer shares that kind of data. The
/// server puts an upload in place of what it has.
nonisolated enum RecordedKind: String, CaseIterable, Sendable {
    case route, heartRate, cadence, power, speed, strideLength, verticalOscillation, groundContactTime
    case distance = "total_distance"
    case energy = "total_energy_burned"
    case vo2Max = "vo2_max"
}

/// A workout as the server has it: what an upload for its rating has to keep.
nonisolated struct WorkoutOnServer: Sendable {
    /// The session it counts for.
    let planWorkoutId: UUID?
    let recorded: Set<RecordedKind>

    /// Nil when `answer` is not a workout.
    init?(answer: Data) {
        guard let workout = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any],
              workout["id"] is String else { return nil }
        planWorkoutId = (workout["plan_workout_id"] as? String).flatMap(UUID.init)
        // The series are in `data`, the figures beside it.
        let series = workout["data"] as? [String: Any] ?? [:]
        recorded = Set(RecordedKind.allCases.filter { kind in
            if let samples = series[kind.rawValue] as? [Any] { return !samples.isEmpty }
            return workout[kind.rawValue] is NSNumber
        })
    }

    /// Nothing the server has would go missing. The VO2 max is left out of
    /// it while the athlete doesn't share Body, and the cadence while they
    /// don't share Daily activity: the app may not send those then.
    func isKept(by upload: WorkoutUpload, sharing shared: DataDomains) -> Bool {
        var needed = recorded
        if !shared.contains(.body) { needed.remove(.vo2Max) }
        if !shared.contains(.activity) { needed.remove(.cadence) }
        return needed.isSubset(of: upload.recorded)
    }
}

/// A workout ready to be sent.
nonisolated struct WorkoutUpload: Sendable {
    let body: Data
    /// The rating it goes with.
    let effortScore: Double?
    let recorded: Set<RecordedKind>
}

nonisolated extension DetailedWorkout {
    var recorded: Set<RecordedKind> {
        Set(RecordedKind.allCases.filter { kind in
            switch kind {
            case .route: route?.isEmpty == false
            case .heartRate: heartRate?.isEmpty == false
            case .cadence: cadence?.isEmpty == false
            case .power: power?.isEmpty == false
            case .speed: speed?.isEmpty == false
            case .strideLength: strideLength?.isEmpty == false
            case .verticalOscillation: verticalOscillation?.isEmpty == false
            case .groundContactTime: groundContactTime?.isEmpty == false
            case .distance: totalDistance != nil
            case .energy: totalEnergyBurned != nil
            case .vo2Max: vo2Max != nil
            }
        })
    }
}
