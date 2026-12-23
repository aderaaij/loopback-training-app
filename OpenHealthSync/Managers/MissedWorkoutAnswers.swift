//
//  MissedWorkoutAnswers.swift
//  OpenHealthSync
//
//  Carries out what was tapped on the notifications about a missed workout
//  (`Models/MissedWorkoutReply.swift` decides what that is). For most buttons
//  iOS starts the app in the background, with no screen and little time, so
//  the answer is saved on the phone before the server is tried.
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
    private let notifications: NotificationManager
    private let isSignedIn: () -> Bool

    init(
        scheduleManager: WorkoutScheduleManager,
        detector: MissedWorkoutDetector,
        notifications: NotificationManager,
        isSignedIn: @escaping () -> Bool
    ) {
        self.scheduleManager = scheduleManager
        self.detector = detector
        self.notifications = notifications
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
        let given: WorkoutFeedback?
        do {
            context = try feedbackContext()
            let checkIns = try context.fetch(FetchDescriptor<WorkoutFeedback>())
            given = notice.workout.flatMap { checkIns.latest(for: $0.id, scheduledOn: $0.scheduledDate) }
        } catch {
            // Nothing is lost but the tap: the workout stays as it was, and
            // the app goes on asking.
            AppLog.sync.error("Couldn't open the check-ins for an answer: \(String(describing: error), privacy: .public)")
            return
        }

        let now = Date()
        let tomorrow = notice.workout.map {
            MissedWorkoutReply.Tomorrow(in: schedule, for: $0, now: now, calendar: .current)
        } ?? .unknown
        let outcome = MissedWorkoutReply.outcome(
            of: button, on: notice,
            isStillMissed: notice.workout.map {
                MissedWorkoutReply.isStillMissed($0, in: schedule, calendar: .current)
            } ?? false,
            answer: given?.answer ?? .none,
            tomorrow: tomorrow,
            isSignedIn: isSignedIn(),
            isSameAccount: notice.isFor(SessionStore.lastAccount)
        )
        switch outcome {
        case .save(let workout, let reason, let sending):
            let feedback = WorkoutFeedback(quickReason: reason, for: workout)
            guard await save(feedback, in: context) else { return }
            guard sending else { return }
            await notifications.askWhatNext(about: workout, reason: reason, tomorrow: tomorrow)
            await send(feedback, in: context, since: began)
        case .askWhatNext(let workout):
            guard let given else { return }
            await notifications.askWhatNext(about: workout, reason: given.reason, tomorrow: tomorrow)
        case .moveToTomorrow(let workout):
            guard let given, let day = Calendar.current.date(byAdding: .day, value: 1, to: now) else { return }
            let newDate = workout.time(on: day, now: now)
            let feedback = WorkoutFeedback(deciding: .move, newDate: newDate, after: given)
            guard await save(feedback, in: context) else { return }
            await send(feedback, in: context, since: began, movingTo: newDate)
        case .skip:
            guard let given else { return }
            let feedback = WorkoutFeedback(deciding: .skip, after: given)
            guard await save(feedback, in: context) else { return }
            await send(feedback, in: context, since: began)
        case .ask(let workout, let pickingDay):
            detector.ask(about: [workout], pickingDay: pickingDay)
        case .askAboutAll:
            let manager = scheduleManager
            await manager.loadScheduledWorkouts()
            _ = try? await withTimeLimit(5) { await manager.ensureSessionLinks() }
            detector.refresh()
            detector.ask(about: detector.missedWorkouts)
        case .nothing:
            AppLog.notifications.info("Nothing to do for a tap on a missed-workout notification")
        }
    }

    /// False when the phone couldn't keep it, and then nothing has changed.
    private func save(_ feedback: WorkoutFeedback, in context: ModelContext) async -> Bool {
        context.insert(feedback)
        do {
            try context.save()
        } catch {
            AppLog.sync.error("Couldn't save an answer: \(String(describing: error), privacy: .public)")
            return false
        }
        let id = feedback.workoutId
        detector.settle(id)
        await detector.badge?.settled()
        AppLog.notifications.info("Saved '\(feedback.action.rawValue, privacy: .public)' for \(id, privacy: .public)")
        return true
    }

    /// Tells the server, and for a move the watch first, which the check-in
    /// does too: the watch needs no connection to the server.
    private func send(
        _ feedback: WorkoutFeedback, in context: ModelContext,
        since began: ContinuousClock.Instant, movingTo newDate: Date? = nil
    ) async {
        let (payload, id) = (feedback.payload, feedback.id)
        let manager = scheduleManager
        let work = Task {
            await SyncPositions.asOnePass {
                if let newDate, !(await manager.rescheduleWorkout(id: payload.workoutId, to: newDate)) {
                    // Every sync puts back what the server expects and the
                    // watch lacks.
                    AppLog.scheduling.error("Moved workout \(payload.workoutId, privacy: .public) from the notification, but not on the watch")
                }
                guard !SyncPositions.passIsOver else { return }
                await manager.feedbackSync.upload(payload, feedbackId: id, modelContext: context)
            }
        }
        let left = Self.timeLimit - (ContinuousClock.now - began) / .seconds(1)
        await waitAtMost(max(left, 1), for: work)
    }
}
