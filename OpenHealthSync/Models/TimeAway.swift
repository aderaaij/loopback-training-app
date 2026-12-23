//
//  TimeAway.swift
//  OpenHealthSync
//
//  Days the athlete says ahead of time they will be away: a holiday, a work
//  trip. Told to the coach in a plan note, which is also where the app reads
//  it back from. What to do with the runs planned on those days is worked out
//  here: which ones they are, the free days one could move to, and a
//  suggestion for each. Planned absence, so no setback is logged.
//

import Foundation

// MARK: - The days away

nonisolated struct TimeAway: Identifiable, Hashable, Sendable {
    let first: SetbackDay
    let last: SetbackDay
    /// Whether they can run where they are.
    let canRun: Bool
    /// What the athlete typed: where, or what is possible there.
    let text: String?
    /// Tells two of the same days apart, and one tried twice from two.
    let token: String

    /// How far ahead the days can be picked. The coach gets the note until it
    /// expires, however long ago it was written (server 0.1.56; before that
    /// only for 60 days).
    static let daysAhead = 365
    private static let prefix = "time-away"

    init(first: SetbackDay, last: SetbackDay, canRun: Bool, text: String?, token: String = String(UUID().uuidString.prefix(8))) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.first = first
        self.last = max(first, last)
        self.canRun = canRun
        self.text = (trimmed?.isEmpty ?? true) ? nil : trimmed
        self.token = token
    }

    /// Nil for a note that is about something else.
    init?(note: PlanNote) {
        let parts = (note.conversationId ?? "").components(separatedBy: ":")
        guard parts.count == 5, parts[0] == Self.prefix,
              ScheduleDay.date(from: parts[1]) != nil, ScheduleDay.date(from: parts[2]) != nil
        else { return nil }
        self.init(
            first: SetbackDay(text: parts[1]), last: SetbackDay(text: parts[2]),
            canRun: parts[3] == "run", text: note.body, token: parts[4]
        )
    }

    /// The days as the app reads them back. The summary beside it is the
    /// coach's to reword; this isn't.
    var id: String {
        [Self.prefix, first.text, last.text, canRun ? "run" : "rest", token].joined(separator: ":")
    }

    /// For the coach, and in English whatever the phone speaks, as the notes
    /// of the onboarding are. The athlete's own words go along as typed.
    var note: PlanNoteCreate {
        let days = first == last ? "on \(first.text)" : "from \(first.text) to \(last.text)"
        let running = canRun ? "Can run there." : "No running there."
        return PlanNoteCreate(
            kind: "life_context",
            summary: "Away \(days) (planned, not ill). \(running)",
            body: text,
            importance: 3,
            conversationId: id,
            // Two weeks on, a quiet week still explains the one after it.
            expiresAt: Calendar.current.date(byAdding: .day, value: 15, to: last.date)
        )
    }

    func overlaps(_ other: TimeAway) -> Bool {
        first <= other.last && other.first <= last
    }

    /// "3 – 10 Jan", or "3 Jan" for a single day.
    var dates: String {
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        guard first < last else { return first.date.formatted(day) }
        // Over New Year an interval names both years, too long for a title.
        guard first.text.prefix(4) == last.text.prefix(4) else {
            return "\(first.date.formatted(day)) – \(last.date.formatted(day))"
        }
        return (first.date..<last.date).formatted(.interval.day().month(.abbreviated))
    }

    var title: String {
        String(localized: "Away \(dates)", comment: "Days the athlete is away from home, on holiday or for work. The placeholder is the dates, as '3 – 10 Jan'. Also the note on a run that was moved or skipped for it, which the coach reads.")
    }
}

// MARK: - A run on those days

nonisolated struct AwaySession: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let date: Date
    let planId: UUID?
    let isDone: Bool

    var info: MissedWorkoutInfo {
        MissedWorkoutInfo(id: id, displayName: name, scheduledDate: date)
    }
}

nonisolated enum AwayChoice: Hashable, Sendable {
    case keep
    /// To the start of this day.
    case move(Date)
    case skip
}

// MARK: - What is planned around those days

