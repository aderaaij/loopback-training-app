//
//  WorkoutContextModels.swift
//  OpenHealthSync
//
//  Wire models for GET /api/workouts/{id}/context — the server's
//  authoritative linkage from a synced workout to the queue item it
//  fulfilled, that item's plan, and any missed-day feedback. Every key is
//  nullable: a freestyle run that never matched a queued session comes back
//  with all-null context, and feedback can outlive its (deleted) queue item.
//
//  All snake_case (workouts resource family). Timestamps are kept as Strings
//  because the backend mixes `Z` / `+00:00` suffixes and some fields carry
//  fractional seconds `.iso8601` can't parse (same issue as
//  PlanNoteModels.swift) — parse leniently via `parseServerDate`.
//
//  Marked `nonisolated` because the project defaults types to @MainActor
//  (SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor); without this the Codable
//  conformances couldn't be used from the WorkoutAPIClient actor.
//

import Foundation

nonisolated struct WorkoutContext: Decodable, Sendable {
    let workoutId: String
    let planWorkoutId: String?
    /// The athlete linked or unlinked this workout by hand. Absent on servers
    /// before 0.1.20.
    let planLinkManual: Bool?
    let queueItem: WorkoutContextQueueItem?
    let plan: WorkoutContextPlan?
    let feedback: WorkoutContextFeedback?
    /// How the workout differed from its session, and the athlete's answer.
    /// Nil when it matched; absent on servers that predate the check-in.
    let planDeviation: PlanDeviationRecord?
    /// Read apart from the rest: an analysis that can't be made sense of
    /// counts as none, and the plan card is not lost with it.
    private let readableAnalysis: FailableDecodable<WorkoutAnalysis>?
    /// Read apart for the same reason.
    private let readableStrengthAppWorkout: FailableDecodable<StrengthAppWorkout>?

    /// The server keeps analyses and has none for this workout: it sent the
    /// key, with null. False on a server that predates analyses, which sends
    /// no key, and for an analysis that is there but can't be read.
    let awaitsAnalysis: Bool

    /// What the coach wrote about this workout. Nil when there is nothing
    /// to read; absent on servers that predate it.
    var analysis: WorkoutAnalysis? {
        guard let analysis = readableAnalysis?.value, !analysis.isBlank else { return nil }
        return analysis
    }

    /// This workout came from the strength app the athlete chose, as the
    /// server tells: it keeps the choice and knows each app's workouts. Nil
    /// for any other workout, while no app is chosen, and on servers before
    /// 0.1.50.
    var strengthAppWorkout: StrengthAppWorkout? { readableStrengthAppWorkout?.value }

    /// The strength app this workout came from, when this build knows it.
    var strengthApp: StrengthApp? { strengthAppWorkout?.knownApp }

    enum CodingKeys: String, CodingKey {
        case plan, feedback
        case workoutId = "workout_id"
        case planWorkoutId = "plan_workout_id"
        case planLinkManual = "plan_link_manual"
        case queueItem = "queue_item"
        case planDeviation = "plan_deviation"
        case readableAnalysis = "analysis"
        case readableStrengthAppWorkout = "strength_app_workout"
    }

    /// Written out for `awaitsAnalysis`: an optional reads an absent key and
    /// a null alike, and those are two different servers.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        workoutId = try container.decode(String.self, forKey: .workoutId)
        planWorkoutId = try container.decodeIfPresent(String.self, forKey: .planWorkoutId)
        planLinkManual = try container.decodeIfPresent(Bool.self, forKey: .planLinkManual)
        queueItem = try container.decodeIfPresent(WorkoutContextQueueItem.self, forKey: .queueItem)
        plan = try container.decodeIfPresent(WorkoutContextPlan.self, forKey: .plan)
        feedback = try container.decodeIfPresent(WorkoutContextFeedback.self, forKey: .feedback)
        planDeviation = try container.decodeIfPresent(PlanDeviationRecord.self, forKey: .planDeviation)
        readableAnalysis = try container.decodeIfPresent(FailableDecodable<WorkoutAnalysis>.self, forKey: .readableAnalysis)
        awaitsAnalysis = try container.contains(.readableAnalysis) && container.decodeNil(forKey: .readableAnalysis)
        readableStrengthAppWorkout = try container.decodeIfPresent(
            FailableDecodable<StrengthAppWorkout>.self,
            forKey: .readableStrengthAppWorkout
        )
    }
}

/// A workout that came from the athlete's strength app, with that app's own
/// id and title for it when the server has them.
nonisolated struct StrengthAppWorkout: Decodable, Sendable, Equatable {
    /// The app's wire value, as in `StrengthApp`.
    let app: String
    let workoutId: String?
    let title: String?

    /// The app, when this build knows it.
    var knownApp: StrengthApp? { StrengthApp(rawValue: app) }

    enum CodingKeys: String, CodingKey {
        case app, title
        case workoutId = "workout_id"
    }
}

/// A workout and the planned session it counts for, as the workout list and
/// the upload response carry it, with whether the coach wrote an analysis
/// of it and how hard the athlete said it was. Everything else in those rows is ignored.
nonisolated struct WorkoutPlanLink: Decodable, Sendable {
    let id: UUID
    let planWorkoutId: UUID?
    /// The athlete made or removed the link by hand, so it is not this
    /// phone's own match.
    let planLinkManual: Bool?
    /// Absent on servers that predate analyses.
    let hasAnalysis: Bool?
    var effortScore: Double? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case effortScore = "effort_score"
        case planWorkoutId = "plan_workout_id"
        case planLinkManual = "plan_link_manual"
        case hasAnalysis = "has_analysis"
    }
}

/// The queue item this workout fulfilled. `status` is live server state
/// (e.g. "completed", "skipped"), not a snapshot from upload time.
nonisolated struct WorkoutContextQueueItem: Decodable, Sendable {
    let id: String
    let title: String?
    let description: String?
    let activityType: String?
    let status: String?
    let scheduledDate: String?
    let planId: String?
    let completedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, description, status
        case activityType = "activity_type"
        case scheduledDate = "scheduled_date"
        case planId = "plan_id"
        case completedAt = "completed_at"
    }
}

nonisolated struct WorkoutContextPlan: Decodable, Sendable {
    let id: String
    let name: String?
    let activityType: String?
    let status: String?
    let startDate: String?
    let endDate: String?

    enum CodingKeys: String, CodingKey {
        case id, name, status
        case activityType = "activity_type"
        case startDate = "start_date"
        case endDate = "end_date"
    }
}

/// Missed-day feedback keyed by the queue item; survives queue deletion.
/// `reason` / `action` are the same raw strings as MissedWorkoutReason /
/// MissedWorkoutAction, so they map straight onto those enums for display.
nonisolated struct WorkoutContextFeedback: Decodable, Sendable {
    let reason: String?
    let reasonNote: String?
    let action: String?
    let newDate: String?
    let scheduledDate: String?
    let dismissed: Bool?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case reason, action, dismissed
        case reasonNote = "reason_note"
        case newDate = "new_date"
        case scheduledDate = "scheduled_date"
        case createdAt = "created_at"
    }
}

/// Lenient ISO8601 parsing for server timestamps: `Z` or `+00:00` suffix,
/// with or without fractional seconds. Builds formatters per call so it stays
/// usable from any isolation domain.
nonisolated func parseServerDate(_ string: String?) -> Date? {
    guard let string else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    if let date = formatter.date(from: string) { return date }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: string)
}
