//
//  TrainingPlanTests.swift
//  OpenHealthSyncTests
//
//  Training plans (Models/TrainingPlanModels.swift): reading what the server
//  sends, whose metadata the coach writes freely, and working out the plan's
//  week, phase and state for a given day. Every date question is asked with
//  a calendar handed in, so no test depends on the machine's clock, time
//  zone or calendar.
//

import Foundation
import Testing
@testable import OpenHealthSync

private func makeCalendar(
    _ zone: String = "Europe/Lisbon",
    identifier: Calendar.Identifier = .gregorian,
    firstWeekday: Int = 2,
    locale: String = "en_GB"
) -> Calendar {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.locale = Locale(identifier: locale)
    calendar.firstWeekday = firstWeekday
    return calendar
}

/// A moment on the wall clock of a Gregorian `calendar`.
private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

/// The phases of the demo server's 10K plan, numbered from week 1.
private let demoPhases = """
[{"name":"Build","notes":"Volume + 10K-effort intervals","weeks":[1,2,3]},
 {"name":"Absorb","notes":"Down week","weeks":[4]},
 {"name":"Peak","notes":"Race-specific tempo","weeks":[5,6,7]},
 {"name":"Taper","notes":"Freshness","weeks":[8]}]
"""

/// The demo server's 10K plan: Monday 2 November to Sunday 27 December 2026.
private func makePlan(
    status: String = "active",
    start: String = "2026-11-02",
    end: String? = "2026-12-27",
    phases: String = "[]"
) throws -> TrainingPlan {
    let endJSON = end.map { "\"\($0)\"" } ?? "null"
    let json = """
    {"id":"50efa670-3cd5-4d74-8882-0d6a62b2afca","name":"Road to the autumn 10K","activity_type":"running",
     "status":"\(status)","start_date":"\(start)","end_date":\(endJSON),"metadata":{"phases":\(phases)}}
    """
    return try WorkoutAPIClient.decoder.decode(TrainingPlan.self, from: Data(json.utf8))
}

// MARK: - Reading plans

@Suite struct TrainingPlanDecoding {
    /// `GET /api/plans` as the demo server (0.1.35) answered it, shortened.
    private let plansJSON = """
    [
     {"id":"50efa670-3cd5-4d74-8882-0d6a62b2afca","name":"Road to the autumn 10K","activity_type":"running","status":"active",
      "start_date":"2026-11-02","end_date":"2026-12-27","description":"Eight-week 10K build.",
      "metadata":{"goals":[{"type":"race","distance":"10k","race_date":"2026-12-27","target_time":"0:55:00"},
                           {"type":"weekly_volume","unit":"km","target":31,"by_week":6}],
                  "phases":\(demoPhases),
                  "background":"Second structured block after a spring of base building.",
                  "guardrails":["No more than 5 sessions a week","Weekly volume stays under 34 km","Miss a run: don't make it up, move on"]},
      "created_at":"2026-11-30T15:25:39.008320Z","updated_at":"2026-11-30T15:25:39.008320Z",
      "progress":{"runs_total":18,"runs_completed":12,"runs_skipped":1,"runs_remaining":5},"finishable":false},
     {"id":"46d3443f-eadf-4d86-bc7f-06438e4307d6","name":"Strength × run support","activity_type":"strength","status":"active",
      "start_date":"2026-10-05","end_date":"2026-12-27","description":null,
      "metadata":{"goals":[{"type":"habit","detail":"2 strength sessions per week"}],
                  "schedule":{"days":{"fri":{"title":"Upper body + hinge (Routine B)","routineId":"demo-hevy-routine-b"},
                                      "tue":{"title":"Lower body + core (Routine A)","routineId":"demo-hevy-routine-a"}},
                              "time":"17:30","weeks":12,"timezone":"Europe/Lisbon","startDate":"2026-10-05"}},
      "created_at":"2026-11-30T15:25:38.988364Z","updated_at":"2026-11-30T15:25:38.993990Z",
      "progress":{"runs_total":24,"runs_completed":0,"runs_skipped":19,"runs_remaining":5},"finishable":false}
    ]
    """

