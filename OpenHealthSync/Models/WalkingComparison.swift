//
//  WalkingComparison.swift
//  OpenHealthSync
//
//  How even the athlete's walking is during an injury, and how fast, next to
//  the weeks before it began. The iPhone measures both by itself when it is
//  carried near the waist. The figures are read from Health for one card
//  (`Views/WalkingCard.swift`) and go nowhere: they are not synced, and not
//  among the Health types of `DataDomains.healthKitReadTypes`.
//
//  It describes and does not judge, like `RecoveryTrendsModels.swift`. Nothing
//  here says that an injury has healed or that running is fine again: an even
//  walk doesn't show that. Keep it that way in the views too.
//

import Foundation

// MARK: - Which injury

/// What the athlete answered for one injury.
nonisolated enum WalkingChoice: String, Sendable {
    case shown
    /// Not for this injury. The app can't tell a shoulder from an ankle: where
    /// it hurts is a text in the athlete's own words and language.
    case hidden
}

nonisolated enum WalkingCardRule {
    /// How long the card stays once the injury is over: the first two weeks
    /// back are when the comparison is still about that injury.
    static let daysAfter = 14

    /// Whether the card can be about this setback at all.
    static func fits(_ setback: Setback, today: Date, calendar: Calendar) -> Bool {
        guard setback.kind == .injury, setback.start.date <= today else { return false }
        guard let end = setback.end else { return true }
        guard let last = calendar.date(byAdding: .day, value: daysAfter, to: end.date) else { return false }
        return calendar.startOfDay(for: today) <= last
    }

    /// The injury the card is about, one at a time: how the athlete walks is
    /// one thing, however many injuries there are. One that is still going on
    /// goes before one that is over, one the athlete chose the card for before
    /// one still to be answered, and then the latest. After an injury the card
    /// is not offered any more, only kept.
    static func injury(
        in setbacks: [Setback], choices: [UUID: WalkingChoice], today: Date, calendar: Calendar
    ) -> Setback? {
        func rank(_ setback: Setback) -> (Int, Int, String) {
            (setback.isActive ? 1 : 0, choices[setback.id] == .shown ? 1 : 0, setback.start.text)
        }
        return setbacks
            .filter { setback in
                fits(setback, today: today, calendar: calendar)
                    && choices[setback.id] != .hidden
                    && (setback.isActive || choices[setback.id] == .shown)
            }
            .max { rank($0) < rank($1) }
    }
}

// MARK: - Which days

/// The days that are compared, each by its start.
nonisolated struct WalkingDays: Equatable, Sendable {
    /// The last week, today included. Fewer days while the injury is younger.
    let recent: [Date]
    /// The first week of the injury, once it is no part of the last one.
    let firstWeek: [Date]
    /// The four weeks the usual comes from, oldest first.
    let usual: [Date]

    static let week = 7
    static let usualLength = 28
    /// The week right before the first day is left out: an injury is often
    /// felt, and walked on, before it is logged.
    static let leftOutBefore = 7
    /// How far back to go for four weeks without a setback.
    static let furthestBack = 91

    /// `others` are the athlete's other illnesses and injuries, first and last
    /// day; no last day while one goes on. Their days are nobody's usual.
    init(
        start: Date, others: [(start: Date, end: Date?)], today: Date, calendar: Calendar
    ) {
        func day(_ offset: Int, from date: Date) -> Date {
            calendar.date(byAdding: .day, value: offset, to: date).map(calendar.startOfDay) ?? date
        }
        let today = calendar.startOfDay(for: today)
        let start = min(calendar.startOfDay(for: start), today)

        let recent = (0..<Self.week).reversed().map { day(-$0, from: today) }.filter { $0 >= start }
        let first = (0..<Self.week).map { day($0, from: start) }
        self.recent = recent
        firstWeek = recent.allSatisfy { !first.contains($0) } ? first : []

        let taken = others.map { (calendar.startOfDay(for: $0.start), $0.end.map(calendar.startOfDay) ?? .distantFuture) }
        var usual: [Date] = []
        for back in (Self.leftOutBefore + 1)...Self.furthestBack where usual.count < Self.usualLength {
            let date = day(-back, from: start)
            if !taken.contains(where: { $0.0 <= date && date <= $0.1 }) { usual.append(date) }
        }
        self.usual = usual.reversed()
    }

    /// From where on Health has to be read.
    var first: Date { usual.first ?? firstWeek.first ?? recent[0] }
}

// MARK: - The comparison

