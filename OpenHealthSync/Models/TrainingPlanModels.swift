//
//  TrainingPlanModels.swift
//  OpenHealthSync
//
//  Created by Claude on 04/04/2026.
//

import Foundation

// MARK: - Plan Lifecycle

/// Where a plan sits relative to today. Date-derived, with an explicit
/// `archived` status from the backend taking precedence.
enum PlanLifecycle: String, Sendable {
    case upcoming
    case current
    case completed
    case archived

    /// The heading over the plans in this state. Its own keys: the same
    /// words elsewhere describe one plan or one session, and a language may
    /// write a group differently.
    var label: String {
        switch self {
        case .upcoming:
            return String(localized: "plans.upcoming", defaultValue: "Upcoming",
                          comment: "Heading on the Plans screen: the training plans that haven't started yet, as a group.")
        case .current:
            return String(localized: "plans.current", defaultValue: "Current",
                          comment: "Heading on the Plans screen: the training plans that are running now, as a group.")
        case .completed:
            return String(localized: "plans.completed", defaultValue: "Completed",
                          comment: "Heading on the Plans screen: the training plans that were finished, as a group.")
        case .archived:
            return String(localized: "plans.archived", defaultValue: "Archived",
                          comment: "Heading on the Plans screen: the training plans that were retired, as a group.")
        }
    }
}

// MARK: - Training Plan

