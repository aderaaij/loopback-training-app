//
//  LocalizedFormat.swift
//  OpenHealthSync
//
//  Numbers, durations and unit names the way the reader's language and
//  region write them. Display only: nothing here is for the wire, and
//  nothing here is read back (typed numbers take a comma or a point,
//  see `FuelFormat.parse`).
//
//  Use these in place of `String(format: "%.1f", …)` and of "h"/"m" letters
//  typed into a string: a Dutch phone writes 8,42 km and 1 u 23 min.
//

import Foundation

// MARK: - Numbers

nonisolated extension Double {
    /// "8.42" in English, "8,42" in Dutch: exactly `decimals` decimals. No
    /// thousands separator, so a figure keeps its width in a tile.
    func formatted(decimals: Int) -> String {
        formatted(.number.precision(.fractionLength(decimals)).grouping(.never))
    }

    /// At most `decimals` decimals and no trailing zeros: "30", "7.5".
    func formatted(upTo decimals: Int) -> String {
        formatted(
            .number
                .precision(.fractionLength(0...decimals))
                .rounded(rule: .toNearestOrAwayFromZero)
                .grouping(.never)
        )
    }
}

// MARK: - Days

/// The day of something that has been, as a row in a list writes it.
nonisolated enum DayText {
    /// "Wed 23 Dec", and "23 Dec 2025" for a day in another year: far back,
    /// the year says more than the weekday.
    static func inList(
        _ date: Date, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent
    ) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated)
        return date.formatted(
            calendar.isDate(date, equalTo: now, toGranularity: .year) ? style.weekday(.abbreviated) : style.year()
        )
    }
}

// MARK: - Durations

/// A length of time as the app writes it: a stopwatch face under an hour,
/// letters from an hour up.
nonisolated enum DurationText {
    /// "44:10", or "1h 23m" from an hour up.
    static func compact(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        guard minutes >= 60 else { return clock(seconds) }
        return String(
            localized: "\(minutes / 60)h \(minutes % 60)m",
            comment: "A duration of an hour or more, kept short: hours then minutes, as in 1h 23m."
        )
    }

    /// "44:10", or "1h 23m 45s" from an hour up.
    static func exact(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        guard minutes >= 60 else { return clock(seconds) }
        return String(
            localized: "\(minutes / 60)h \(minutes % 60)m \(Int(seconds) % 60)s",
            comment: "A duration of an hour or more with its seconds: hours, minutes, seconds, as in 1h 23m 45s."
        )
    }

    /// "12h": a total rounded to whole hours.
    static func wholeHours(_ seconds: TimeInterval) -> String {
        String(
            localized: "\(Int((seconds / 3600).rounded()))h",
            comment: "A total time in whole hours, kept short, as in 12h."
        )
    }

    /// "44:10": minutes and seconds, the same in every language.
    static func clock(_ seconds: TimeInterval) -> String {
        "\(Int(seconds) / 60):\(String(format: "%02d", Int(seconds) % 60))"
    }

    /// "44:10", or "1:23:45" from an hour up: a finish time as a race clock
    /// shows it, the same in every language.
    static func stopwatch(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds)
        guard whole >= 3600 else { return clock(seconds) }
        return "\(whole / 3600):\(String(format: "%02d", whole / 60 % 60)):\(String(format: "%02d", whole % 60))"
    }
}

// MARK: - Unit names

/// Unit abbreviations that differ between languages. The metric ones (km, g,
/// ml, kcal) are the same everywhere and are typed where they are used.
nonisolated enum UnitLabel {
    static var bpm: String {
        String(localized: "bpm", comment: "Unit after a heart rate: beats per minute.")
    }

    static var hours: String {
        String(localized: "h", comment: "Unit beside a field or figure: hours, abbreviated.")
    }

    static var minutes: String {
        String(localized: "min", comment: "Unit beside a field or figure: minutes, abbreviated.")
    }

    static var seconds: String {
        String(localized: "s", comment: "Unit beside a field or figure: seconds, abbreviated.")
    }
}
