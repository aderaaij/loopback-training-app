//
//  RecoveryTrendsModels.swift
//  OpenHealthSync
//
//  Wire models for GET /api/health/metrics/usual (the last week of each daily
//  metric next to the four weeks before it) and GET /api/health/sleep/nights
//  (when the athlete slept), and what the Recovery part of Trends makes of
//  them. snake_case, like the other health routes.
//
//  It describes and does not judge. Nothing here calls a value good, high or
//  worrying, and there is no combined figure: which direction is good depends
//  on the metric, the athlete and the week, and none of that is in these
//  numbers. Keep it that way in the views too.
//

import Foundation

// MARK: - Metrics against the usual

nonisolated struct MetricsUsual: Decodable, Sendable, Equatable {
    struct Window: Decodable, Sendable, Equatable {
        let days: Int
    }

    struct Recent: Decodable, Sendable, Equatable {
        /// Nil when too few of the days have a reading.
        let mean: Double?
        let readings: Int
    }

    struct Usual: Decodable, Sendable, Equatable {
        /// Where most of the athlete's days lay: the median minus and plus
        /// the spread. Nil when too few of the days have a reading.
        let low: Double?
        let high: Double?
        let readings: Int
    }

    struct Metric: Decodable, Sendable, Equatable {
        let recent: Recent
        let usual: Usual

        /// Nothing measured in five weeks: not something this athlete's
        /// watch records, or not something Loopback may read.
        var isEmpty: Bool { recent.readings + usual.readings == 0 }
    }

    let recent: Window
    let usual: Window
    /// By the server's name for the metric. One this build doesn't know
    /// is left alone.
    let metrics: [String: Metric]
}

/// The metrics the server compares, in the order they are shown.
nonisolated enum RecoveryMetric: String, CaseIterable, Sendable {
    case restingHeartRate = "resting_heart_rate"
    case hrv = "hrv_sdnn"
    case sleep = "sleep_duration"
    case breathingRate = "respiratory_rate"
    case bloodOxygen = "spo2"
    case wristTemperature = "wrist_temperature"
    case steps
    case activeEnergy = "active_energy_burned"

    /// What the athlete has to share for it to be shown. The server answers
    /// the app with every metric it holds, also from before a switch was
    /// turned off.
    var domain: DataDomains {
        switch self {
        case .steps, .activeEnergy: .activity
        default: .recovery
        }
    }

    var title: String {
        switch self {
        case .restingHeartRate: String(localized: "Resting heart rate")
        case .hrv: String(localized: "HRV", comment: "Heart rate variability, abbreviated: the name of a measurement.")
        case .sleep: String(localized: "Sleep", comment: "The name of a measurement, a noun: how long the athlete slept.")
        case .breathingRate: String(localized: "Breathing rate")
        case .bloodOxygen: String(localized: "Blood oxygen")
        case .wristTemperature: String(localized: "Wrist temperature")
        // Its own key: "steps" elsewhere are the parts of a workout.
        case .steps: String(localized: "metric.steps", defaultValue: "Steps",
                            comment: "The name of a measurement: steps walked in a day, not the steps of a workout.")
        case .activeEnergy: String(localized: "Active energy")
        }
    }

}

@MainActor
extension RecoveryMetric {
    /// The figure as it is shown, without its unit.
    func number(_ value: Double, units: DisplayUnits, locale: Locale = .current) -> String {
        func plain(_ value: Double, _ decimals: Int) -> String {
            value.formatted(.number.precision(.fractionLength(decimals)).grouping(.never).locale(locale))
        }
        switch self {
        case .restingHeartRate, .hrv, .steps, .activeEnergy: return plain(value, 0)
        case .breathingRate: return plain(value, 1)
        case .wristTemperature: return plain(units.temperature(celsius: value), 1)
        case .bloodOxygen:
            return (value / 100).formatted(.percent.precision(.fractionLength(1)).locale(locale))
        // To the nearest minute: DurationText leaves the seconds off.
        case .sleep: return SleepText.length((value / 60).rounded() * 60)
        }
    }

    /// Nil where the figure holds it already.
    func unit(_ units: DisplayUnits) -> String? {
        switch self {
        case .restingHeartRate: UnitLabel.bpm
        case .hrv: "ms"
        case .breathingRate: String(localized: "breaths/min", comment: "Unit after a breathing rate: breaths per minute, abbreviated.")
        case .wristTemperature: units.temperatureUnit
        case .activeEnergy: "kcal"
        case .sleep, .bloodOxygen, .steps: nil
        }
    }

    /// "52 – 54 bpm"
    func range(_ low: Double, _ high: Double, units: DisplayUnits, locale: Locale = .current) -> String {
        let numbers = "\(number(low, units: units, locale: locale)) – \(number(high, units: units, locale: locale))"
        return unit(units).map { "\(numbers) \($0)" } ?? numbers
    }
}