    /// As the client reads the list: a plan that can't be read is left out.
    private func decodePlans(_ json: String) throws -> [TrainingPlan] {
        try WorkoutAPIClient.decoder
            .decode([FailableDecodable<TrainingPlan>].self, from: Data(json.utf8))
            .compactMap(\.value)
    }

    private func metadata(_ json: String) throws -> TrainingPlanMetadata {
        try JSONDecoder().decode(TrainingPlanMetadata.self, from: Data(json.utf8))
    }

    @Test func readsTheServersPlans() throws {
        let plans = try decodePlans(plansJSON)
        #expect(plans.map(\.name) == ["Road to the autumn 10K", "Strength × run support"])

        let running = try #require(plans.first)
        #expect(!running.isStrength)
        #expect(!running.isFinishable)
        #expect(running.progress?.runsTotal == 18)
        #expect(running.progress?.runsCompleted == 12)
        #expect(running.progress?.runsSkipped == 1)
        #expect(running.progress?.runsRemaining == 5)

        let metadata = try #require(running.metadata)
        #expect(metadata.guardrails?.count == 3)
        #expect(metadata.background == "Second structured block after a spring of base building.")
        // A goal with keys the app doesn't know is still a goal.
        #expect(metadata.goals?.map(\.type) == ["race", "weekly_volume"])
        #expect(metadata.goals?.first?.target?.displayString == nil)
        #expect(metadata.goals?.last?.target?.doubleValue == 31)
        #expect(metadata.goals?.last?.target?.displayString == "31")
        #expect(metadata.goals?.last?.byWeek == 6)
    }

    /// The app counts a plan's weeks from 0. This plan numbers its phases
    /// from 1, as the coach's own example does.
    @Test func phasesNumberedFromOneAreReadFromZero() throws {
        let running = try #require(decodePlans(plansJSON).first)
        #expect(running.metadata?.phases?.map(\.name) == ["Build", "Absorb", "Peak", "Taper"])
        #expect(running.metadata?.phases?.map(\.weeks) == [[0, 1, 2], [3], [4, 5, 6], [7]])
    }

