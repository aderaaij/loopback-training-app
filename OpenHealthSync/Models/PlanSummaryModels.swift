//
//  PlanSummaryModels.swift
//  OpenHealthSync
//
//  How a plan went: what the server works out for `GET /api/plans/{id}/summary`
//  from the workouts and daily figures it holds, and the coach's review of
//  the plan when one was saved. The app reads it and can remove the review,
//  never write one.
//
//  Snake case with days as "yyyy-MM-dd" strings, like a plan read; distances
//  in metres and durations in seconds. `nonisolated` like the other wire
//  models, so it decodes off the main actor.
//

import Foundation

// MARK: - Wire

nonisolated struct PlanSummary: Decodable, Sendable, Equatable {
    let planId: UUID
    /// The days counted: from the plan's first day to its last, to the day
    /// it was wrapped up when that came first, or to today while it runs.
    let startDate: String
    let endDate: String
    let days: Int
    /// The count stops at today because the plan has not ended.
    let inProgress: Bool
    /// The plan's own session counts, as on a plan read.
    let sessions: PlanProgress?
    let totals: Totals
    let weeks: [Week]
    /// Nil when the plan's days hold no workout.
    let weeklyDistance: Change?
    let longestRun: Change?
    /// Nil when Health recorded none inside the plan.
    let vo2Max: Readings?
    /// Nil for a plan under two weeks, or with too few readings at an end.
    let restingHeartRate: EndsCompared?
    let setbacks: [SetbackInPlan]
    private(set) var goals: [Goal]
    /// What the athlete said when wrapping the plan up; nil when they haven't.
    let completion: Completion?
    private(set) var review: PlanReview?

    enum CodingKeys: String, CodingKey {
        case days, sessions, totals, weeks, setbacks, goals, completion, review
        case planId = "plan_id"
        case startDate = "start_date"
        case endDate = "end_date"
        case inProgress = "in_progress"
        case weeklyDistance = "weekly_distance"
        case longestRun = "longest_run"
        case vo2Max = "vo2_max"
        case restingHeartRate = "resting_heart_rate"
    }

    /// The days, the totals and the weeks are the summary; without them
    /// there is nothing to show and the decode fails. Every other part is
    /// read on its own, so a shape this build does not know costs that one
    /// card and not the screen.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planId = try c.decode(UUID.self, forKey: .planId)
        startDate = try c.decode(String.self, forKey: .startDate)
        endDate = try c.decode(String.self, forKey: .endDate)
        totals = try c.decode(Totals.self, forKey: .totals)
        weeks = try c.decode([Week].self, forKey: .weeks)
        days = (try? c.decode(Int.self, forKey: .days)) ?? 0
        inProgress = (try? c.decode(Bool.self, forKey: .inProgress)) ?? false
        sessions = try? c.decodeIfPresent(PlanProgress.self, forKey: .sessions)
        weeklyDistance = try? c.decodeIfPresent(Change.self, forKey: .weeklyDistance)
        longestRun = try? c.decodeIfPresent(Change.self, forKey: .longestRun)
        vo2Max = try? c.decodeIfPresent(Readings.self, forKey: .vo2Max)
        restingHeartRate = try? c.decodeIfPresent(EndsCompared.self, forKey: .restingHeartRate)
        setbacks = (try? c.decodeIfPresent([FailableDecodable<SetbackInPlan>].self, forKey: .setbacks))?
            .compactMap(\.value) ?? []
        goals = (try? c.decodeIfPresent([FailableDecodable<Goal>].self, forKey: .goals))?
            .compactMap(\.value) ?? []
        completion = try? c.decodeIfPresent(Completion.self, forKey: .completion)
        review = try? c.decodeIfPresent(PlanReview.self, forKey: .review)
    }

    // MARK: Parts

    nonisolated struct Totals: Decodable, Sendable, Equatable {
        /// Every workout of the plan's activity in the plan's days.
        let workouts: Int
        let distance: Double
        let duration: Double
        /// Of those: how many count for one of the plan's sessions, and how
        /// many were done besides.
        let plannedWorkouts: Int
        let extraWorkouts: Int

        enum CodingKeys: String, CodingKey {
            case workouts, distance, duration
            case plannedWorkouts = "planned_workouts"
            case extraWorkouts = "extra_workouts"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            workouts = try c.decode(Int.self, forKey: .workouts)
            distance = try c.decode(Double.self, forKey: .distance)
            duration = (try? c.decode(Double.self, forKey: .duration)) ?? 0
            plannedWorkouts = (try? c.decode(Int.self, forKey: .plannedWorkouts)) ?? 0
            extraWorkouts = (try? c.decode(Int.self, forKey: .extraWorkouts)) ?? 0
        }
    }

    /// One week of the plan. Week 1 is the seven days that begin on the
    /// plan's first day, so these are not Monday-to-Sunday weeks.
    nonisolated struct Week: Decodable, Sendable, Equatable, Identifiable {
        let week: Int
        /// False for a last week the plan's days cut short.
        let complete: Bool
        let workouts: Int
        let distance: Double

        var id: Int { week }
    }

    /// A week and the figure it had.
    nonisolated struct WeekValue: Decodable, Sendable, Equatable {
        let week: Int
        let value: Double
    }

    /// One figure in the first week that has a workout, the best week, and
    /// the last complete week.
    nonisolated struct Change: Decodable, Sendable, Equatable {
        let first: WeekValue
        let best: WeekValue
        let last: WeekValue
    }

    nonisolated struct Reading: Decodable, Sendable, Equatable {
        let date: String
        let value: Double
    }

    /// A figure that has a reading on some days: VO2 max (mL/kg/min).
    nonisolated struct Readings: Decodable, Sendable, Equatable {
        let first: Reading
        let last: Reading
        let highest: Reading
        let readings: Int
    }

    nonisolated struct Average: Decodable, Sendable, Equatable {
        let value: Double
    }

    /// Resting heart rate (bpm): the plan's first seven days against its
    /// last seven.
    nonisolated struct EndsCompared: Decodable, Sendable, Equatable {
        let first: Average
        let last: Average
    }

    nonisolated struct SetbackInPlan: Decodable, Sendable, Equatable {
        let kind: String
        let startDate: String
        /// Nil while it is still going on.
        let endDate: String?
        /// How many of its days fall inside the plan.
        let days: Int

        enum CodingKeys: String, CodingKey {
            case kind, days
            case startDate = "start_date"
            case endDate = "end_date"
        }
    }

    nonisolated struct Completion: Decodable, Sendable, Equatable {
        let completedOn: String?
        let rating: Int?
        let feedback: String?

        enum CodingKeys: String, CodingKey {
            case rating, feedback
            case completedOn = "completed_on"
        }
    }

    // MARK: Goals

    /// One of the plan's goals, with what became of it.
    nonisolated struct Goal: Decodable, Sendable, Equatable, Identifiable {
        /// Its place among the plan's goals, counted from 1.
        let position: Int
        let type: String
        let target: PlanGoalTarget?
        let unit: String?
        /// The goal in the coach's words, when it wrote any.
        let description: String?
        /// What the workouts say, for the goals they can answer.
        let measured: Measured?
        /// What the coach's review said about this goal.
        fileprivate(set) var verdict: Verdict?

        var id: Int { position }

        enum CodingKeys: String, CodingKey {
            case position, type, target, unit, description, measured
            case verdict = "outcome"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            position = try c.decode(Int.self, forKey: .position)
            type = try c.decode(String.self, forKey: .type)
            target = try? c.decodeIfPresent(PlanGoalTarget.self, forKey: .target)
            unit = try? c.decodeIfPresent(String.self, forKey: .unit)
            description = try? c.decodeIfPresent(String.self, forKey: .description)
            measured = try? c.decodeIfPresent(Measured.self, forKey: .measured)
            verdict = try? c.decodeIfPresent(Verdict.self, forKey: .verdict)
        }
    }

    nonisolated struct Measured: Decodable, Sendable, Equatable {
        /// The best the plan reached, in the goal's own unit.
        let actual: Double
        let met: Bool
        /// The week the target was first reached in, or the best week when
        /// it never was.
        let week: Int
    }

    /// An outcome this build does not know fails the decode, and the goal
    /// then shows without a verdict.
    nonisolated struct Verdict: Decodable, Sendable, Equatable {
        let outcome: Outcome
        let note: String?
    }

    nonisolated enum Outcome: String, Decodable, Sendable {
        case met, partly, missed
    }
}