/// Where a metric's usual range and its last week go on a small bar, each
/// from 0 to 1. The usual range always takes the same middle part and the bar
/// is stretched when the last week lies outside that, so the marker never
/// runs off it. No scale is implied beyond the athlete's own days.
nonisolated struct UsualTrack: Equatable, Sendable {
    let low: Double
    let high: Double
    /// Nil without a figure for the last week.
    let recent: Double?

    /// Nil without a usual range to draw.
    init?(_ metric: MetricsUsual.Metric) {
        guard let low = metric.usual.low, let high = metric.usual.high else { return nil }
        self.init(low: low, high: high, recent: metric.recent.mean)
    }

    init?(low: Double, high: Double, recent: Double?) {
        guard high >= low else { return nil }
        let middle = (low + high) / 2
        // A usual without any spread is still drawn, on a bar of some width.
        let spread = max((high - low) / 2, abs(middle) * 0.002, 0.001)
        let away = recent.map { abs($0 - middle) } ?? 0
        let reach = max(spread * 2.5, away * 1.15)
        func place(_ value: Double) -> Double { 0.5 + (value - middle) / (2 * reach) }
        self.low = place(low)
        self.high = place(high)
        self.recent = recent.map(place)
    }
}

// MARK: - Sleep nights

nonisolated struct SleepNights: Decodable, Sendable, Equatable {
    struct Typical: Decodable, Sendable, Equatable {
        /// Nights behind the figures.
        let nights: Int
        /// Clock times ("23:12"); nil while there are too few nights.
        let fellAsleep: String?
        let fellAsleepSpreadMinutes: Int?
        let wokeUp: String?
        let wokeUpSpreadMinutes: Int?

        enum CodingKeys: String, CodingKey {
            case nights
            case fellAsleep = "fell_asleep"
            case fellAsleepSpreadMinutes = "fell_asleep_spread_minutes"
            case wokeUp = "woke_up"
            case wokeUpSpreadMinutes = "woke_up_spread_minutes"
        }
    }

    /// The zone every clock time is in.
    let timezone: String
    /// Whether that zone is the athlete's own setting on the server.
    let timezoneIsAthletes: Bool
    let startDate: String
    let endDate: String
    let typical: Typical
    /// Newest first. A night nobody recorded is absent.
    let nights: [SleepNight]

    enum CodingKeys: String, CodingKey {
        case timezone, typical, nights
        case timezoneIsAthletes = "timezone_is_athletes"
        case startDate = "start_date"
        case endDate = "end_date"
    }
}

nonisolated struct SleepNight: Decodable, Sendable, Equatable, Identifiable {
    /// The day the athlete woke up, "2026-05-14".
    let date: String
    /// Moments with the offset of the zone they are in. Kept as text: the
    /// clock time is read off them as it stands, and a `Date` would turn it
    /// into this phone's zone.
    let fellAsleep: String
    let wokeUp: String
    let asleepSeconds: Double
    let awakeSeconds: Double
    /// Between falling asleep and waking up, but not covered by any reading.
    let unrecordedSeconds: Double
    let awakenings: Int
    /// Naps, and any other sleep of the day.
    let otherSleepSeconds: Double
    /// False for a night still going on or a very short one; those are left
    /// out of the usual times.
    let counted: Bool

    var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date, awakenings, counted
        case fellAsleep = "fell_asleep"
        case wokeUp = "woke_up"
        case asleepSeconds = "asleep_seconds"
        case awakeSeconds = "awake_seconds"
        case unrecordedSeconds = "unrecorded_seconds"
        case otherSleepSeconds = "other_sleep_seconds"
    }
}

