//
//  NextRunWidgetWriter.swift
//  OpenHealthSync
//
//  Keeps the Next Run widget's snapshot in step with the app: the next runs
//  on the watch's schedule, with their steps and the pair of shoes planned
//  for each, each session itself for the watch app to start, and the
//  strength sessions the plan has beside them. Called
//  whenever one of those has been read again; it writes only when what the
//  widget would show has changed, and then asks iOS to draw the widget anew
//  and hands the new snapshot to the watch app (`WatchLink`).
//
//  Nothing is asked of the server for it. The runs come from the watch's
//  schedule, the planned pairs and the strength sessions from the agenda the
//  app loads anyway.
//

import Foundation
import WidgetKit
import WorkoutKit

@MainActor
final class NextRunWidgetWriter {
    weak var scheduleManager: WorkoutScheduleManager?
    weak var shoeStore: ShoeStore?
    /// Whether an account is signed in. Signed out, nothing is written: the
    /// snapshot was removed with the session (`SessionStore`), and the
    /// watch's schedule may still hold the runs of the account that left.
    var isSignedIn: () -> Bool = { false }

    func refresh() {
        guard isSignedIn(), let scheduleManager,
              // Until the schedule has been read this launch, an empty list
              // means "not known yet", not "nothing planned".
              scheduleManager.didLoadScheduledWorkouts else { return }

        let units = DisplayUnits.current
        let sessions = scheduleManager.upcomingWorkouts.map { scheduled in
            let amount = scheduled.plan.workout.plannedAmount
            return NextRunSnapshot.Session(
                id: scheduled.plan.id,
                title: scheduled.plan.displayTitle,
                // As the phone's calendar counts it, like every date the app
                // schedules with.
                date: Calendar.current.gregorian(scheduled.date),
                length: amount?.length(units: units),
                figure: amount?.figure(units: units, locale: .current),
                steps: scheduled.plan.workout.snapshotSteps(units: units),
                // For the watch app's Start button. An equal session is
                // written as the same bytes every time, so the snapshot
                // still only changes when what it holds does.
                workout: try? scheduled.plan.dataRepresentation,
                pacer: scheduled.plan.workout.snapshotPacer(units: units)
            )
        }

        let runEntries = scheduleManager.calendarEntries.filter { $0.kind == .run }
        let listed = Set(runEntries.compactMap(\.queueId))
        var planned: [UUID: UUID] = [:]
        for entry in runEntries {
            if let session = entry.queueId, let pair = entry.plannedShoeId { planned[session] = pair }
        }
        var names: [UUID: String]?
        if let shoeStore, shoeStore.loadState == .loaded {
            names = Dictionary(shoeStore.shoes.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        }

        // The race the plan builds to, and the races on the way to it for the
        // medium widget, as the server lists them on the running plans.
        let plans = scheduleManager.activePlans
            .filter { !$0.isStrength }
            .map { NextRunSnapshot.RacePlan($0, calendar: .current) }
        let now = Date()
        let race = NextRunSnapshot.Race.next(among: plans, at: now, calendar: .current, units: units)
        let tuneUps = NextRunSnapshot.Race.onTheWay(among: plans, to: race, at: now, calendar: .current, units: units)
        let races = NextRunSnapshot.Race.allAhead(among: plans, at: now, calendar: .current, units: units)

        let previous = NextRunStore.read()
        var snapshot = NextRunSnapshot.make(
            sessions: sessions,
            listedSessions: listed,
            plannedShoes: planned,
            shoeNames: names,
            race: race,
            tuneUps: tuneUps,
            races: races,
            raceKnown: scheduleManager.didLoadActivePlans,
            strength: NextRunSnapshot.Strength.ahead(in: scheduleManager.calendarEntries, at: now, calendar: .current),
            strengthKnown: scheduleManager.didLoadAgenda,
            previous: previous
        )
        snapshot.look = LBThemeStore.shared.look
        guard snapshot != previous else { return }
        publish(snapshot)
    }

    /// Another theme was chosen: the snapshot as it is, in the new one. Apart
    /// from `refresh()`, which waits for the schedule to have been read.
    func refreshLook() {
        guard isSignedIn(), var snapshot = NextRunStore.read(),
              snapshot.look != LBThemeStore.shared.look else { return }
        snapshot.look = LBThemeStore.shared.look
        publish(snapshot)
    }

    private func publish(_ snapshot: NextRunSnapshot) {
        NextRunStore.write(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: NextRunStore.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: NextRunStore.raceWidgetKind)
        WatchLink.shared.send()
    }
}

// MARK: - Building the snapshot

nonisolated extension NextRunSnapshot {
    /// A planned session as the app holds it, before its pair of shoes is
    /// looked up.
    struct Session {
        let id: UUID
        let title: String
        let date: DateComponents
        let length: String?
        var figure: Figure?
        var steps: [Block]?
        var workout: Data?
        var pacer: String?
    }

    /// - Parameters:
    ///   - sessions: the sessions still to do, soonest first.
    ///   - listedSessions: the sessions the server's agenda lists. For one
    ///     it doesn't list (the agenda isn't loaded yet, or the server
    ///     doesn't know the session) the pair isn't known either way.
    ///   - plannedShoes: session → the pair planned for it.
    ///   - shoeNames: pair → its name; nil while the pairs aren't loaded.
    ///   - race: the race the plans build to, the soonest one still ahead.
    ///   - tuneUps: the races on the way to it, soonest first.
    ///   - races: every race still ahead, soonest first, for Edit Widget to offer.
    ///   - raceKnown: whether the plans have been read this launch. Until
    ///     they have, no race in `race` means "not known yet", not "none".
    ///   - strength: the strength sessions still to do, soonest first.
    ///   - strengthKnown: whether the agenda has been read this launch.
    ///     Until it has, the sessions written before stay.
    ///   - previous: what the widget has now. Where the pair can't be told
    ///     yet, the one written before stays, so a launch without a
    ///     connection doesn't take the shoes off the widget. The race stays
    ///     the same way until the plans have been read.
    static func make(
        sessions: [Session],
        listedSessions: Set<UUID>,
        plannedShoes: [UUID: UUID],
        shoeNames: [UUID: String]?,
        race: Race? = nil,
        tuneUps: [Race] = [],
        races: [Race] = [],
        raceKnown: Bool = true,
        strength: [Strength] = [],
        strengthKnown: Bool = true,
        previous: NextRunSnapshot?
    ) -> NextRunSnapshot {
        var before: [UUID: String] = [:]
        for run in previous?.runs ?? [] {
            if let shoe = run.shoe { before[run.id] = shoe }
        }

        var seen = Set<UUID>()
        var runs: [Run] = []
        // A schedule can hold the same session twice; the widget shows it once.
        for session in sessions where seen.insert(session.id).inserted {
            let shoe: String?
            if !listedSessions.contains(session.id) {
                shoe = before[session.id]
            } else if let pair = plannedShoes[session.id] {
                shoe = shoeNames.map { $0[pair] } ?? before[session.id]
            } else {
                shoe = nil
            }
            runs.append(Run(
                id: session.id, title: session.title, date: session.date,
                length: session.length, figure: session.figure, shoe: shoe,
                steps: session.steps, workout: session.workout, pacer: session.pacer
            ))
            if runs.count == limit { break }
        }
        var sessions = strengthKnown ? strength : previous?.strength ?? []
        // With more runs planned than are written, a strength session after
        // the last of them would pass for the next one once that run is
        // behind us, though a run may come before it.
        if runs.count == limit, let last = runs.last {
            sessions.removeAll { ($0.year, $0.month, $0.day) > (last.year, last.month, last.day) }
        }
        sessions = Array(sessions.prefix(strengthLimit))
        return NextRunSnapshot(
            runs: runs,
            race: raceKnown ? race : previous?.race,
            tuneUps: raceKnown ? (tuneUps.isEmpty ? nil : tuneUps) : previous?.tuneUps,
            races: raceKnown ? (races.isEmpty ? nil : Array(races.prefix(raceLimit))) : previous?.races,
            strength: sessions.isEmpty ? nil : sessions
        )
    }

    /// How many strength sessions are written: enough to go with the runs,
    /// and no more, since the agenda holds eight weeks of them.
    private static let strengthLimit = limit * 2
}

nonisolated extension NextRunSnapshot.Strength {
    /// The agenda's strength sessions still to do, today's included, soonest
    /// first and each once. One that has been done is left out, so it doesn't
    /// stand in the place of what comes next.
    static func ahead(in entries: [CalendarEntry], at now: Date, calendar: Calendar) -> [NextRunSnapshot.Strength] {
        let today = calendar.startOfDay(for: now)
        var found: [(date: Date, session: NextRunSnapshot.Strength)] = []
        for entry in entries where entry.kind == .strength && !entry.completed {
            guard let date = ScheduleDay.date(from: entry.date, in: calendar.timeZone), date >= today else { continue }
            let day = calendar.gregorian.dateComponents([.year, .month, .day], from: date)
            guard let year = day.year, let month = day.month, let dayOfMonth = day.day else { continue }
            let session = NextRunSnapshot.Strength(title: entry.title, year: year, month: month, day: dayOfMonth)
            if !found.contains(where: { $0.session == session }) { found.append((date, session)) }
        }
        return found.sorted { $0.date < $1.date }.map(\.session)
    }
}

// MARK: - The race to count down to

nonisolated extension NextRunSnapshot {
    /// A running plan as the race widget needs it: its name, its races, and
    /// its weeks.
    struct RacePlan {
        let name: String
        let races: [PlanRace]
        var weeks: PlanWeeks? = nil
    }
}

nonisolated extension NextRunSnapshot.RacePlan {
    init(_ plan: TrainingPlan, calendar: Calendar) {
        var weeks: NextRunSnapshot.PlanWeeks?
        if let start = plan.start(in: calendar) {
            let day = calendar.gregorian.dateComponents([.year, .month, .day], from: start)
            if let year = day.year, let month = day.month, let date = day.day {
                weeks = NextRunSnapshot.PlanWeeks(
                    year: year, month: month, day: date, count: plan.totalWeeks(calendar: calendar)
                )
            }
        }
        self.init(name: plan.name, races: plan.races, weeks: weeks)
    }
}

nonisolated extension NextRunSnapshot.Race {
    /// The race to count down to: the soonest race a plan builds to (its "A"
    /// race) still ahead, today's included, for the day of a race is still
    /// the day to count down to. A race that doesn't name itself goes by its
    /// plan's name. Nil when no plan has one ahead. It carries what the race
    /// aims for, the time and the pace in the athlete's units, and its
    /// plan's weeks.
    static func next(
        among plans: [NextRunSnapshot.RacePlan], at now: Date, calendar: Calendar,
        units: DisplayUnits = .metric
    ) -> NextRunSnapshot.Race? {
        let main = plans.map { NextRunSnapshot.RacePlan(name: $0.name, races: $0.races.filter(\.isMain), weeks: $0.weeks) }
        return ahead(among: main, at: now, calendar: calendar, units: units).first
    }

    /// The races on the way to that one (the "B" races), still ahead and no
    /// later than its day, soonest first. None without a race to count down
    /// to: they are the way to one.
    static func onTheWay(
        among plans: [NextRunSnapshot.RacePlan], to race: NextRunSnapshot.Race?,
        at now: Date, calendar: Calendar, units: DisplayUnits = .metric
    ) -> [NextRunSnapshot.Race] {
        guard let race, let last = race.startOfDay(in: calendar) else { return [] }
        let onTheWay = plans.map { NextRunSnapshot.RacePlan(name: $0.name, races: $0.races.filter { !$0.isMain }, weeks: $0.weeks) }
        return ahead(among: onTheWay, at: now, calendar: calendar, units: units)
            .filter { !$0.isSameRace(as: race) && ($0.startOfDay(in: calendar) ?? .distantFuture) <= last }
    }

    /// Every race still ahead, "A" and "B" alike, soonest first and each once:
    /// what the Race Countdown widget lets the athlete pick from.
    static func allAhead(
        among plans: [NextRunSnapshot.RacePlan], at now: Date, calendar: Calendar,
        units: DisplayUnits = .metric
    ) -> [NextRunSnapshot.Race] {
        ahead(among: plans, at: now, calendar: calendar, units: units)
    }

    /// Every race still ahead, today's included, soonest first and each
    /// once. A race that doesn't name itself takes its plan's name.
    private static func ahead(
        among plans: [NextRunSnapshot.RacePlan], at now: Date, calendar: Calendar, units: DisplayUnits
    ) -> [NextRunSnapshot.Race] {
        let today = calendar.startOfDay(for: now)
        var found: [(date: Date, race: NextRunSnapshot.Race)] = []
        for plan in plans {
            for race in plan.races {
                let candidate = NextRunSnapshot.Race(
                    name: race.name ?? plan.name, year: race.year, month: race.month, day: race.day,
                    goal: race.targetTime.map { DurationText.stopwatch($0) },
                    pace: race.targetPace.map { "\(units.paceNumber(secondsPerKm: $0)) \(units.paceUnit)" },
                    plan: plan.weeks
                )
                guard let date = candidate.startOfDay(in: calendar), date >= today,
                      !found.contains(where: { $0.race.isSameRace(as: candidate) }) else { continue }
                found.append((date, candidate))
            }
        }
        return found.sorted { $0.date < $1.date }.map(\.race)
    }
}

// MARK: - A session's length

/// How long a session is planned to be, before it is put into words.
nonisolated enum PlannedAmount: Equatable, Sendable {
    case distance(meters: Double)
    case time(seconds: TimeInterval)
}

extension PlannedAmount {
    /// "18 km" or "45 min", "1 hr, 15 min": as the session's own screen
    /// writes it.
    func length(units: DisplayUnits) -> String? {
        switch self {
        case .distance(let meters):
            return IntentPhrasing.plannedDistance(meters: meters, units: units)
        case .time(let seconds):
            let formatter = DateComponentsFormatter()
            formatter.allowedUnits = [.hour, .minute]
            formatter.unitsStyle = .short
            formatter.zeroFormattingBehavior = .dropAll
            return formatter.string(from: seconds)
        }
    }