// MARK: - Review

/// The coach's look back on a whole plan, written to the athlete. Its
/// verdicts on single goals are not read from here: the server puts each on
/// its goal.
nonisolated struct PlanReview: Decodable, Sendable, Equatable, CoachText {
    let headline: String?
    let summary: String
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case headline, summary
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - Reading it

nonisolated extension PlanSummary {
    /// Nothing was recorded in the plan's days.
    var isEmpty: Bool { totals.workouts == 0 }

    /// The plan had days to count. One closed before its first day has
    /// none: the server answers with no weeks, and there is nothing to look
    /// back on.
    var hasDays: Bool { !weeks.isEmpty }

    /// As it reads once the review is deleted. The coach's verdicts on the
    /// goals were part of the review and go with it.
    func withoutReview() -> PlanSummary {
        var copy = self
        copy.review = nil
        copy.goals = goals.map { goal in
            var goal = goal
            goal.verdict = nil
            return goal
        }
        return copy
    }

    /// The first and the last day counted, at midnight on this phone.
    var firstDay: Date? { ScheduleDay.date(from: startDate) }
    var lastDay: Date? { ScheduleDay.date(from: endDate) }

    /// The plan stopped before the day it was written to end on.
    func endedEarly(plannedEnd: String?) -> Bool {
        guard let plannedEnd, !inProgress else { return false }
        // Both are "yyyy-MM-dd", which sorts as the days do.
        return endDate < plannedEnd
    }

    /// The review, when there is anything in it to read.
    var shownReview: PlanReview? {
        guard let review, !review.isBlank else { return nil }
        return review
    }

    /// What the athlete said at the wrap-up, when they said anything.
    var shownCompletion: Completion? {
        guard let completion, completion.stars != nil || completion.words != nil else { return nil }
        return completion
    }
}

nonisolated extension PlanSummary.Completion {
    /// One to five; anything else is no rating.
    var stars: Int? {
        guard let rating, (1...5).contains(rating) else { return nil }
        return rating
    }

    var words: String? {
        guard let text = feedback?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    var day: Date? { completedOn.flatMap { ScheduleDay.date(from: $0) } }
}

nonisolated extension PlanSummary.Goal {
    nonisolated enum State: Sendable, Equatable {
        /// Reached: the figure says so, or the coach did.
        case met
        case partly
        case missed
        /// Nothing measured it and the coach gave no verdict.
        case open
    }

    /// A figure that reached the target settles it. Short of that the
    /// coach's verdict stands, which can say "partly" where the figure only
    /// knows yes or no; with no verdict a measured goal was not reached.
    var state: State {
        if measured?.met == true { return .met }
        if let verdict {
            switch verdict.outcome {
            case .met: return .met
            case .partly: return .partly
            case .missed: return .missed
            }
        }
        return measured == nil ? .open : .missed
    }

    /// The coach's sentence about this goal, when it wrote one.
    var note: String? {
        guard let text = verdict?.note?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

// MARK: - A goal in words

/// The line a goal is shown as, on the plan and on its summary.
nonisolated enum PlanGoalText {
    /// What the workouts say about a goal they can answer. The week of a goal
    /// that was reached is the first one that got there, while the figure is
    /// the plan's best, which may be from a later week: the two are kept
    /// apart.
    static func result(_ measured: PlanSummary.Measured, unit: String?) -> String {
        let figure = [measured.actual.formatted(upTo: 1), unit].compactMap { $0 }.joined(separator: " ")
        if measured.met {
            return String(
                localized: "Reached in week \(measured.week) · best: \(figure)",
                comment: "Under a goal of a finished plan that was reached. First the number of the plan week it was first reached in, then the best figure of the whole plan, such as '26 km' or '4', which may be from a later week."
            )
        }
        return String(
            localized: "Best: \(figure) in week \(measured.week)",
            comment: "Under a goal of a finished plan that was not reached. First the best figure, such as '22 km' or '3', then the number of the plan week it was in."
        )
    }

    /// The coach's own sentence when there is one. Otherwise what kind of
    /// goal it is and its target, as in "Weekly distance · 26 km".
    static func title(type: String, target: PlanGoalTarget?, unit: String?, description: String?) -> String {
        if let description = description?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty {
            return description
        }
        var parts = [kind(type)]
        if let target {
            parts.append([target.displayString, unit].compactMap { $0 }.joined(separator: " "))
        }
        return parts.joined(separator: " · ")
    }

    /// The kinds the server measures have a name here. Any other is a word
    /// the coach chose and is shown as it wrote it, tidied up.
    static func kind(_ type: String) -> String {
        switch type.lowercased() {
        case "weekly_volume":
            String(localized: "Weekly distance", comment: "A kind of goal in a training plan: how far to run in one week.")
        case "long_run":
            String(localized: "Long run", comment: "A kind of goal in a training plan: how far the longest single run should get.")
        case "frequency":
            String(localized: "Runs per week", comment: "A kind of goal in a training plan: how many times to run in one week.")
        default:
            type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