/// The nights laid out as bars, evening at the top and morning at the bottom.
///
/// A night is on the scale of its own day: minutes since the midnight before
/// the morning it ended on, so 23:10 the evening before is -50 and 07:00 is
/// 420. The same scale as the dashboard's chart.
nonisolated struct SleepChart: Equatable, Sendable {
    struct Bar: Equatable, Sendable, Identifiable {
        let night: SleepNight
        /// Its place among the days of the window, from 0. A night that was
        /// not recorded leaves its place empty.
        let day: Int
        let start: Int
        let end: Int
        var id: String { night.date }
    }

    /// Oldest first.
    let bars: [Bar]
    let days: Int
    /// The hours the chart runs over, in minutes, and the ones it names.
    let from: Int
    let to: Int
    let ticks: [Int]
    /// The usual times on the same scale.
    let usual: [Int]

    /// Nil when there is no night to draw.
    init?(_ data: SleepNights) {
        guard let first = Self.day(data.startDate), let last = Self.day(data.endDate), last >= first else { return nil }
        // Naps and half-recorded nights would stretch the chart to the
        // afternoon. Last night is always there, also while the server
        // still waits for the rest of it.
        bars = data.nights
            .filter { $0.counted || $0.date == data.endDate }
            .compactMap { night in
                guard let day = Self.day(night.date), (first...last).contains(day),
                      let start = Self.minutes(from: night.date, to: night.fellAsleep),
                      let end = Self.minutes(from: night.date, to: night.wokeUp), end > start
                else { return nil }
                return Bar(night: night, day: day - first, start: start, end: end)
            }
            .sorted { $0.day < $1.day }
        guard let newest = bars.last else { return nil }
        days = last - first + 1

        let hour = 60.0
        let from = Int((Double(bars.map(\.start).min() ?? 0) / hour).rounded(.down)) * 60
        let to = Int((Double(bars.map(\.end).max() ?? 0) / hour).rounded(.up)) * 60
        self.from = from
        self.to = to
        let step = ([2, 3, 4, 6].first { (to - from) / 60 / $0 <= 5 } ?? 12) * 60
        let firstTick = Int((Double(from) / Double(step)).rounded(.up)) * step
        ticks = Array(stride(from: firstTick, through: to, by: step))

        usual = [(data.typical.fellAsleep, newest.start), (data.typical.wokeUp, newest.end)]
            .compactMap { clock, near in clock.flatMap { Self.clock($0, near: near) } }
            .filter { (from...to).contains($0) }
    }

    /// Minutes from the start of `day` to the clock time in an ISO moment.
    static func minutes(from day: String, to moment: String) -> Int? {
        guard moment.count >= 16, let start = Self.day(day), let date = Self.day(String(moment.prefix(10))),
              let clock = clockMinutes(String(moment.dropFirst(11).prefix(5)))
        else { return nil }
        return (date - start) * 24 * 60 + clock
    }

    /// A clock time ("23:12") on that scale, on the side of midnight that is
    /// nearest to `near`, a time already on it.
    static func clock(_ text: String, near: Int) -> Int? {
        guard let minutes = clockMinutes(text) else { return nil }
        return minutes + Int((Double(near - minutes) / 1440).rounded()) * 1440
    }

    static func clockMinutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    /// The number of a "yyyy-MM-dd" day, to count days with.
    private static func day(_ text: String) -> Int? {
        guard let date = try? Date(text, strategy: Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        else { return nil }
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }
}

/// Times and lengths of a night as they are shown.
nonisolated enum SleepText {
    /// "23:12", or "11:12 PM" where the phone writes that. Any number of
    /// minutes around midnight: -50 is 23:10.
    static func clock(minutes: Int, locale: Locale = .current) -> String {
        moment(minutes).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt))
    }

    /// An hour on the axis: "23", or "11 PM".
    static func hour(minutes: Int, locale: Locale = .current) -> String {
        moment(minutes).formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).hour())
    }

    /// "7h 12m", or "22 min" under an hour, where a stopwatch's "22:00"
    /// would read as a time of day.
    static func length(_ seconds: Double) -> String {
        seconds >= 3600 ? DurationText.compact(seconds) : "\(Int((seconds / 60).rounded())) \(UnitLabel.minutes)"
    }

    private static func moment(_ minutes: Int) -> Date {
        Date(timeIntervalSince1970: Double(((minutes % 1440) + 1440) % 1440) * 60)
    }
}

// MARK: - What the server gave

/// One of the two answers.
nonisolated enum TrendsPart<Value: Sendable & Equatable>: Sendable, Equatable {
    case loaded(Value)
    /// The server has no such route: an older one.
    case unavailable
    case failed

    var value: Value? { if case .loaded(let value) = self { value } else { nil } }

    /// The client gives nil for a server without the route.
    static func load(_ fetch: @Sendable () async throws -> Value?) async -> Self {
        do {
            return try await fetch().map(Self.loaded) ?? .unavailable
        } catch {
            return .failed
        }
    }
}

nonisolated struct RecoveryTrends: Sendable, Equatable {
    let usual: TrendsPart<MetricsUsual>
    let sleep: TrendsPart<SleepNights>

    /// A server that has neither route gets no Recovery tab at all.
    var isOffered: Bool { usual != .unavailable || sleep != .unavailable }
    var hasFailure: Bool { usual == .failed || sleep == .failed }

    /// The metrics of one domain that have any reading, in order. None of a
    /// domain that isn't shared.
    func metrics(of domain: DataDomains, sharing shared: DataDomains) -> [(metric: RecoveryMetric, figures: MetricsUsual.Metric)] {
        guard shared.contains(domain), let answer = usual.value else { return [] }
        return RecoveryMetric.allCases.compactMap { metric in
            guard metric.domain == domain, let figures = answer.metrics[metric.rawValue], !figures.isEmpty else { return nil }
            return (metric, figures)
        }
    }
}
