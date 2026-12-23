//
//  DataCoverageModels.swift
//  OpenHealthSync
//
//  What data has been arriving on the server, and until when
//  (GET /api/me/data-coverage): per kind of data the first day, the last day
//  and on how many of the last 30 days there was any.
//
//  Apple Health answers a refused permission as if there were no data, so a
//  permission that was switched off looks like nothing at all: a chart just
//  ends. The days are all anybody knows. Whether a gap is a permission, a
//  watch in a drawer or something never tracked is the athlete's to know, so
//  nothing here calls a kind missing or late.
//

import Foundation

nonisolated struct DataCoverage: Decodable, Sendable, Equatable {
    struct Entry: Decodable, Sendable, Equatable {
        let kind: String
        /// "2026-08-31"; both nil when nothing of this kind ever arrived.
        let firstDay: String?
        let lastDay: String?
        let recentDays: Int
    }

    /// Today where the athlete lives, and how many days back from it, itself
    /// included, `recentDays` counts over.
    let today: String
    let windowDays: Int
    let kinds: [Entry]

    /// One kind that has arrived.
    struct Received: Sendable, Equatable, Identifiable {
        let kind: DataKind
        let firstDay: String
        let lastDay: String
        let recentDays: Int
        var id: DataKind { kind }
    }

    /// The kinds the athlete shares that have arrived, in the server's order.
    /// One this build has no name for is left out.
    func received(sharing shared: DataDomains) -> [Received] {
        entries(sharing: shared).compactMap { kind, entry in
            guard let first = entry.firstDay, let last = entry.lastDay else { return nil }
            return Received(kind: kind, firstDay: first, lastDay: last, recentDays: entry.recentDays)
        }
    }

    /// The kinds the athlete shares of which nothing ever arrived.
    func neverReceived(sharing shared: DataDomains) -> [DataKind] {
        entries(sharing: shared).filter { $0.entry.lastDay == nil }.map(\.kind)
    }

    private func entries(sharing shared: DataDomains) -> [(kind: DataKind, entry: Entry)] {
        kinds.compactMap { entry in
            guard let kind = DataKind(rawValue: entry.kind), shared.contains(kind.domain) else { return nil }
            return (kind, entry)
        }
    }

    /// A day as it stands in the list: "Today", or its date.
    func dayText(_ day: String, locale: Locale = .current) -> String {
        if day == today {
            return String(localized: "data.today", defaultValue: "Today",
                          comment: "In a list of kinds of data: the newest day there is data of is today.")
        }
        return dateText(day, locale: locale)
    }

    /// The date itself, with its year when that is not this one.
    func dateText(_ day: String, locale: Locale = .current) -> String {
        // Read and written in one zone, so the day stays the day it is.
        guard let date = ScheduleDay.date(from: day, in: .gmt) else { return day }
        var style = Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.abbreviated)
        if day.prefix(4) != today.prefix(4) { style = style.year() }
        return date.formatted(style)
    }
}

/// The kinds of data the server reports on, by its names for them.
nonisolated enum DataKind: String, CaseIterable, Sendable {
    case workouts
    case sleep
    case restingHeartRate
    case hrv
    case respiratoryRate
    case bloodOxygen
    case wristTemperature
    case steps
    case activeEnergy
    case restingEnergy
    case weight
    case bodyFat
    case leanMass
    case vo2Max
    case nutrition

    /// The switch it is shared under.
    var domain: DataDomains {
        switch self {
        case .workouts: .training
        case .sleep, .restingHeartRate, .hrv, .respiratoryRate, .bloodOxygen, .wristTemperature: .recovery
        case .steps, .activeEnergy, .restingEnergy: .activity
        case .weight, .bodyFat, .leanMass, .vo2Max: .body
        case .nutrition: .nutrition
        }
    }

    var title: String {
        switch self {
        case .workouts: String(localized: "Workouts")
        case .sleep: String(localized: "Sleep", comment: "The name of a measurement, a noun: how long the athlete slept.")
        case .restingHeartRate: String(localized: "Resting heart rate")
        case .hrv: String(localized: "HRV", comment: "Heart rate variability, abbreviated: the name of a measurement.")
        case .respiratoryRate: String(localized: "Breathing rate")
        case .bloodOxygen: String(localized: "Blood oxygen")
        case .wristTemperature: String(localized: "Wrist temperature")
        // Its own key: "steps" elsewhere are the parts of a workout.
        case .steps: String(localized: "metric.steps", defaultValue: "Steps",
                            comment: "The name of a measurement: steps walked in a day, not the steps of a workout.")
        case .activeEnergy: String(localized: "Active energy")
        case .restingEnergy: String(localized: "Resting energy")
        case .weight: String(localized: "Weight")
        case .bodyFat: String(localized: "Body fat")
        case .leanMass: String(localized: "Lean mass", comment: "The name of a measurement: body weight without the fat.")
        case .vo2Max: String(localized: "VO2 max")
        case .nutrition: String(localized: "Nutrition")
        }
    }
}
