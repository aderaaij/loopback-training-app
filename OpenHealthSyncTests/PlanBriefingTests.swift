//
//  PlanBriefingTests.swift
//  OpenHealthSyncTests
//
//  What the athlete takes to their assistant to get a plan when there is no
//  server (WithoutServer/PlanBriefing.swift). The runner and every figure
//  are made up.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("A briefing to write a plan from")
struct PlanBriefingTests {
    /// A phone in Lisbon whose weeks start on Monday.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 8) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// A run of late 2026, in the morning.
    private static func run(
        _ month: Int, _ day: Int, km: Double, _ seconds: Double,
        heartRate: Double? = nil, effort: Double? = nil, session: String? = nil
    ) -> PlanBriefing.Run {
        .init(
            start: at(2026, month, day), distance: km * 1000, duration: seconds,
            heartRate: heartRate, effort: effort, session: session
        )
    }

    /// On a Sunday evening, the day before a week begins.
    private static let runner = PlanBriefing(
        id: "LB-7F3K",
        today: at(2026, 12, 27, 18),
        told: [
            "Goal: half marathon on 2027-03-21",
            "Injury history: achilles. Left side, spring 2025, healed.",
            "Available to train Tue/Wed/Fri/Sun, prefers mornings",
            "Says they can run 30 min continuously",
        ],
        runs: [
            run(11, 22, km: 5, 1460, heartRate: 172, effort: 9),
            run(12, 13, km: 13.1, 4912, heartRate: 144.6, effort: 5),
            run(12, 15, km: 6.5, 2366),
            run(12, 20, km: 14.2, 5311, heartRate: 146, session: "Long run 14 km"),
            run(12, 22, km: 6.3, 2306),
            run(12, 27, km: 13.4, 4985, heartRate: 144, effort: 4),
        ]
    )

    private func text(_ briefing: PlanBriefing, miles: Bool = false, language: String? = nil) -> String {
        briefing.text(miles: miles, calendar: Self.calendar, language: language)
    }

    // MARK: The text

