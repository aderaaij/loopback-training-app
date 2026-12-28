//
//  PlanBriefing.swift
//  OpenHealthSync
//
//  What the athlete takes to their assistant to get a plan while the phone is
//  its own server: what they told the app, their running from Apple Health,
//  how to coach them, and the format of the file that comes back
//  (`PlanFile`). The assistant knows nothing else about them, so it is told
//  to ask first for what the app never asked: a target time, a race.
//
//  While a plan is under way it is an update instead: the plan as it stands,
//  what became of its sessions, and the ask for the next weeks. It is whole
//  in itself, because the chat it goes into may be a new one.
//
//  The rules for the coach and the words about the format are the ones
//  assistants were tried with. A change to them is tried again, and the
//  example in it has to be a file `PlanFile` takes.
//
//  English with plain figures, as `RunBriefing` is, and it leaves the phone
//  the same way: by the athlete's own Copy or Share.
//

import Foundation

nonisolated struct PlanBriefing: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        var start: Date
        /// In metres.
        var distance: Double
        var duration: Double
        var heartRate: Double? = nil
        /// 1 to 10: the athlete's own, or the watch's estimate.
        var effort: Double? = nil
        /// The planned session it counted for.
        var session: String? = nil
    }

    /// A session of the plan the phone holds.
    struct Session: Equatable, Sendable {
        enum State: Equatable, Sendable {
            case done, skipped
            /// Its day has passed.
            case notRun
            case toCome
        }

        var day: Date
        var name: String
        var state: State
        /// Why it was skipped or moved, as the athlete answered.
        var reason: String? = nil
    }

    /// The plan the phone holds.
    struct Standing: Equatable, Sendable {
        var name: String
        /// "yyyy-MM-dd", as the phone's file has them.
        var start: String
        var end: String? = nil
        /// What its writer said about it.
        var description: String? = nil
        /// Its goals, guardrails, phases and weeks as the file had them, on
        /// one line.
        var outline: String? = nil
        var sessions: [Session] = []
        /// The athlete closed it.
        var isOver = false
    }

    /// The file that comes back repeats it.
    var id: String
    var today: Date
    /// What the athlete told the app, as it was noted for the coach.
    var told: [String] = []
    /// While its last day is still to come the text is an update of it.
    var plan: Standing? = nil
    /// The runs Health has, in any order.
    var runs: [Run] = []
    /// How far back the app reads Health. Nil for all of it.
    var since: Date? = nil

    /// The weeks before the plan that are counted.
    static let weeks = 12
    /// The weeks whose runs are listed one by one.
    static let weeksOfRuns = 6
    /// A longer list and a chat app takes the paste for a file.
    static let mostRuns = 40
    /// As much of what the athlete typed as goes along.
    static let longestNote = 300
    /// In an update, which has the plan to carry too: fewer weeks counted,
    /// fewer weeks of runs, and this much of what was written about the plan.
    static let weeksInUpdate = 8
    static let weeksOfRunsInUpdate = 4
    static let longestDescription = 500
    /// The days of sessions behind today that an update lists one by one.
    static let daysOfSessions = 28
    /// The weeks of sessions an update asks for.
    static let weeksAsked = 4
    /// With sessions for fewer days than this ahead, the next ones are due.
    static let daysAhead = 14

    /// Without the letters and figures that are read for one another.
    static func newID() -> String {
        "LB-" + String((0..<4).map { _ in "23456789ABCDEFGHJKLMNPQRSTUVWXYZ".randomElement() ?? "X" })
    }

    /// The plan's first day: that of the week tomorrow is in, so that its
    /// weeks are the calendar's and a run of earlier this week counts.
    static func start(today: Date, calendar: Calendar) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        return calendar.dateInterval(of: .weekOfYear, for: tomorrow)?.start ?? tomorrow
    }

    // MARK: - The text

    /// - Parameter language: The athlete's, by its English name. Nil for English.
    func text(miles: Bool, calendar: Calendar = .current, language: String? = nil) -> String {
        let write = BriefingWording(miles: miles, calendar: calendar)
        let start = Self.start(today: today, calendar: calendar)
        if let plan = underWay(write) {
            let asked = asked(of: plan, write)
            let parts = [
                "# Loopback update \(id)",
                updateOpening(plan, asked, write, language),
                standing(plan, write),
                sessions(of: plan, write),
                about(start, write),
            ] + history(before: start, write, weeks: Self.weeksInUpdate, weeksOfRuns: Self.weeksOfRunsInUpdate) + [
                Self.coaching(write),
                format(write, asked: asked),
            ]
            return parts.joined(separator: "\n\n")
        }
        let parts = [
            "# Loopback briefing \(id)",
            opening(language),
            dates(start, write),
            about(start, write),
        ] + history(before: start, write, weeks: Self.weeks, weeksOfRuns: Self.weeksOfRuns) + [
            Self.coaching(write),
            format(write, asked: nil),
        ]
        return parts.joined(separator: "\n\n")
    }

    /// True when the text is an update of a plan, false when it asks for one.
    func isUpdate(calendar: Calendar = .current) -> Bool {
        underWay(BriefingWording(miles: false, calendar: calendar)) != nil
    }

    /// What the athlete needs from their coach now, for the card that says so.
    enum Need: Equatable, Sendable {
        case plan
        /// The next weeks: the sessions run out on this day, or have.
        case nextWeeks(last: Date?)
        /// There are sessions for weeks ahead.
        case nothing(last: Date?)
    }

    func need(calendar: Calendar = .current) -> Need {
        let write = BriefingWording(miles: false, calendar: calendar)
        guard let plan = underWay(write) else { return .plan }
        let asked = asked(of: plan, write)
        return asked.isDue ? .nextWeeks(last: asked.lastToCome) : .nothing(last: asked.lastToCome)
    }

    /// The plan, while its last day is still to come.
    private func underWay(_ write: BriefingWording) -> Standing? {
        guard let plan, !plan.isOver, plan.end.map({ $0 >= write.isoDay(today) }) ?? true else { return nil }
        return plan
    }

    private func opening(_ language: String?) -> String {
        var ask = "Before you write the plan, ask me in one short message what you still need to know: the race I'm training for and its day if they are not below, the time I'm aiming for, whether anything hurts now, and anything else that would change the plan. Then write it."
        if let language {
            ask += " Write to me in \(language), in the chat and in the plan's names and descriptions. The field names and the fixed values of the plan file stay as they are."
        }
        return """
        You are my running coach. Below is what the Loopback app on my iPhone knows about me: what I told it, and my running from Apple Health. You have no other access to my data. I want a training plan from you as a plan file, which I paste into Loopback; it puts the sessions on my Apple Watch.

        \(ask)
        """
    }

    private func dates(_ start: Date, _ write: BriefingWording) -> String {
        let day = write.calendar.startOfDay(for: today)
        let begins: String
        if start > day {
            begins = "The plan starts tomorrow, \(write.weekday(start)) \(write.isoDay(start)): that is its start_date."
        } else if start == day {
            begins = "The plan starts today: its start_date is \(write.isoDay(start)). Its first session is tomorrow at the earliest."
        } else {
            begins = "The plan's start_date is \(write.weekday(start)) \(write.isoDay(start)), the first day of this week, so that its weeks are whole ones. Its first session is tomorrow at the earliest, and what I ran this week counts for week 1."
        }
        return "Today is \(write.weekday(today)) \(write.isoDay(today)). \(begins) It ends on the day of my race. With no race it is twelve weeks long."
    }

    private func about(_ start: Date, _ write: BriefingWording) -> String {
        var lines = ["## What I told the app"]
        lines.append(write.miles
            ? "- My units: miles. Write distances to me in miles and paces per mile."
            : "- My units: km.")
        // Asked of someone the app knew nothing about yet. Health answers it
        // better, and beside a list of long runs it only raises a question.
        let from = write.calendar.date(byAdding: .weekOfYear, value: -Self.weeks, to: start) ?? start
        let ranThat = runs.contains { $0.start >= from && $0.duration >= 30 * 60 }
        lines += told.filter { !(ranThat && $0.hasPrefix("Says they can run 30 min")) }.map { "- " + $0 }
        if told.isEmpty {
            lines.append("- I answered none of its questions. Ask me about my goal, the days I can run and injuries.")
        }
        if let plan, underWay(write) == nil {
            let until = plan.end.map { " to \($0)" } ?? ""
            let done = plan.sessions.count { $0.state == .done }
            lines.append(plan.isOver
                ? "- My last plan, which I finished: \"\(plan.name)\", from \(plan.start)\(until), \(done) of \(plan.sessions.count) sessions done."
                : "- A plan from before is in the app: \"\(plan.name)\", from \(plan.start)\(until), \(done) of \(plan.sessions.count) sessions done. The new plan takes its place.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Running

    private func history(before start: Date, _ write: BriefingWording, weeks reach: Int, weeksOfRuns: Int) -> [String] {
        let calendar = write.calendar
        let title = "## My running, from Apple Health"
        var weeks: [(from: Date, runs: [Run])] = []
        for back in stride(from: reach, through: 1, by: -1) {
            guard let from = calendar.date(byAdding: .weekOfYear, value: -back, to: start),
                  let to = calendar.date(byAdding: .weekOfYear, value: 1, to: from) else { continue }
            // A week the app reads only a part of would look like a light one.
            if let since, from < since { continue }
            weeks.append((from, runs.filter { $0.start >= from && $0.start < to }))
        }
        let thisWeek = runs.filter { $0.start >= start }
        let counted = weeks.flatMap(\.runs) + thisWeek
        guard !counted.isEmpty else {
            return [title + "\nApple Health has no runs of mine in the last \(reach) weeks. Ask me how much I run now, if at all."]
        }

        var table = [title, "Week from | runs | distance | time | longest run"]
        for week in weeks {
            let day = write.isoDay(week.from)
            guard let longest = week.runs.map(\.distance).max() else {
                table.append("\(day) | 0")
                continue
            }
            table.append([
                day, String(week.runs.count), write.length(Self.distance(week.runs), decimals: 1),
                write.clock(week.runs.reduce(0) { $0 + $1.duration }), write.length(longest, decimals: 1),
            ].joined(separator: " | "))
        }
        if weeks.count < reach, let since {
            table.append("The app reads Apple Health back to \(write.isoDay(since)): earlier weeks are not here.")
        }
        if weeks.count >= 4 {
            let average = Self.distance(weeks.suffix(4).flatMap(\.runs)) / 4
            table.append("Average of the last four weeks: \(write.length(average, decimals: 1)) a week.")
        }
        if !thisWeek.isEmpty {
            table.append("This week so far: \(Self.count(thisWeek.count)), \(write.length(Self.distance(thisWeek), decimals: 1)).")
        }
        var parts = [table.joined(separator: "\n")]

        // By the whole run: the phone keeps no fastest kilometre inside one.
        let races: [(name: String, meters: Double)] = [
            ("5 km", 5000), ("10 km", 10_000), ("half marathon", 21_097.5), ("marathon", 42_195),
        ]
        var fastest: [String] = []
        var last: Run?
        for race in races {
            // A race measured by GPS comes out a little short as often as long.
            guard let run = counted.filter({ $0.distance >= race.meters * 0.98 })
                .min(by: { $0.duration / $0.distance < $1.duration / $1.distance }) else { continue }
            // A long run that is also the fastest of the shorter ones is named once.
            if run == last { continue }
            last = run
            fastest.append("- \(race.name) or longer: \(write.length(run.distance, decimals: 1)) in \(write.clock(run.duration)), \(write.pace(seconds: run.duration, meters: run.distance)), on \(write.isoDay(run.start))")
        }
        if !fastest.isEmpty {
            parts.append((["## Fastest runs in these weeks", "Whole runs, not the fastest part of one."] + fastest).joined(separator: "\n"))
        }

        let back = calendar.date(byAdding: .weekOfYear, value: -weeksOfRuns, to: start) ?? start
        let from = max(back, since ?? back)
        var listed = counted.filter { $0.start >= from }.sorted { $0.start < $1.start }
        let cut = listed.count > Self.mostRuns
        if cut { listed = Array(listed.suffix(Self.mostRuns)) }
        if !listed.isEmpty {
            let lines = [
                cut ? "## My latest \(Self.mostRuns) runs" : "## Runs since \(write.isoDay(from))",
                "Each line: day | distance | time | pace, and when known the average heart rate, the effort I gave it (1-10) and the planned session it was.",
            ] + listed.map { line($0, write) }
            parts.append(lines.joined(separator: "\n"))
        }
        return parts
    }

    private func line(_ run: Run, _ write: BriefingWording) -> String {
        var parts = [
            "\(write.isoDay(run.start)) \(write.shortWeekday(run.start))", write.length(run.distance, decimals: 1),
            write.clock(run.duration), write.pace(seconds: run.duration, meters: run.distance),
        ]
        if let heartRate = run.heartRate { parts.append("HR \(Int(heartRate.rounded()))") }
        if let effort = run.effort { parts.append("effort \(write.number(effort, decimals: 1))") }
        if let session = run.session { parts.append("planned as \"\(session)\"") }
        return parts.joined(separator: " | ")
    }

    private static func distance(_ runs: [Run]) -> Double {
        runs.reduce(0) { $0 + $1.distance }
    }

    private static func count(_ runs: Int) -> String {
        runs == 1 ? "1 run" : "\(runs) runs"
    }

    // MARK: A plan under way

    /// The sessions an update asks for.
    struct Asked: Equatable, Sendable {
        /// "yyyy-MM-dd": tomorrow, and the last day of the plan's fourth week
        /// from then or of the plan.
        var from: String
        var through: String
        /// The plan's week today is in, from 1. Nil before its first day.
        var week: Int?
        var weeks: Int?
        /// The last day there is a session for. Nil with none to come.
        var lastToCome: Date?
        /// Sessions for too few days ahead: the next ones are due.
        var isDue: Bool
    }

    func asked(of plan: Standing, _ write: BriefingWording) -> Asked {
        let calendar = write.calendar
        let day = calendar.startOfDay(for: today)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        func days(_ from: Date, _ to: Date) -> Int { calendar.dateComponents([.day], from: from, to: to).day ?? 0 }

        let first = write.date(isoDay: plan.start)
        let last = plan.end.flatMap(write.date(isoDay:))
        // The plan's weeks are seven days from its first day on.
        var through = calendar.date(byAdding: .day, value: Self.weeksAsked * 7 - 1, to: tomorrow) ?? tomorrow
        if let first, first <= tomorrow {
            let week = days(first, tomorrow) / 7
            through = calendar.date(byAdding: .day, value: (week + Self.weeksAsked) * 7 - 1, to: first) ?? through
        }
        if let last, last < through { through = max(last, tomorrow) }

        let toCome = plan.sessions.filter { $0.state == .toCome }.map(\.day).max()
        let due = toCome.map { days(day, $0) < Self.daysAhead } ?? true
        return Asked(
            from: write.isoDay(tomorrow), through: write.isoDay(through),
            week: first.flatMap { $0 <= day ? days($0, day) / 7 + 1 : nil },
            weeks: first.flatMap { first in last.map { days(first, $0) / 7 + 1 } },
            lastToCome: toCome, isDue: due
        )
    }

    private func updateOpening(_ plan: Standing, _ asked: Asked, _ write: BriefingWording, _ language: String?) -> String {
        var ask: String
        if asked.isDue {
            let runsOut = asked.lastToCome.map { "My sessions run out on \(write.isoDay($0))." } ?? "I have no sessions left."
            ask = "\(runsOut) Write the next ones: the sessions from \(asked.from) through \(asked.through), as a plan file that I paste into Loopback. Look first at what became of the sessions so far, and change what lies ahead where that asks for it."
        } else {
            ask = "Look at how it is going. If you would change the sessions to come, send me a plan file with the sessions from \(asked.from) through \(asked.through), which I paste into Loopback. If you would change nothing, tell me so in a few sentences and send no file."
        }
        ask += " If you need to know something first, ask me in one short message."
        if let language {
            ask += " Write to me in \(language), in the chat and in the plan's names and descriptions. The field names and the fixed values of the plan file stay as they are."
        }
        var when = "Today is \(write.weekday(today)) \(write.isoDay(today))"
        if let week = asked.week {
            when += ", in week \(week)" + (asked.weeks.map { " of \($0)" } ?? "") + " of the plan"
        }
        return """
        You are my running coach. I train by the plan below. It is in the Loopback app on my iPhone, which puts its sessions on my Apple Watch. Here is the plan as it stands, what became of its sessions, what I told the app, and my running from Apple Health. You have no other access to my data, and you may not have what was said when the plan was written: go by what is here.

        \(ask)

        \(when).
        """
    }

    private func standing(_ plan: Standing, _ write: BriefingWording) -> String {
        var lines = ["## My plan"]
        lines.append("\"\(plan.name)\", start_date \(plan.start)" + (plan.end.map { ", end_date \($0)" } ?? "") + ".")
        let said = (plan.description ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        if !said.isEmpty {
            let kept = said.count > Self.longestDescription ? String(said.prefix(Self.longestDescription)) + "…" : said
            lines.append("What was written about it: \(kept)")
        }
        if let outline = plan.outline {
            lines.append("Its outline: \(outline)")
        }
        return lines.joined(separator: "\n")
    }

    private func sessions(of plan: Standing, _ write: BriefingWording) -> String {
        let calendar = write.calendar
        let day = calendar.startOfDay(for: today)
        let from = calendar.date(byAdding: .day, value: -Self.daysOfSessions, to: day) ?? day
        let all = plan.sessions.sorted { $0.day < $1.day }
        var lines = [
            "## Its sessions",
            "Each line: day | session | what became of it. One I ran is in the list of runs below under its name.",
        ]
        let before = all.filter { $0.day < from }
        if !before.isEmpty {
            func count(_ state: Session.State) -> Int { before.count { $0.state == state } }
            lines.append("Before \(write.isoDay(from)): \(count(.done)) done, \(count(.skipped)) skipped, \(count(.notRun)) not run.")
        }
        let listed = all.filter { $0.day >= from }
        lines += listed.map { session in
            let became = switch session.state {
            case .done: "done"
            case .skipped: "skipped"
            case .notRun: "not run"
            case .toCome: "to come"
            }
            let why = session.reason.map { " (\($0))" } ?? ""
            return "\(write.isoDay(session.day)) \(write.shortWeekday(session.day)) | \(session.name) | \(became)\(why)"
        }
        if all.isEmpty { lines.append("The app has none of its sessions.") }
        return lines.joined(separator: "\n")
    }

    // MARK: The coach's rules

    private static func coaching(_ write: BriefingWording) -> String {
        """
        ## How to coach me
        - Start from the average of my last four weeks, not from what I once ran. Keep each week at or under 1.3 times the average of the four weeks before it.
        - Every third or fourth week is a lighter one: about 30% less distance, with a little quality kept.
        - About 80% of the running time is easy: heart rate zone 2, able to talk.
        - At most two hard sessions a week, never on two days in a row. A long run with fast parts counts as hard.
        - Threshold work at most 10% of the week's distance, intervals at most 8%. Set paces from my fastest recent runs, not from the goal alone.
        - The long run is usually 25-35% of the week, and more when I run three times a week or the race asks for it: the long runs a goal needs win over that share. No long run is more than \(write.miles ? "1.5 miles" : "2 km") longer than the longest run of the six weeks before it.
        - With a race: taper in the last two weeks, 40-60% less distance than the biggest week with the race not counted, the same number of runs, some race pace kept. Nothing hard in the last two days before it.
        - Sessions only on the days I said I can train, and none on a day I am away and can't run.
        - If I named an injury, be careful with it: no sudden jump in fast running.
        - If I can't run 30 minutes in one go yet, start with run-walk sessions.
        """
    }

    // MARK: The file

    private func format(_ write: BriefingWording, asked: Asked?) -> String {
        let whole = asked.map {
            "When you send a plan file, that whole answer is one code block with one JSON object in it: no words before it and none after it. What you want to tell me goes in the plan's description. Use only the fields named here. The file is the whole plan again: its name, start_date and end_date as they are unless its goal changes, the outline (phases and weeks) for all its weeks with what you change, and as workouts only the sessions from \($0.from) through \($0.through). They take the place of the sessions I have to come. What lies before stays in the app as it is: don't send it."
        } ?? "When you write the plan, that whole answer is one code block with one JSON object in it: no words before it and none after it. What you want to tell me goes in the plan's description. Use only the fields named here. The plan covers all its weeks as an outline (phases and weeks), and the first four weeks in full as workouts. I ask you for later weeks when I get there."
        let lengths = write.miles ? #""meters", "kilometers" or "miles""# : #""meters" or "kilometers""#
        let perMile = write.miles ? ", or 1609.344 / (seconds per mile), so 8:00/mile is 3.35" : ""
        let inKm = write.miles ? " The fields with km in their name are in kilometres, also for me." : ""
        return #"""
        ## The plan file
        \#(whole)

        Top level: "format" is "loopback-plan", "format_version" is 1, "briefing_id" is "\#(id)", then "plan", "workouts" and last "workout_count", the number of workouts in the file.

        plan:
        - name, activity_type ("running"), start_date, end_date (YYYY-MM-DD), description (what the plan does and why, a few sentences to me)
        - metadata.goals: a list; a race is {"type":"race","name","race_date","distance":"5k", "10k", "half_marathon" or "marathon","target_time" as H:MM:SS,"priority":"A"}
        - metadata.guardrails: {"max_sessions_per_week","max_weekly_km"}
        - metadata.phases: a list of {"name","weeks","focus"}; weeks is the list of week numbers. Week 1 starts on start_date. Every week is in one phase.
        - metadata.weeks: a list with one entry for every week: {"week","start_date","km","long_run_km"}. km is the week's whole distance, the race included.\#(inKm)

        workouts, in order of date, each:
        - activity_type ("running"), display_name (at most 24 characters, shown on the watch; a distance in it is the whole session's, or the repeats like 6 x 400 m), location ("outdoor" or "indoor"), scheduled_date (YYYY-MM-DD), description (one or two sentences to me)
        - warmup and cooldown: optional, one step each
        - blocks: a list of {"iterations","steps"}; the steps are done in order, iterations times

        A step is {"goal", "alert"}, and inside blocks also "purpose": "work" or "recovery".
        - goal: {"type":"distance","value","unit":\#(lengths)} or {"type":"time","value","unit":"seconds" or "minutes"} or {"type":"open"}
        - alert, optional, at most one: {"type":"heartRateZone","zone":1-5} or {"type":"heartRate","min","max"} in beats per minute or {"type":"speed","min","max","unit":"metersPerSecond"}. The watch shows speed as pace: metres per second = 1000 / (seconds per km), so 5:00/km is 3.33\#(perMile).

        Two workouts as an example (dates and values are not for me):
        \#(Self.example)
        """#
    }

    /// Two sessions as the file has them, which `PlanFile` has to take.
    static let example = #"""
    [{"activity_type":"running","display_name":"Easy 5K","location":"outdoor","scheduled_date":"2025-06-03","description":"Relaxed; you can talk the whole way.","blocks":[{"iterations":1,"steps":[{"purpose":"work","goal":{"type":"distance","value":5,"unit":"kilometers"},"alert":{"type":"heartRateZone","zone":2}}]}]},
    {"activity_type":"running","display_name":"6 x 400 m","location":"outdoor","scheduled_date":"2025-06-05","description":"Quick but controlled.","warmup":{"goal":{"type":"time","value":10,"unit":"minutes"},"alert":{"type":"heartRateZone","zone":2}},"blocks":[{"iterations":6,"steps":[{"purpose":"work","goal":{"type":"distance","value":400,"unit":"meters"},"alert":{"type":"speed","min":3.28,"max":3.45,"unit":"metersPerSecond"}},{"purpose":"recovery","goal":{"type":"time","value":90,"unit":"seconds"}}]}],"cooldown":{"goal":{"type":"time","value":10,"unit":"minutes"}}}]
    """#

    // MARK: - What the athlete told

    /// The notes the phone keeps for the coach, the weightiest first as a
    /// server hands them over, without the ones whose time has passed.
    static func told(_ notes: [PhoneStore.Note], at now: Date) -> [String] {
        notes
            .filter { $0.expires.map { $0 > now } ?? true }
            .sorted { ($0.importance, $0.written) > ($1.importance, $1.written) }
            .map { note in
                var line = note.summary
                // Where the note came from, which the coach here has no use for.
                for tail in [" (app onboarding)", " (set in app onboarding)"] where line.hasSuffix(tail) {
                    line.removeLast(tail.count)
                }
                // The goal's second line is a key for a server's coach.
                let typed = (note.body ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
                    .trimmingCharacters(in: .whitespaces)
                if !typed.isEmpty, !typed.hasPrefix("Playbook goal:") {
                    let kept = typed.count > Self.longestNote ? String(typed.prefix(Self.longestNote)) + "…" : typed
                    line += (line.hasSuffix(".") ? " " : ". ") + kept
                }
                return line
            }
    }
}

// MARK: - From the phone

@MainActor extension PlanBriefing {
    /// - Parameters:
    ///   - workouts: What Health has of the athlete's workouts.
    ///   - kept: The phone's file: what was told, and of a run the session it
    ///     counted for, with its heart rate and its effort once the app has
    ///     been through it.
    ///   - figures: The heart rate and the effort Health itself has of a run.
    ///     They come first: the file has none of a run from before the
    ///     sign-in until the app gets to it, and a rating can be given later.
    init(
        id: String, today: Date, workouts: [WorkoutSummary], kept: PhoneStore.Contents,
        figures: [UUID: RunFigures] = [:], since: Date?, calendar: Calendar = .current
    ) {
        let known = Dictionary(kept.runs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let names = Dictionary(
            kept.sessions.map { ($0.id, $0.composition.displayName) }, uniquingKeysWith: { first, _ in first }
        )
        let runs = workouts.compactMap { workout -> Run? in
            guard workout.activityType == "running", let distance = workout.distance, distance > 0,
                  workout.duration > 0 else { return nil }
            let run = known[workout.id]
            let read = figures[workout.id]
            return Run(
                start: workout.startDate, distance: distance, duration: workout.duration,
                heartRate: read?.heartRate ?? run?.splits.flatMap(Self.heartRate), effort: read?.effort ?? run?.effort,
                session: run?.session.flatMap { names[$0] }
            )
        }
        let day = calendar.startOfDay(for: today)
        let answers = Dictionary(grouping: kept.feedback.filter { !$0.dismissed }, by: \.workoutId)
        // The one under way, or else the last one the athlete closed.
        let differed = Dictionary(
            kept.runs.compactMap { run in run.session.flatMap { session in run.deviation.map { (session, $0) } } },
            uniquingKeysWith: { first, _ in first }
        )
        let chosen = kept.plans.last { $0.status == "active" } ?? kept.plans.last { $0.status == "completed" }
        let plan = chosen.map { plan in
            Standing(
                name: plan.name, start: plan.start, end: plan.end, description: plan.description,
                outline: Self.outline(plan.metadata),
                sessions: kept.sessions
                    .filter { $0.plan == plan.id && $0.leavesWatch == nil }
                    .sorted { $0.date < $1.date }
                    .map { session in
                        let state: Session.State = switch session.status {
                        case "completed": .done
                        case "skipped": .skipped
                        default: session.date < day ? .notRun : .toCome
                        }
                        let said = [Self.reason(answers[session.id] ?? []), differed[session.id].map(Self.differed)]
                            .compactMap(\.self)
                        return Session(
                            day: session.date, name: session.composition.displayName, state: state,
                            reason: said.isEmpty ? nil : said.joined(separator: "; ")
                        )
                    },
                isOver: plan.status != "active"
            )
        }
        self.init(
            id: id, today: today, told: Self.told(kept.notes ?? [], at: today), plan: plan, runs: runs, since: since
        )
    }

    /// What the athlete answered about a session, the last answer: that it
    /// was moved or that the plan should change, why, and what they typed.
    nonisolated static func reason(_ answers: [WorkoutFeedbackPayload]) -> String? {
        guard let answer = answers.max(by: {
            ($0.acknowledgedAt ?? $0.detectedAt) < ($1.acknowledgedAt ?? $1.detectedAt)
        }) else { return nil }
        let did: String? = switch answer.action {
        case "move": "moved"
        case "adjust": "asks for the plan to be adjusted"
        default: nil
        }
        let word: String? = switch answer.reason {
        case "busy": "too busy"
        case "tired": "tired"
        case "weather": "weather"
        case "soreness": "sore"
        case "sick": "sick"
        case "injured": "injured"
        case "motivation": "no motivation"
        default: nil
        }
        let typed = (answer.reasonNote ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let note = typed.isEmpty ? nil : (typed.count > longestNote ? String(typed.prefix(longestNote)) + "…" : typed)
        let why = [word, note].compactMap(\.self).joined(separator: ": ")
        let parts = [did, why.isEmpty ? nil : why].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// How a run differed from its session and why, as the athlete answered
    /// the question the app asked after it.
    nonisolated static func differed(_ deviation: PhoneStore.Deviation) -> String {
        let how = switch deviation.kind {
        case "shorter": "ran it shorter"
        case "longer": "ran it longer"
        default: "ran it differently"
        }
        let word = deviation.reason.flatMap { $0 == "other" ? nil : $0.replacingOccurrences(of: "_", with: " ") }
        let typed = (deviation.note ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let note = typed.isEmpty ? nil : (typed.count > longestNote ? String(typed.prefix(longestNote)) + "…" : typed)
        let why = [word, note].compactMap(\.self).joined(separator: ": ")
        return why.isEmpty ? how : "\(how), \(why)"
    }

    /// The plan's goals, guardrails, phases and weeks on one line, as the
    /// file has them, so that the coach can send them back changed. Without
    /// what a phase is for: those sentences are the coach's to write again.
    nonisolated static func outline(_ metadata: JSONValue?) -> String? {
        guard case .object(var fields)? = metadata, !fields.isEmpty else { return nil }
        if case .array(let phases)? = fields["phases"] {
            fields["phases"] = .array(phases.map { phase in
                guard case .object(var named) = phase else { return phase }
                named["focus"] = nil
                return .object(named)
            })
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(JSONValue.object(fields))).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Over the splits that have one, each by the time it took.
    private static func heartRate(_ splits: [Split]) -> Double? {
        let measured = splits.compactMap { split in split.averageHeartRate.map { (rate: $0, time: split.duration) } }
        let time = measured.reduce(0) { $0 + $1.time }
        guard time > 0 else { return nil }
        return measured.reduce(0) { $0 + $1.rate * $1.time } / time
    }
}