nonisolated struct TrainingPlan: Codable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let activityType: String
    let status: String
    let startDate: String
    /// Nullable on the backend — plans without a defined end date are open-ended.
    let endDate: String?
    let description: String?
    let metadata: TrainingPlanMetadata?
    let createdAt: String?
    let updatedAt: String?
    /// Queue-derived run counts. Only plan *reads* carry it (POST/PATCH
    /// responses default it to null), and strength plans — scheduled via
    /// metadata.schedule, not the queue — always report zeros.
    let progress: PlanProgress?
    /// Server-computed "offer the wrap-up flow" signal. Optional so a read
    /// that omits it can never fail-and-drop the plan via FailableDecodable —
    /// use `isFinishable`. Never derive this client-side; the rule lives on
    /// the server.
    private let finishable: Bool?
    /// The coach saved a review of this plan. Optional for the same reason,
    /// and absent from a server that predates plan reviews.
    private let reviewed: Bool?
    /// The races the plan names, soonest first, as the server lists them.
    /// Absent from a server older than 0.1.51. Use `races`.
    private let raceList: PlanRaces?

    var isFinishable: Bool { finishable ?? false }

    var races: [PlanRace] { raceList?.list ?? [] }

    var hasReview: Bool { reviewed ?? false }

    enum CodingKeys: String, CodingKey {
        case id, name, status, description, metadata, progress, finishable
        case reviewed = "has_review"
        case raceList = "races"
        case activityType = "activity_type"
        case startDate = "start_date"
        case endDate = "end_date"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    /// Parse startDate string to Date
    var start: Date? { start(in: .current) }

    var end: Date? { end(in: .current) }

    /// The plan's first day at midnight in the calendar's time zone. Read
    /// with a fixed formatter: one that follows the phone's calendar reads
    /// the server's "2026" as a year of the Buddhist era on a phone set to
    /// that calendar, five centuries back.
    func start(in calendar: Calendar) -> Date? {
        ScheduleDay.date(from: startDate, in: calendar.timeZone)
    }

    func end(in calendar: Calendar) -> Date? {
        guard let endDate else { return nil }
        return ScheduleDay.date(from: endDate, in: calendar.timeZone)
    }

    /// Current week number (0-indexed from start date)
    var currentWeek: Int? { week(on: Date()) }

    /// The plan's week that `date` falls in, counted from 0.
    func week(on date: Date, calendar: Calendar = .current) -> Int? {
        guard let start = start(in: calendar) else { return nil }
        let days = calendar.dateComponents([.day], from: start, to: date).day ?? 0
        return max(0, days / 7)
    }

    /// The week a running plan is in, counted from 1, and how many weeks
    /// it has: "Week 3/8". Nil for a plan that is over or has not begun,
    /// which is not in any week: a six-week plan that ended in October read
    /// "Week 15/6". A plan past its last day and not wrapped up yet stays
    /// in its last week.
    func runningWeek(on date: Date = Date(), calendar: Calendar = .current) -> (number: Int, of: Int)? {
        guard lifecycle(on: date, calendar: calendar) == .current,
              let week = week(on: date, calendar: calendar),
              let total = totalWeeks(calendar: calendar) else { return nil }
        return (min(week + 1, total), total)
    }

    /// Total weeks in the plan
    var totalWeeks: Int? { totalWeeks(calendar: .current) }

    func totalWeeks(calendar: Calendar) -> Int? {
        guard let start = start(in: calendar), let end = end(in: calendar) else { return nil }
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        return max(1, (days / 7) + 1)
    }

    /// Current phase based on week number
    var currentPhase: PlanPhase? { phase(on: Date()) }

    func phase(on date: Date, calendar: Calendar = .current) -> PlanPhase? {
        guard let week = week(on: date, calendar: calendar) else { return nil }
        return metadata?.phases?.first { $0.weeks.contains(week) }
    }

    /// Strength cycles are display-only plan markers (Hevy routines per
    /// weekday) — never sent to WorkoutKit / the watch.
    var isStrength: Bool {
        activityType.lowercased() == "strength"
    }

    /// Running plans carry either code.
    var isRunning: Bool {
        ["running", "run"].contains(activityType.lowercased())
    }

    /// Whole days from today until the plan's end date (0 = ends today,
    /// negative = already ended, nil = open-ended). Drives the cycle-horizon
    /// chip that cues planning the next cycle.
    var daysRemaining: Int? { daysRemaining(on: Date()) }

    func daysRemaining(on date: Date, calendar: Calendar = .current) -> Int? {
        guard let end = end(in: calendar) else { return nil }
        return calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: end)
        ).day
    }

    /// A running plan that is over: its screen is the summary of how it
    /// went. The summary speaks of runs, so a plan of another activity
    /// keeps the screen it had, and so does a strength cycle, which has no
    /// distance or goals of that kind to sum up.
    var hasSummary: Bool { hasSummary(on: Date()) }

    func hasSummary(on date: Date, calendar: Calendar = .current) -> Bool {
        guard isRunning else { return false }
        switch lifecycle(on: date, calendar: calendar) {
        case .completed, .archived: return true
        case .current, .upcoming: return false
        }
    }

    /// Bucket the plan into upcoming / current / completed / archived.
    ///
    /// An explicit backend status wins: `active` is the current plan (even if it
    /// starts tomorrow), `completed` was wrapped up via the celebration flow
    /// (even if it finished early, before its end date), and `archived` is
    /// retired (even if its dates haven't passed). For any other free-form
    /// status, dates decide: starting in the future is upcoming, a passed end
    /// date is archived, otherwise current (including open-ended plans with no
    /// end date).
    var lifecycle: PlanLifecycle { lifecycle(on: Date()) }

    func lifecycle(on date: Date, calendar: Calendar = .current) -> PlanLifecycle {
        switch status.lowercased() {
        case "active": return .current
        case "completed": return .completed
        case "archived": return .archived
        default: break
        }

        let today = calendar.startOfDay(for: date)

        if let start = start(in: calendar), today < calendar.startOfDay(for: start) {
            return .upcoming
        }
        if let end = end(in: calendar), today > calendar.startOfDay(for: end) {
            return .archived
        }
        return .current
    }
}

// MARK: - Plan Progress

/// Run counts derived from the Apple Watch queue on a plan read.
nonisolated struct PlanProgress: Codable, Sendable, Equatable {
    let runsTotal: Int
    let runsCompleted: Int
    let runsSkipped: Int
    let runsRemaining: Int

    enum CodingKeys: String, CodingKey {
        case runsTotal = "runs_total"
        case runsCompleted = "runs_completed"
        case runsSkipped = "runs_skipped"
        case runsRemaining = "runs_remaining"
    }
}

// MARK: - Plan Completion

