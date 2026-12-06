//
//  RunCheckInModels.swift
//  OpenHealthSync
//
//  The check-in after a run that didn't match its planned session: the
//  reasons on offer, the entry kept on this phone, and the record as the
//  server holds it. `PlanComparison` decides whether there is anything to
//  ask about; `RunCheckInStore` does the asking.
//

import Foundation

// MARK: - Reasons

/// Why a run differed from its session. The raw value goes to the server,
/// where the coach reads it; a new one needs listing in the coach's tool
/// description (`get_recent_runs` in the server repo) and the dashboard.
nonisolated enum PlanDeviationReason: String, CaseIterable, Identifiable, Sendable {
    case pain
    case ill
    case tired
    case time
    case weather
    case tooHard = "too_hard"
    case feltGood = "felt_good"
    case company
    case route
    case makeUp = "make_up"
    case forgotToStop = "forgot_to_stop"
    case easedOff = "eased_off"
    case byFeel = "by_feel"
    case terrain
    case watchTrouble = "watch_trouble"
    case didItAnyway = "did_it_anyway"
    case other

    var id: String { rawValue }

    /// What is offered for each kind of difference, likeliest first.
    static func options(for kind: PlanDeviation.Kind) -> [PlanDeviationReason] {
        switch kind {
        case .shorter: [.pain, .ill, .tired, .time, .weather, .tooHard, .other]
        case .longer: [.feltGood, .company, .route, .makeUp, .forgotToStop, .other]
        case .different: [.easedOff, .pain, .byFeel, .terrain, .company, .watchTrouble, .didItAnyway, .other]
        }
    }

    var label: String {
        switch self {
        case .pain: "Pain or injury"
        case .ill: "Felt ill"
        case .tired: "Tired / low energy"
        case .time: "Ran out of time"
        case .weather: "Weather"
        case .tooHard: "Too hard today"
        case .feltGood: "Felt good"
        case .company: "Ran with others"
        case .route: "Route was longer"
        case .makeUp: "Making up for a missed run"
        case .forgotToStop: "Forgot to stop the watch"
        case .easedOff: "Eased off"
        case .byFeel: "Ran by feel"
        case .terrain: "Terrain or route"
        case .watchTrouble: "Watch trouble"
        case .didItAnyway: "Did it, without the watch's steps"
        case .other: "Other"
        }
    }

    var emoji: String {
        switch self {
        case .pain: "🤕"
        case .ill: "🤒"
        case .tired: "😴"
        case .time: "⏱️"
        case .weather: "🌧️"
        case .tooHard: "🥵"
        case .feltGood: "💪"
        case .company: "👥"
        case .route: "🗺️"
        case .makeUp: "➕"
        case .forgotToStop: "⌚️"
        case .easedOff: "🐢"
        case .byFeel: "🧘"
        case .terrain: "⛰️"
        case .watchTrouble: "⌚️"
        case .didItAnyway: "✅"
        case .other: "💬"
        }
    }

    /// The kind of setback this reason opens; nil for everything else.
    var setbackKind: SetbackKind? {
        switch self {
        case .pain: .injury
        case .ill: .illness
        default: nil
        }
    }

    /// The prompt in the note field once this reason is picked.
    var notePrompt: String {
        switch self {
        case .pain: "What hurts? (optional)"
        case .ill: "Symptoms (optional)"
        case .other: "What happened?"
        default: "Anything to add? (optional)"
        }
    }
}

// MARK: - Entry

