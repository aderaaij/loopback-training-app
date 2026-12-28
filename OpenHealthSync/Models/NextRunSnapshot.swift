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
//  by the phone (`WatchPayload`). For the watch app it also carries each
//  session itself, so a run can be started from the watch app: it opens in
//  the Workout app, which records it.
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
        /// The session's parts in the order they are run: a warm-up, the
        /// sets of steps, a cooldown. Nil for a session with nothing to
        /// list, and in a snapshot from a build that didn't write them yet.
        var steps: [Block]?
        /// The session itself, as WorkoutKit writes one down
        /// (`WorkoutPlan.dataRepresentation`): what the watch app hands the
        /// Workout app when the run is started from it. The widgets have no
        /// use for it.
        var workout: Data?
        /// The goal time and pace of a race the watch opens as a pacer, in
        /// the athlete's units ("1:55:00 · 5:27 /km"). Such a run has no
        /// steps. Nil for every other run.
        var pacer: String?
    }

    /// One planned strength session. The plan gives it a day and a name, and
    /// no time or length. It is no session of the watch's: there is nothing
    /// to open in the Workout app, and no screen of its own to link to.
    struct Strength: Codable, Equatable, Sendable {
        let title: String
        let year: Int
        let month: Int
        let day: Int
    }

    /// One part of a session: its steps, and how many times they are run
    /// in a row. A warm-up or a cooldown is one step, run once.
    struct Block: Codable, Equatable, Sendable {
        let times: Int
        let steps: [Step]
    }

    /// One step of a session, with its goal and its target in words as the
    /// session's own screen writes them, in the athlete's units. Its name
    /// ("Warmup", "Work") is not here: whoever shows the step has the words
    /// for the four kinds.
    struct Step: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case warmup, work, recovery, cooldown

            /// A kind this build doesn't know is drawn as work, so that a
            /// snapshot from a newer build still reads.
            init(from decoder: Decoder) throws {
                let name = try decoder.singleValueContainer().decode(String.self)
                self = Kind(rawValue: name) ?? .work
            }
        }

        let kind: Kind
        /// "10 min", "400 m", or "Open" for a step that lasts until the
        /// athlete moves on.
        let goal: String
        /// "Pace: 4:05–4:20 /km" or "HR Zone 2". Nil for a step without one.
        var target: String?
    }

    /// A length in two parts: "18" and "km", "45" and "min", "1:15" and
    /// "hr". The circle on a watch face draws the figure large and the unit
    /// small beside it.
    struct Figure: Codable, Equatable, Sendable {
        let value: String
        let unit: String
    }

    /// The race the athlete's plan builds to: the next one ahead, named as the
    /// plan names it. A day on the calendar, as for a run. The Race Countdown
    /// widget draws it.
    struct Race: Codable, Equatable, Sendable {
        let name: String
        let year: Int
        let month: Int
        let day: Int
        /// The finish time it aims for, as the widget shows it ("1:55:00").
        /// Nil when the plan doesn't say, and in a snapshot from a build that
        /// didn't write it.
        var goal: String? = nil
        /// The pace it aims for, in the athlete's units ("5:27 /km"), which
        /// the widget can't read for itself.
        var pace: String? = nil
        /// The weeks of the plan that builds to it, for "Week 6/22".
        var plan: PlanWeeks? = nil
    }

    /// A plan's weeks: the day it starts, and how many weeks it has (nil for
    /// a plan without an end date). Its weeks are seven days from the start,
    /// as the plan's own week numbers are.
    struct PlanWeeks: Codable, Equatable, Sendable {
        let year: Int
        let month: Int
        let day: Int
        let count: Int?
    }

    /// How many races the app writes for Edit Widget to offer.
    static let raceLimit = 12

    /// How many runs the app writes. The widget shows three at most; the
    /// rest are for the days it goes without the app being opened.
    static let limit = 7

    /// Soonest first.
    var runs: [Run]

    /// Nil while no plan names a race still ahead, and in a snapshot from a
    /// build that didn't write one yet.
    var race: Race?

    /// The races on the way to it, soonest first and still ahead: what the
    /// medium Race Countdown widget lists beside the count. Nil when there
    /// are none, and in a snapshot from a build that didn't write them.
    var tuneUps: [Race]?

    /// Every race still ahead, "A" and "B" alike, soonest first: what Edit
    /// Widget offers to count down to. Nil when there are none, and in a
    /// snapshot from a build that didn't write them.
    var races: [Race]?

    /// The strength sessions still to do, soonest first. Apart from the runs,
    /// so a watch app of an older build, which would take one for a run,
    /// doesn't see them. Nil when there are none, and in a snapshot from a
    /// build that didn't write them.
    var strength: [Strength]?

    /// The theme the athlete chose and whether it is light or dark, which the
    /// widgets and the watch can't read for themselves. Nil in a snapshot
    /// from a build that didn't write it: the app's own, dark.
    var look: LBLook?

    /// The same runs without the sessions themselves, which are most of a
    /// snapshot's size: what the watch is handed when the whole of it is
    /// more than one delivery takes. It then shows the runs and their
    /// steps, and can't start one.
    var withoutWorkouts: NextRunSnapshot {
        var slim = self
        for index in slim.runs.indices { slim.runs[index].workout = nil }
        return slim
    }
}