/// Response of `POST /api/plans/{id}/complete`. `nextPlan` is another
/// already-active plan of the same activity type (soonest start first),
/// or nil when nothing is lined up — that's the "talk to your coach" nudge.
nonisolated struct PlanCompletionResponse: Codable, Sendable {
    let plan: TrainingPlan
    let nextPlan: TrainingPlan?

    enum CodingKeys: String, CodingKey {
        case plan
        case nextPlan = "next_plan"
    }
}

// MARK: - Plan Metadata

nonisolated struct TrainingPlanMetadata: Codable, Sendable {
    let goals: [PlanGoal]?
    let guardrails: [String]?
    let phases: [PlanPhase]?
    /// The plan numbers its weeks from 0: one of its phases names week 0
    /// (see `zeroBased`). Its goals count the same way.
    private let weeksFromZero: Bool
    let background: String?
    let athleteContext: AthleteContext?
    /// Weekly cadence for strength cycles. Nested camelCase even though the
    /// surrounding plan read is snake_case — the server stores it verbatim.
    let schedule: PlanSchedule?

    enum CodingKeys: String, CodingKey {
        case goals, guardrails, phases, background, schedule
        case athleteContext = "athlete_context"
    }

    /// Metadata is free-form JSON on the server — the coach writes it, and
    /// the server's own plan validator reads `guardrails` as an object while
    /// the coach's examples use a list of sentences. `fetchPlans` drops any
    /// plan that fails to decode, so a strict decode here made a whole plan
    /// vanish from the app over a field the app barely shows. Every key is
    /// decoded on its own: an unexpected shape costs that one field, never
    /// the plan.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goals = (try? c.decodeIfPresent([FailableDecodable<PlanGoal>].self, forKey: .goals))?
            .compactMap(\.value)
        let written = (try? c.decodeIfPresent([FailableDecodable<PlanPhase>].self, forKey: .phases))?
            .compactMap(\.value)
        weeksFromZero = written?.flatMap(\.weeks).min().map { $0 < 1 } ?? false
        phases = Self.zeroBased(written)
        schedule = try? c.decodeIfPresent(PlanSchedule.self, forKey: .schedule)
        athleteContext = try? c.decodeIfPresent(AthleteContext.self, forKey: .athleteContext)
        // Athlete context also arrives as plain prose; keep it as background
        // rather than lose it.
        background = (try? c.decodeIfPresent(String.self, forKey: .background))
            ?? (try? c.decodeIfPresent(String.self, forKey: .athleteContext))

        if let sentences = try? c.decodeIfPresent([String].self, forKey: .guardrails) {
            guardrails = sentences
        } else if let limits = try? c.decodeIfPresent([String: PlanGoalTarget].self, forKey: .guardrails) {
            // {"max_weekly_km": 34} → "Max weekly km: 34"
            guardrails = limits.keys.sorted().map { key in
                let label = key.replacingOccurrences(of: "_", with: " ")
                return "\(label.prefix(1).uppercased())\(label.dropFirst()): \(limits[key]?.displayString ?? "")"
            }
        } else {
            guardrails = nil
        }
    }

    /// The week a goal is to be met by, counted from 1 as the screen counts
    /// weeks. `by_week` is in the plan's own numbering: from 1 as the
    /// server and the coach's tools count, unless the plan's phases show it
    /// counts from 0. With no phases to tell by, it is taken as written.
    func dueWeek(of goal: PlanGoal) -> Int? {
        guard let week = goal.byWeek else { return nil }
        return weeksFromZero ? week + 1 : week
    }

    /// The app indexes plan weeks from 0 (`TrainingPlan.currentWeek`), but
    /// plans in the wild number their phase weeks both ways — the coach has
    /// written `[0], [1, 2, 3]` for one block and `[1], [2, 3]` for the next,
    /// and its own tool example starts at 1. A plan whose phases never mention
    /// week 0 is read as 1-based and shifted down, so the highlighted phase
    /// matches the week counter either way. (A 0-based plan with no phase
    /// covering its first week would be misread; none has turned up.)
    private static func zeroBased(_ phases: [PlanPhase]?) -> [PlanPhase]? {
        guard let phases, let first = phases.flatMap(\.weeks).min(), first >= 1 else {
            return phases
        }
        return phases.map { $0.shiftingWeeks(by: -1) }
    }
}