nonisolated struct WalkingComparison: Equatable, Sendable {
    struct Measure: Equatable, Sendable {
        /// In the shape the bar of the Recovery part of Trends draws.
        let figures: MetricsUsual.Metric
        /// Nil too when too few of those days have a reading.
        let firstWeek: Double?

        var hasRecent: Bool { figures.recent.mean != nil }
        var hasUsual: Bool { figures.usual.low != nil }
    }

    /// A share of 1, as Health keeps it.
    let asymmetry: Measure
    /// In metres per second.
    let speed: Measure
    let days: WalkingDays

    /// Days with a reading it takes for a figure of a week, and for a usual:
    /// the same as the server asks of the other recovery metrics.
    static let fewestRecent = 3
    static let fewestUsual = 7

    /// One figure per day, by the start of the day. A day without a reading
    /// is absent.
    init(asymmetry: [Date: Double], speed: [Date: Double], days: WalkingDays) {
        self.asymmetry = Self.measure(asymmetry, days)
        self.speed = Self.measure(speed, days)
        self.days = days
    }

    /// Neither has enough readings for a figure of the last week.
    var hasNoFigures: Bool { !asymmetry.hasRecent && !speed.hasRecent }
    /// Nothing at all was read: not measured, or not shared. Health doesn't
    /// say which.
    var isEmpty: Bool { asymmetry.figures.isEmpty && speed.figures.isEmpty }
    /// Of the last days, those with a reading of either.
    var recentReadings: Int { max(asymmetry.figures.recent.readings, speed.figures.recent.readings) }

    private static func measure(_ values: [Date: Double], _ days: WalkingDays) -> Measure {
        let recent = days.recent.compactMap { values[$0] }
        let usual = days.usual.compactMap { values[$0] }
        let range = usual.count >= fewestUsual ? middle(of: usual) : nil
        return Measure(
            figures: MetricsUsual.Metric(
                recent: .init(mean: mean(recent), readings: recent.count),
                usual: .init(low: range?.low, high: range?.high, readings: usual.count)
            ),
            firstWeek: mean(days.firstWeek.compactMap { values[$0] })
        )
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.count >= fewestRecent ? values.reduce(0, +) / Double(values.count) : nil
    }

    /// Where about two in three of the days lay. For most metrics that is the
    /// server's median minus and plus the standard deviation. Asymmetry sits
    /// close to zero with a day far above it now and then, which would pull
    /// such a range below zero and make it too wide.
    static func middle(of values: [Double]) -> (low: Double, high: Double) {
        let sorted = values.sorted()
        func at(_ share: Double) -> Double {
            let place = share * Double(sorted.count - 1)
            let below = Int(place.rounded(.down))
            let above = min(below + 1, sorted.count - 1)
            return sorted[below] + (sorted[above] - sorted[below]) * (place - Double(below))
        }
        return (at(1.0 / 6), at(5.0 / 6))
    }
}

// MARK: - As it is shown

nonisolated enum WalkingMeasure: CaseIterable, Sendable {
    case asymmetry
    case speed

    /// As Apple's Health app names them.
    var title: String {
        switch self {
        case .asymmetry:
            String(localized: "Walking Asymmetry", comment: "The name of a measurement, as Apple's Health app writes it in your language.")
        case .speed:
            String(localized: "Walking Speed", comment: "The name of a measurement, as Apple's Health app writes it in your language.")
        }
    }
}

@MainActor
extension WalkingMeasure {
    func measure(in comparison: WalkingComparison) -> WalkingComparison.Measure {
        switch self {
        case .asymmetry: comparison.asymmetry
        case .speed: comparison.speed
        }
    }

    /// The figure without its unit; a percentage holds its sign.
    func number(_ value: Double, units: DisplayUnits, locale: Locale = .current) -> String {
        switch self {
        case .asymmetry:
            value.formatted(.percent.precision(.fractionLength(1)).locale(locale))
        case .speed:
            units.speedValue(metersPerSecond: value)
                .formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(locale))
        }
    }

    /// Nil where the figure holds it already.
    func unit(_ units: DisplayUnits) -> String? {
        self == .speed ? units.speedUnit : nil
    }

    /// "4.6 km/h"
    func text(_ value: Double, units: DisplayUnits, locale: Locale = .current) -> String {
        [number(value, units: units, locale: locale), unit(units)].compactMap(\.self).joined(separator: " ")
    }

    /// "4.6 – 5.1 km/h"
    func range(_ low: Double, _ high: Double, units: DisplayUnits, locale: Locale = .current) -> String {
        "\(number(low, units: units, locale: locale)) – \(text(high, units: units, locale: locale))"
    }
}
