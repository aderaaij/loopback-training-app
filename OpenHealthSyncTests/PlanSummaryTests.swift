//
//  PlanSummaryTests.swift
//  OpenHealthSyncTests
//
//  A finished plan's summary (Models/PlanSummaryModels.swift): reading what
//  the server sends, deciding what became of a goal, and the figures of the
//  Progress table (Views/PlanSummaryView.swift). The server does the adding
//  up, so nothing here checks a total.
//

import Foundation
import Testing
@testable import OpenHealthSync

/// `GET /api/plans/{id}/summary` as the demo server answered it for its
/// finished plan, shortened to three of its six weeks.
private let summaryJSON = """
{"plan_id":"f4599d81-3978-4ad1-b04e-af7485916411","name":"Spring base block","activity_type":"running","status":"completed",
 "start_date":"2026-09-07","end_date":"2026-10-18","days":42,"in_progress":false,"timezone":"UTC",
 "sessions":{"runs_total":18,"runs_completed":15,"runs_skipped":2,"runs_remaining":1},
 "totals":{"workouts":15,"distance":121200.0,"duration":46715.5,"planned_workouts":13,"extra_workouts":2,
           "longest":{"workout_id":"efe5a1c4-e385-5471-8fff-b9fed2f5f430","date":"2026-10-17","distance":11200.0}},
 "weeks":[{"week":1,"start_date":"2026-09-07","end_date":"2026-09-13","days":7,"complete":true,"workouts":3,"distance":24000.0,"duration":9156.2,"longest_distance":9600.0},
          {"week":2,"start_date":"2026-09-14","end_date":"2026-09-20","days":7,"complete":true,"workouts":0,"distance":0.0,"duration":0.0,"longest_distance":null},
          {"week":3,"start_date":"2026-09-21","end_date":"2026-09-24","days":4,"complete":false,"workouts":3,"distance":26000.0,"duration":10282.0,"longest_distance":11200.0}],
 "weekly_distance":{"first":{"week":1,"value":24000.0},"best":{"week":3,"value":26000.0},"last":{"week":2,"value":0.0}},
 "longest_run":{"first":{"week":1,"value":9600.0},"best":{"week":3,"value":11200.0},"last":{"week":2,"value":0.0}},
 "vo2_max":{"first":{"date":"2026-09-07","value":44.4},"last":{"date":"2026-10-16","value":45.2},
            "highest":{"date":"2026-10-13","value":45.3},"readings":14,"series":[{"date":"2026-09-07","value":44.4}]},
 "resting_heart_rate":{"first":{"value":55.42857142857143,"days":7},"last":{"value":54.42857142857143,"days":7}},
 "setbacks":[{"kind":"illness","severity":"mild","start_date":"2026-09-15","end_date":"2026-09-19","body_part":null,"days":5}],
 "goals":[{"position":1,"type":"weekly_volume","target":26.0,"unit":"km","by_week":6,"description":null,
           "measured":{"actual":26.0,"met":true,"week":3},"outcome":null},
          {"position":2,"type":"habit","target":null,"unit":null,"by_week":null,"description":"A run in every week of the block",
           "measured":null,"outcome":{"outcome":"partly","note":" A week without a run in the middle. "}}],
 "completion":{"completed_on":"2026-10-19","rating":4,"feedback":"Consistency was the win."},
 "review":{"headline":"A base that held","summary":"You ran 15 times.\\n\\n- **Showing up:** nearly every week",
           "goal_outcomes":[{"position":2,"outcome":"partly","note":"A week without a run in the middle."}],
           "created_at":"2026-12-12T14:22:58.663637Z","updated_at":"2026-12-12T14:22:58.663637Z"}}
"""

private func summary(_ json: String = summaryJSON) throws -> PlanSummary {
    try WorkoutAPIClient.decoder.decode(PlanSummary.self, from: Data(json.utf8))
}

