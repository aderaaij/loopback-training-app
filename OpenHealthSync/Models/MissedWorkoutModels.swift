//
//  MissedWorkoutModels.swift
//  OpenHealthSync
//
//  SwiftData model for tracking missed workout feedback.
//  Stores the user's reason for missing and their chosen action
//  (reschedule, adjust plan, or skip).
//

import Foundation
import SwiftData
import os

// MARK: - Enums

nonisolated enum MissedWorkoutReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case busy
    case tired
    case weather
    case soreness
    case sick
    case injured
    case motivation
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .busy:
            return String(localized: "Too busy")
        case .tired:
            return String(localized: "Tired / low energy")
        case .weather:
            return String(localized: "Weather", comment: "A reason a run was missed or went differently than planned.")
        case .soreness:
            return String(localized: "Sore / minor pain")
        case .sick:
            return String(localized: "Sick", comment: "A reason a run was missed: the athlete was ill.")
        case .injured:
            return String(localized: "Injured", comment: "A reason a run was missed: the athlete was injured.")
        case .motivation:
            return String(localized: "Not feeling it", comment: "A reason a run was missed: no motivation that day.")
        case .other:
            return String(localized: "Other", comment: "A reason a run was missed or went differently than planned: none of the ones listed.")
        }
    }

    /// The kind of setback this reason opens; nil for everything else.
    var setbackKind: SetbackKind? {
        switch self {
        case .sick: return .illness
        case .injured: return .injury
        default: return nil
        }
    }

    /// The note that goes to the server with this reason. "Other" and the
    /// setback reasons carry one; the rest explain themselves.
    func note(from text: String) -> String? {
        guard self == .other || setbackKind != nil else { return nil }
        // "Other" has always sent its note, empty or not.
        if self == .other { return text }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var emoji: String {
        switch self {
        case .busy: return "🗓️"
        case .tired: return "😴"
        case .weather: return "🌧️"
        case .soreness: return "🤕"
        case .sick: return "🤒"
        case .injured: return "🩹"
        case .motivation: return "😐"
        case .other: return "✏️"
        }
    }
}

enum MissedWorkoutAction: String, Codable, CaseIterable {
    case move
    case adjust
    case skip

    var label: String {
        switch self {
        case .move:
            return String(localized: "Rescheduled", comment: "What became of a missed run: it was moved to another day. On a small chip.")
        case .adjust:
            return String(localized: "Adjusting plan", comment: "What became of a missed run: the plan is to be changed around it. On a small chip.")
        case .skip:
            return String(localized: "Skipped", comment: "What became of a missed run: it was let go. On a small chip.")
        }
    }
}

// MARK: - SwiftData Model

@Model
final class WorkoutFeedback {
    var id: UUID
    var workoutId: UUID
    var workoutName: String
    var scheduledDate: Date
    var detectedAt: Date
    var acknowledgedAt: Date?
    var reason: MissedWorkoutReason
    var reasonNote: String?
    var action: MissedWorkoutAction
    var newDate: Date?
    var dismissed: Bool
    var synced: Bool = false
    /// The run's day on the calendar, "yyyy-MM-dd", where the check-in was
    /// filed. `scheduledDate` is a moment, and the watch holds a session by
    /// its day and its time on the clock: in another time zone the two no
    /// longer meet. Nil on a check-in from a build that didn't keep it.
    var scheduledDay: String?

    init(
        workoutId: UUID,
        workoutName: String,
        scheduledDate: Date,
        reason: MissedWorkoutReason,
        action: MissedWorkoutAction,
        reasonNote: String? = nil,
        newDate: Date? = nil,
        calendar: Calendar = .current
    ) {
        self.id = UUID()
        self.workoutId = workoutId
        self.workoutName = workoutName
        self.scheduledDate = scheduledDate
        self.detectedAt = Date()
        self.acknowledgedAt = Date()
        self.reason = reason
        self.reasonNote = reasonNote
        self.action = action
        self.newDate = newDate
        self.dismissed = false
        self.synced = false
        self.scheduledDay = Self.day(of: scheduledDate, calendar: calendar)
    }
}

extension WorkoutFeedback {
    /// Drops every check-in on this phone. For another account signing in:
    /// one that hadn't been sent yet would go to that account's coach.
    @MainActor
    static func deleteAll() {
        do {
            let context = ModelContext(try ModelContainer(for: WorkoutFeedback.self))
            try context.delete(model: WorkoutFeedback.self)
            try context.save()
        } catch {
            AppLog.sync.error("Couldn't drop the previous account's check-ins: \(String(describing: error), privacy: .public)")
        }
    }

