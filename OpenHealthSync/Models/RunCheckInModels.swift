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
        case .pain:
            String(localized: "Pain or injury")
        case .ill:
            String(localized: "Felt ill")
        case .tired:
            String(localized: "Tired / low energy")
        case .time:
            String(localized: "Ran out of time")
        case .weather:
            String(localized: "Weather", comment: "A reason a run was missed or went differently than planned.")
        case .tooHard:
            String(localized: "Too hard today", comment: "A reason a run was cut short: the session was too hard that day.")
        case .feltGood:
            String(localized: "Felt good", comment: "A reason a run went on longer than planned.")
        case .company:
            String(localized: "Ran with others")
        case .route:
            String(localized: "Route was longer")
        case .makeUp:
            String(localized: "Making up for a missed run")
        case .forgotToStop:
            String(localized: "Forgot to stop the watch")
        case .easedOff:
            String(localized: "Eased off", comment: "A reason a run was slower than planned: the athlete held back on purpose.")
        case .byFeel:
            String(localized: "Ran by feel", comment: "A reason a run differed from its plan: run on feeling, not on the planned paces.")
        case .terrain:
            String(localized: "Terrain or route")
        case .watchTrouble:
            String(localized: "Watch trouble", comment: "A reason a run differed from its plan: a problem with the watch.")
        case .didItAnyway:
            String(localized: "Did it, without the watch's steps", comment: "A reason a run shows none of the planned steps: the session was run, but not guided by the watch.")
        case .other:
            String(localized: "Other", comment: "A reason a run was missed or went differently than planned: none of the ones listed.")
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
        case .pain: String(localized: "What hurts? (optional)")
        case .ill: String(localized: "Symptoms (optional)")
        case .other: String(localized: "What happened?")
        default: String(localized: "Anything to add? (optional)")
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

    /// A run where that is what it was; nobody "runs" a ride. The wording
    /// around it is picked whole, one sentence for a run and one for the rest.
    var isRun: Bool { activity == "running" }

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
        case (.shorter, _):
            String(localized: "Shorter than planned", comment: "How a run differed from its planned session: it was cut short. A heading.")
        case (.longer, _):
            String(localized: "Longer than planned", comment: "How a run differed from its planned session: it went on after the last step. A heading.")
        case (.different, .pace):
            String(localized: "Slower than planned", comment: "How a run differed from its planned session: the paced parts were run under their target. A heading.")
        case (.different, _):
            String(localized: "Not run as planned", comment: "How a run differed from its planned session: it has none of the session's steps. A heading.")
        }
    }

    /// "Easy 6K: shorter than planned", for a banner or a notification: the
    /// headline after the session's name, as one sentence per difference so
    /// that none is made by lowercasing the headline.
    func headline(for sessionName: String) -> String {
        switch (kind, difference) {
        case (.shorter, _):
            String(
                localized: "\(sessionName): shorter than planned",
                comment: "Title of a banner or notification about a run that was cut short. The placeholder is the planned session's name."
            )
        case (.longer, _):
            String(
                localized: "\(sessionName): longer than planned",
                comment: "Title of a banner or notification about a run that went on after its last step. The placeholder is the planned session's name."
            )
        case (.different, .pace):
            String(
                localized: "\(sessionName): slower than planned",
                comment: "Title of a banner or notification about a run whose paced parts were under their target. The placeholder is the planned session's name."
            )
        case (.different, _):
            String(
                localized: "\(sessionName): not run as planned",
                comment: "Title of a banner or notification about a run that has none of the session's steps. The placeholder is the planned session's name."
            )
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
        let goal = amount(planned, units: units)
        switch (kind, difference) {
        case (.shorter, _):
            let done = amount(actual, units: units)
            return estimated
                ? String(
                    localized: "\(done) of about \(goal) planned",
                    comment: "A run that was cut short. First placeholder: how much was run, a distance ('5.20 km') or a time ('31:40'). Second: what the session came to, which is an estimate here."
                )
                : String(
                    localized: "\(done) of \(goal) planned",
                    comment: "A run that was cut short. First placeholder: how much was run, a distance ('5.20 km') or a time ('31:40'). Second: what the session came to."
                )
        case (.longer, _):
            let extra = amount(actual - planned, units: units)
            return estimated
                ? String(
                    localized: "\(extra) more than the about \(goal) planned",
                    comment: "A run that went on after its last step. First placeholder: how much more was run, a distance ('1.20 km') or a time ('4:34'). Second: what the session came to, which is an estimate here."
                )
                : String(
                    localized: "\(extra) more than the \(goal) planned",
                    comment: "A run that went on after its last step. First placeholder: how much more was run, a distance ('1.20 km') or a time ('4:34'). Second: what the session came to."
                )
        case (.different, .pace):
            return String(localized: "Most of the paced steps were slower than their target")
        case (.different, _):
            return String(localized: "Recorded without the session's steps")
        }
    }

    /// The question the sheet asks.
    var question: String {
        switch kind {
        case .shorter: String(localized: "What cut it short?")
        case .longer: String(localized: "What made you keep going?")
        case .different: String(localized: "What happened?")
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