nonisolated struct PlanGoal: Codable, Sendable {
    let type: String
    let target: PlanGoalTarget?
    let unit: String?
    let byWeek: Int?
    let description: String?
    /// The name the server takes for the race when this goal is one (`name`,
    /// or else `race`): what ties the goal to its race in `TrainingPlan.races`.
    let raceName: String?

    var isRace: Bool { type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "race" }

    enum CodingKeys: String, CodingKey {
        case type, target, unit, description
        case byWeek = "by_week"
        case raceName = "name"
    }

    /// The coach words a goal under `description`, `detail` or `name`: its
    /// own examples use the second, and a race is given by its name.
    private enum WordingKeys: String, CodingKey {
        case detail, name, race
    }

    /// Only the type is needed for a goal to be one. The rest is read a key
    /// at a time, so a unit written as a number costs the unit, not the goal.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        target = try? c.decodeIfPresent(PlanGoalTarget.self, forKey: .target)
        unit = try? c.decodeIfPresent(String.self, forKey: .unit)
        byWeek = try? c.decodeIfPresent(Int.self, forKey: .byWeek)

        let wording = try? decoder.container(keyedBy: WordingKeys.self)
        let candidates: [String?] = [
            try? c.decodeIfPresent(String.self, forKey: .description),
            try? wording?.decodeIfPresent(String.self, forKey: .detail),
            try? wording?.decodeIfPresent(String.self, forKey: .name),
        ]
        description = candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        let names: [String?] = [
            try? wording?.decodeIfPresent(String.self, forKey: .name),
            try? wording?.decodeIfPresent(String.self, forKey: .race),
        ]
        raceName = names
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}

/// A goal target is free-form on the backend: it can be numeric (e.g. `20` km)
/// or prose (e.g. "pre-op steady pace ~6:00-6:15/km"), depending on the goal
/// type. Decoding it as a single Swift type would fail the whole plan, so it
/// accepts either shape.
nonisolated enum PlanGoalTarget: Codable, Sendable, Equatable {
    case number(Double)
    case text(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .text(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Goal target is neither a number nor a string"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        }
    }

    /// Numeric value when the target is a number, else nil.
    var doubleValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    /// Human-readable representation for display. A number follows the
    /// region ("42.195" / "42,195"), to three decimals at most: enough for
    /// a marathon in km.
    var displayString: String {
        switch self {
        case .number(let value):
            return value.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(value)) : value.formatted(upTo: 3)
        case .text(let value):
            return value
        }
    }
}

nonisolated struct PlanPhase: Codable, Sendable {
    let name: String
    let weeks: [Int]
    let volumeTargetKm: Double?
    let notes: String?

    enum CodingKeys: String, CodingKey {
        case name, weeks, notes
        case volumeTargetKm = "volume_target_km"
    }

    /// `weeks` is a list in the coach's examples, but free-form metadata also
    /// carries it as a single number or a range like "1-3". All three decode
    /// to the same list; anything else leaves the phase without weeks rather
    /// than dropping it.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        volumeTargetKm = try? c.decodeIfPresent(Double.self, forKey: .volumeTargetKm)
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)

        if let list = try? c.decode([Int].self, forKey: .weeks) {
            weeks = list
        } else if let single = try? c.decode(Int.self, forKey: .weeks) {
            weeks = [single]
        } else if let text = try? c.decode(String.self, forKey: .weeks) {
            let bounds = text.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if let first = bounds.first, let last = bounds.last, first <= last {
                weeks = Array(first...last)
            } else {
                weeks = []
            }
        } else {
            weeks = []
        }
    }

    private init(name: String, weeks: [Int], volumeTargetKm: Double?, notes: String?) {
        self.name = name
        self.weeks = weeks
        self.volumeTargetKm = volumeTargetKm
        self.notes = notes
    }

    func shiftingWeeks(by offset: Int) -> PlanPhase {
        PlanPhase(name: name, weeks: weeks.map { $0 + offset },
                  volumeTargetKm: volumeTargetKm, notes: notes)
    }
}

nonisolated struct AthleteContext: Codable, Sendable {
    let age: Int?
    let fitnessLevel: String?
    let constraints: [String]?
    let riskFactors: [String]?

    enum CodingKeys: String, CodingKey {
        case age, constraints
        case fitnessLevel = "fitness_level"
        case riskFactors = "risk_factors"
    }
}

