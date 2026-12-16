//
//  NextRunSnapshot.swift
//  OpenHealthSync
//
//  What the Next Run widget knows: the next few planned runs, as the app
//  last saw them on the watch's schedule. A widget is drawn by a process of
//  its own, which can't read that schedule or sign in to the server, so the
//  app leaves this copy where both can reach it (`NextRunStore`) and the
//  widget only reads it.
//
//  The watch app and its complication show the same snapshot, handed over
//  by the phone (`WatchPayload`).
//
//  This file is compiled into the app, the widget extension, the watch app
//  and the watch app's widget extension.
//

import Foundation

// MARK: - Snapshot

nonisolated struct NextRunSnapshot: Codable, Equatable, Sendable {
    /// One planned run.
    struct Run: Codable, Equatable, Sendable, Identifiable {
        /// The session's id: the one the watch, the server's queue and the
        /// plan know it by.
        let id: UUID
        let title: String
        /// The day it is planned for, as the watch holds it: a day on the
        /// calendar and not a moment, so it is still that day after the
        /// phone has changed time zone.
        let year: Int
        let month: Int
        let day: Int
        /// The time of day, for a session planned at one.
        let hour: Int?
        let minute: Int?
        /// "18 km" or "45 min", written the way the app writes it. Nil for a
        /// session that mixes distances and times, whose total isn't known.
        let length: String?
        /// The same length as a figure and its unit, for where the two are
        /// drawn apart. Nil as well in a snapshot from a build that didn't
        /// write it yet.
        var figure: Figure?
        /// The name of the pair of shoes planned for it.
        var shoe: String?
    }

    /// A length in two parts: "18" and "km", "45" and "min", "1:15" and
    /// "hr". The circle on a watch face draws the figure large and the unit
    /// small beside it.
    struct Figure: Codable, Equatable, Sendable {
        let value: String
        let unit: String
    }

    /// How many runs the app writes. The widget shows three at most; the
    /// rest are for the days it goes without the app being opened.
    static let limit = 7

    /// Soonest first.
    var runs: [Run]
}

nonisolated extension NextRunSnapshot.Run {
    init(
        id: UUID, title: String, date: DateComponents,
        length: String? = nil, figure: NextRunSnapshot.Figure? = nil, shoe: String? = nil
    ) {
        // Midnight is how "no time" arrives from the server.
        let hasTime = (date.hour ?? 0) != 0 || (date.minute ?? 0) != 0
        self.init(
            id: id, title: title,
            year: date.year ?? 1, month: date.month ?? 1, day: date.day ?? 1,
            hour: hasTime ? (date.hour ?? 0) : nil,
            minute: hasTime ? (date.minute ?? 0) : nil,
            length: length, figure: figure, shoe: shoe
        )
    }

    /// Midnight at the start of the run's day.
    func startOfDay(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// The moment it is planned at; nil for a run without a time of day.
    func time(in calendar: Calendar) -> Date? {
        guard let hour, let minute else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }
}

// MARK: - What the widget shows

/// What the widget shows at one moment.
nonisolated enum NextRunContent: Equatable, Sendable {
    /// The next run, and the ones after it.
    case run(NextRunSnapshot.Run, then: [NextRunSnapshot.Run])
    /// The app looked, and nothing was planned.
    case nothingPlanned
    /// The app hasn't written anything (not signed in, or not opened since
    /// the widget arrived), or every run it knew of is behind us. Either
    /// way, what comes next isn't known until it has looked again.
    case unknown

    /// - Parameter snapshot: nil when there is none to read.
    init(_ snapshot: NextRunSnapshot?, at now: Date, calendar: Calendar) {
        guard let snapshot else {
            self = .unknown
            return
        }
        guard !snapshot.runs.isEmpty else {
            self = .nothingPlanned
            return
        }
        // A run stays the next one for the whole of its day: the app drops
        // it when it has been done, and until then it is still to do.
        let today = calendar.startOfDay(for: now)
        let due = snapshot.runs.filter { run in
            guard let day = run.startOfDay(in: calendar) else { return false }
            return day >= today
        }
        guard let next = due.first else {
            self = .unknown
            return
        }
        self = .run(next, then: Array(due.dropFirst()))
    }

    /// The moments at which the widget has to be drawn again: now, and every
    /// midnight up to the one after the last run's day. At each of them
    /// "Tomorrow" turns into "Today", or a day that has gone by makes way
    /// for the run after it.
    static func turningPoints(
        for snapshot: NextRunSnapshot?, from now: Date, calendar: Calendar
    ) -> [Date] {
        var moments = [now]
        let today = calendar.startOfDay(for: now)
        guard let last = snapshot?.runs.compactMap({ $0.startOfDay(in: calendar) }).max(),
              last >= today else { return moments }

        var midnight = today
        // Guarded by a count as well: a run years away must not make years
        // of entries. The app writes again long before these run out.
        while midnight <= last, moments.count <= NextRunSnapshot.limit * 4 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: midnight) else { break }
            moments.append(next)
            midnight = next
        }
        return moments
    }

    /// How much this is worth a place at the top of a Smart Stack, which
    /// brings a widget up when what it shows matters most: on the day of a
    /// run above all, less while one is ahead, and not at all with no run
    /// to show.
    func relevance(at now: Date, calendar: Calendar) -> Float {
        guard case .run(let next, _) = self, let day = next.startOfDay(in: calendar) else { return 0 }
        return day == calendar.startOfDay(for: now) ? 1 : 0.25
    }

    /// One of the seven days from today on.
    enum DayAhead: Equatable, Sendable {
        /// The day of the next run.
        case nextRun
        /// A day with a run after that one.
        case run
        /// A day with nothing planned.
        case rest
    }

    /// The week ahead, today first: the ring around the circle on a watch
    /// face, and the row under the three lines there, light up the days
    /// with a run. The nearer the next one, the nearer it is to the start.
    func weekAhead(at now: Date, calendar: Calendar) -> [DayAhead] {
        guard case .run(let next, let then) = self else {
            return Array(repeating: .rest, count: 7)
        }
        let today = calendar.startOfDay(for: now)
        let nextDay = next.startOfDay(in: calendar)
        let laterDays = Set(then.compactMap { $0.startOfDay(in: calendar) })
        return (0..<7).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return .rest }
            if day == nextDay { return .nextRun }
            return laterDays.contains(day) ? .run : .rest
        }
    }
}

