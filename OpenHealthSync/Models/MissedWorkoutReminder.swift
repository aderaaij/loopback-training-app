//
//  MissedWorkoutReminder.swift
//  OpenHealthSync
//
//  When the notification about a missed workout goes, and what it says.
//

import Foundation

nonisolated enum MissedWorkoutReminder {
    /// The next time the clock reads `hour`, today or tomorrow.
    static func fireDate(hour: Int, after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0), matchingPolicy: .nextTime)
    }

    /// Names the workout's day as it is called when the notification shows,
    /// not when it is written: a run missed on Monday and noticed on Tuesday
    /// evening is asked about on Wednesday, and that is not "yesterday".
    static func body(for workout: MissedWorkoutInfo, firing: Date) -> String {
        String(
            localized: "You had \(workout.displayName) scheduled \(IntentPhrasing.whenPast(workout.scheduledDate, now: firing)) — want to check in?",
            comment: "Notification. First placeholder: the name of a workout. Second: the day it was planned for, as 'yesterday' or 'on Thursday'."
        )
    }
}