/// The summary with one of its top-level values swapped for another.
private func summary(replacing key: String, with value: String) throws -> PlanSummary {
    var object = try #require(JSONSerialization.jsonObject(with: Data(summaryJSON.utf8)) as? [String: Any])
    object[key] = try JSONSerialization.jsonObject(with: Data(value.utf8), options: .fragmentsAllowed)
    return try WorkoutAPIClient.decoder.decode(PlanSummary.self, from: JSONSerialization.data(withJSONObject: object))
}

private func summaryWithout(_ keys: String...) throws -> PlanSummary {
    var object = try #require(JSONSerialization.jsonObject(with: Data(summaryJSON.utf8)) as? [String: Any])
    keys.forEach { object[$0] = nil }
    return try WorkoutAPIClient.decoder.decode(PlanSummary.self, from: JSONSerialization.data(withJSONObject: object))
}

private func goal(_ json: String) throws -> PlanSummary.Goal {
    try JSONDecoder().decode(PlanSummary.Goal.self, from: Data(json.utf8))
}

// MARK: - Reading the summary

@Suite struct PlanSummaryDecoding {
    @Test func readsTheServersSummary() throws {
        let read = try summary()
        #expect(read.startDate == "2026-09-07")
        #expect(read.endDate == "2026-10-18")
        #expect(!read.inProgress)
        #expect(!read.isEmpty)

        #expect(read.totals.workouts == 15)
        #expect(read.totals.distance == 121_200)
        #expect(read.totals.plannedWorkouts == 13)
        #expect(read.totals.extraWorkouts == 2)
        #expect(read.sessions == PlanProgress(runsTotal: 18, runsCompleted: 15, runsSkipped: 2, runsRemaining: 1))

        #expect(read.weeks.map(\.week) == [1, 2, 3])
        #expect(read.weeks.map(\.distance) == [24_000, 0, 26_000])
        #expect(read.weeks.map(\.complete) == [true, true, false])

        #expect(read.weeklyDistance?.first == PlanSummary.WeekValue(week: 1, value: 24_000))
        #expect(read.weeklyDistance?.best.week == 3)
        #expect(read.longestRun?.best.value == 11_200)
        #expect(read.vo2Max?.first.value == 44.4)
        #expect(read.vo2Max?.highest.value == 45.3)
        #expect(read.vo2Max?.readings == 14)
        #expect(read.restingHeartRate?.last.value == 54.42857142857143)

        #expect(read.setbacks.map(\.kind) == ["illness"])
        #expect(read.setbacks.first?.days == 5)
        #expect(read.setbacks.first?.endDate == "2026-09-19")

        #expect(read.completion?.stars == 4)
        #expect(read.completion?.words == "Consistency was the win.")
        #expect(read.review?.shownHeadline == "A base that held")
        #expect(read.review?.summary.hasPrefix("You ran 15 times.") == true)
    }

    @Test func readsEachGoalWithWhatBecameOfIt() throws {
        let goals = try summary().goals
        #expect(goals.map(\.position) == [1, 2])

        let volume = try #require(goals.first)
        #expect(volume.type == "weekly_volume")
        #expect(volume.target?.doubleValue == 26)
        #expect(volume.unit == "km")
        #expect(volume.measured == PlanSummary.Measured(actual: 26, met: true, week: 3))
        #expect(volume.verdict == nil)

        let habit = try #require(goals.last)
        #expect(habit.description == "A run in every week of the block")
        #expect(habit.measured == nil)
        #expect(habit.verdict?.outcome == .partly)
        #expect(habit.note == "A week without a run in the middle.")
    }

    /// The coach's copy leaves out what the athlete does not share, and a
    /// plan can simply have none of it. The app's own read has the keys.
    @Test func whatIsAbsentOrNullIsNotThere() throws {
        let absent = try summaryWithout("vo2_max", "resting_heart_rate", "setbacks", "review", "completion", "sessions")
        #expect(absent.vo2Max == nil)
        #expect(absent.restingHeartRate == nil)
        #expect(absent.setbacks.isEmpty)
        #expect(absent.review == nil)
        #expect(absent.shownReview == nil)
        #expect(absent.completion == nil)
        #expect(absent.sessions == nil)
        // The figures themselves are untouched.
        #expect(absent.totals.workouts == 15)

        let empty = try summary(replacing: "weekly_distance", with: "null")
        #expect(empty.weeklyDistance == nil)
        #expect(empty.longestRun != nil)
    }