nonisolated struct AwayAgenda: Sendable {
    struct Plan: Sendable {
        let id: UUID
        let first: Date?
        let last: Date?
    }

    struct Race: Equatable, Sendable {
        let day: Date
        let name: String?
    }

    /// The planned runs, done ones too: their day is taken. Skipped ones not.
    let sessions: [AwaySession]
    /// Days with a strength session still to do. The app can't move those.
    let strengthDays: Set<Date>
    let plans: [Plan]
    let races: [Race]
    /// Every time away told about: no run moves into another one.
    let trips: [TimeAway]
    let calendar: Calendar

    init(
        sessions: [AwaySession], strengthDays: Set<Date> = [], plans: [Plan] = [], races: [Race] = [],
        trips: [TimeAway] = [], calendar: Calendar = .current
    ) {
        self.sessions = sessions.sorted { $0.date < $1.date }
        self.strengthDays = strengthDays
        self.plans = plans
        self.races = races.sorted { $0.day < $1.day }
        self.trips = trips
        self.calendar = calendar
    }

    /// - Parameters:
    ///   - times: when each run is planned, from the runs themselves: the
    ///     agenda only has the day.
    ///   - done: sessions the phone knows are done, which the server may not
    ///     have heard yet.
    init(entries: [CalendarEntry], times: [UUID: Date], plans: [TrainingPlan], trips: [TimeAway] = [], done: Set<UUID>, calendar: Calendar = .current) {
        func day(_ entry: CalendarEntry) -> Date? { ScheduleDay.date(from: entry.date, in: calendar.timeZone) }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone

        self.init(
            sessions: entries.compactMap { entry in
                guard entry.kind == .run, entry.status != "skipped", let id = entry.queueId,
                      let date = times[id] ?? day(entry).flatMap({ calendar.date(byAdding: .hour, value: 12, to: $0) })
                else { return nil }
                return AwaySession(
                    id: id, name: entry.title, date: date, planId: entry.planId,
                    isDone: entry.completed || entry.status == "completed" || done.contains(id)
                )
            },
            strengthDays: Set(entries.filter { $0.kind == .strength && !$0.completed }.compactMap(day)),
            plans: plans.map { Plan(id: $0.id, first: $0.start(in: calendar), last: $0.end(in: calendar)) },
            races: plans.flatMap(\.races).compactMap { race in
                gregorian.date(from: DateComponents(year: race.year, month: race.month, day: race.day))
                    .map { Race(day: $0, name: race.name) }
            },
            trips: trips,
            calendar: calendar
        )
    }

    // MARK: On the days away

    private func isAway(_ day: Date, _ first: Date, _ last: Date) -> Bool {
        day >= calendar.startOfDay(for: first) && day <= calendar.startOfDay(for: last)
    }

    /// The runs still to decide about. A run on a race day is left out: that
    /// is the race, which has its own line and isn't moved or skipped here.
    func open(from first: Date, to last: Date) -> [AwaySession] {
        sessions.filter { session in
            let day = calendar.startOfDay(for: session.date)
            return !session.isDone && isAway(day, first, last) && !races.contains { $0.day == day }
        }
    }

    func races(from first: Date, to last: Date) -> [Race] {
        races.filter { isAway($0.day, first, last) }
    }

    func hasStrength(from first: Date, to last: Date) -> Bool {
        strengthDays.contains { isAway($0, first, last) }
    }

    // MARK: Moving

    /// The days within a week of the time away that a run can move to: today
    /// or later, with no run on it (nor one of `taken`), not in another time
    /// away, inside its own plan, and with no race on it or on the way there.
    func freeDays(for session: AwaySession, from first: Date, to last: Date, now: Date, taken: Set<Date> = []) -> [Date] {
        let from = calendar.startOfDay(for: session.date)
        let plan = plans.first { $0.id == session.planId }
        let busy = Set(sessions.map { calendar.startOfDay(for: $0.date) }).union(taken)
        let trips = trips.compactMap { trip -> (first: Date, last: Date)? in
            guard let first = ScheduleDay.date(from: trip.first.text, in: calendar.timeZone),
                  let last = ScheduleDay.date(from: trip.last.text, in: calendar.timeZone)
            else { return nil }
            return (first, last)
        }
        guard var day = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: first)),
              let end = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: last))
        else { return [] }

        var days: [Date] = []
        while day <= end {
            let fits = day >= calendar.startOfDay(for: now)
                && !isAway(day, first, last)
                && !busy.contains(day)
                && !trips.contains { isAway(day, $0.first, $0.last) }
                && plan?.first.map { day >= $0 } ?? true
                && plan?.last.map { day <= $0 } ?? true
                && !races.contains { $0.day >= min(day, from) && $0.day <= max(day, from) }
            if fits { days.append(day) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            // Where the clocks go forward at midnight a day starts at one
            // o'clock, and the days after it would too.
            day = calendar.startOfDay(for: next)
        }
        return days
    }

    /// A choice for each open run. Where they can run, all stay. Otherwise
    /// one run at most goes to the days just before and one to the days just
    /// after, no further than three days from its own, and the rest is
    /// skipped: the runs of a whole trip crammed around it would be worse
    /// than missing them. Never today, which may be half over, nor the day
    /// before a race.
    func suggestions(from first: Date, to last: Date, canRun: Bool, now: Date) -> [UUID: AwayChoice] {
        let open = open(from: first, to: last)
        guard !canRun else { return Dictionary(uniqueKeysWithValues: open.map { ($0.id, .keep) }) }
        var choices: [UUID: AwayChoice] = Dictionary(uniqueKeysWithValues: open.map { ($0.id, .skip) })

        func distance(_ day: Date, _ session: AwaySession) -> Int {
            abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: session.date), to: day).day ?? .max)
        }
        /// The best day on one side; one with a strength session comes last.
        func best(_ session: AwaySession, before: Bool) -> Date? {
            freeDays(for: session, from: first, to: last, now: now)
                .filter { day in
                    let next = calendar.date(byAdding: .day, value: 1, to: day)
                    return (day < session.date) == before
                        && !calendar.isDate(day, inSameDayAs: now)
                        && distance(day, session) <= 3
                        && !races.contains { $0.day == next }
                }
                .min { (strengthDays.contains($0) ? 1 : 0, distance($0, session)) < (strengthDays.contains($1) ? 1 : 0, distance($1, session)) }
        }

        if open.count == 1, let only = open.first {
            let days = [best(only, before: true), best(only, before: false)].compactMap { $0 }
            if let day = days.min(by: { distance($0, only) < distance($1, only) }) { choices[only.id] = .move(day) }
            return choices
        }
        var movedAhead: UUID?
        for session in open {
            guard let day = best(session, before: true) else { continue }
            choices[session.id] = .move(day)
            movedAhead = session.id
            break
        }
        for session in open.reversed() where session.id != movedAhead {
            guard let day = best(session, before: false) else { continue }
            choices[session.id] = .move(day)
            break
        }
        return choices
    }

    // MARK: Read again

    /// What is left of the choices once the plans have been read again.
    struct Review: Equatable, Sendable {
        var choices: [UUID: AwayChoice]
        /// Runs a try before this one did change, though its answer was lost.
        /// They are no longer planned on these days, and are still to be
        /// sent, which changes nothing on the server.
        var landed: [AwaySession] = []
        /// Runs that are elsewhere now, new here, or whose day was taken.
        var changed: Set<UUID> = []
    }

    /// Holds `choices`, made for `shown`, against this newer agenda. One that
    /// still holds stays. The others get what `suggested` says.
    func review(
        _ choices: [UUID: AwayChoice], for shown: [AwaySession], tried: Set<UUID>, suggested: [UUID: AwayChoice],
        from first: Date, to last: Date, now: Date
    ) -> Review {
        func day(_ session: AwaySession) -> Date { calendar.startOfDay(for: session.date) }
        let open = open(from: first, to: last)
        var review = Review(choices: [:])

        for session in shown {
            guard !open.contains(where: { $0.id == session.id && day($0) == day(session) }) else { continue }
            let there = sessions.first { $0.id == session.id }
            let choice = choices[session.id] ?? .keep
            let landed = switch choice {
            case .keep: false
            case .skip: there == nil
            case .move(let to): there.map { day($0) == to } ?? false
            }
            if landed, tried.contains(session.id) {
                review.landed.append(session)
                review.choices[session.id] = choice
            } else {
                review.changed.insert(session.id)
            }
        }

        var taken: Set<Date> = []
        for session in open {
            guard shown.contains(where: { $0.id == session.id && day($0) == day(session) }) else {
                review.changed.insert(session.id)
                continue
            }
            let choice = choices[session.id] ?? .keep
            if case .move(let to) = choice {
                guard freeDays(for: session, from: first, to: last, now: now, taken: taken).contains(to) else {
                    review.changed.insert(session.id)
                    continue
                }
                taken.insert(to)
            }
            review.choices[session.id] = choice
        }
        for session in open where review.choices[session.id] == nil {
            let choice = suggested[session.id] ?? .keep
            if case .move(let to) = choice, !taken.insert(to).inserted {
                review.choices[session.id] = .skip
            } else {
                review.choices[session.id] = choice
            }
        }
        return review
    }
}
