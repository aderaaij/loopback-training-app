//
//  ScheduleCalendarModels.swift
//  OpenHealthSync
//
//  Models for the unified schedule calendar (runs + strength sessions) and
//  per-plan cadence. Unlike the plan reads (snake_case), the scheduling
//  endpoints are camelCase, so these decode with default keys.
//
//  Strength sessions are display-only plan markers referencing a Hevy
//  routine — they must never be enqueued to WorkoutKit / the watch.
//

import Foundation

// MARK: - Schedule Kind

nonisolated enum ScheduleKind: String, Codable, Sendable {
    case run
    case strength
}

// MARK: - Calendar Entry (GET /api/schedule/calendar)

nonisolated struct CalendarEntry: Codable, Sendable, Identifiable {
    /// Local calendar day as "yyyy-MM-dd".
    let date: String
    let kind: ScheduleKind
    let title: String
    let activityType: String?
    /// Runs only: pending / fetched / synced / completed / skipped.
    let status: String?
    let planId: UUID?
    /// The name of the plan the entry belongs to. Nil for a run that is in
    /// no plan.
    let planName: String?
    /// Strength only — the Hevy routine id.
    let routineId: String?
    /// Runs only: the queued workout behind the entry, which is also the id
    /// of its session on the watch. Nil from a server that predates the
    /// field.
    let queueId: UUID?
    /// Runs only: the pair of shoes planned for the run, if one is. Nil
    /// from a server that predates planned shoes (0.1.45).
    let plannedShoeId: UUID?
    let completed: Bool
    /// True on both entries when a run and a strength session share a date.
    let conflict: Bool
    /// Runs only: the athlete may leave it out (`OptionalSession`). Nil from
    /// a server that predates optional sessions (0.1.65).
    var optional: Bool? = nil

    var id: String { "\(date)-\(kind.rawValue)-\(title)" }

    /// The entry's day at local midnight.
    var day: Date? { ScheduleDay.date(from: date) }

    var isSkippedRun: Bool { kind == .run && status == "skipped" }

    var isOptionalRun: Bool { kind == .run && optional == true }
}

extension Sequence where Element == CalendarEntry {
    /// The planned runs from `today` on that are still to do and that the
    /// phone's schedule doesn't have. With the app not allowed to schedule
    /// workouts that is every one of them, and without them a day with a run
    /// reads as a rest day. `done` are the sessions a recorded run counts for:
    /// after a run those are read again sooner than the agenda is.
    func runsOffWatch(
        scheduled: Set<UUID>, done: Set<UUID> = [], today: Date = Date(), calendar: Calendar = .current
    ) -> [CalendarEntry] {
        let startOfToday = calendar.startOfDay(for: today)
        return filter { entry in
            guard entry.kind == .run, !entry.completed, entry.status != "skipped",
                  let day = entry.day, day >= startOfToday else { return false }
            return entry.queueId.map { !scheduled.contains($0) && !done.contains($0) } ?? true
        }
        .sorted { $0.date < $1.date }
    }

    /// The name of the plan a run on the watch belongs to, found by the
    /// run's id. Nil for a run in no plan, and for one the calendar doesn't
    /// hold.
    ///
    /// - Parameter currentPlanId: a plan to leave unnamed. The Training tab
    ///   passes the plan whose card heads it, which every run of that plan
    ///   would otherwise repeat; what is left is the runs of another plan,
    ///   such as the next block, queued before this one is over.
    nonisolated func planName(forRun id: UUID, unless currentPlanId: UUID? = nil) -> String? {
        guard let entry = first(where: { $0.kind == .run && $0.queueId == id }),
              let name = entry.planName, !name.isEmpty else { return nil }
        if let currentPlanId, entry.planId == currentPlanId { return nil }
        return name
    }
}

nonisolated struct CalendarResponse: Decodable, Sendable {
    let from: String
    let to: String
    let entries: [CalendarEntry]

    private enum CodingKeys: String, CodingKey { case from, to, entries }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        from = try container.decode(String.self, forKey: .from)
        to = try container.decode(String.self, forKey: .to)
        // One malformed entry (e.g. a future entry kind) shouldn't blank the feed.
        let wrapped = try container.decode([FailableDecodable<CalendarEntry>].self, forKey: .entries)
        entries = wrapped.compactMap(\.value)
    }
}

// MARK: - Plan Cadence (plan.metadata.schedule / GET /api/plans/{id}/schedule)

nonisolated struct RoutineRef: Codable, Sendable {
    let title: String
    let routineId: String?
}

/// A strength session on its own date, outside the weekly cadence.
nonisolated struct DatedSession: Codable, Sendable {
    /// Local calendar day as "yyyy-MM-dd".
    let date: String
    let title: String
    let routineId: String?

    var day: Date? { ScheduleDay.date(from: date) }
}