// MARK: - Plan Workout

nonisolated struct PlanWorkout: Codable, Sendable, Identifiable {
    let id: UUID
    let activityType: String
    let title: String
    let description: String?
    let status: String
    let planId: UUID?
    let createdAt: String?
    /// Nil for legacy queue items inserted by the old backfill migration (pre ~2026-03-18).
    /// For those, fall back to WorkoutScheduleManager.scheduledDate(for:) which reads
    /// the iOS-side scheduledDateMap populated at schedule time.
    let scheduledDate: Date?
    /// The athlete may leave it out (`OptionalSession`). Nil from a server
    /// that predates optional sessions (0.1.65).
    var optional: Bool? = nil

    var isOptional: Bool { optional == true }

    enum CodingKeys: String, CodingKey {
        case id, title, description, status, optional
        case activityType = "activity_type"
        case planId = "plan_id"
        case createdAt = "created_at"
        case scheduledDate = "scheduled_date"
    }
}

// MARK: - Progress bar

/// What became of one planned session, as a plan's progress bar shows it.
nonisolated enum PlanSessionMark: Equatable, Sendable {
    /// A workout counts for it.
    case done
    /// The athlete let it go, or the plan ended without it.
    case skipped
    /// Its day passed and it is neither done nor let go.
    case missed
    /// The first one still to come.
    case next
    /// Still to come, after the next one.
    case upcoming
}

/// A plan's sessions as its progress bar draws them: one mark each, in the
/// order they were planned for. The bar used to count instead: so many
/// done, drawn first, and every other session after them as still to come.
/// A session skipped in week 2 then sat at the end of the bar, and a plan
/// with nothing left to run showed one as up next.
nonisolated struct PlanSessionProgress: Equatable, Sendable {
    struct Session: Sendable {
        let day: Date?
        let done: Bool
        let skipped: Bool
        /// The athlete may leave it out: past its day it was let go, not
        /// missed.
        var optional = false
    }

    let marks: [PlanSessionMark]

    var total: Int { marks.count }
    var done: Int { marks.filter { $0 == .done }.count }

    /// - Parameter planIsOver: nothing is still to come on a plan that is
    ///   over, so a session it left undone reads as skipped.
    init(sessions: [Session], planIsOver: Bool, on date: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: date)
        // By day, as the server listed them within a day, undated ones last.
        let ordered = sessions.enumerated().sorted { first, second in
            let (a, b) = (first.element.day ?? .distantFuture, second.element.day ?? .distantFuture)
            return a == b ? first.offset < second.offset : a < b
        }

        var marks: [PlanSessionMark] = ordered.map { _, session in
            if session.done { return .done }
            if session.skipped || planIsOver { return .skipped }
            if let day = session.day, day < today { return session.optional ? .skipped : .missed }
            return .upcoming
        }
        if let next = marks.firstIndex(of: .upcoming) {
            marks[next] = .next
        }
        self.marks = marks
    }
}

// MARK: - Resilient Decoding

/// Wraps a `Decodable` so a single failing element in an array doesn't fail the
/// whole array. Used when decoding plans, whose LLM-authored metadata can drift:
/// `JSONDecoder().decode([FailableDecodable<TrainingPlan>].self, ...)` yields
/// `nil` for any malformed element while keeping the rest. The init never throws,
/// so the surrounding unkeyed container still advances past the bad element.
nonisolated struct FailableDecodable<Wrapped: Decodable>: Decodable {
    let value: Wrapped?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        value = try? container.decode(Wrapped.self)
    }
}

extension FailableDecodable: Sendable where Wrapped: Sendable {}

