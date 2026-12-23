//
//  MissedWorkoutDetector.swift
//  OpenHealthSync
//
//  Compares scheduled workouts against the current date to detect
//  missed (past-due, incomplete) workouts. Filters out workouts
//  already checked in for their current date in SwiftData.
//

import Foundation
import SwiftUI
import SwiftData
import WorkoutKit
import os

extension MissedWorkoutBadge.Session {
    init(_ scheduled: ScheduledWorkoutPlan, calendar: Calendar) {
        self.init(
            id: scheduled.plan.id, name: scheduled.plan.displayTitle,
            date: calendar.date(from: scheduled.date), isDone: scheduled.complete
        )
    }
}

/// The missed workouts a notification asks about, as they were when it was
/// tapped.
struct CheckInQuestion: Identifiable {
    let id = UUID()
    let workouts: [MissedWorkoutInfo]
    /// "Pick another day…" was tapped: the days come up at once.
    let pickingDay: Bool
}

@MainActor
@Observable
class MissedWorkoutDetector {
    /// Every change goes on to the number on the app's icon, so that the two
    /// agree whichever way a workout was settled.
    var missedWorkouts: [MissedWorkoutInfo] = [] {
        didSet { badge?.show(missedWorkouts) }
    }

    @ObservationIgnored weak var scheduleManager: WorkoutScheduleManager?
    /// Signed out, nothing is missed: the watch's schedule may still hold
    /// the runs of the account that left.
    @ObservationIgnored var isSignedIn: () -> Bool = { false }
    @ObservationIgnored var badge: AppIconBadge?

    /// A check-in is on screen. The list is what keeps it there, so it then
    /// only gets shorter by the runs the check-in reports as handled; the
    /// number on the icon doesn't wait.
    @ObservationIgnored var isCheckingIn = false {
        didSet { if oldValue, !isCheckingIn { refresh() } }
    }

    /// The check-in a notification asked for. The tab view shows it.
    var asking: CheckInQuestion?

    /// Puts the question on screen, unless one already is.
    func ask(about workouts: [MissedWorkoutInfo], pickingDay: Bool = false) {
        guard !workouts.isEmpty, !isCheckingIn else { return }
        asking = CheckInQuestion(workouts: workouts, pickingDay: pickingDay)
    }

    /// A workout got its reason from the notification. The list may not have
    /// been made yet, and an empty one then says nothing about the others.
    func settle(_ id: UUID) {
        // The same question may still be open in the app.
        if asking?.workouts.map(\.id) == [id] { asking = nil }
        if isMissed(workoutId: id) {
            missedWorkouts.removeAll { $0.id == id }
        } else {
            badge?.takeOff(id)
        }
    }

    /// Looks for missed workouts in the schedule as it was last read. Called
    /// each time it has been, in the background too. Does nothing until it is
    /// known which sessions a workout counts for: without that, one linked by
    /// hand looks missed.
    func refresh() {
        guard isSignedIn() else {
            missedWorkouts = []
            return
        }
        guard let scheduleManager, scheduleManager.didLoadScheduledWorkouts,
              scheduleManager.knowsSessionLinks,
              let found = missed(in: scheduleManager.scheduledWorkouts) else { return }
        if isCheckingIn {
            badge?.show(found)
        } else {
            missedWorkouts = found
        }
    }

    /// Nil when the check-ins can't be read, which is not the same as there
    /// being none.
    private func missed(in scheduled: [ScheduledWorkoutPlan]) -> [MissedWorkoutInfo]? {
        let calendar = Calendar.current
        let sessions = scheduled.map { MissedWorkoutBadge.Session($0, calendar: calendar) }
        do {
            let checkIns = try feedbackContext().fetch(FetchDescriptor<WorkoutFeedback>())
            return MissedWorkoutBadge.missed(in: sessions, now: Date(), calendar: calendar) { id, date in
                checkIns.contains { $0.covers(workoutId: id, scheduledOn: date) }
            }
        } catch {
            AppLog.sync.error("Couldn't read the check-ins: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Whether a workout that got its reason still waits for a decision. As
    /// long as the schedule or the check-ins can't be read, it does.
    func awaitsDecision(_ workout: MissedWorkoutInfo) -> Bool {
        guard let scheduleManager, scheduleManager.didLoadScheduledWorkouts, scheduleManager.knowsSessionLinks,
              let checkIns = try? feedbackContext().fetch(FetchDescriptor<WorkoutFeedback>()) else { return true }
        let calendar = Calendar.current
        let sessions = scheduleManager.scheduledWorkouts.map { MissedWorkoutBadge.Session($0, calendar: calendar) }
        return MissedWorkoutReply.isStillMissed(workout, in: sessions, calendar: calendar)
            && checkIns.latest(for: workout.id, scheduledOn: workout.scheduledDate)?.answer == .reasonOnly
    }

    /// Dismiss a missed workout without providing feedback.
    /// Creates a dismissed feedback entry so it won't be flagged again.
    func dismiss(workout: MissedWorkoutInfo, modelContext: ModelContext) {
        let feedback = WorkoutFeedback(
            workoutId: workout.id,
            workoutName: workout.displayName,
            scheduledDate: workout.scheduledDate,
            reason: .other,
            action: .skip
        )
        feedback.dismissed = true
        feedback.acknowledgedAt = nil
        modelContext.insert(feedback)
        // The list is made from what is saved.
        try? modelContext.save()

        missedWorkouts.removeAll { $0.id == workout.id }
    }

    /// Check if a specific workout plan ID is in the current missed workouts list.
    func isMissed(workoutId: UUID) -> Bool {
        missedWorkouts.contains { $0.id == workoutId }
    }

    /// Returns the MissedWorkoutInfo for a given workout ID, if it's missed.
    func missedInfo(for workoutId: UUID) -> MissedWorkoutInfo? {
        missedWorkouts.first { $0.id == workoutId }
    }
}