nonisolated extension NextRunSnapshot.Run {
    init(
        id: UUID, title: String, date: DateComponents,
        length: String? = nil, figure: NextRunSnapshot.Figure? = nil, shoe: String? = nil,
        steps: [NextRunSnapshot.Block]? = nil, workout: Data? = nil, pacer: String? = nil
    ) {
        // Midnight is how "no time" arrives from the server.
        let hasTime = (date.hour ?? 0) != 0 || (date.minute ?? 0) != 0
        self.init(
            id: id, title: title,
            year: date.year ?? 1, month: date.month ?? 1, day: date.day ?? 1,
            hour: hasTime ? (date.hour ?? 0) : nil,
            minute: hasTime ? (date.minute ?? 0) : nil,
            length: length, figure: figure, shoe: shoe,
            steps: steps, workout: workout, pacer: pacer
        )
    }

}

// MARK: - Days on the calendar

/// The days in a snapshot are Gregorian, as the server writes them, whatever
/// calendar the phone is set to: in Thailand, where the Buddhist one is
/// standard, 2027 is 2570.
nonisolated extension Calendar {
    /// The Gregorian calendar in this one's time zone.
    var gregorian: Calendar {
        guard identifier != .gregorian else { return self }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// A day and time as this calendar counts them, as the Gregorian one does.
    func gregorian(_ parts: DateComponents) -> DateComponents {
        guard identifier != .gregorian, let date = date(from: parts) else { return parts }
        return gregorian.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }
}

// MARK: - A session on its day

/// What a run and a strength session have in common for whoever writes down
/// when it is: a day on the calendar, a time of day if it has one, and a word
/// or two to go with the day.
nonisolated protocol PlannedOnADay {
    var year: Int { get }
    var month: Int { get }
    var day: Int { get }
    var hour: Int? { get }
    var minute: Int? { get }
    /// What stands beside the day: how long a run is, or that it is strength.
    var detail: String? { get }
}

nonisolated extension PlannedOnADay {
    /// Midnight at the start of its day.
    func startOfDay(in calendar: Calendar) -> Date? {
        calendar.gregorian.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// Whether it is planned for the day `now` falls in.
    func isToday(at now: Date, calendar: Calendar) -> Bool {
        startOfDay(in: calendar) == calendar.startOfDay(for: now)
    }

    /// The moment it is planned at; nil for one without a time of day.
    func time(in calendar: Calendar) -> Date? {
        guard let hour, let minute else { return nil }
        return calendar.gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }
}

nonisolated extension NextRunSnapshot.Run: PlannedOnADay {
    var detail: String? { length }
}

nonisolated extension NextRunSnapshot.Strength: PlannedOnADay {
    var hour: Int? { nil }
    var minute: Int? { nil }
    var detail: String? {
        String(localized: "Strength", comment: "Name of an activity: strength training.")
    }
}

/// A planned session of either kind, as the widget lists them.
nonisolated enum UpcomingSession: Equatable, Sendable, Identifiable {
    case run(NextRunSnapshot.Run)
    case strength(NextRunSnapshot.Strength)

    var id: String {
        switch self {
        case .run(let run): "run-\(run.id.uuidString)"
        case .strength(let session): "strength-\(session.year)-\(session.month)-\(session.day)-\(session.title)"
        }
    }

    var title: String {
        switch self {
        case .run(let run): run.title
        case .strength(let session): session.title
        }
    }

    /// The run it is; nil for a strength session.
    var run: NextRunSnapshot.Run? {
        if case .run(let run) = self { run } else { nil }
    }

    /// The symbol that stands for its kind.
    var symbol: String {
        switch self {
        case .run: "figure.run"
        case .strength: "dumbbell.fill"
        }
    }

    private var planned: any PlannedOnADay {
        switch self {
        case .run(let run): run
        case .strength(let session): session
        }
    }
}

nonisolated extension UpcomingSession: PlannedOnADay {
    var year: Int { planned.year }
    var month: Int { planned.month }
    var day: Int { planned.day }
    var hour: Int? { planned.hour }
    var minute: Int? { planned.minute }
    var detail: String? { planned.detail }
}

nonisolated extension NextRunSnapshot.Race {
    /// Midnight at the start of the race's day.
    func startOfDay(in calendar: Calendar) -> Date? {
        calendar.gregorian.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// How many days from the day `now` falls in to the race's day: 0 on the
    /// day itself, negative after it.
    func daysLeft(at now: Date, calendar: Calendar) -> Int? {
        guard let date = startOfDay(in: calendar) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day
    }

    /// What Edit Widget stores when the athlete picks this race: its day and
    /// its name, which is how `NextRunSnapshot.counting(on:)` finds it again.
    var choiceId: String { "\(year)-\(month)-\(day)-\(name)" }

    /// The same race, whatever else two plans say about it.
    func isSameRace(as other: NextRunSnapshot.Race) -> Bool {
        name == other.name && year == other.year && month == other.month && day == other.day
    }
}

nonisolated extension NextRunSnapshot {
    /// The snapshot as the Race Countdown widget reads it when the athlete
    /// picked the race `id` in Edit Widget: that race is the one counted down
    /// to, and the races on the way to it are those listed before it. Itself
    /// when nothing was picked, or the race picked has gone by or is no
    /// longer in the plans: the widget then goes back to the next main race.
    func counting(on id: String?, at now: Date, calendar: Calendar) -> NextRunSnapshot {
        guard let id, let chosen = races?.first(where: { $0.choiceId == id }),
              let days = chosen.daysLeft(at: now, calendar: calendar), days >= 0,
              let last = chosen.startOfDay(in: calendar) else { return self }
        var focused = self
        focused.race = chosen
        let before = (races ?? []).filter {
            !$0.isSameRace(as: chosen) && ($0.startOfDay(in: calendar) ?? .distantFuture) <= last
        }
        focused.tuneUps = before.isEmpty ? nil : before
        return focused
    }
}

nonisolated extension NextRunSnapshot.PlanWeeks {
    /// The plan's week that `now` falls in, counted from 1. Nil before the
    /// plan starts. Past its last week it stays in its last, as the plan card
    /// does.
    func week(at now: Date, calendar: Calendar) -> Int? {
        guard let start = calendar.gregorian.date(from: DateComponents(year: year, month: month, day: day)),
              let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day,
              days >= 0 else { return nil }
        let week = days / 7 + 1
        return count.map { min(week, max($0, 1)) } ?? week
    }
}

// MARK: - Beside the count

/// What the medium Race Countdown widget can show beside the count about the
/// race itself: the finish time and the pace it aims for, and the week of the
/// plan that builds to it. Each is nil when there is nothing to show.
nonisolated struct RaceGoalCard: Equatable, Sendable {
    let goal: String?
    let pace: String?
    /// "Week 6/22", or "Week 6" for a plan without an end date.
    let week: String?

    init(goal: String?, pace: String?, week: String?) {
        self.goal = goal
        self.pace = pace
        self.week = week
    }

    init(race: NextRunSnapshot.Race, at now: Date, calendar: Calendar) {
        var week: String?
        if let plan = race.plan, let number = plan.week(at: now, calendar: calendar) {
            week = plan.count.map { String(localized: "Week \(number)/\($0)") } ?? String(localized: "Week \(number)")
        }
        self.init(goal: race.goal, pace: race.pace, week: week)
    }

    var isEmpty: Bool { goal == nil && pace == nil && week == nil }
}

/// What the athlete chose, in Edit Widget, for the medium widget to show
/// beside the count.
nonisolated enum RaceCountdownChoice: String, Sendable, CaseIterable {
    /// The races on the way when there are any, the race's goal when not.
    case automatic
    case racesOnTheWay
    case raceGoal
}

/// What the medium widget shows beside the count at one moment.
nonisolated enum RaceCountdownBeside: Equatable, Sendable {
    case racesOnTheWay([RaceCountdownLater])
    case goal(RaceGoalCard)
    /// The half stays empty: nothing of what was chosen is there.
    case nothing

    /// - Parameters:
    ///   - later: the races on the way still ahead (`RaceCountdown.later`).
    ///   - card: the race's goal, nil when there is no race to count down to.
    static func pick(
        _ choice: RaceCountdownChoice, later: [RaceCountdownLater], card: RaceGoalCard?
    ) -> RaceCountdownBeside {
        let races: RaceCountdownBeside = later.isEmpty ? .nothing : .racesOnTheWay(later)
        var goal = RaceCountdownBeside.nothing
        if let card, !card.isEmpty { goal = .goal(card) }
        switch choice {
        case .racesOnTheWay: return races
        case .raceGoal: return goal
        case .automatic: return races == .nothing ? goal : races
        }
    }

    /// What to show beside the count in `snapshot` at `now`.
    init(_ choice: RaceCountdownChoice, snapshot: NextRunSnapshot?, at now: Date, calendar: Calendar) {
        let card: RaceGoalCard?
        switch RaceCountdown(snapshot, at: now, calendar: calendar) {
        case .ahead(let race, _), .today(let race): card = RaceGoalCard(race: race, at: now, calendar: calendar)
        case .noRace, .unknown: card = nil
        }
        self = Self.pick(choice, later: RaceCountdown.later(in: snapshot, at: now, calendar: calendar), card: card)
    }
}

/// A race beside the main one, with the days to it.
nonisolated struct RaceCountdownLater: Equatable, Sendable, Identifiable {
    let race: NextRunSnapshot.Race
    let days: Int

    var id: String { "\(race.year)-\(race.month)-\(race.day)" }
}

// MARK: - What the Race Countdown widget shows

/// What the Race Countdown widget shows at one moment.
nonisolated enum RaceCountdown: Equatable, Sendable {
    /// The race is some days away, a day or more.
    case ahead(NextRunSnapshot.Race, days: Int)
    /// The race is today.
    case today(NextRunSnapshot.Race)
    /// The app looked, and no plan names a race still ahead.
    case noRace
    /// The app hasn't written anything yet (not signed in, or not opened
    /// since the widget arrived).
    case unknown

    /// - Parameter snapshot: nil when there is none to read.
    init(_ snapshot: NextRunSnapshot?, at now: Date, calendar: Calendar) {
        guard let snapshot else {
            self = .unknown
            return
        }
        // A race whose day has gone by is no longer one to count down to.
        guard let race = snapshot.race,
              let days = race.daysLeft(at: now, calendar: calendar), days >= 0 else {
            self = .noRace
            return
        }
        self = days == 0 ? .today(race) : .ahead(race, days: days)
    }

    /// The races on the way that are still ahead, today's included, soonest
    /// first, as many as the medium widget has room for. Nothing when there
    /// is no race to count down to: they are the way to one.
    static func later(
        in snapshot: NextRunSnapshot?, at now: Date, calendar: Calendar
    ) -> [RaceCountdownLater] {
        guard let snapshot, case .ahead = RaceCountdown(snapshot, at: now, calendar: calendar)
        else { return [] }
        let found: [RaceCountdownLater] = (snapshot.tuneUps ?? []).compactMap { race in
            guard let days = race.daysLeft(at: now, calendar: calendar), days >= 0 else { return nil }
            return RaceCountdownLater(race: race, days: days)
        }
        return Array(found.sorted { $0.days < $1.days }.prefix(maxLater))
    }

    /// How many other races the medium widget lists.
    static let maxLater = 2

    /// The moments at which the widget has to be drawn again: now, and the
    /// midnights up to the one after the race's day, where the count turns
    /// over. Capped, so a race months away doesn't make months of entries;
    /// the widget asks for a new timeline when the last one has been shown.
    static func turningPoints(
        for snapshot: NextRunSnapshot?, from now: Date, calendar: Calendar
    ) -> [Date] {
        var moments = [now]
        guard let last = snapshot?.race?.startOfDay(in: calendar) else { return moments }
        var midnight = calendar.startOfDay(for: now)
        while midnight <= last, moments.count <= maxEntries {
            guard let next = calendar.date(byAdding: .day, value: 1, to: midnight) else { break }
            moments.append(next)
            midnight = next
        }
        return moments
    }

    /// How many midnights ahead the timeline holds.
    private static let maxEntries = 8
}

// MARK: - What the widget shows

/// What the widget shows at one moment.
nonisolated enum NextRunContent: Equatable, Sendable {
    /// The next session, and the ones after it. On a day with both, the run
    /// comes before the strength session: it has a time and starts on the
    /// watch.
    case next(UpcomingSession, then: [UpcomingSession])
    /// The app looked, and nothing was planned.
    case nothingPlanned
    /// The app hasn't written anything (not signed in, or not opened since
    /// the widget arrived), or every session it knew of is behind us. Either
    /// way, what comes next isn't known until it has looked again.
    case unknown

    /// - Parameter snapshot: nil when there is none to read.
    init(_ snapshot: NextRunSnapshot?, at now: Date, calendar: Calendar) {
        guard let snapshot else {
            self = .unknown
            return
        }
        let sessions = snapshot.runs.map(UpcomingSession.run) + (snapshot.strength ?? []).map(UpcomingSession.strength)
        guard !sessions.isEmpty else {
            self = .nothingPlanned
            return
        }
        // A session stays the next one for the whole of its day: the app
        // drops it when it has been done, and until then it is still to do.
        let today = calendar.startOfDay(for: now)
        let due = sessions.enumerated()
            .compactMap { index, session in
                session.startOfDay(in: calendar).map { (day: $0, index: index, session: session) }
            }
            .filter { $0.day >= today }
            // The runs come first in the list, so within a day they stay first.
            .sorted { ($0.day, $0.index) < ($1.day, $1.index) }
            .map(\.session)
        guard let next = due.first else {
            self = .unknown
            return
        }
        self = .next(next, then: Array(due.dropFirst()))
    }

    /// The strength session on the same day as the next run: the small widget
    /// has a line for it under the run. Nil when the next session is itself
    /// strength.
    func strengthOnTheDay(calendar: Calendar) -> UpcomingSession? {
        guard case .next(.run(let run), let then) = self else { return nil }
        return then.first { $0.run == nil && $0.startOfDay(in: calendar) == run.startOfDay(in: calendar) }
    }

    /// The moments at which the widget has to be drawn again: now, and every
    /// midnight up to the one after the last session's day. At each of them
    /// "Tomorrow" turns into "Today", or a day that has gone by makes way
    /// for the session after it.
    static func turningPoints(
        for snapshot: NextRunSnapshot?, from now: Date, calendar: Calendar
    ) -> [Date] {
        var moments = [now]
        let today = calendar.startOfDay(for: now)
        let days = (snapshot?.runs ?? []).compactMap { $0.startOfDay(in: calendar) }
            + (snapshot?.strength ?? []).compactMap { $0.startOfDay(in: calendar) }
        guard let last = days.max(), last >= today else { return moments }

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
    /// session above all, less while one is ahead, and not at all with none
    /// to show.
    func relevance(at now: Date, calendar: Calendar) -> Float {
        guard case .next(let next, _) = self, next.startOfDay(in: calendar) != nil else { return 0 }
        return next.isToday(at: now, calendar: calendar) ? 1 : 0.25
    }

    /// When the Apple Watch's Smart Stack is to bring the widget up: around
    /// the planned time of each run ahead, from an hour before it to an hour
    /// after it, or in the morning of its day, from 6 to 10, for a run
    /// without a time. All the runs ahead and not the next one alone, because
    /// the watch asks when it suits it. A strength session has no moment of
    /// its own. A run that was done is not in the snapshot, and a time that
    /// has gone by is left out.
    static func smartStackTimes(
        for snapshot: NextRunSnapshot?, from now: Date, calendar: Calendar
    ) -> [SmartStackTime] {
        (snapshot?.runs ?? []).compactMap { run in
            let time: SmartStackTime
            if let planned = run.time(in: calendar) {
                let hour: TimeInterval = 3600
                time = SmartStackTime(
                    interval: DateInterval(start: planned.addingTimeInterval(-hour), end: planned.addingTimeInterval(hour)),
                    isPlannedTime: true
                )
            } else {
                guard let day = run.startOfDay(in: calendar),
                      let from = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: day),
                      let to = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day),
                      from < to else { return nil }
                time = SmartStackTime(interval: DateInterval(start: from, end: to), isPlannedTime: false)
            }
            return time.interval.end > now ? time : nil
        }
    }

    /// A stretch of time in which the widget is worth bringing up.
    struct SmartStackTime: Equatable, Sendable {
        let interval: DateInterval
        /// Around a time the run is planned at, and not just some time on its
        /// day.
        let isPlannedTime: Bool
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

    /// The week ahead, today first: the ring around the circle on the Lock
    /// Screen and on a watch face, and the row under the watch's three lines,
    /// light up the days with a run. The nearer the next one, the nearer it
    /// is to the start. Runs only: a strength session leaves its day as it is.
    func weekAhead(at now: Date, calendar: Calendar) -> [DayAhead] {
        guard case .next(let next, let then) = self else {
            return Array(repeating: .rest, count: 7)
        }
        let today = calendar.startOfDay(for: now)
        let runDays = ([next] + then).compactMap(\.run).compactMap { $0.startOfDay(in: calendar) }
        let nextDay = runDays.first
        let laterDays = Set(runDays.dropFirst())
        return (0..<7).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return .rest }
            if day == nextDay { return .nextRun }
            return laterDays.contains(day) ? .run : .rest
        }
    }
}

// MARK: - Wording

/// The day and time of a session as the widget writes them.
nonisolated enum NextRunWording {
    /// "Today", "Tomorrow", "Sunday" within a week, where the weekday alone
    /// says which day, and "Sun 13 Dec" further off.
    static func day(
        of run: some PlannedOnADay, now: Date, calendar: Calendar, locale: Locale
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
        of run: some PlannedOnADay, now: Date, calendar: Calendar, locale: Locale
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
    /// few letters only, in the circle on the Lock Screen and on a watch face.
    /// Within a week the weekday says which day it is, today and tomorrow too.
    static func shortestDay(
        of run: some PlannedOnADay, now: Date, calendar: Calendar, locale: Locale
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

    /// "Sun · 18 km" or "Mon · Strength": the day in its short form and how
    /// long the run is, or the day alone. Beside the sessions that come after the next one, and
    /// along the corner of a watch face.
    static func summary(
        of run: some PlannedOnADay, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        let day = shortDay(of: run, now: now, calendar: calendar, locale: locale)
        return [day, run.detail].compactMap { $0 }.joined(separator: " · ")
    }

    /// "07:30", or "7:30 AM" where the region writes it so. Nil for a run
    /// without a time of day.
    static func time(of run: some PlannedOnADay, calendar: Calendar, locale: Locale) -> String? {
        run.time(in: calendar)?.formatted(style(calendar, locale).hour().minute())
    }

    /// "Tomorrow · 07:30", or the day alone.
    static func when(
        of run: some PlannedOnADay, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        let day = day(of: run, now: now, calendar: calendar, locale: locale)
        guard let time = time(of: run, calendar: calendar, locale: locale) else { return day }
        return "\(day) · \(time)"
    }

    /// "Long run, Tomorrow, 07:30, 18 km": what VoiceOver says for the circle
    /// on the Lock Screen, which has no room for the words.
    static func spoken(
        _ session: UpcomingSession, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        [
            session.title,
            day(of: session, now: now, calendar: calendar, locale: locale),
            time(of: session, calendar: calendar, locale: locale),
            session.detail,
        ].compactMap { $0 }.joined(separator: ", ")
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