/// A list read item by item: what could be read, and what was wrong with the
/// rest. The coach writes a session's date and steps as free text, and one
/// date without a time zone kept every queued session off the watch.
nonisolated struct ReadableItems<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
    let problems: [String]
    fileprivate let firstError: (any Error)?

    private struct Attempt: Decodable {
        let result: Result<Item, Error>

        init(from decoder: Decoder) throws {
            result = Result { try Item(from: decoder) }
        }
    }

    init(from decoder: Decoder) throws {
        let attempts = try decoder.singleValueContainer().decode([Attempt].self)
        var items: [Item] = []
        var problems: [String] = []
        var firstError: (any Error)?
        for attempt in attempts {
            switch attempt.result {
            case .success(let item): items.append(item)
            case .failure(let error):
                problems.append(String(describing: error))
                firstError = firstError ?? error
            }
        }
        self.firstError = firstError
        self.items = items
        self.problems = problems
    }
}

/// The same for a list that replaces what the app has: when there are items
/// and none can be read it fails to decode, so nothing is dropped for it and
/// the copy kept for offline stays.
nonisolated struct ReplacingItems<Item: Decodable & Sendable>: Decodable, Sendable {
    let list: ReadableItems<Item>

    init(from decoder: Decoder) throws {
        list = try ReadableItems(from: decoder)
        if list.items.isEmpty, let error = list.firstError { throw error }
    }
}

// MARK: - Races

/// A race a plan names, as the server lists it on a plan read (`races`,
/// Loopback Server 0.1.51 and newer). The server reads it from wherever the
/// coach wrote it in the plan's free-form metadata, so the app doesn't. A day
/// on the calendar, not a moment: the coach writes `2027-02-07`, and that is
/// the day in whichever zone the athlete is in.
nonisolated struct PlanRace: Codable, Equatable, Sendable {
    let year: Int
    let month: Int
    let day: Int
    let name: String?
    /// The race the plan builds to (priority "A"), not one on the way to it
    /// ("B").
    let isMain: Bool
    /// What the race aims for, when the coach wrote it (Loopback Server
    /// 0.1.52 and newer): the distance in metres, the finish time in
    /// seconds, the pace in seconds per km (the coach's, or the server's
    /// from the time and the distance).
    var distance: Double? = nil
    var targetTime: Double? = nil
    var targetPace: Double? = nil

    /// Nil for anything but a `yyyy-MM-dd` day, and for a day that isn't one
    /// (`2026-02-30`).
    init?(
        isoDate text: String, name: String? = nil, isMain: Bool = true,
        distance: Double? = nil, targetTime: Double? = nil, targetPace: Double? = nil
    ) {
        let parts = text.trimmingCharacters(in: .whitespaces)
            .prefix(10)
            .split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }

        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.year = year
        self.month = month
        self.day = day
        self.name = (trimmed?.isEmpty ?? true) ? nil : trimmed
        self.isMain = isMain
        // Only what can be shown: nothing, nought or less is no aim.
        self.distance = distance.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        self.targetTime = targetTime.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        self.targetPace = targetPace.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
    }

    private enum CodingKeys: String, CodingKey {
        case name, date, priority, distance
        case targetTime = "target_time"
        case targetPace = "target_pace"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let text = try c.decode(String.self, forKey: .date)
        let name = try? c.decodeIfPresent(String.self, forKey: .name)
        let priority = try? c.decodeIfPresent(String.self, forKey: .priority)
        guard let race = PlanRace(
            isoDate: text, name: name, isMain: priority == "A",
            distance: try? c.decodeIfPresent(Double.self, forKey: .distance),
            targetTime: try? c.decodeIfPresent(Double.self, forKey: .targetTime),
            targetPace: try? c.decodeIfPresent(Double.self, forKey: .targetPace)
        ) else {
            throw DecodingError.dataCorruptedError(forKey: .date, in: c, debugDescription: "Not a day: \(text)")
        }
        self = race
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(String(format: "%04d-%02d-%02d", year, month, day), forKey: .date)
        try c.encode(isMain ? "A" : "B", forKey: .priority)
        try c.encodeIfPresent(distance, forKey: .distance)
        try c.encodeIfPresent(targetTime, forKey: .targetTime)
        try c.encodeIfPresent(targetPace, forKey: .targetPace)
    }
}

/// The races of a plan read. A race that can't be read is left out rather
/// than losing the whole plan with it.
nonisolated struct PlanRaces: Codable, Sendable {
    let list: [PlanRace]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        list = ((try? container.decode([FailableDecodable<PlanRace>].self)) ?? []).compactMap(\.value)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(list)
    }
}