/// One run that differed from its session, as this phone knows it.
nonisolated struct RunCheckIn: Codable, Identifiable, Sendable, Equatable {
    let workoutId: UUID
    var sessionId: UUID
    var sessionName: String
    /// "running", "cycling" and so on, as uploads name it.
    var activity: String
    var workoutEnd: Date
    var deviation: PlanDeviation
    /// A `PlanDeviationReason` raw value. Kept as text so an answer given
    /// with a newer build, or read back from the server, survives.
    var reason: String?
    var note: String?
    /// The server has the answer above.
    var answerSent = false
    /// A notification went out, or the question was on screen in the app.
    var notified = false
    /// Waved away on the Training tab. Still answerable from the workout.
    var dismissed = false
    /// The server holds the difference as it stands here, answered or not.
    var recorded = false

    var id: UUID { workoutId }

    var isAnswered: Bool { reason != nil }

    /// "run" where that is what it was; nobody "runs" a ride.
    var noun: String { activity == "running" ? "run" : "workout" }

    /// The answer as a line of text: "🤕 Pain or injury — “left calf”".
    var answerLine: String? {
        guard let reason else { return nil }
        let known = PlanDeviationReason(rawValue: reason)
        var line = [known?.emoji, known?.label ?? reason].compactMap(\.self).joined(separator: " ")
        if let note, !note.isEmpty { line += " — “\(note)”" }
        return line
    }
}

// MARK: - Wording

@MainActor
extension PlanDeviation {
    /// "Shorter than planned"
    var headline: String {
        switch (kind, difference) {
        case (.shorter, _): "Shorter than planned"
        case (.longer, _): "Longer than planned"
        case (.different, .pace): "Slower than planned"
        case (.different, _): "Not run as planned"
        }
    }

    var systemImage: String {
        switch (kind, difference) {
        case (.shorter, _): "arrow.down.right.circle.fill"
        case (.longer, _): "arrow.up.right.circle.fill"
        case (.different, .pace): "tortoise.circle.fill"
        case (.different, _): "arrow.triangle.branch"
        }
    }

    /// "5.20 km of 8.00 km planned", "4:34 more than the 51:00 planned".
    func summary(units: DisplayUnits) -> String {
        let about = estimated ? "about " : ""
        switch (kind, difference) {
        case (.shorter, _):
            return "\(amount(actual, units: units)) of \(about)\(amount(planned, units: units)) planned"
        case (.longer, _):
            return "\(amount(actual - planned, units: units)) more than the \(about)\(amount(planned, units: units)) planned"
        case (.different, .pace):
            return "Most of the paced steps were slower than their target"
        case (.different, _):
            return "Recorded without the session's steps"
        }
    }

    /// The question the sheet asks.
    var question: String {
        switch kind {
        case .shorter: "What cut it short?"
        case .longer: "What made you keep going?"
        case .different: "What happened?"
        }
    }

    private func amount(_ value: Double, units: DisplayUnits) -> String {
        switch measure {
        case .distance:
            return units.distance(meters: max(0, value))
        case .time:
            let total = Int(max(0, value).rounded())
            let (hours, minutes, seconds) = (total / 3600, (total % 3600) / 60, total % 60)
            return hours > 0
                ? "\(hours):\(String(format: "%02d", minutes)):\(String(format: "%02d", seconds))"
                : "\(minutes):\(String(format: "%02d", seconds))"
        }
    }
}

// MARK: - Wire

/// The record the server keeps on a workout (`plan_deviation`), as the
/// answer to sending one and inside the workout's context. Snake case, like
/// the rest of the workouts family.
nonisolated struct PlanDeviationRecord: Decodable, Sendable {
    let kind: String
    let difference: String?
    let measure: String
    let planned: Double
    let actual: Double
    let estimated: Bool?
    let stepsPlanned: Int?
    let stepsCompleted: Int?
    let sessionName: String?
    let reason: String?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case kind, difference, measure, planned, actual, estimated, reason, note
        case stepsPlanned = "steps_planned"
        case stepsCompleted = "steps_completed"
        case sessionName = "session_name"
    }

    /// Nil for a kind or measure this build doesn't know.
    var deviation: PlanDeviation? {
        guard let kind = PlanDeviation.Kind(rawValue: kind),
              let measure = PlanDeviation.Measure(rawValue: measure)
        else { return nil }
        return PlanDeviation(
            kind: kind,
            difference: difference.flatMap(PlanDeviation.Difference.init(rawValue:)),
            measure: measure,
            planned: planned,
            actual: actual,
            estimated: estimated ?? false,
            stepsPlanned: stepsPlanned,
            stepsCompleted: stepsCompleted
        )
    }
}
