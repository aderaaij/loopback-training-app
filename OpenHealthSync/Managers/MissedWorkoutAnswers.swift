//
//  MissedWorkoutAnswers.swift
//  OpenHealthSync
//
//  Carries out what was tapped on the notification about a missed workout
//  (`Models/MissedWorkoutReply.swift` decides what that is). For a reason iOS
//  starts the app in the background, with no screen and little time, so the
//  reason is saved on the phone before the server is tried.
//

import SwiftData
import UIKit
import os

@MainActor
final class MissedWorkoutAnswers {
    /// Seconds from the tap until the server is given up on. iOS gives the app
    /// about half a minute; what didn't get through goes with the next sync.
    private static let timeLimit: Double = 20

    private let scheduleManager: WorkoutScheduleManager
    private let detector: MissedWorkoutDetector
    private let isSignedIn: () -> Bool

    init(
        scheduleManager: WorkoutScheduleManager,
        detector: MissedWorkoutDetector,
        isSignedIn: @escaping () -> Bool
    ) {
        self.scheduleManager = scheduleManager
        self.detector = detector
        self.isSignedIn = isSignedIn
    }

    /// Returns when the work is done, or can be left to the next sync.
    func take(_ button: MissedWorkoutReply.Button, on notice: MissedWorkoutReply.Notice) async {
        guard button != .dismiss else { return }
        let began = ContinuousClock.now
        // Ended when time runs out too, or iOS stops the app for it. What is
        // saved by then is saved.
        var time = UIBackgroundTaskIdentifier.invalid
        func giveBack() {
            UIApplication.shared.endBackgroundTask(time)
            time = .invalid
        }
        time = UIApplication.shared.beginBackgroundTask { giveBack() }
        defer { giveBack() }

        var schedule: [MissedWorkoutBadge.Session]?
        if notice.workout != nil { schedule = await scheduleManager.sessionsKnownToPhone() }

        // From here to the save nothing waits, so of two taps, one on the
        // phone and one on the watch, the second finds the first's answer.
        let context: ModelContext
        let isAnswered: Bool
        do {
            context = try feedbackContext()
            let checkIns = try context.fetch(FetchDescriptor<WorkoutFeedback>())
            isAnswered = notice.workout.map { workout in
                checkIns.contains { $0.covers(workoutId: workout.id, scheduledOn: workout.scheduledDate) }
            } ?? false
        } catch {
            // Nothing is lost but the tap: the workout stays missed, and the
            // app goes on asking.
            AppLog.sync.error("Couldn't open the check-ins for a reason: \(String(describing: error), privacy: .public)")
            return
        }

        let outcome = MissedWorkoutReply.outcome(
            of: button, on: notice,
            isStillMissed: notice.workout.map {
                MissedWorkoutReply.isStillMissed($0, in: schedule, isAnswered: isAnswered, calendar: .current)
            } ?? false,
            isSignedIn: isSignedIn(),
            isSameAccount: notice.isFor(SessionStore.lastAccount)
        )
        switch outcome {
        case .save(let workout, let reason, let sending):
            await save(reason, for: workout, sending: sending, in: context, since: began)
        case .ask(let workout):
            detector.ask(about: [workout])
        case .askAboutAll:
            let manager = scheduleManager
            await manager.loadScheduledWorkouts()
            _ = try? await withTimeLimit(5) { await manager.ensureSessionLinks() }
            detector.refresh()
            detector.ask(about: detector.missedWorkouts)
        case .nothing:
            AppLog.notifications.info("Nothing to do for a tap on the missed-workout notification")
        }
    }

    private func save(
        _ reason: MissedWorkoutReason, for workout: MissedWorkoutInfo, sending: Bool,
        in context: ModelContext, since began: ContinuousClock.Instant
    ) async {
        let feedback = WorkoutFeedback(quickReason: reason, for: workout)
        context.insert(feedback)
        do {
            try context.save()
        } catch {
            AppLog.sync.error("Couldn't save a reason: \(String(describing: error), privacy: .public)")
            return
        }
        detector.settle(workout.id)
        await detector.badge?.settled()
        AppLog.notifications.info("Reason saved for \(workout.id, privacy: .public)")

        guard sending else { return }
        let (payload, id) = (feedback.payload, feedback.id)
        let upload = Task {
            await scheduleManager.feedbackSync.upload(payload, feedbackId: id, modelContext: context)
        }
        let left = Self.timeLimit - (ContinuousClock.now - began) / .seconds(1)
        await waitAtMost(max(left, 1), for: upload)
    }
}