    /// The whole of it, as the assistants were tried with it on 28 December
    /// 2026. A change to the rules for the coach or to the words about the
    /// file shows here, and is one to try on them again.
    @Test("the whole text")
    func everything() {
        #expect(text(Self.runner, language: "Dutch") == """
        # Loopback briefing LB-7F3K

        You are my running coach. Below is what the Loopback app on my iPhone knows about me: what I told it, and my running from Apple Health. You have no other access to my data. I want a training plan from you as a plan file, which I paste into Loopback; it puts the sessions on my Apple Watch.

        Before you write the plan, ask me in one short message what you still need to know: the race I'm training for and its day if they are not below, the time I'm aiming for, whether anything hurts now, and anything else that would change the plan. Then write it. Write to me in Dutch, in the chat and in the plan's names and descriptions. The field names and the fixed values of the plan file stay as they are.

        Today is Sunday 2026-12-27. The plan starts tomorrow, Monday 2026-12-28: that is its start_date. It ends on the day of my race. With no race it is twelve weeks long.

        ## What I told the app
        - My units: km.
        - Goal: half marathon on 2027-03-21
        - Injury history: achilles. Left side, spring 2025, healed.
        - Available to train Tue/Wed/Fri/Sun, prefers mornings

        ## My running, from Apple Health
        Week from | runs | distance | time | longest run
        2026-10-05 | 0
        2026-10-12 | 0
        2026-10-19 | 0
        2026-10-26 | 0
        2026-11-02 | 0
        2026-11-09 | 0
        2026-11-16 | 1 | 5 km | 24:20 | 5 km
        2026-11-23 | 0
        2026-11-30 | 0
        2026-12-07 | 1 | 13.1 km | 1:21:52 | 13.1 km
        2026-12-14 | 2 | 20.7 km | 2:07:57 | 14.2 km
        2026-12-21 | 2 | 19.7 km | 2:01:31 | 13.4 km
        Average of the last four weeks: 13.4 km a week.

        ## Fastest runs in these weeks
        Whole runs, not the fastest part of one.
        - 5 km or longer: 5 km in 24:20, 4:52/km, on 2026-11-22
        - 10 km or longer: 13.4 km in 1:23:05, 6:12/km, on 2026-12-27

        ## Runs since 2026-11-16
        Each line: day | distance | time | pace, and when known the average heart rate, the effort I gave it (1-10) and the planned session it was.
        2026-11-22 Sun | 5 km | 24:20 | 4:52/km | HR 172 | effort 9
        2026-12-13 Sun | 13.1 km | 1:21:52 | 6:15/km | HR 145 | effort 5
        2026-12-15 Tue | 6.5 km | 39:26 | 6:04/km
        2026-12-20 Sun | 14.2 km | 1:28:31 | 6:14/km | HR 146 | planned as "Long run 14 km"
        2026-12-22 Tue | 6.3 km | 38:26 | 6:06/km
        2026-12-27 Sun | 13.4 km | 1:23:05 | 6:12/km | HR 144 | effort 4

        ## How to coach me
        - Start from the average of my last four weeks, not from what I once ran. Keep each week at or under 1.3 times the average of the four weeks before it.
        - Every third or fourth week is a lighter one: about 30% less distance, with a little quality kept.
        - About 80% of the running time is easy: heart rate zone 2, able to talk.
        - At most two hard sessions a week, never on two days in a row. A long run with fast parts counts as hard.
        - Threshold work at most 10% of the week's distance, intervals at most 8%. Set paces from my fastest recent runs, not from the goal alone.
        - The long run is usually 25-35% of the week, and more when I run three times a week or the race asks for it: the long runs a goal needs win over that share. No long run is more than 2 km longer than the longest run of the six weeks before it.
        - With a race: taper in the last two weeks, 40-60% less distance than the biggest week with the race not counted, the same number of runs, some race pace kept. Nothing hard in the last two days before it.
        - Sessions only on the days I said I can train, and none on a day I am away and can't run.
        - If I named an injury, be careful with it: no sudden jump in fast running.
        - If I can't run 30 minutes in one go yet, start with run-walk sessions.

        ## The plan file
        When you write the plan, that whole answer is one code block with one JSON object in it: no words before it and none after it. What you want to tell me goes in the plan's description. Use only the fields named here. The plan covers all its weeks as an outline (phases and weeks), and the first four weeks in full as workouts. I ask you for later weeks when I get there.

        Top level: "format" is "loopback-plan", "format_version" is 1, "briefing_id" is "LB-7F3K", then "plan", "workouts" and last "workout_count", the number of workouts in the file.

        plan:
        - name, activity_type ("running"), start_date, end_date (YYYY-MM-DD), description (what the plan does and why, a few sentences to me)
        - metadata.goals: a list; a race is {"type":"race","name","race_date","distance":"5k", "10k", "half_marathon" or "marathon","target_time" as H:MM:SS,"priority":"A"}
        - metadata.guardrails: {"max_sessions_per_week","max_weekly_km"}
        - metadata.phases: a list of {"name","weeks","focus"}; weeks is the list of week numbers. Week 1 starts on start_date. Every week is in one phase.
        - metadata.weeks: a list with one entry for every week: {"week","start_date","km","long_run_km"}. km is the week's whole distance, the race included.

        workouts, in order of date, each:
        - activity_type ("running"), display_name (at most 24 characters, shown on the watch; a distance in it is the whole session's, or the repeats like 6 x 400 m), location ("outdoor" or "indoor"), scheduled_date (YYYY-MM-DD), description (one or two sentences to me)
        - warmup and cooldown: optional, one step each
        - blocks: a list of {"iterations","steps"}; the steps are done in order, iterations times

        A step is {"goal", "alert"}, and inside blocks also "purpose": "work" or "recovery".
        - goal: {"type":"distance","value","unit":"meters" or "kilometers"} or {"type":"time","value","unit":"seconds" or "minutes"} or {"type":"open"}
        - alert, optional, at most one: {"type":"heartRateZone","zone":1-5} or {"type":"heartRate","min","max"} in beats per minute or {"type":"speed","min","max","unit":"metersPerSecond"}. The watch shows speed as pace: metres per second = 1000 / (seconds per km), so 5:00/km is 3.33.

        Two workouts as an example (dates and values are not for me):
        [{"activity_type":"running","display_name":"Easy 5K","location":"outdoor","scheduled_date":"2025-06-03","description":"Relaxed; you can talk the whole way.","blocks":[{"iterations":1,"steps":[{"purpose":"work","goal":{"type":"distance","value":5,"unit":"kilometers"},"alert":{"type":"heartRateZone","zone":2}}]}]},
        {"activity_type":"running","display_name":"6 x 400 m","location":"outdoor","scheduled_date":"2025-06-05","description":"Quick but controlled.","warmup":{"goal":{"type":"time","value":10,"unit":"minutes"},"alert":{"type":"heartRateZone","zone":2}},"blocks":[{"iterations":6,"steps":[{"purpose":"work","goal":{"type":"distance","value":400,"unit":"meters"},"alert":{"type":"speed","min":3.28,"max":3.45,"unit":"metersPerSecond"}},{"purpose":"recovery","goal":{"type":"time","value":90,"unit":"seconds"}}]}],"cooldown":{"goal":{"type":"time","value":10,"unit":"minutes"}}}]
        """)
    }

    // MARK: When the plan starts

    @Test("the plan starts with the week that tomorrow is in", arguments: [
        (27, "Today is Sunday 2026-12-27. The plan starts tomorrow, Monday 2026-12-28: that is its start_date."),
        (28, "Today is Monday 2026-12-28. The plan starts today: its start_date is 2026-12-28. Its first session is tomorrow at the earliest."),
        (30, "Today is Wednesday 2026-12-30. The plan's start_date is Monday 2026-12-28, the first day of this week, so that its weeks are whole ones. Its first session is tomorrow at the earliest, and what I ran this week counts for week 1."),
    ])
    func starts(day: Int, sentence: String) {
        var briefing = Self.runner
        briefing.today = Self.at(2026, 12, day, 18)
        #expect(text(briefing).contains("\n\n\(sentence) It ends on the day of my race. With no race it is twelve weeks long.\n\n"))
    }

    @Test("on a phone whose weeks start on Sunday the plan's do too")
    func sundayFirst() {
        var calendar = Self.calendar
        calendar.firstWeekday = 1
        var briefing = Self.runner
        briefing.today = Self.at(2026, 12, 26, 18)
        let text = briefing.text(miles: false, calendar: calendar)
        #expect(text.contains("Today is Saturday 2026-12-26. The plan starts tomorrow, Sunday 2026-12-27: that is its start_date."))
        // The weeks before it are that phone's weeks.
        #expect(text.contains("\n2026-12-20 | 2 | 20.5 km | 2:06:57 | 14.2 km\nAverage of the last four weeks"))
    }

    // MARK: The running

    @Test("twelve weeks, the fastest runs and the runs of the last six")
    func running() {
        let text = text(Self.runner)
        #expect(text.contains("""
        ## My running, from Apple Health
        Week from | runs | distance | time | longest run
        2026-10-05 | 0
        2026-10-12 | 0
        2026-10-19 | 0
        2026-10-26 | 0
        2026-11-02 | 0
        2026-11-09 | 0
        2026-11-16 | 1 | 5 km | 24:20 | 5 km
        2026-11-23 | 0
        2026-11-30 | 0
        2026-12-07 | 1 | 13.1 km | 1:21:52 | 13.1 km
        2026-12-14 | 2 | 20.7 km | 2:07:57 | 14.2 km
        2026-12-21 | 2 | 19.7 km | 2:01:31 | 13.4 km
        Average of the last four weeks: 13.4 km a week.

        ## Fastest runs in these weeks
        Whole runs, not the fastest part of one.
        - 5 km or longer: 5 km in 24:20, 4:52/km, on 2026-11-22
        - 10 km or longer: 13.4 km in 1:23:05, 6:12/km, on 2026-12-27

        ## Runs since 2026-11-16
        Each line: day | distance | time | pace, and when known the average heart rate, the effort I gave it (1-10) and the planned session it was.
        2026-11-22 Sun | 5 km | 24:20 | 4:52/km | HR 172 | effort 9
        2026-12-13 Sun | 13.1 km | 1:21:52 | 6:15/km | HR 145 | effort 5
        2026-12-15 Tue | 6.5 km | 39:26 | 6:04/km
        2026-12-20 Sun | 14.2 km | 1:28:31 | 6:14/km | HR 146 | planned as "Long run 14 km"
        2026-12-22 Tue | 6.3 km | 38:26 | 6:06/km
        2026-12-27 Sun | 13.4 km | 1:23:05 | 6:12/km | HR 144 | effort 4

        ## How to coach me
        """))
    }

    @Test("what was run in the plan's first week stands apart from the weeks before it")
    func weekSoFar() {
        var briefing = Self.runner
        briefing.today = Self.at(2026, 12, 30, 18)
        briefing.runs += [Self.run(12, 28, km: 6, 2190), Self.run(12, 29, km: 6.3, 2300)]
        let text = text(briefing)
        #expect(text.contains("""
        2026-12-21 | 2 | 19.7 km | 2:01:31 | 13.4 km
        Average of the last four weeks: 13.4 km a week.
        This week so far: 2 runs, 12.3 km.
        """))
        #expect(text.contains("\n2026-12-29 Tue | 6.3 km | 38:20 | 6:05/km\n\n## How to coach me"))
    }

    @Test("a long run that is also the fastest of the shorter ones is named once")
    func fastestOnce() {
        var briefing = Self.runner
        briefing.runs = [Self.run(12, 20, km: 15, 4500), Self.run(12, 22, km: 6, 2160)]
        let text = text(briefing)
        #expect(text.contains("""
        ## Fastest runs in these weeks
        Whole runs, not the fastest part of one.
        - 5 km or longer: 15 km in 1:15:00, 5:00/km, on 2026-12-20

        ## Runs since 2026-11-16
        """))
    }

    @Test("with no runs in Health the coach is told to ask")
    func nothingInHealth() {
        var briefing = Self.runner
        // One from before the twelve weeks is none.
        briefing.runs = [Self.run(9, 20, km: 8, 2900)]
        let text = text(briefing)
        #expect(text.contains("""
        ## My running, from Apple Health
        Apple Health has no runs of mine in the last 12 weeks. Ask me how much I run now, if at all.

        ## How to coach me
        """))
        #expect(!text.contains("Week from"))
        #expect(!text.contains("Fastest runs"))
        // What Health doesn't show stays as the athlete said it.
        #expect(text.contains("\n- Says they can run 30 min continuously\n"))
    }

    @Test("a week the app reads only a part of is left out, and said so")
    func window() {
        var briefing = Self.runner
        briefing.since = Self.at(2026, 11, 28)
        let text = text(briefing)
        #expect(text.contains("""
        Week from | runs | distance | time | longest run
        2026-11-30 | 0
        2026-12-07 | 1 | 13.1 km | 1:21:52 | 13.1 km
        2026-12-14 | 2 | 20.7 km | 2:07:57 | 14.2 km
        2026-12-21 | 2 | 19.7 km | 2:01:31 | 13.4 km
        The app reads Apple Health back to 2026-11-28: earlier weeks are not here.
        Average of the last four weeks: 13.4 km a week.
        """))
        // The race of 22 November is in none of those weeks.
        #expect(text.contains("- 5 km or longer: 6.5 km in 39:26, 6:04/km, on 2026-12-15"))
        #expect(text.contains("## Runs since 2026-11-28\n"))
    }

    @Test("no more than forty runs are listed, the latest")
    func manyRuns() {
        var briefing = Self.runner
        // One a day for the six weeks.
        briefing.runs = (0..<42).map { day in
            PlanBriefing.Run(
                start: Self.calendar.date(byAdding: .day, value: day, to: Self.at(2026, 11, 16))!, distance: 5000, duration: 1800
            )
        }
        let text = text(briefing)
        let lines = text.split(separator: "\n").filter { $0.hasPrefix("2026-") && $0.contains("/km") }
        #expect(text.contains("## My latest 40 runs\n"))
        #expect(lines.count == 40)
        #expect(lines.first == "2026-11-18 Wed | 5 km | 30:00 | 6:00/km")
        #expect(lines.last == "2026-12-27 Sun | 5 km | 30:00 | 6:00/km")
    }

    @Test("in miles for an athlete who thinks in them")
    func miles() {
        let text = text(Self.runner, miles: true)
        #expect(text.contains("- My units: miles. Write distances to me in miles and paces per mile."))
        #expect(text.contains("\n2026-12-21 | 2 | 12.2 mi | 2:01:31 | 8.3 mi\nAverage of the last four weeks: 8.3 mi a week."))
        #expect(text.contains("- 5 km or longer: 3.1 mi in 24:20, 7:50/mi, on 2026-11-22"))
        #expect(text.contains("\n2026-12-27 Sun | 8.3 mi | 1:23:05 | 9:59/mi | HR 144 | effort 4\n"))
        #expect(text.contains("No long run is more than 1.5 miles longer than the longest run of the six weeks before it."))
        // What the file may hold then, and what stays in kilometres.
        #expect(text.contains(#"{"type":"distance","value","unit":"meters", "kilometers" or "miles"}"#))
        #expect(text.contains("so 5:00/km is 3.33, or 1609.344 / (seconds per mile), so 8:00/mile is 3.35."))
        #expect(text.contains("The fields with km in their name are in kilometres, also for me."))

        let metric = self.text(Self.runner)
        #expect(metric.contains(#"{"type":"distance","value","unit":"meters" or "kilometers"}"#))
        #expect(metric.contains("so 5:00/km is 3.33.\n"))
        #expect(!metric.contains("mile"))
    }

    // MARK: What the athlete told

    @Test("what was told, a plan from before, and nothing told")
    func about() {
        var briefing = Self.runner
        // One that is over: its last day was yesterday.
        briefing.plan = .init(
            name: "Winter base", start: "2026-11-02", end: "2026-12-26",
            sessions: (0..<24).map { .init(day: Self.at(2026, 11, 3 + $0), name: "Easy", state: $0 < 21 ? .done : .notRun) }
        )
        #expect(!briefing.isUpdate(calendar: Self.calendar))
        #expect(text(briefing).contains("""
        ## What I told the app
        - My units: km.
        - Goal: half marathon on 2027-03-21
        - Injury history: achilles. Left side, spring 2025, healed.
        - Available to train Tue/Wed/Fri/Sun, prefers mornings
        - A plan from before is in the app: "Winter base", from 2026-11-02 to 2026-12-26, 21 of 24 sessions done. The new plan takes its place.

        ## My running, from Apple Health
        """))

        briefing.told = []
        briefing.plan = nil
        #expect(text(briefing).contains("""
        ## What I told the app
        - My units: km.
        - I answered none of its questions. Ask me about my goal, the days I can run and injuries.

        ## My running, from Apple Health
        """))
    }

    @Test("the notes the phone keeps: the weightiest first, none whose time has passed")
    func told() {
        func note(
            _ summary: String, _ body: String? = nil, importance: Int, written day: Int, expires: Date? = nil
        ) -> PhoneStore.Note {
            PhoneStore.Note(
                kind: "observation", summary: summary, body: body, importance: importance,
                expires: expires, written: Self.at(2026, 12, day)
            )
        }
        let long = String(repeating: "word ", count: 80)
        let notes = [
            note("Available to train Tue/Wed/Fri/Sun, prefers mornings (app onboarding)", importance: 2, written: 20),
            note("Goal: half marathon on 2027-03-21 (set in app onboarding)", "Playbook goal: half_marathon. Target date 2027-03-21.", importance: 3, written: 20),
            note("Injury history: achilles", " Left side,\nspring 2025, healed. ", importance: 3, written: 21),
            note("Away from 2026-12-29 to 2027-01-04 (planned, not ill). No running there.", "Skiing", importance: 3, written: 22, expires: Self.at(2027, 1, 19)),
            note("Away on 2026-12-05 (planned, not ill). Can run there.", importance: 3, written: 1, expires: Self.at(2026, 12, 20)),
            note("Injury history: other", long, importance: 1, written: 2),
        ]
        #expect(PlanBriefing.told(notes, at: Self.at(2026, 12, 27)) == [
            "Away from 2026-12-29 to 2027-01-04 (planned, not ill). No running there. Skiing",
            "Injury history: achilles. Left side, spring 2025, healed.",
            "Goal: half marathon on 2027-03-21",
            "Available to train Tue/Wed/Fri/Sun, prefers mornings",
            "Injury history: other. " + long.prefix(300) + "…",
        ])
    }

    @Test("the answer is asked for in the athlete's language")
    func language() {
        #expect(text(Self.runner, language: "Dutch").contains(
            "Then write it. Write to me in Dutch, in the chat and in the plan's names and descriptions. The field names and the fixed values of the plan file stay as they are.\n\n"
        ))
        #expect(text(Self.runner).contains("Then write it.\n\n"))
    }

    // MARK: The file it asks for

    @Test("the example in the briefing is a plan the app takes")
    func example() {
        let file = """
        {"format":"loopback-plan","format_version":1,"briefing_id":"LB-7F3K",
         "plan":{"name":"Made-up plan","activity_type":"running","start_date":"2025-06-02","end_date":"2025-06-29"},
         "workouts":\(PlanBriefing.example),"workout_count":2}
        """
        guard case .plan(let plan) = PlanFile.read(file, today: Self.at(2025, 6, 1), calendar: Self.calendar) else {
            Issue.record("The example was refused")
            return
        }
        #expect(plan.sessions.map(\.composition.displayName) == ["Easy 5K", "6 x 400 m"])
        #expect(plan.remarks.isEmpty)
        #expect(text(Self.runner).contains("\"briefing_id\" is \"LB-7F3K\""))
        #expect(text(Self.runner).hasSuffix(PlanBriefing.example))
    }

    @Test("a new briefing has a number of its own")
    func number() {
        let ids = Set((0..<20).map { _ in PlanBriefing.newID() })
        #expect(ids.count > 1)
        #expect(ids.allSatisfy { $0.hasPrefix("LB-") && $0.count == 7 })
    }

    // MARK: A plan under way

    /// The same runner four weeks into the plan, on a Monday evening: the
    /// sessions they have end that Sunday.
    private static let underWay: PlanBriefing = {
        func session(_ month: Int, _ day: Int, _ name: String, _ state: PlanBriefing.Session.State, _ reason: String? = nil) -> PlanBriefing.Session {
            // December is the one before the plan's January.
            .init(day: at(month == 12 ? 2026 : 2027, month, day, 7), name: name, state: state, reason: reason)
        }
        func ran(_ day: Int, km: Double, _ seconds: Double, heartRate: Double? = nil, session: String? = nil) -> PlanBriefing.Run {
            .init(start: at(2027, 1, day), distance: km * 1000, duration: seconds, heartRate: heartRate, session: session)
        }
        return PlanBriefing(
            id: "LB-9QWC",
            today: at(2027, 1, 25, 18),
            told: ["Goal: half marathon on 2027-03-21", "Available to train Tue/Thu/Sun, prefers mornings"],
            plan: .init(
                name: "Meadow Half 1:52", start: "2026-12-28", end: "2027-03-21",
                description: "Twelve weeks to the Meadow Half.\nLong runs build to 19 km.",
                outline: #"{"goals":[{"distance":"half_marathon","name":"Meadow Half Marathon","priority":"A","race_date":"2027-03-21","target_time":"1:52:00","type":"race"}],"weeks":[{"km":22,"long_run_km":11,"start_date":"2027-01-04","week":2}]}"#,
                sessions: [
                    session(12, 22, "Shake-out 4 km", .done),
                    session(12, 24, "Easy 6 km", .skipped),
                    session(12, 27, "Long 10 km", .notRun),
                    session(1, 5, "Easy 5 km", .done),
                    session(1, 7, "Easy 6 km", .skipped, "sick: a cold"),
                    session(1, 10, "Long 11 km", .done, "moved, too busy"),
                    session(1, 12, "Easy 5.5 km", .done),
                    session(1, 14, "Tempo 2 x 1 km", .notRun),
                    session(1, 17, "Long 12.5 km", .done),
                    session(1, 26, "Easy 6 km", .toCome),
                    session(1, 31, "Long 13 km", .toCome),
                ]
            ),
            runs: [
                ran(5, km: 5.1, 1700, heartRate: 138, session: "Easy 5 km"),
                ran(11, km: 11, 4026, heartRate: 144, session: "Long 11 km"),
                ran(12, km: 5.5, 1826, session: "Easy 5.5 km"),
                ran(17, km: 12.6, 4586, heartRate: 146, session: "Long 12.5 km"),
                ran(20, km: 7, 2380),
            ]
        )
    }()

    /// The whole update, as assistants were tried with one like it on 28
    /// December 2026.
    @Test("the whole text of an update")
    func update() {
        #expect(text(Self.underWay, language: "Dutch") == """
        # Loopback update LB-9QWC

        You are my running coach. I train by the plan below. It is in the Loopback app on my iPhone, which puts its sessions on my Apple Watch. Here is the plan as it stands, what became of its sessions, what I told the app, and my running from Apple Health. You have no other access to my data, and you may not have what was said when the plan was written: go by what is here.

        My sessions run out on 2027-01-31. Write the next ones: the sessions from 2027-01-26 through 2027-02-21, as a plan file that I paste into Loopback. Look first at what became of the sessions so far, and change what lies ahead where that asks for it. If you need to know something first, ask me in one short message. Write to me in Dutch, in the chat and in the plan's names and descriptions. The field names and the fixed values of the plan file stay as they are.

        Today is Monday 2027-01-25, in week 5 of 12 of the plan.

        ## My plan
        "Meadow Half 1:52", start_date 2026-12-28, end_date 2027-03-21.
        What was written about it: Twelve weeks to the Meadow Half. Long runs build to 19 km.
        Its outline: {"goals":[{"distance":"half_marathon","name":"Meadow Half Marathon","priority":"A","race_date":"2027-03-21","target_time":"1:52:00","type":"race"}],"weeks":[{"km":22,"long_run_km":11,"start_date":"2027-01-04","week":2}]}

        ## Its sessions
        Each line: day | session | what became of it. One I ran is in the list of runs below under its name.
        Before 2026-12-28: 1 done, 1 skipped, 1 not run.
        2027-01-05 Tue | Easy 5 km | done
        2027-01-07 Thu | Easy 6 km | skipped (sick: a cold)
        2027-01-10 Sun | Long 11 km | done (moved, too busy)
        2027-01-12 Tue | Easy 5.5 km | done
        2027-01-14 Thu | Tempo 2 x 1 km | not run
        2027-01-17 Sun | Long 12.5 km | done
        2027-01-26 Tue | Easy 6 km | to come
        2027-01-31 Sun | Long 13 km | to come

        ## What I told the app
        - My units: km.
        - Goal: half marathon on 2027-03-21
        - Available to train Tue/Thu/Sun, prefers mornings

        ## My running, from Apple Health
        Week from | runs | distance | time | longest run
        2026-11-30 | 0
        2026-12-07 | 0
        2026-12-14 | 0
        2026-12-21 | 0
        2026-12-28 | 0
        2027-01-04 | 1 | 5.1 km | 28:20 | 5.1 km
        2027-01-11 | 3 | 29.1 km | 2:53:58 | 12.6 km
        2027-01-18 | 1 | 7 km | 39:40 | 7 km
        Average of the last four weeks: 10.3 km a week.

        ## Fastest runs in these weeks
        Whole runs, not the fastest part of one.
        - 5 km or longer: 5.5 km in 30:26, 5:32/km, on 2027-01-12
        - 10 km or longer: 12.6 km in 1:16:26, 6:04/km, on 2027-01-17

        ## Runs since 2026-12-28
        Each line: day | distance | time | pace, and when known the average heart rate, the effort I gave it (1-10) and the planned session it was.
        2027-01-05 Tue | 5.1 km | 28:20 | 5:33/km | HR 138 | planned as "Easy 5 km"
        2027-01-11 Mon | 11 km | 1:07:06 | 6:06/km | HR 144 | planned as "Long 11 km"
        2027-01-12 Tue | 5.5 km | 30:26 | 5:32/km | planned as "Easy 5.5 km"
        2027-01-17 Sun | 12.6 km | 1:16:26 | 6:04/km | HR 146 | planned as "Long 12.5 km"
        2027-01-20 Wed | 7 km | 39:40 | 5:40/km

        ## How to coach me
        - Start from the average of my last four weeks, not from what I once ran. Keep each week at or under 1.3 times the average of the four weeks before it.
        - Every third or fourth week is a lighter one: about 30% less distance, with a little quality kept.
        - About 80% of the running time is easy: heart rate zone 2, able to talk.
        - At most two hard sessions a week, never on two days in a row. A long run with fast parts counts as hard.
        - Threshold work at most 10% of the week's distance, intervals at most 8%. Set paces from my fastest recent runs, not from the goal alone.
        - The long run is usually 25-35% of the week, and more when I run three times a week or the race asks for it: the long runs a goal needs win over that share. No long run is more than 2 km longer than the longest run of the six weeks before it.
        - With a race: taper in the last two weeks, 40-60% less distance than the biggest week with the race not counted, the same number of runs, some race pace kept. Nothing hard in the last two days before it.
        - Sessions only on the days I said I can train, and none on a day I am away and can't run.
        - If I named an injury, be careful with it: no sudden jump in fast running.
        - If I can't run 30 minutes in one go yet, start with run-walk sessions.

        ## The plan file
        When you send a plan file, that whole answer is one code block with one JSON object in it: no words before it and none after it. What you want to tell me goes in the plan's description. Use only the fields named here. The file is the whole plan again: its name, start_date and end_date as they are unless its goal changes, the outline (phases and weeks) for all its weeks with what you change, and as workouts only the sessions from 2027-01-26 through 2027-02-21. They take the place of the sessions I have to come. What lies before stays in the app as it is: don't send it.

        Top level: "format" is "loopback-plan", "format_version" is 1, "briefing_id" is "LB-9QWC", then "plan", "workouts" and last "workout_count", the number of workouts in the file.

        plan:
        - name, activity_type ("running"), start_date, end_date (YYYY-MM-DD), description (what the plan does and why, a few sentences to me)
        - metadata.goals: a list; a race is {"type":"race","name","race_date","distance":"5k", "10k", "half_marathon" or "marathon","target_time" as H:MM:SS,"priority":"A"}
        - metadata.guardrails: {"max_sessions_per_week","max_weekly_km"}
        - metadata.phases: a list of {"name","weeks","focus"}; weeks is the list of week numbers. Week 1 starts on start_date. Every week is in one phase.
        - metadata.weeks: a list with one entry for every week: {"week","start_date","km","long_run_km"}. km is the week's whole distance, the race included.

        workouts, in order of date, each:
        - activity_type ("running"), display_name (at most 24 characters, shown on the watch; a distance in it is the whole session's, or the repeats like 6 x 400 m), location ("outdoor" or "indoor"), scheduled_date (YYYY-MM-DD), description (one or two sentences to me)
        - warmup and cooldown: optional, one step each
        - blocks: a list of {"iterations","steps"}; the steps are done in order, iterations times

        A step is {"goal", "alert"}, and inside blocks also "purpose": "work" or "recovery".
        - goal: {"type":"distance","value","unit":"meters" or "kilometers"} or {"type":"time","value","unit":"seconds" or "minutes"} or {"type":"open"}
        - alert, optional, at most one: {"type":"heartRateZone","zone":1-5} or {"type":"heartRate","min","max"} in beats per minute or {"type":"speed","min","max","unit":"metersPerSecond"}. The watch shows speed as pace: metres per second = 1000 / (seconds per km), so 5:00/km is 3.33.

        Two workouts as an example (dates and values are not for me):
        [{"activity_type":"running","display_name":"Easy 5K","location":"outdoor","scheduled_date":"2025-06-03","description":"Relaxed; you can talk the whole way.","blocks":[{"iterations":1,"steps":[{"purpose":"work","goal":{"type":"distance","value":5,"unit":"kilometers"},"alert":{"type":"heartRateZone","zone":2}}]}]},
        {"activity_type":"running","display_name":"6 x 400 m","location":"outdoor","scheduled_date":"2025-06-05","description":"Quick but controlled.","warmup":{"goal":{"type":"time","value":10,"unit":"minutes"},"alert":{"type":"heartRateZone","zone":2}},"blocks":[{"iterations":6,"steps":[{"purpose":"work","goal":{"type":"distance","value":400,"unit":"meters"},"alert":{"type":"speed","min":3.28,"max":3.45,"unit":"metersPerSecond"}},{"purpose":"recovery","goal":{"type":"time","value":90,"unit":"seconds"}}]}],"cooldown":{"goal":{"type":"time","value":10,"unit":"minutes"}}}]
        """)
    }

    @Test("which sessions an update asks for: four of the plan's weeks from tomorrow, and never past its end")
    func asked() {
        let write = BriefingWording(miles: false, calendar: Self.calendar)
        let plan = Self.underWay.plan!
        // Monday of week 5: through the Sunday that ends week 8.
        let monday = Self.underWay.asked(of: plan, write)
        #expect(monday.from == "2027-01-26")
        #expect(monday.through == "2027-02-21")
        #expect(monday.week == 5)
        #expect(monday.weeks == 12)
        // Sessions until Sunday only: the next ones are due.
        #expect(monday.lastToCome == Self.at(2027, 1, 31, 7))
        #expect(monday.isDue)

        // With sessions for two weeks or more ahead, they are not.
        var ahead = Self.underWay
        ahead.plan?.sessions.append(.init(day: Self.at(2027, 2, 9, 7), name: "Easy 7 km", state: .toCome))
        #expect(!ahead.asked(of: ahead.plan!, write).isDue)

        // On the Sunday that ends a week, tomorrow begins the next.
        var sunday = Self.underWay
        sunday.today = Self.at(2027, 1, 31, 18)
        #expect(sunday.asked(of: plan, write).from == "2027-02-01")
        #expect(sunday.asked(of: plan, write).through == "2027-02-28")
        #expect(sunday.asked(of: plan, write).week == 5)

        // Near the end there are fewer than four weeks to ask for.
        var late = Self.underWay
        late.today = Self.at(2027, 3, 9, 18)
        #expect(late.asked(of: plan, write).through == "2027-03-21")
        #expect(late.asked(of: plan, write).week == 11)

        // A plan with no last day, and none left of its sessions.
        var open = Self.underWay
        open.plan?.end = nil
        open.plan?.sessions.removeAll { $0.state == .toCome }
        let asked = open.asked(of: open.plan!, write)
        #expect(asked.weeks == nil)
        #expect(asked.lastToCome == nil)
        #expect(asked.isDue)
        #expect(text(open).contains("I have no sessions left. Write the next ones: the sessions from 2027-01-26 through 2027-02-21, as a plan file"))
    }

    @Test("with sessions for weeks ahead the update asks for a look, and a file only for a change")
    func look() {
        var ahead = Self.underWay
        ahead.plan?.sessions.append(.init(day: Self.at(2027, 2, 9, 7), name: "Easy 7 km", state: .toCome))
        let text = text(ahead)
        #expect(text.contains("Look at how it is going. If you would change the sessions to come, send me a plan file with the sessions from 2027-01-26 through 2027-02-21, which I paste into Loopback. If you would change nothing, tell me so in a few sentences and send no file. If you need to know something first, ask me in one short message.\n\nToday is Monday 2027-01-25, in week 5 of 12 of the plan."))
        #expect(text.contains("\n2027-02-09 Tue | Easy 7 km | to come\n\n## What I told the app"))
    }

    @Test("a plan that is over is a plan from before, and the text asks for a new one")
    func over() {
        var briefing = Self.underWay
        briefing.today = Self.at(2027, 3, 22, 9)
        #expect(!briefing.isUpdate(calendar: Self.calendar))
        #expect(text(briefing).hasPrefix("# Loopback briefing LB-9QWC\n"))
        // On its last day it is still under way.
        briefing.today = Self.at(2027, 3, 21, 9)
        #expect(briefing.isUpdate(calendar: Self.calendar))
        #expect(text(briefing).hasPrefix("# Loopback update LB-9QWC\n"))
    }

    @Test("what the athlete needs from their coach now, for the card on the Training tab")
    func need() {
        // Sessions until Sunday only: the next weeks.
        #expect(Self.underWay.need(calendar: Self.calendar) == .nextWeeks(last: Self.at(2027, 1, 31, 7)))
        // Sessions for weeks ahead: nothing.
        var ahead = Self.underWay
        ahead.plan?.sessions.append(.init(day: Self.at(2027, 2, 9, 7), name: "Easy 7 km", state: .toCome))
        #expect(ahead.need(calendar: Self.calendar) == .nothing(last: Self.at(2027, 2, 9, 7)))
        // None left.
        var out = Self.underWay
        out.plan?.sessions.removeAll { $0.state == .toCome }
        #expect(out.need(calendar: Self.calendar) == .nextWeeks(last: nil))
        // No plan, one that is over, one the athlete closed: a plan.
        #expect(Self.runner.need(calendar: Self.calendar) == .plan)
        var over = Self.underWay
        over.today = Self.at(2027, 3, 22, 9)
        #expect(over.need(calendar: Self.calendar) == .plan)
        var closed = Self.underWay
        closed.plan?.isOver = true
        #expect(closed.need(calendar: Self.calendar) == .plan)
    }

    @Test("a plan the athlete closed is their last plan, not one to take the place of")
    func finished() {
        var briefing = Self.underWay
        briefing.plan?.isOver = true
        #expect(!briefing.isUpdate(calendar: Self.calendar))
        #expect(text(briefing).contains("\n- My last plan, which I finished: \"Meadow Half 1:52\", from 2026-12-28 to 2027-03-21, 5 of 11 sessions done.\n\n## My running"))
    }

    @Test("how a run differed from its session, as the coach reads it")
    func differed() {
        func deviation(_ kind: String, _ reason: String? = nil, _ note: String? = nil) -> PhoneStore.Deviation {
            .init(kind: kind, measure: "distance", planned: 5000, actual: 3000, reason: reason, note: note)
        }
        #expect(PlanBriefing.differed(deviation("shorter")) == "ran it shorter")
        #expect(PlanBriefing.differed(deviation("shorter", "tired", "Heavy legs")) == "ran it shorter, tired: Heavy legs")
        #expect(PlanBriefing.differed(deviation("longer", "felt_good")) == "ran it longer, felt good")
        #expect(PlanBriefing.differed(deviation("different", "other", "Ran with a friend")) == "ran it differently, Ran with a friend")
    }

    @Test("what the athlete answered about a session, as the coach reads it")
    func reason() {
        func answer(_ reason: String, _ action: String, note: String? = nil, hour: Int = 9, dismissed: Bool = false) -> WorkoutFeedbackPayload {
            WorkoutFeedbackPayload(
                id: UUID(), workoutId: UUID(), workoutName: "Easy", scheduledDate: Self.at(2027, 1, 7), detectedAt: Self.at(2027, 1, 7, hour),
                acknowledgedAt: Self.at(2027, 1, 7, hour), reason: reason, reasonNote: note, action: action, newDate: nil, dismissed: dismissed
            )
        }
        #expect(PlanBriefing.reason([]) == nil)
        #expect(PlanBriefing.reason([answer("sick", "skip", note: " a cold\nsince Tuesday ")]) == "sick: a cold since Tuesday")
        #expect(PlanBriefing.reason([answer("busy", "move")]) == "moved, too busy")
        #expect(PlanBriefing.reason([answer("tired", "adjust")]) == "asks for the plan to be adjusted, tired")
        #expect(PlanBriefing.reason([answer("other", "move", note: "Dentist")]) == "moved, Dentist")
        #expect(PlanBriefing.reason([answer("other", "skip")]) == nil)
        // Answered twice: the last answer.
        #expect(PlanBriefing.reason([answer("weather", "move", hour: 12), answer("busy", "skip", hour: 9)]) == "moved, weather")
    }

    // MARK: From the phone

    @Test("from the phone: Health's runs and their figures, with what the phone's file knows of each")
    @MainActor
    func fromThePhone() {
        guard case .plan(let file) = PlanFile.read(
            PlanFileFixtures.plan(days: ["2027-01-05", "2027-01-07"]), today: Self.at(2027, 1, 3), calendar: Self.calendar
        ) else {
            Issue.record("The fixture was refused")
            return
        }
        var sessions = file.sessions
        sessions[0].status = "completed"

        func split(_ seconds: Double, heartRate: Double?) -> Split {
            Split(
                index: 0, distance: 1000, duration: seconds, pace: seconds, averageHeartRate: heartRate, averageCadence: nil,
                averagePower: nil, elevationGain: nil, elevationLoss: nil, startDate: Self.at(2027, 1, 5), endDate: Self.at(2027, 1, 5)
            )
        }
        let counted = UUID(), fromBefore = UUID()
        var kept = PhoneStore.Contents()
        kept.plans = [file.plan]
        kept.sessions = sessions
        kept.runs = [PhoneStore.Run(
            id: counted, session: sessions[0].id, activityType: "running", start: Self.at(2027, 1, 5),
            end: Self.at(2027, 1, 5, 9), duration: 1800, distance: 5000, effort: 4,
            // The heart rate over the splits that have one, by their time.
            splits: [split(300, heartRate: 140), split(300, heartRate: nil), split(100, heartRate: 160)],
            deviation: .init(kind: "longer", measure: "distance", planned: 4000, actual: 5000, reason: "felt_good")
        )]
        kept.notes = [PhoneStore.Note(
            kind: "decision", summary: "Goal: 10K — no target date yet (set in app onboarding)", body: "Playbook goal: 10k.",
            importance: 3, written: Self.at(2027, 1, 3)
        )]

        func workout(_ id: UUID = UUID(), _ type: String = "running", day: Int, _ seconds: Double, meters: Double?) -> WorkoutSummary {
            WorkoutSummary(
                id: id, activityType: type, activityName: "Workout", startDate: Self.at(2027, 1, day), duration: seconds, distance: meters
            )
        }
        let briefing = PlanBriefing(
            id: "LB-TEST", today: Self.at(2027, 1, 6, 18),
            workouts: [
                workout(counted, day: 5, 1800, meters: 5000),
                // One the phone's file doesn't have yet.
                workout(fromBefore, day: 6, 1500, meters: 4000),
                workout(UUID(), "cycling", day: 6, 3600, meters: 20_000),
                // On a treadmill that gave no length.
                workout(day: 4, 1200, meters: nil),
            ],
            kept: kept,
            figures: [
                // Rated again after the app had been through it; Health gave
                // no heart rate, so the file's stays.
                counted: RunFigures(effort: 6),
                fromBefore: RunFigures(heartRate: 151.6, effort: 3),
            ],
            since: Self.at(2026, 7, 6), calendar: Self.calendar
        )

        #expect(briefing.runs == [
            .init(start: Self.at(2027, 1, 5), distance: 5000, duration: 1800, heartRate: 145, effort: 6, session: "Easy 1"),
            .init(start: Self.at(2027, 1, 6), distance: 4000, duration: 1500, heartRate: 151.6, effort: 3),
        ])
        #expect(briefing.told == ["Goal: 10K — no target date yet"])
        #expect(briefing.plan == .init(
            name: "Made-up plan", start: "2027-01-04", end: "2027-01-31", description: "Four easy weeks.",
            // As the file had it, without what the phase is for.
            outline: #"{"goals":[{"distance":"10k","name":"Meadow 10K","priority":"A","race_date":"2027-01-31","target_time":"0:55:00","type":"race"}],"phases":[{"name":"Base","weeks":[1,2,3,4]}]}"#,
            sessions: [
                .init(day: Self.at(2027, 1, 5, 7), name: "Easy 1", state: .done, reason: "ran it longer, felt good"),
                .init(day: Self.at(2027, 1, 7, 7), name: "Easy 2", state: .toCome),
            ]
        ))
        #expect(briefing.isUpdate(calendar: Self.calendar))
        #expect(briefing.since == Self.at(2026, 7, 6))
        #expect(briefing.id == "LB-TEST")
    }
}