    @Test func phasesAlreadyCountedFromZeroStayAsWritten() throws {
        let read = try metadata(#"{"phases":[{"name":"Intro","weeks":[0]},{"name":"Build","weeks":[1,2,3]}]}"#)
        #expect(read.phases?.map(\.weeks) == [[0], [1, 2, 3]])
    }

    /// `by_week` is in the plan's own numbering, from 1 unless its phases
    /// name a week 0. The screen read every plan as counting from 0, so a
    /// goal due by week 6 of a plan numbered from 1 showed "by week 7".
    @Test func aGoalsDueWeekIsCountedFromOne() throws {
        let fromOne = try #require(decodePlans(plansJSON).first?.metadata)
        #expect(fromOne.goals?.map { fromOne.dueWeek(of: $0) } == [nil, 6])

        let fromZero = try metadata(#"""
        {"phases":[{"name":"Intro","weeks":[0]},{"name":"Build","weeks":[1,2,3]}],
         "goals":[{"type":"weekly_volume","unit":"km","target":30,"by_week":3}]}
        """#)
        #expect(fromZero.goals?.map { fromZero.dueWeek(of: $0) } == [4])

        // Without phases there is nothing to tell by: taken as written.
        let noPhases = try metadata(#"{"goals":[{"type":"long_run","unit":"km","target":13,"by_week":5}]}"#)
        #expect(noPhases.goals?.map { noPhases.dueWeek(of: $0) } == [5])
    }

    @Test func phaseWeeksAreReadAsAListANumberOrARange() throws {
        let read = try metadata(#"{"phases":[{"name":"Base","weeks":"1-3"},{"name":"Down","weeks":4},{"name":"Later","weeks":"when ready"}]}"#)
        // A phase whose weeks can't be read is kept, without weeks.
        #expect(read.phases?.map(\.name) == ["Base", "Down", "Later"])
        #expect(read.phases?.map(\.weeks) == [[0, 1, 2], [3], []])
    }

    @Test func guardrailsWrittenAsLimitsBecomeSentences() throws {
        let read = try metadata(#"{"guardrails":{"max_weekly_km":34,"long_run_cap":"90 minutes"}}"#)
        #expect(read.guardrails == ["Long run cap: 90 minutes", "Max weekly km: 34"])
    }

    /// The coach writes metadata freely. A plan used to vanish from the app
    /// over one field in a shape it did not expect.
    @Test func aFieldInAnUnexpectedShapeCostsOnlyThatField() throws {
        let read = try metadata("""
        {"goals":[{"type":"race","target":"sub-55"},{"target":10},{"type":"volume","target":42.195,"unit":"km"}],
         "phases":"to be decided","guardrails":7,
         "athlete_context":"Morning runner, back from a calf strain."}
        """)
        // The goal without a type is left out; the others stay.
        #expect(read.goals?.map(\.type) == ["race", "volume"])
        #expect(read.goals?.first?.target?.displayString == "sub-55")
        #expect(read.goals?.first?.target?.doubleValue == nil)
        #expect(read.goals?.last?.target?.doubleValue == 42.195)
        #expect(read.phases?.count == nil)
        #expect(read.guardrails == nil)
        // Athlete context written as prose is kept as background.
        #expect(read.athleteContext?.age == nil)
        #expect(read.background == "Morning runner, back from a calf strain.")
    }

    @Test func readsAStrengthPlansWeeklyCadence() throws {
        let strength = try #require(decodePlans(plansJSON).last)
        #expect(strength.isStrength)
        let schedule = try #require(strength.metadata?.schedule)
        #expect(schedule.startDate == "2026-10-05")
        #expect(schedule.weeks == 12)
        #expect(schedule.time == "17:30")
        #expect(schedule.timezone == "Europe/Lisbon")
        #expect(schedule.days["tue"]?.routineId == "demo-hevy-routine-a")
        // Monday first, whatever order the server's object has.
        #expect(schedule.orderedDays.map(\.weekday) == ["tue", "fri"])

        let english = makeCalendar()
        #expect(schedule.summary(on: day(2026, 12, 1, in: english), calendar: english)
            == "Tue Lower body + core (Routine A) · Fri Upper body + hinge (Routine B)")
        #expect(PlanSchedule.weekdaySymbol(for: "tue", calendar: makeCalendar(locale: "nl_NL")) == "di")
        #expect(PlanSchedule.weekdaySymbol(for: "SUN", calendar: english) == "Sun")
        #expect(PlanSchedule.weekdaySymbol(for: "someday", calendar: english) == nil)
    }

    /// Sessions on their own dates (server 0.1.26 and later), with no weekly
    /// cadence: the summary names the next two.
    @Test func aPlanOfDatedSessionsNamesItsNextTwo() throws {
        let json = """
        {"startDate":"2026-11-23","weeks":2,"days":{},
         "sessions":[{"date":"2026-11-28","title":"Upper Push","routineId":null},{"date":"2026-11-24","title":"Mobility"},
                     {"date":"2026-11-26","title":"Legs"},{"date":"2026-12-01","title":"Core"}]}
        """
        let schedule = try JSONDecoder().decode(PlanSchedule.self, from: Data(json.utf8))
        let lisbon = makeCalendar()
        // Late on the 26th: that day's session still counts, the 24th's is over.
        let parts = schedule.summary(on: day(2026, 11, 26, 22, in: lisbon), calendar: lisbon).components(separatedBy: " · ")
        #expect(parts.count == 2)
        #expect(parts.first?.hasSuffix(" Legs") == true)
        #expect(parts.first?.contains("26") == true)
        #expect(parts.last?.hasSuffix(" Upper Push") == true)
        #expect(parts.last?.contains("28") == true)
        // After the last one there is nothing to name.
        #expect(schedule.summary(on: day(2026, 12, 2, in: lisbon), calendar: lisbon) == "")
    }

    /// No `progress`, `finishable` or `metadata`, and no end date.
    @Test func aPlanFromAnOlderServerStillReads() throws {
        let plans = try decodePlans("""
        [{"id":"3f978b60-e0c1-4c4e-9549-f0a03b2ee5b7","name":"Spring base block","activity_type":"running",
          "status":"completed","start_date":"2026-08-31","end_date":null}]
        """)
        let plan = try #require(plans.first)
        #expect(!plan.isFinishable)
        #expect(plan.progress?.runsTotal == nil)
        #expect(plan.metadata?.goals?.count == nil)
        let lisbon = makeCalendar()
        #expect(plan.end(in: lisbon) == nil)
        #expect(plan.totalWeeks(calendar: lisbon) == nil)
        #expect(plan.daysRemaining(on: day(2026, 9, 10, in: lisbon), calendar: lisbon) == nil)
        #expect(plan.phase(on: day(2026, 9, 10, in: lisbon), calendar: lisbon)?.name == nil)
        #expect(plan.week(on: day(2026, 9, 10, in: lisbon), calendar: lisbon) == 1)
    }

    @Test func onePlanThatCannotBeReadDoesNotTakeTheOthersWithIt() throws {
        let plans = try decodePlans("""
        [{"id":"not-an-id","name":"Broken"},
         {"id":"3f978b60-e0c1-4c4e-9549-f0a03b2ee5b7","name":"Spring base block","activity_type":"running",
          "status":"completed","start_date":"2026-08-31"}]
        """)
        #expect(plans.map(\.name) == ["Spring base block"])
    }
}

// MARK: - Weeks, phases and state

@Suite struct TrainingPlanWeeks {
    @Test func weeksCountFromThePlansFirstDay() throws {
        let lisbon = makeCalendar()
        let plan = try makePlan()
        #expect(plan.week(on: day(2026, 11, 2, in: lisbon), calendar: lisbon) == 0)
        #expect(plan.week(on: day(2026, 11, 8, 23, 59, in: lisbon), calendar: lisbon) == 0)
        #expect(plan.week(on: day(2026, 11, 9, in: lisbon), calendar: lisbon) == 1)
        #expect(plan.week(on: day(2026, 12, 27, 12, in: lisbon), calendar: lisbon) == 7)
        // Before the plan starts there is no week before the first.
        #expect(plan.week(on: day(2026, 10, 20, in: lisbon), calendar: lisbon) == 0)
        #expect(plan.totalWeeks(calendar: lisbon) == 8)
    }

    /// "Week 3/8" belongs to a plan that is running. One that is over is
    /// not in any week: a plan that ended weeks ago kept counting.
    @Test func onlyARunningPlanIsInAWeek() throws {
        let lisbon = makeCalendar()
        let running = try makePlan()
        let first = running.runningWeek(on: day(2026, 11, 2, in: lisbon), calendar: lisbon)
        #expect(first?.number == 1)
        #expect(first?.of == 8)
        #expect(running.runningWeek(on: day(2026, 12, 27, 12, in: lisbon), calendar: lisbon)?.number == 8)
        // Past its last day and not wrapped up yet: still its last week.
        let overdue = running.runningWeek(on: day(2027, 2, 1, in: lisbon), calendar: lisbon)
        #expect(overdue?.number == 8)
        #expect(overdue?.of == 8)

        let later = day(2027, 2, 1, in: lisbon)
        #expect(try makePlan(status: "completed").runningWeek(on: later, calendar: lisbon) == nil)
        #expect(try makePlan(status: "archived").runningWeek(on: later, calendar: lisbon) == nil)
        // A plan with a status of its own goes by its dates.
        let paused = try makePlan(status: "paused")
        #expect(paused.runningWeek(on: later, calendar: lisbon) == nil)
        #expect(paused.runningWeek(on: day(2026, 10, 20, in: lisbon), calendar: lisbon) == nil)
        #expect(paused.runningWeek(on: day(2026, 11, 10, in: lisbon), calendar: lisbon)?.number == 2)
        // Without an end date there is no "of".
        #expect(try makePlan(end: nil).runningWeek(on: day(2026, 11, 10, in: lisbon), calendar: lisbon) == nil)
    }

    @Test func thePhaseFollowsTheWeek() throws {
        let lisbon = makeCalendar()
        let plan = try makePlan(phases: demoPhases)
        #expect(plan.phase(on: day(2026, 11, 2, in: lisbon), calendar: lisbon)?.name == "Build")
        #expect(plan.phase(on: day(2026, 11, 22, 23, in: lisbon), calendar: lisbon)?.name == "Build")
        #expect(plan.phase(on: day(2026, 11, 23, in: lisbon), calendar: lisbon)?.name == "Absorb")
        #expect(plan.phase(on: day(2026, 12, 14, in: lisbon), calendar: lisbon)?.name == "Peak")
        #expect(plan.phase(on: day(2026, 12, 21, in: lisbon), calendar: lisbon)?.name == "Taper")
        // A week after the plan's last has no phase.
        #expect(plan.phase(on: day(2027, 1, 4, in: lisbon), calendar: lisbon)?.name == nil)
    }

    /// A plan's week is seven calendar days, not 168 hours.
    @Test func aWeekTurnsOverAtMidnightAcrossAClockChange() throws {
        let lisbon = makeCalendar()
        // Clocks go back on Sunday 25 October 2026, a day of 25 hours: late
        // that evening more than 168 hours have passed since the plan began.
        let autumn = try makePlan(start: "2026-10-19", end: nil)
        let lateSunday = day(2026, 10, 25, 23, 30, in: lisbon)
        #expect(lateSunday.timeIntervalSince(day(2026, 10, 19, in: lisbon)) > 168 * 3600)
        #expect(autumn.week(on: lateSunday, calendar: lisbon) == 0)
        #expect(autumn.week(on: day(2026, 10, 26, in: lisbon), calendar: lisbon) == 1)

        // And forward on Sunday 28 March 2027, a day of 23 hours: the next
        // Monday begins 167 hours after the plan did.
        let spring = try makePlan(start: "2027-03-22", end: nil)
        let nextMonday = day(2027, 3, 29, in: lisbon)
        #expect(nextMonday.timeIntervalSince(day(2027, 3, 22, in: lisbon)) == 167 * 3600)
        #expect(spring.week(on: day(2027, 3, 28, 23, 30, in: lisbon), calendar: lisbon) == 0)
        #expect(spring.week(on: nextMonday, calendar: lisbon) == 1)
    }

    /// The plan's weeks run from its own first day, whichever day the
    /// reader's calendar starts a week on.
    @Test func theCalendarsFirstWeekdayDoesNotMoveThePlansWeeks() throws {
        let plan = try makePlan()
        let mondayFirst = makeCalendar(firstWeekday: 2)
        let sundayFirst = makeCalendar(firstWeekday: 1, locale: "en_US")
        for offset in 0..<56 {
            let noon = day(2026, 11, 2 + offset, 12, in: mondayFirst)
            #expect(plan.week(on: noon, calendar: mondayFirst) == offset / 7)
            #expect(plan.week(on: noon, calendar: sundayFirst) == offset / 7)
        }
    }

    @Test func theSameMomentIsADifferentPlanDayElsewhere() throws {
        let plan = try makePlan()
        let moment = day(2026, 11, 9, 5, in: makeCalendar("UTC"))
        // Monday morning in Lisbon, still Sunday evening in Los Angeles.
        #expect(plan.week(on: moment, calendar: makeCalendar("Europe/Lisbon")) == 1)
        #expect(plan.week(on: moment, calendar: makeCalendar("America/Los_Angeles")) == 0)
    }

    @Test func daysRemainingCountsWholeDaysToTheLastOne() throws {
        let lisbon = makeCalendar()
        let plan = try makePlan()
        #expect(plan.daysRemaining(on: day(2026, 12, 20, 8, in: lisbon), calendar: lisbon) == 7)
        #expect(plan.daysRemaining(on: day(2026, 12, 27, 23, in: lisbon), calendar: lisbon) == 0)
        #expect(plan.daysRemaining(on: day(2026, 12, 29, in: lisbon), calendar: lisbon) == -2)
    }

    @Test func anExplicitStatusBeatsTheDates() throws {
        let lisbon = makeCalendar()
        let duringThePlan = day(2026, 11, 10, in: lisbon)
        // Active long after its end date, and before its start.
        #expect(try makePlan(status: "active").lifecycle(on: day(2027, 6, 1, in: lisbon), calendar: lisbon) == .current)
        #expect(try makePlan(status: "active").lifecycle(on: day(2026, 10, 1, in: lisbon), calendar: lisbon) == .current)
        // Wrapped up or retired while its dates still run.
        #expect(try makePlan(status: "Completed").lifecycle(on: duringThePlan, calendar: lisbon) == .completed)
        #expect(try makePlan(status: "archived").lifecycle(on: duringThePlan, calendar: lisbon) == .archived)
    }

    @Test func anyOtherStatusGoesByTheDates() throws {
        let lisbon = makeCalendar()
        let plan = try makePlan(status: "planned")
        #expect(plan.lifecycle(on: day(2026, 11, 1, 23, 59, in: lisbon), calendar: lisbon) == .upcoming)
        #expect(plan.lifecycle(on: day(2026, 11, 2, in: lisbon), calendar: lisbon) == .current)
        // The last day counts to its end.
        #expect(plan.lifecycle(on: day(2026, 12, 27, 23, 59, in: lisbon), calendar: lisbon) == .current)
        #expect(plan.lifecycle(on: day(2026, 12, 28, in: lisbon), calendar: lisbon) == .archived)
        // Without an end date a plan is never over.
        #expect(try makePlan(status: "planned", end: nil).lifecycle(on: day(2030, 1, 1, in: lisbon), calendar: lisbon) == .current)
    }
}

// MARK: - A phone that is not on the Gregorian calendar

@Suite struct ServerDaysOnAnotherCalendar {
    /// The Buddhist calendar, the default in Thailand, counts this year as
    /// 2569. The server's days are Gregorian whatever the phone is set to.
    @Test func aPlanReadsTheSameOnABuddhistCalendar() throws {
        let lisbon = makeCalendar()
        let buddhist = makeCalendar(identifier: .buddhist)
        let plan = try makePlan(status: "planned", phases: demoPhases)
        #expect(plan.start(in: buddhist) == day(2026, 11, 2, in: lisbon))
        #expect(plan.end(in: buddhist) == day(2026, 12, 27, in: lisbon))

        let tuesday = day(2026, 11, 24, 7, in: lisbon)
        #expect(plan.week(on: tuesday, calendar: buddhist) == 3)
        #expect(plan.phase(on: tuesday, calendar: buddhist)?.name == "Absorb")
        #expect(plan.daysRemaining(on: tuesday, calendar: buddhist) == 33)
        #expect(plan.totalWeeks(calendar: buddhist) == 8)
        #expect(plan.lifecycle(on: tuesday, calendar: buddhist) == .current)
    }

    /// Why server days go through `ScheduleDay.formatter`. A formatter left
    /// to follow the phone, which is what read a plan's dates and wrote the
    /// days of health uploads before, takes the phone's calendar with it.
    @Test func aFormatterThatFollowsABuddhistPhoneGetsTheYearWrong() throws {
        let lisbon = makeCalendar()
        let following = DateFormatter()
        following.locale = Locale(identifier: "en_US@calendar=buddhist")
        following.timeZone = lisbon.timeZone
        following.dateFormat = "yyyy-MM-dd"
        // The server's 2026 is read as a year of the Buddhist era…
        let misread = try #require(following.date(from: "2026-11-02"))
        #expect(lisbon.component(.year, from: misread) == 1483)
        // …and today is written as one.
        #expect(following.string(from: day(2026, 12, 2, in: lisbon)) == "2569-12-02")

        let fixed = ScheduleDay.formatter(timeZone: lisbon.timeZone)
        // Asked of the formatter itself: on a Gregorian machine the lines
        // below pass with or without the fixed locale.
        #expect(fixed.locale.identifier == "en_US_POSIX")
        #expect(fixed.calendar.identifier == .gregorian)
        #expect(fixed.date(from: "2026-11-02") == day(2026, 11, 2, in: lisbon))
        #expect(fixed.string(from: day(2026, 12, 2, in: lisbon)) == "2026-12-02")
        #expect(ScheduleDay.date(from: "2026-11-02", in: lisbon.timeZone) == day(2026, 11, 2, in: lisbon))
        #expect(ScheduleDay.date(from: "02/11/2026", in: lisbon.timeZone) == nil)
    }

    /// Where the clocks go forward at midnight, that day has no 00:00. The
    /// day is still read, as its first moment: a nil here drops the day's
    /// entries from the training calendar and the plan's sessions.
    @Test(arguments: [
        ("Atlantic/Azores", "2027-03-28"),
        ("Asia/Beirut", "2027-03-28"),
        ("Africa/Cairo", "2027-04-30"),
        ("America/Santiago", "2027-09-05"),
    ])
    func aDayWithoutAMidnightIsStillRead(zone: String, day: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        let read = try #require(ScheduleDay.date(from: day, in: timeZone))
        #expect(ScheduleDay.formatter(timeZone: timeZone).string(from: read) == day)
        // Its first moment: a second earlier is still the day before.
        #expect(ScheduleDay.formatter(timeZone: timeZone).string(from: read.addingTimeInterval(-1)) != day)
    }

    /// Reading a day makes no formatter, and has to come to what the
    /// formatter that writes the days makes of it: every day of two years,
    /// in zones either side of Greenwich, with and without a clock change,
    /// and with one at midnight.
    @Test(arguments: [
        "Europe/Lisbon", "Atlantic/Azores", "Africa/Cairo", "America/Los_Angeles",
        "America/Santiago", "Asia/Kolkata", "Australia/Lord_Howe", "Pacific/Kiritimati",
    ])
    func aDayIsReadAsTheFormatterReadsIt(zone: String) throws {
        let calendar = makeCalendar(zone)
        let formatter = ScheduleDay.formatter(timeZone: calendar.timeZone)
        for offset in 0..<731 {
            let noon = try #require(calendar.date(byAdding: .day, value: offset, to: day(2026, 1, 1, 12, in: calendar)))
            let string = formatter.string(from: noon)
            let read = ScheduleDay.date(from: string, in: calendar.timeZone)
            #expect(read == calendar.startOfDay(for: noon), "\(string)")
            // The formatter takes the second 00:00 of a day that has two.
            let hadTwoMidnights = read.map { calendar.component(.hour, from: $0.addingTimeInterval(3600)) == 0 } ?? false
            if !hadTwoMidnights { #expect(read == formatter.date(from: string), "\(string)") }
        }
    }

    @Test(arguments: ["", "race day", "2026-11", "2026-13-01", "2026-11-32", "2026-11-02T10:00:00", "2026-11-02x"])
    func whatIsNotADayIsNotRead(string: String) {
        #expect(ScheduleDay.date(from: string, in: makeCalendar().timeZone) == nil)
    }

    /// The server's periods are moments, of which the first ten characters
    /// are the day.
    @Test func aPeriodStartsOnTheDayItNames() throws {
        let json = #"{"period":"2026-11-01T00:00:00+00:00","activity_type":"running","count":3}"#
        let row = try JSONDecoder().decode(ServerWorkoutSummaryRow.self, from: Data(json.utf8))
        #expect(row.periodStart != nil)
        #expect(row.periodStart == ScheduleDay.date(from: "2026-11-01"))
    }

    /// A day string names a day in a time zone: the same string is a
    /// different moment in Lisbon and in Auckland.
    @Test func aDayStringIsReadInTheTimeZoneGiven() throws {
        let lisbon = try #require(ScheduleDay.date(from: "2026-12-02", in: makeCalendar("Europe/Lisbon").timeZone))
        let auckland = try #require(ScheduleDay.date(from: "2026-12-02", in: makeCalendar("Pacific/Auckland").timeZone))
        // Auckland is 13 hours ahead of Lisbon in December.
        #expect(lisbon.timeIntervalSince(auckland) == 13 * 3600)
    }
}

// MARK: - The progress bar

/// The bar on a plan's card: one mark per session, in the order they were
/// planned for.
@Suite struct PlanProgressBar {
    private let lisbon = makeCalendar()

    private func session(
        _ month: Int, _ dayOfMonth: Int, done: Bool = false, skipped: Bool = false
    ) -> PlanSessionProgress.Session {
        .init(day: day(2026, month, dayOfMonth, 8, in: lisbon), done: done, skipped: skipped)
    }

    private func progress(
        _ sessions: [PlanSessionProgress.Session], planIsOver: Bool = false, today: Date
    ) -> PlanSessionProgress {
        PlanSessionProgress(sessions: sessions, planIsOver: planIsOver, on: today, calendar: lisbon)
    }

    /// The bar counted: the done ones first, then every other session as
    /// still to come. A skipped run sat at the end, whichever week it was in.
    @Test func aSkippedSessionKeepsItsPlace() {
        let bar = progress(
            [session(11, 12, done: true), session(11, 5, done: true), session(11, 10, skipped: true),
             session(11, 19), session(11, 17)],
            today: day(2026, 11, 14, 12, in: lisbon)
        )
        #expect(bar.marks == [.done, .skipped, .done, .next, .upcoming])
        #expect(bar.done == 2)
        #expect(bar.total == 5)
    }

    /// Fourteen runs done and four skipped showed one segment as up next and
    /// three as still to come, on a plan with nothing left to run.
    @Test func aPlanWithNothingLeftToRunHasNothingUpNext() {
        let sessions = (1...18).map { number in
            session(11, number, done: number != 8 && number <= 15, skipped: number == 8 || number > 15)
        }
        let bar = progress(sessions, today: day(2026, 12, 12, 12, in: lisbon))
        #expect(bar.done == 14)
        #expect(bar.marks.filter { $0 == .skipped }.count == 4)
        #expect(!bar.marks.contains(.next))
        #expect(!bar.marks.contains(.upcoming))
        // Each skipped one where it was: the eighth, and the last three.
        #expect(bar.marks[6...8] == [.done, .skipped, .done])
        #expect(bar.marks.suffix(4) == [.done, .skipped, .skipped, .skipped])
    }

    @Test func aSessionWhoseDayPassedWithoutAnAnswerIsMissed() {
        let bar = progress(
            [session(11, 5, done: true), session(11, 10), session(11, 14), session(11, 17)],
            today: day(2026, 11, 14, 23, in: lisbon)
        )
        // Today's run is still to come until the day is over.
        #expect(bar.marks == [.done, .missed, .next, .upcoming])
    }

    @Test func onAPlanThatIsOverNothingIsStillToCome() {
        let bar = progress(
            [session(11, 5, done: true), session(11, 10), session(11, 12, skipped: true), session(12, 20)],
            planIsOver: true,
            today: day(2026, 11, 14, 12, in: lisbon)
        )
        #expect(bar.marks == [.done, .skipped, .skipped, .skipped])
    }

    @Test func sessionsOfOneDayKeepTheirOrderAndUndatedOnesComeLast() {
        let undated = PlanSessionProgress.Session(day: nil, done: false, skipped: false)
        let bar = progress(
            [undated, session(11, 5, skipped: true), session(11, 5, done: true), undated],
            today: day(2026, 11, 14, 12, in: lisbon)
        )
        #expect(bar.marks == [.skipped, .done, .next, .upcoming])
    }

    /// An optional session that was left out was let go, not missed: the bar
    /// draws it as it draws a skipped one. Until its day is over it is still
    /// to come, and done it is done.
    @Test func anOptionalSessionLeftOutIsLetGo() {
        func optional(_ dayOfMonth: Int, done: Bool = false) -> PlanSessionProgress.Session {
            .init(day: day(2026, 11, dayOfMonth, 8, in: lisbon), done: done, skipped: false, optional: true)
        }
        let bar = progress(
            [session(11, 9), optional(10), optional(12, done: true), optional(14), optional(17)],
            today: day(2026, 11, 14, 12, in: lisbon)
        )
        #expect(bar.marks == [.missed, .skipped, .done, .next, .upcoming])
    }

    @Test func aPlanWithoutSessionsHasNoBar() {
        let bar = progress([], today: day(2026, 11, 14, 12, in: lisbon))
        #expect(bar.total == 0)
        #expect(bar.done == 0)
    }
}
