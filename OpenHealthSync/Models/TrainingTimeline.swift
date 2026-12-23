//
//  TrainingTimeline.swift
//  OpenHealthSync
//
//  What the Training tab's calendar shows on which day: planned runs,
//  strength sessions and recorded workouts, with a workout left out where a
//  session's row already stands for it.
//

import Foundation
import WorkoutKit

enum TrainingTimeline {
    /// - Parameters:
    ///   - runsOffWatch: Planned runs that are missing from `scheduled`
    ///     (`WorkoutScheduleManager.runsOffWatch`).
    ///   - links: The workout that counts for a session, by the session's id,
    ///     where the server knows.
    static func itemsByDay(
        scheduled: [ScheduledWorkoutPlan],
        calendarEntries: [CalendarEntry],
        runsOffWatch: [CalendarEntry] = [],
        workouts: [WorkoutSummary],
        links: [UUID: UUID],
        calendar: Calendar = .current
    ) -> [DateComponents: [TrainingTimelineItem]] {
        var byDay: [DateComponents: [(date: Date, item: TrainingTimelineItem)]] = [:]
        func day(_ date: Date) -> DateComponents {
            calendar.dateComponents([.year, .month, .day], from: date)
        }
        func add(_ item: TrainingTimelineItem, on day: DateComponents, at date: Date) {
            byDay[day, default: []].append((date, item))
        }

        // The completed sessions a workout is held against. Their dates are
        // worked out once here: doing it for every workout anew took most of
        // the time with a few years of history.
        var linkedDays: [UUID: [DateComponents]] = [:]
        var unlinkedTimes: [Date] = []
        for plan in scheduled {
            let date = calendar.date(from: plan.date)
            add(.scheduledPlan(plan), on: day(date ?? .distantPast), at: date ?? .distantPast)
            guard plan.complete, let date else { continue }
            if let linked = links[plan.plan.id] {
                linkedDays[linked, default: []].append(day(date))
            } else {
                unlinkedTimes.append(date)
            }
        }

        // Strength sessions from the unified schedule calendar (display-only).
        // Runs from the feed are skipped: they already appear via the
        // WorkoutKit schedule above, or among those it doesn't have.
        var completedStrengthDays: Set<DateComponents> = []
        for entry in calendarEntries where entry.kind == .strength {
            let date = entry.day ?? .distantPast
            add(.strengthSession(entry), on: day(date), at: date)
            if entry.completed { completedStrengthDays.insert(day(date)) }
        }

        for entry in runsOffWatch {
            let date = entry.day ?? .distantPast
            add(.runOffWatch(entry), on: day(date), at: date)
        }

        for workout in workouts {
            let workoutDay = day(workout.startDate)
            // The server knows which workout counts for this session, so no
            // guessing. One done on another day keeps its own row there; the
            // session's row points at it.
            if linkedDays[workout.id]?.contains(workoutDay) == true { continue }
            // Otherwise a workout that starts within an hour of a completed
            // session is that session.
            if unlinkedTimes.contains(where: { abs(workout.startDate.timeIntervalSince($0)) <= 3600 }) { continue }
            // Likewise a strength workout on a day whose scheduled session is
            // completed: the session row carries the check mark and links to it.
            if workout.activityType == "traditionalStrength", completedStrengthDays.contains(workoutDay) { continue }
            add(.pastWorkout(workout), on: workoutDay, at: workout.startDate)
        }

        return byDay.mapValues { items in
            items.count == 1 ? [items[0].item] : items.sorted { $0.date < $1.date }.map(\.item)
        }
    }
}