// MARK: - Wording

/// The day and time of a run as the widget writes them.
nonisolated enum NextRunWording {
    /// "Today", "Tomorrow", "Sunday" within a week, where the weekday alone
    /// says which day, and "Sun 13 Dec" further off.
    static func day(
        of run: NextRunSnapshot.Run, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        guard let date = run.startOfDay(in: calendar) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        switch days {
        case 0:
            return DayWording.standalone(DayWording.today)
        case 1:
            return DayWording.standalone(DayWording.tomorrow)
        case 2..<7:
            return date.formatted(style(calendar, locale).weekday(.wide))
        default:
            return date.formatted(style(calendar, locale).weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    /// "Today", "Tomorrow", "Sun" or "13 Dec": the day where room is short,
    /// beside the runs that come after the next one and in the line above
    /// the Lock Screen's clock.
    static func shortDay(
        of run: NextRunSnapshot.Run, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        guard let date = run.startOfDay(in: calendar) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        switch days {
        case 0:
            return DayWording.standalone(DayWording.today)
        case 1:
            return DayWording.standalone(DayWording.tomorrow)
        case 2..<7:
            return date.formatted(style(calendar, locale).weekday(.abbreviated))
        default:
            return date.formatted(style(calendar, locale).day().month(.abbreviated))
        }
    }

    /// "Tue", "Wed", "Sun" or "13 Dec": the day where there is room for a
    /// few letters only, in the circle on a watch face. Within a week the
    /// weekday says which day it is, today and tomorrow too.
    static func shortestDay(
        of run: NextRunSnapshot.Run, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        guard let date = run.startOfDay(in: calendar) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        switch days {
        case 0..<7:
            return date.formatted(style(calendar, locale).weekday(.abbreviated))
        default:
            return date.formatted(style(calendar, locale).day().month(.abbreviated))
        }
    }

    /// "Sun · 18 km": the day in its short form and how long the run is, or
    /// the day alone. Beside the runs that come after the next one, and
    /// along the corner of a watch face.
    static func summary(
        of run: NextRunSnapshot.Run, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        let day = shortDay(of: run, now: now, calendar: calendar, locale: locale)
        return [day, run.length].compactMap { $0 }.joined(separator: " · ")
    }

    /// "07:30", or "7:30 AM" where the region writes it so. Nil for a run
    /// without a time of day.
    static func time(of run: NextRunSnapshot.Run, calendar: Calendar, locale: Locale) -> String? {
        run.time(in: calendar)?.formatted(style(calendar, locale).hour().minute())
    }

    /// "Tomorrow · 07:30", or the day alone.
    static func when(
        of run: NextRunSnapshot.Run, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        let day = day(of: run, now: now, calendar: calendar, locale: locale)
        guard let time = time(of: run, calendar: calendar, locale: locale) else { return day }
        return "\(day) · \(time)"
    }

    private static func style(_ calendar: Calendar, _ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}

/// "today" and "tomorrow" as the catalog has them, once, for the widget and
/// for the answers Siri gives (`IntentPhrasing`).
nonisolated enum DayWording {
    static var today: String {
        String(
            localized: "today",
            comment: "Inside a sentence, lowercase, as in 'Your next run is Tempo, today.' and 'from Sunday to today'."
        )
    }

    static var tomorrow: String {
        String(
            localized: "tomorrow",
            comment: "Inside a sentence, lowercase, as in 'Your next run is Tempo, tomorrow.' and 'from Sunday to tomorrow'."
        )
    }

    /// The phrase with a capital first letter, for where it stands on its
    /// own: "Today" above a run's name.
    static func standalone(_ phrase: String) -> String {
        phrase.prefix(1).localizedUppercase + phrase.dropFirst()
    }
}