    /// Whether this check-in settles the run scheduled on `date`. A move
    /// re-dates the run, so its check-in only covers the day it left: a moved
    /// run that's missed on its new day needs a check-in of its own. One moved
    /// ahead of time wasn't missed yet, so when the run is on that day all the
    /// same it was brought back, and missing it there is news.
    func covers(workoutId: UUID, scheduledOn date: Date, calendar: Calendar = .current) -> Bool {
        guard self.workoutId == workoutId, !(action == .move && wasFiledAheadOfTime(calendar: calendar)) else {
            return false
        }
        if let scheduledDay { return scheduledDay == Self.day(of: date, calendar: calendar) }
        // Without the day, the same time on another clock is hours away and
        // never a day.
        return calendar.isDate(scheduledDate, inSameDayAs: date)
            || abs(scheduledDate.timeIntervalSince(date)) < 14 * 3600
    }

    private static func day(of date: Date, calendar: Calendar) -> String {
        ScheduleDay.formatter(timeZone: calendar.timeZone).string(from: date)
    }

    /// `scheduledDay`, or for an older check-in the day it is here.
    func day(calendar: Calendar) -> String {
        scheduledDay ?? Self.day(of: scheduledDate, calendar: calendar)
    }

    /// Filed on or before the run's own day: a change of plans rather than a
    /// miss, since a missed run can only be checked in from the next day on.
    var wasFiledAheadOfTime: Bool { wasFiledAheadOfTime(calendar: .current) }

    private func wasFiledAheadOfTime(calendar: Calendar) -> Bool {
        guard let acknowledgedAt,
              let dayAfter = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: scheduledDate))
        else { return false }
        return acknowledgedAt < dayAfter
    }

    var payload: WorkoutFeedbackPayload {
        WorkoutFeedbackPayload(
            id: id,
            workoutId: workoutId,
            workoutName: workoutName,
            scheduledDate: scheduledDate,
            detectedAt: detectedAt,
            acknowledgedAt: acknowledgedAt,
            reason: reason.rawValue,
            reasonNote: reasonNote,
            action: action.rawValue,
            newDate: newDate,
            dismissed: dismissed
        )
    }
}

// MARK: - Several Misses in One Go

/// The missed runs one check-in goes through, as they were when it opened.
/// The detector's own list gets shorter with every run that is handled, so
/// counting along in that one would pass over every second run.
struct CheckInQueue {
    private let runs: [MissedWorkoutInfo]
    private var index = 0

    init(_ runs: [MissedWorkoutInfo]) {
        self.runs = runs
    }

    var count: Int { runs.count }
    /// Counted from one, for "2 of 3".
    var position: Int { index + 1 }
    /// Nil once every run has been handled.
    var current: MissedWorkoutInfo? { index < runs.count ? runs[index] : nil }

    mutating func advance() { index += 1 }

    func contains(_ id: UUID) -> Bool { runs.contains { $0.id == id } }
}

// MARK: - Lightweight Info for Detection

/// Non-persisted struct used by the detector to surface missed workouts to the
/// UI. Also carries a run that isn't due yet into the same sheet, when the
/// athlete moves or skips it ahead of time.
nonisolated struct MissedWorkoutInfo: Identifiable, Equatable {
    let id: UUID          // the workout plan ID
    let displayName: String
    let scheduledDate: Date

    /// Due today or later: a change of plans rather than a check-in on a miss.
    var isUpcoming: Bool {
        scheduledDate >= Calendar.current.startOfDay(for: Date())
    }

    /// Planned for a later day than today, so it can be brought forward.
    var canDoToday: Bool {
        let calendar = Calendar.current
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) else {
            return false
        }
        return scheduledDate >= tomorrow
    }

    /// The days a run can be moved to: the next 14, today included.
    static func movableDays(from now: Date = Date()) -> [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// Whether `day` is one of those and not the day the run already sits
    /// on, where moving it would change nothing.
    func canMove(to day: Date, now: Date = Date()) -> Bool {
        let calendar = Calendar.current
        return !calendar.isDate(day, inSameDayAs: scheduledDate)
            && Self.movableDays(from: now).contains { calendar.isDate($0, inSameDayAs: day) }
    }

    /// The day the picker opens on: the one after the run, or tomorrow for a
    /// missed run. A run planned further ahead than the picker reaches gets
    /// the last day there is to pick, so that the day about to be confirmed is
    /// always one that can be seen.
    func suggestedDay(now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let from = max(scheduledDate, now)
        let next = calendar.date(byAdding: .day, value: 1, to: from) ?? from
        if canMove(to: next, now: now) { return next }
        return Self.movableDays(from: now).last { canMove(to: $0, now: now) } ?? next
    }

    /// The run's own time of day on `day`. A bare day would be local
    /// midnight, which the server (bucketing by UTC date) files under the day
    /// before anywhere east of UTC. When that time has already gone by, which
    /// only today can do, it is now instead: a run moved to today is about to
    /// be done, and one planned for hours ago would be too far from the
    /// workout for the two to be matched by time.
    func time(on day: Date, now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: scheduledDate)
        let moved = calendar.date(
            bySettingHour: time.hour ?? 0,
            minute: time.minute ?? 0,
            second: 0,
            of: day
        ) ?? day
        guard calendar.isDate(day, inSameDayAs: now), moved < now else { return moved }
        // Whole minutes: the watch schedules by the minute, and the server
        // should hold the same moment.
        return calendar.date(from: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)) ?? now
    }
}