    @Test func aPartInAShapeThisBuildDoesNotKnowCostsOnlyThatPart() throws {
        let read = try summary(replacing: "vo2_max", with: #"{"first": 44.4, "last": 45.2}"#)
        #expect(read.vo2Max == nil)
        #expect(read.weeklyDistance != nil)
        #expect(read.goals.count == 2)

        // One goal that can't be read is left out; a verdict in a word not
        // known here leaves the goal without one.
        let goals = try summary(replacing: "goals", with: """
        [{"type":"long_run"},
         {"position":2,"type":"habit","description":"Stretch after every run","outcome":{"outcome":"smashed","note":"Every time."}},
         {"position":3,"type":"long_run","target":"a long one","unit":13}]
        """).goals
        #expect(goals.map(\.position) == [2, 3])
        #expect(goals.first?.verdict == nil)
        #expect(goals.first?.state == .open)
        #expect(goals.last?.target?.displayString == "a long one")
        #expect(goals.last?.unit == nil)
    }

    @Test func withoutItsDaysOrTotalsThereIsNoSummary() {
        #expect(throws: (any Error).self) { try summaryWithout("totals") }
        #expect(throws: (any Error).self) { try summaryWithout("weeks") }
        #expect(throws: (any Error).self) { try summaryWithout("start_date") }
    }

    @Test func aPlanNobodyRanInIsEmpty() throws {
        let read = try summary(replacing: "totals", with: #"{"workouts":0,"distance":0,"duration":0,"planned_workouts":0,"extra_workouts":0,"longest":null}"#)
        #expect(read.isEmpty)
    }
}

// MARK: - What the summary says

@Suite struct PlanSummaryReading {
    @Test func aGoalsStateFollowsTheFigureThenTheCoach() throws {
        let measured = #""measured":{"actual":26,"met":true,"week":4}"#
        let short = #""measured":{"actual":22,"met":false,"week":5}"#
        func verdict(_ outcome: String) -> String { #""outcome":{"outcome":"\#(outcome)","note":null}"# }
        func state(_ parts: String...) throws -> PlanSummary.Goal.State {
            try goal(#"{"position":1,"type":"weekly_volume","target":26,"unit":"km","# + parts.joined(separator: ",") + "}").state
        }

        // A figure that got there settles it, whatever else is said.
        #expect(try state(measured) == .met)
        #expect(try state(measured, verdict("missed")) == .met)
        // Short of the target, the coach's word stands.
        #expect(try state(short, verdict("partly")) == .partly)
        #expect(try state(short, verdict("met")) == .met)
        #expect(try state(short) == .missed)
        // Nothing measured: the coach's word, or nothing yet.
        #expect(try state(#""measured":null"#, verdict("met")) == .met)
        #expect(try state(#""measured":null"#, verdict("missed")) == .missed)
        #expect(try state(#""measured":null"#) == .open)
    }

    /// Deleting the review takes the coach's verdicts on the goals with it,
    /// and leaves every figure where it was.
    @Test func withoutItsReviewTheSummaryKeepsItsFigures() throws {
        let read = try summary()
        #expect(read.shownReview != nil)
        #expect(read.goals[1].state == .partly)

        let bare = read.withoutReview()
        #expect(bare.review == nil)
        #expect(bare.goals.allSatisfy { $0.verdict == nil })
        // The coach's word was all the second goal had; the first is measured.
        #expect(bare.goals.map(\.state) == [.met, .open])
        #expect(bare.totals == read.totals)
        #expect(bare.weeks == read.weeks)
        #expect(bare.completion == read.completion)
    }

    /// A plan closed before its first day: the server answers with no days
    /// and no weeks, and there is nothing to look back on.
    @Test func aPlanThatNeverBeganHasNoDays() throws {
        #expect(try summary().hasDays)

        let unbegun = try summary("""
        {"plan_id":"f4599d81-3978-4ad1-b04e-af7485916411","start_date":"2026-12-22","end_date":"2026-12-12",
         "days":0,"in_progress":false,
         "totals":{"workouts":0,"distance":0.0,"duration":0.0,"planned_workouts":0,"extra_workouts":0,"longest":null},
         "weeks":[],"weekly_distance":null,"longest_run":null,"setbacks":[],
         "goals":[{"position":1,"type":"weekly_volume","target":30.0,"unit":"km","by_week":null,"description":null,
                   "measured":null,"outcome":null}],
         "completion":null,"review":null}
        """)
        #expect(!unbegun.hasDays)
        #expect(unbegun.isEmpty)
    }

    @Test func aPlanEndedEarlyWhenItsDaysStopBeforeItsEndDate() throws {
        let read = try summary()
        #expect(read.endedEarly(plannedEnd: "2026-11-01"))
        #expect(!read.endedEarly(plannedEnd: "2026-10-18"))
        // Wrapped up late: its own end date, which is not early.
        #expect(!read.endedEarly(plannedEnd: "2026-10-04"))
        #expect(!read.endedEarly(plannedEnd: nil))

        // Still counting: nothing has ended.
        let running = try summary(replacing: "in_progress", with: "true")
        #expect(!running.endedEarly(plannedEnd: "2026-11-01"))
    }

    @Test func theWrapUpShowsOnlyWhenSomethingWasSaid() throws {
        #expect(try summary().shownCompletion?.stars == 4)

        let bare = try summary(replacing: "completion", with: #"{"completed_on":"2026-10-19","rating":null,"feedback":"  "}"#)
        #expect(bare.completion != nil)
        #expect(bare.shownCompletion == nil)

        // A rating outside one to five is no rating.
        let odd = try summary(replacing: "completion", with: #"{"completed_on":null,"rating":9,"feedback":"Good block."}"#)
        #expect(odd.shownCompletion?.stars == nil)
        #expect(odd.shownCompletion?.words == "Good block.")
        #expect(odd.shownCompletion?.day == nil)
    }

    @Test func aReviewWithNothingInItIsNotShown() throws {
        let blank = try summary(replacing: "review", with: #"{"headline":" ","summary":"  \n","created_at":null,"updated_at":null}"#)
        #expect(blank.review != nil)
        #expect(blank.shownReview == nil)
    }

    @Test func aReviewKnowsWhenItWasChanged() throws {
        let fresh = try #require(try summary().review)
        #expect(fresh.written != nil)
        #expect(fresh.changed == nil)

        let rewritten = try #require(try summary(replacing: "review", with: """
        {"headline":null,"summary":"Looked at again.","created_at":"2026-12-12T14:22:58Z","updated_at":"2026-12-14T09:00:00Z"}
        """).review)
        #expect(rewritten.shownHeadline == nil)
        #expect(rewritten.changed != nil)
    }
}

// MARK: - A goal in words

@Suite struct PlanGoalWording {
    private func goals(_ json: String) throws -> [PlanGoal] {
        try JSONDecoder().decode([FailableDecodable<PlanGoal>].self, from: Data(json.utf8)).compactMap(\.value)
    }

    /// The coach's own examples put a goal's sentence under `detail`, and a
    /// race is given by its name. Both showed as the bare type before.
    @Test func aGoalsSentenceIsReadUnderAnyOfItsThreeKeys() throws {
        let read = try goals("""
        [{"type":"quality_effort","detail":"Thursday sessions land at effort 7-8"},
         {"type":"event","name":"Lisbon half marathon","date":"2027-03-14"},
         {"type":"decision","description":"Decide on an autumn race","detail":"not this one"},
         {"type":"habit","description":"  ","detail":"Stretch after every run"},
         {"type":"weekly_volume","target":30,"unit":"km","by_week":4}]
        """)
        #expect(read.map(\.description) == [
            "Thursday sessions land at effort 7-8",
            "Lisbon half marathon",
            "Decide on an autumn race",
            "Stretch after every run",
            nil,
        ])
        #expect(read.last?.byWeek == 4)
    }

    @Test func aGoalWithAnOddUnitKeepsEverythingElse() throws {
        let read = try goals(#"[{"type":"long_run","target":13,"unit":5,"by_week":"soon"}]"#)
        #expect(read.count == 1)
        #expect(read.first?.target?.doubleValue == 13)
        #expect(read.first?.unit == nil)
        #expect(read.first?.byWeek == nil)
    }

    @Test func theLineIsTheCoachsSentenceOrTheKindAndItsTarget() {
        #expect(PlanGoalText.title(type: "habit", target: nil, unit: nil, description: " A run in every week ") == "A run in every week")
        // A kind the coach made up is shown as it wrote it, tidied.
        #expect(PlanGoalText.title(type: "return_to", target: .text("easy 5 km"), unit: nil, description: nil) == "Return To · easy 5 km")
        #expect(PlanGoalText.title(type: "decision", target: nil, unit: nil, description: "") == "Decision")
        // A measured kind has a name of its own, then its target.
        let volume = PlanGoalText.title(type: "weekly_volume", target: .number(26), unit: "km", description: nil)
        #expect(volume.hasSuffix(" · 26 km"))
        #expect(!volume.contains("_"))
    }
}

// MARK: - Plans in the list

@Suite struct PlanSummaryEntry {
    private func plan(status: String, activity: String = "running", end: String? = "2026-10-18", extra: String = "") throws -> TrainingPlan {
        let endJSON = end.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"id":"f4599d81-3978-4ad1-b04e-af7485916411","name":"Spring base block","activity_type":"\(activity)",
         "status":"\(status)","start_date":"2026-09-07","end_date":\(endJSON)\(extra)}
        """
        return try WorkoutAPIClient.decoder.decode(TrainingPlan.self, from: Data(json.utf8))
    }

    private var december: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 12))!
    }

    @Test func everyFinishedRunningPlanHasASummary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!

        #expect(try plan(status: "completed").hasSummary(on: december, calendar: calendar))
        #expect(try plan(status: "archived").hasSummary(on: december, calendar: calendar))
        // Cut short, with its end date still ahead.
        #expect(try plan(status: "completed", end: "2027-02-01").hasSummary(on: december, calendar: calendar))
        // Any other status whose dates have passed.
        #expect(try plan(status: "abandoned").hasSummary(on: december, calendar: calendar))

        // The other code a running plan can carry.
        #expect(try plan(status: "completed", activity: "run").hasSummary(on: december, calendar: calendar))

        // Still running or not started: the plan's own screen.
        #expect(try !plan(status: "active").hasSummary(on: december, calendar: calendar))
        #expect(try !plan(status: "active", end: nil).hasSummary(on: december, calendar: calendar))
        // The summary speaks of runs, so no other activity gets it.
        #expect(try !plan(status: "completed", activity: "strength").hasSummary(on: december, calendar: calendar))
        #expect(try !plan(status: "completed", activity: "cycling").hasSummary(on: december, calendar: calendar))
    }

    @Test func aPlanSaysWhetherTheCoachReviewedIt() throws {
        #expect(try plan(status: "completed", extra: #","has_review":true"#).hasReview)
        #expect(try !plan(status: "completed", extra: #","has_review":false"#).hasReview)
        // A server from before reviews sends nothing, and the plan still reads.
        #expect(try !plan(status: "completed").hasReview)
    }
}

// MARK: - The Progress table

@MainActor
@Suite struct PlanProgressRows {
    private func row(start: Double, decimals: Int = 1, lowerIsBetter: Bool = false, firm: Bool = true) -> PlanProgressRow {
        PlanProgressRow(id: "row", label: "Row", unit: nil, start: start, best: nil, end: start,
                        decimals: decimals, lowerIsBetter: lowerIsBetter, firm: firm)
    }

    /// 24.04 and 25.96 are written 24.0 and 26.0. The change beside them is
    /// between what is written.
    @Test func theChangeIsBetweenTheFiguresAsWritten() {
        let distance = row(start: 24.04)
        #expect(distance.change(to: 25.96) == 2.0)
        #expect(distance.change(to: 24.01) == 0)
        #expect(distance.change(to: 19.0) == -5.0)

        let heartRate = row(start: 55.43, decimals: 0, lowerIsBetter: true)
        #expect(heartRate.change(to: 54.43) == -1)
        #expect(heartRate.change(to: 55.2) == 0)
    }

    @Test func betterIsUpExceptWhereLowerIsTheGain() {
        let distance = row(start: 24)
        #expect(distance.direction(to: 26) == .better)
        #expect(distance.direction(to: 19) == .worse)
        #expect(distance.direction(to: 24.02) == .same)

        let heartRate = row(start: 55, decimals: 0, lowerIsBetter: true)
        #expect(heartRate.direction(to: 53) == .better)
        #expect(heartRate.direction(to: 58) == .worse)
    }

    /// Two readings of VO2 max are not a trend: the change shows, uncoloured.
    @Test func aFigureOnTooFewReadingsClaimsNothing() {
        let thin = row(start: 44.4, firm: false)
        #expect(thin.change(to: 45.2) == 0.8)
        #expect(thin.direction(to: 45.2) == .same)
    }

    @Test func theChangeIsWrittenWithItsSign() {
        let distance = row(start: 24)
        let english = Locale(identifier: "en_US")
        #expect(distance.changeText(to: 26, locale: english) == "+2.0")
        #expect(distance.changeText(to: 24, locale: english) == "0.0")
        #expect(distance.changeText(to: 19, locale: english) == "-5.0")
        #expect(distance.changeText(to: 26, locale: Locale(identifier: "nl_NL")) == "+2,0")
    }

    /// A figure halfway between two steps is written one way only: 52.5 is
    /// 53, and the change beside it is counted from 53.
    @Test func aFigureAndItsChangeRoundTheSameWay() {
        let english = Locale(identifier: "en_US")
        let heartRate = row(start: 52.5, decimals: 0, lowerIsBetter: true)
        #expect(heartRate.text(52.5, locale: english) == "53")
        #expect(heartRate.changeText(to: 50, locale: english) == "-3")

        let distance = row(start: 24.25)
        #expect(distance.text(24.25, locale: english) == "24.3")
        #expect(distance.text(26.25, locale: english) == "26.3")
        #expect(distance.changeText(to: 26.25, locale: english) == "+2.0")
    }

    @Test func theRowsAreTheFiguresTheSummaryHas() throws {
        let rows = PlanProgressRow.rows(for: try summary(), units: .metric)
        #expect(rows.map(\.id) == ["weekly-distance", "longest-run", "vo2-max", "resting-heart-rate"])

        let distance = try #require(rows.first)
        #expect((distance.start, distance.best, distance.end) == (24, 26, 0))
        #expect(distance.unit == "km")

        let vo2 = rows[2]
        #expect((vo2.start, vo2.best, vo2.end) == (44.4, 45.3, 45.2))
        #expect(vo2.firm)

        // No "best" for resting heart rate, and a drop is the gain.
        let resting = rows[3]
        #expect(resting.best == nil)
        #expect(resting.lowerIsBetter)
        #expect(resting.direction(to: resting.end) == .better)
        #expect(resting.text(resting.end) == "54")
    }

    @Test func distancesFollowTheAthletesUnit() throws {
        let miles = try #require(PlanProgressRow.rows(for: try summary(), units: .imperial).first)
        #expect(miles.unit == "mi")
        #expect(abs(miles.start - 14.913) < 0.001)
    }

    @Test func aSummaryWithoutAFigureHasNoRowForIt() throws {
        let bare = try summaryWithout("vo2_max", "resting_heart_rate")
        #expect(PlanProgressRow.rows(for: bare, units: .metric).map(\.id) == ["weekly-distance", "longest-run"])

        let thin = try summary(replacing: "vo2_max", with: """
        {"first":{"date":"2026-09-07","value":44.4},"last":{"date":"2026-09-20","value":45.0},
         "highest":{"date":"2026-09-20","value":45.0},"readings":2,"series":[]}
        """)
        let vo2 = try #require(PlanProgressRow.rows(for: thin, units: .metric).first { $0.id == "vo2-max" })
        #expect(!vo2.firm)
    }
}
