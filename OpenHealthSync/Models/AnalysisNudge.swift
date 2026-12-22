//
//  AnalysisNudge.swift
//  OpenHealthSync
//
//  The notification that reminds the athlete to go through a fresh run with
//  their coach: when it goes and what it says. `Managers/AnalysisNudger.swift`
//  sends it. It follows the rule of the Analysis card on the workout's screen
//  (`AnalysisAsk`), and a tap opens that screen, where the sentence to send
//  the coach is.
//

import Foundation

nonisolated enum AnalysisNudge {
    /// `@AppStorage` key for the setting. On until switched off.
    static let notifyKey = "analysisNudgeNotifications"
    /// The key in a notification's `userInfo` that names the workout.
    static let notificationWorkoutKey = "analysisNudgeWorkoutId"

    /// How long after a workout's end the notification goes. The watch
    /// records the heart rate one and two minutes after the end, which is
    /// what the recovery figure is made of.
    static let delay: TimeInterval = 2 * 60

    /// A workout that reaches the phone later than this after its end gets
    /// no notification. The reminder is for a run still fresh in mind, and
    /// history sent again must not set off a row of them.
    static let freshFor: TimeInterval = 12 * 60 * 60

    /// How long a workout the reminder went out for counts as waiting for
    /// its analysis, in the number on the app's icon. A week: a longer
    /// backlog would only grow into a number nobody reads.
    static let badgeFor: TimeInterval = 7 * 24 * 60 * 60

    /// Worth asking the server about: a run, or any workout while a strength
    /// app is chosen, since only the server knows which workouts came from
    /// that app. Spares a request for every walk.
    static func mayBeOffered(activityType: String, strengthAppChosen: Bool) -> Bool {
        activityType == "running" || strengthAppChosen
    }

    /// When the notification for a workout goes: its end plus `delay`, or
    /// now once that has passed. Nil for not at all: it went out before, the
    /// workout is no longer fresh, or its screen would not offer to ask.
    static func sendDate(
        activityType: String,
        strengthApp: StrengthApp?,
        started: Date,
        ended: Date,
        awaitsAnalysis: Bool,
        alreadySent: Bool,
        now: Date = .now
    ) -> Date? {
        guard !alreadySent,
              now.timeIntervalSince(ended) < freshFor,
              AnalysisAsk.isOffered(
                  activityType: activityType,
                  strengthApp: strengthApp,
                  started: started,
                  awaitsAnalysis: awaitsAnalysis,
                  now: now
              )
        else { return nil }
        return max(ended.addingTimeInterval(delay), now)
    }

    /// What the workout was: the session it counts for, as the coach named
    /// it, else the strength app's title for it, else the kind of workout.
    static func name(sessionTitle: String?, strengthAppTitle: String?, activityName: String) -> String {
        for candidate in [sessionTitle, strengthAppTitle] {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }
        return activityName
    }

    /// "Easy Run · 8.21 km": the workout's name and how far it went, or how
    /// long it took when it went nowhere. Names and figures only, so it is
    /// put together here and not in the catalog.
    static func title(name: String, distance meters: Double?, duration: TimeInterval, units: DisplayUnits) -> String {
        let figure: String
        if let meters, meters > 0 {
            figure = units.distance(meters: meters)
        } else {
            figure = DurationText.compact(duration)
        }
        return "\(name) · \(figure)"
    }

    /// Under the title, for a run and a strength session alike.
    static var body: String {
        String(
            localized: "Want to go through it with your coach while it's fresh?",
            comment: "Notification shortly after a run or strength session reached the server. The title above names the workout, as 'Easy Run · 8.21 km'. A tap opens the workout with the message that asks the AI coach for an analysis."
        )
    }
}

/// The workouts the notification went out for, by id, with their end. A
/// workout is sent to the server two or three times, and a background wake
/// can start a fresh process each time, so this lives in UserDefaults.
nonisolated struct AnalysisNudgeLog {
    static let storageKey = "analysisNudgeSent"
    /// Long past `freshFor`: a workout this old gets no notification anyway.
    static let keepFor: TimeInterval = 30 * 24 * 60 * 60

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func contains(_ workoutId: UUID) -> Bool {
        stored[workoutId.uuidString] != nil
    }

    /// How many of the workouts the reminder went out for, in the last
    /// `AnalysisNudge.badgeFor`, still have no analysis: the number on the
    /// app's icon. `analysed` is what the app knows of, so a workout it
    /// hasn't heard of since counts as waiting.
    func pendingCount(excluding analysed: Set<UUID>, now: Date = .now) -> Int {
        stored.filter { id, ended in
            now.timeIntervalSince1970 - ended < AnalysisNudge.badgeFor
                && !analysed.contains(UUID(uuidString: id) ?? UUID())
        }.count
    }

    /// Remembers a workout, and forgets those too old to matter.
    func insert(_ workoutId: UUID, ended: Date, now: Date = .now) {
        var entries = stored.filter { now.timeIntervalSince1970 - $0.value < Self.keepFor }
        entries[workoutId.uuidString] = ended.timeIntervalSince1970
        defaults.set(entries, forKey: Self.storageKey)
    }

    private var stored: [String: Double] {
        defaults.dictionary(forKey: Self.storageKey) as? [String: Double] ?? [:]
    }
}