nonisolated struct PlanSchedule: Codable, Sendable {
    let startDate: String
    let weeks: Int
    /// Weekday key ("mon".."sun") → Hevy routine reference. Empty for a plan
    /// made of sessions on individual dates only.
    let days: [String: RoutineRef]
    /// Sessions on their own dates (server 0.1.26 and later).
    let sessions: [DatedSession]?
    /// Optional default time of day, e.g. "07:00".
    let time: String?
    let timezone: String?

    static let weekdayOrder = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    /// A weekday key as the reader's language abbreviates the day: "Tue",
    /// "di". Nil for a key that isn't one of "mon".."sun".
    static func weekdaySymbol(for key: String, calendar: Calendar = .current) -> String? {
        guard let index = weekdayOrder.firstIndex(of: key.lowercased()) else { return nil }
        // The calendar's list starts on Sunday, the keys on Monday.
        let symbols = calendar.shortStandaloneWeekdaySymbols
        guard symbols.count == weekdayOrder.count else { return nil }
        return symbols[(index + 1) % symbols.count]
    }

    /// Cadence entries in mon..sun order (unknown keys sort last).
    var orderedDays: [(weekday: String, routine: RoutineRef)] {
        days
            .map { (weekday: $0.key, routine: $0.value) }
            .sorted {
                (Self.weekdayOrder.firstIndex(of: $0.weekday) ?? .max)
                    < (Self.weekdayOrder.firstIndex(of: $1.weekday) ?? .max)
            }
    }

    /// Compact cadence summary like "Tue Legs · Thu Upper Push". A plan
    /// without a weekly cadence names its next dated sessions instead, like
    /// "Thu 26 Nov Legs · Sat 28 Nov Upper Push". Empty when it has neither.
    var summary: String { summary(on: Date()) }

    /// The summary as it reads on `now`, in a calendar that carries the
    /// reader's language and time zone.
    func summary(on now: Date, calendar: Calendar = .current) -> String {
        guard days.isEmpty else {
            return orderedDays
                .map { "\(Self.weekdaySymbol(for: $0.weekday, calendar: calendar) ?? $0.weekday.capitalized) \($0.routine.title)" }
                .joined(separator: " · ")
        }
        var dayStyle = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        dayStyle.calendar = calendar
        dayStyle.timeZone = calendar.timeZone
        if let locale = calendar.locale { dayStyle.locale = locale }
        let today = calendar.startOfDay(for: now)
        return (sessions ?? [])
            .compactMap { session in
                ScheduleDay.date(from: session.date, in: calendar.timeZone).map { (day: $0, title: session.title) }
            }
            .filter { $0.day >= today }
            .sorted { $0.day < $1.day }
            .prefix(2)
            .map { "\($0.day.formatted(dayStyle)) \($0.title)" }
            .joined(separator: " · ")
    }
}

nonisolated struct PlanScheduleResponse: Decodable, Sendable {
    let planId: UUID
    /// Nil when the plan has no cadence.
    let schedule: PlanSchedule?
    /// Fully expanded, sorted by date.
    let sessions: [ScheduleSession]
    let warnings: [String]?
}

nonisolated struct ScheduleSession: Decodable, Sendable, Identifiable {
    let date: String
    let weekday: String
    let title: String
    let routineId: String?
    let conflict: Bool
    let conflictsWith: [String]?

    var id: String { "\(date)-\(title)" }

    var day: Date? { ScheduleDay.date(from: date) }
}

// MARK: - Day-string parsing

nonisolated enum ScheduleDay {
    /// The day at midnight in the phone's time zone.
    static func date(from string: String) -> Date? {
        date(from: string, in: .current)
    }

    /// The day at midnight in `timeZone`. Read as `formatter(timeZone:)`
    /// reads it, without making one: views ask for days on every redraw, and
    /// making a formatter takes hundreds of times as long as reading the day.
    /// On a day that has 00:00 twice, as in the Azores when the clocks go
    /// back, it is the first of the two, which is where the day starts.
    static func date(from string: String, in timeZone: TimeZone) -> Date? {
        // The style stops reading after the day and lets anything follow it.
        guard string.utf8.count <= 10 else { return nil }
        return try? Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().parse(string)
    }

    /// A formatter for a day as the server writes and reads it, "yyyy-MM-dd".
    /// The fixed locale keeps it on the Gregorian calendar and on Latin
    /// digits: a phone set to the Buddhist calendar (the default in
    /// Thailand) would otherwise write this year as 2569 and read the
    /// server's 2026 as a year five centuries ago.
    /// The calendar is set as well. It is what reads a day whose midnight
    /// does not exist (the Azores, Beirut or Cairo on the day their clocks go
    /// forward at 00:00) as that day's first moment; without it such a day
    /// comes back nil and its entries drop out of the calendar.
    /// Days are in the phone's time zone unless one is given.
    static func formatter(timeZone: TimeZone? = nil) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        var calendar = Calendar(identifier: .gregorian)
        if let timeZone { calendar.timeZone = timeZone }
        f.calendar = calendar
        if let timeZone { f.timeZone = timeZone }
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
}