    /// "18" and "km", "45" and "min", "1:15" and "hr": the same length as a
    /// figure and its unit. From an hour on a time is written with a colon,
    /// which stays a figure where "1 hr, 15 min" is a phrase.
    func figure(units: DisplayUnits, locale: Locale) -> NextRunSnapshot.Figure {
        switch self {
        case .distance(let meters):
            let value = units.distanceValue(meters: meters).formatted(
                .number
                    .precision(.fractionLength(0...1))
                    .rounded(rule: .toNearestOrAwayFromZero)
                    .grouping(.never)
                    .locale(locale)
            )
            return NextRunSnapshot.Figure(value: value, unit: units.distanceUnit)
        case .time(let seconds):
            let unitNames = MeasurementFormatter()
            unitNames.locale = locale
            unitNames.unitStyle = .short
            let minutes = Int((seconds / 60).rounded())
            guard minutes >= 60 else {
                return NextRunSnapshot.Figure(
                    value: minutes.formatted(.number.locale(locale)),
                    unit: unitNames.string(from: UnitDuration.minutes)
                )
            }
            return NextRunSnapshot.Figure(
                value: Duration.seconds(minutes * 60).formatted(.time(pattern: .hourMinute).locale(locale)),
                unit: unitNames.string(from: UnitDuration.hours)
            )
        }
    }
}

extension WorkoutPlan.Workout {
    /// The distance of a session written as distances throughout, the time
    /// of one written as times. Nil for a session that mixes the two, or has
    /// an open step: its total can't be known beforehand.
    var plannedAmount: PlannedAmount? {
        switch self {
        case .custom:
            if let meters = totalDistance { return .distance(meters: meters) }
            return totalTime.map { .time(seconds: $0) }
        case .goal(let workout):
            switch workout.goal {
            case .distance(let value, let unit):
                return .distance(meters: Measurement(value: value, unit: unit).converted(to: .meters).value)
            case .time(let value, let unit):
                return .time(seconds: Measurement(value: value, unit: unit).converted(to: .seconds).value)
            default:
                return nil
            }
        case .pacer(let workout):
            return .distance(meters: workout.distance.converted(to: .meters).value)
        default:
            return nil
        }
    }

    /// The whole workout's time in seconds. Nil when any step has a goal
    /// other than time, since the total is then unknown.
    nonisolated var totalTime: TimeInterval? {
        guard let goals = stepGoals else { return nil }
        var total: TimeInterval = 0
        for (goal, times) in goals {
            guard case .time(let value, let unit) = goal else { return nil }
            total += Measurement(value: value, unit: unit).converted(to: .seconds).value * Double(times)
        }
        return total > 0 ? total : nil
    }
}
