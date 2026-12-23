//
//  RunCheckInStore.swift
//  OpenHealthSync
//
//  Asks why a run didn't match its planned session, and gets the answer to
//  the coach.
//
//  After a workout reaches the server, the run is held against the session
//  it counts for (`PlanComparison`). A difference goes to the server first,
//  so the coach sees it whether or not the athlete ever answers. Then the
//  athlete is asked: by a notification when the app isn't on screen, and by
//  a banner on the Training tab either way. The answer follows the
//  difference to the server, where both sit on the workout.
//
//  A workout is uploaded two or three times, and its session is often only
//  known on the second, so everything here can run again for the same run
//  without asking twice.
//
//  Entries live in UserDefaults, like the other small per-device records.
//  The server holds the copy that matters; this one is what the banner and
//  the workout screen draw from, and what remembers an answer given
//  offline.
//

import Foundation
import HealthKit
import Observation
import UIKit
import WorkoutKit
import os

@MainActor
@Observable
final class RunCheckInStore {
    /// `@AppStorage` key for the notification. On until switched off.
    static let notifyKey = "runCheckInNotifications"
    /// The key in a notification's `userInfo` that names the workout.
    nonisolated static let notificationWorkoutKey = "runCheckInWorkoutId"

    private static let storageKey = "runCheckIns"
    /// Runs older than this are not compared. Uploading a year of history
    /// again should not raise a year of questions.
    private static let compareWindow: TimeInterval = 14 * 86_400
    /// A notification only makes sense while the run is fresh.
    private static let notifyWindow: TimeInterval = 12 * 3600
    /// How long an unanswered run stays on the Training tab.
    private static let bannerWindow: TimeInterval = 7 * 86_400
    private static let keepFor: TimeInterval = 90 * 86_400

    private(set) var entries: [UUID: RunCheckIn]
    /// The check-in a notification was tapped for. The tab view shows it.
    var presented: RunCheckIn?

    weak var scheduleManager: WorkoutScheduleManager?
    weak var workoutManager: WorkoutManager?
    weak var notificationManager: NotificationManager?

    private let apiClient: WorkoutAPIClient
    private let defaults: UserDefaults

    init(apiClient: WorkoutAPIClient, defaults: UserDefaults = .standard) {
        self.apiClient = apiClient
        self.defaults = defaults
        self.entries = Self.load(from: defaults)
    }

    // MARK: - Reading

    /// Unanswered runs for the Training tab, newest first.
    var pending: [RunCheckIn] {
        let cutoff = Date().addingTimeInterval(-Self.bannerWindow)
        return entries.values
            .filter { !$0.isAnswered && !$0.dismissed && $0.workoutEnd > cutoff }
            .sorted { $0.workoutEnd > $1.workoutEnd }
    }

    func entry(for workoutId: UUID) -> RunCheckIn? {
        entries[workoutId]
    }

    // MARK: - After an upload

    /// A workout reached the server, which counts it for `sessionId`.
    /// `watchId` is the id this phone matched the workout to, when the
    /// server's answer came from that match: the same session, as the watch
    /// has it, if the two ids differ.
    func review(_ workout: HKWorkout, sessionId: UUID?, onWatchAs watchId: UUID? = nil) async {
        let id = workout.uuid
        guard let sessionId else {
            // It counts for no session, so there is nothing to differ from.
            // The server dropped its own record along with the link.
            forget(id)
            return
        }
        if let existing = entries[id], existing.sessionId != sessionId {
            forget(id)
        }
        guard workout.endDate > Date().addingTimeInterval(-Self.compareWindow) else { return }
        // Not on this phone means nothing to compare with, which is not the
        // same as a match: whatever is known stays as it is.
        var found = await plan(for: sessionId)
        if found == nil, let watchId, watchId != sessionId {
            found = await plan(for: watchId)
        }
        guard let session = found else { return }
        let plan = PlanComparison.planRun(
            kept: await KeptPlans.shared.plan(of: workout).plan, session: session, ids: Set([sessionId, watchId].compactMap(\.self))
        )
        guard let sides = PlanComparison.sides(plan.workout, RecordedRun(workout), activity: workout.workoutActivityType)
        else { return }

        guard let deviation = PlanComparison.compare(plan: sides.plan, run: sides.run) else {
            await withdraw(id)
            return
        }

        var entry = entries[id] ?? RunCheckIn(
            workoutId: id,
            sessionId: sessionId,
            sessionName: plan.displayTitle,
            activity: WorkoutManager.activityTypeName(workout.workoutActivityType),
            workoutEnd: workout.endDate,
            deviation: deviation
        )
        if entry.deviation.kind != deviation.kind || entry.deviation.difference != deviation.difference {
            // Late figures turned it into another kind of difference. An
            // answer to the old question doesn't answer the new one.
            entry.reason = nil
            entry.note = nil
            entry.answerSent = false
            entry.dismissed = false
        }
        if entry.deviation != deviation { entry.recorded = false }
        entry.deviation = deviation
        entry.sessionName = plan.displayTitle
        entry.workoutEnd = workout.endDate
        entries[id] = entry
        save()

        // The server hears first. Only once it holds the difference is
        // there a point in asking: an answer nobody can read is a chore.
        guard await send(id) else { return }
        await askIfNeeded(id)
    }

    /// The athlete changed which session a workout counts for.
    func review(workoutId: UUID, sessionId: UUID?) async {
        guard let workout = await workoutManager?.fetchHKWorkout(id: workoutId) else {
            forget(workoutId)
            return
        }
        await review(workout, sessionId: sessionId)
    }

    /// The workout screen read the server's record for a run this phone has
    /// no entry for: a new phone, or an answer given before a reinstall.
    func adopt(_ record: PlanDeviationRecord, workout: WorkoutSummary, sessionId: UUID) {
        guard entries[workout.id] == nil, let deviation = record.deviation else { return }
        entries[workout.id] = RunCheckIn(
            workoutId: workout.id,
            sessionId: sessionId,
            sessionName: record.sessionName ?? String(localized: "Planned session", comment: "Stands in for the name of a planned workout when the server has none."),
            activity: workout.activityType,
            workoutEnd: workout.startDate.addingTimeInterval(workout.duration),
            deviation: deviation,
            reason: record.reason,
            note: record.note,
            answerSent: record.reason != nil,
            // Found while looking at the run, so not news.
            notified: true,
            recorded: true
        )
        save()
    }

    // MARK: - Answering

    /// Keeps the answer and sends it, without making the sheet wait on the
    /// network. It is kept even when the server can't be reached, and sent
    /// with the next upload or foreground.
    func answer(workoutId: UUID, reason: PlanDeviationReason, note: String?) {
        guard var entry = entries[workoutId] else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.reason = reason.rawValue
        entry.note = (trimmed?.isEmpty ?? true) ? nil : trimmed
        entry.answerSent = false
        entries[workoutId] = entry
        save()
        clearNotification(for: workoutId)
        Task { await send(workoutId) }
    }

    /// "Not now" on the Training tab. The workout screen still offers it.
    func dismiss(workoutId: UUID) {
        guard var entry = entries[workoutId] else { return }
        entry.dismissed = true
        entries[workoutId] = entry
        save()
        clearNotification(for: workoutId)
    }

    /// Whatever the server was out of reach for: a difference it never
    /// received, or an answer given since.
    func sendUnsent() async {
        await SyncPositions.asOnePass {
            for entry in entries.values where !entry.recorded || (entry.isAnswered && !entry.answerSent) {
                guard !SyncPositions.passIsOver else { return }
                await send(entry.workoutId)
            }
        }
    }

    /// A notification was tapped.
    func open(workoutId: UUID) {
        guard let entry = entries[workoutId] else { return }
        presented = entry
    }

    /// The signed-in account changed: these belong to the previous one.
    func reset() {
        entries = [:]
        presented = nil
        save()
    }

    // MARK: - Server

    /// Sends the entry as it stands. False when the server doesn't hold it
    /// afterwards: out of reach (the entry waits), or unwilling (it goes).
    @discardableResult
    private func send(_ workoutId: UUID) async -> Bool {
        guard let entry = entries[workoutId] else { return false }
        do {
            let record = try await apiClient.sendPlanDeviation(
                workoutId: workoutId,
                deviation: entry.deviation,
                sessionName: entry.sessionName,
                reason: entry.answerSent ? nil : entry.reason,
                note: entry.answerSent ? nil : entry.note
            )
            guard let record else {
                // A server from before the check-in, or one that counts the
                // workout for no session. Either way nobody would read it.
                forget(workoutId)
                return false
            }
            // Something may have changed while that was in flight.
            guard var current = entries[workoutId] else { return false }
            current.recorded = current.deviation == entry.deviation
            if current.reason == entry.reason, current.note == entry.note {
                if current.isAnswered {
                    current.answerSent = true
                } else if let reason = record.reason {
                    // Answered on another phone, or before a reinstall.
                    current.reason = reason
                    current.note = record.note
                    current.answerSent = true
                }
            }
            entries[workoutId] = current
            save()
            return true
        } catch {
            AppLog.sync.info("Run check-in not sent for \(workoutId, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// The run matches its session now. Tells the server only when there
    /// was something to take back.
    private func withdraw(_ workoutId: UUID) async {
        guard entries[workoutId] != nil else { return }
        forget(workoutId)
        do {
            try await apiClient.deletePlanDeviation(workoutId: workoutId)
        } catch {
            AppLog.sync.info("Run check-in not withdrawn for \(workoutId, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    private func forget(_ workoutId: UUID) {
        guard entries.removeValue(forKey: workoutId) != nil else { return }
        if presented?.workoutId == workoutId { presented = nil }
        save()
        clearNotification(for: workoutId)
    }

    // MARK: - Asking

    private func askIfNeeded(_ workoutId: UUID) async {
        guard var entry = entries[workoutId],
              !entry.isAnswered, !entry.notified, !entry.dismissed,
              entry.workoutEnd > Date().addingTimeInterval(-Self.notifyWindow)
        else { return }

        if UIApplication.shared.applicationState == .active {
            // The app is on screen and so is the banner.
            entry.notified = true
        } else if defaults.object(forKey: Self.notifyKey) as? Bool ?? true {
            guard let notificationManager,
                  await notificationManager.notifyRunCheckIn(entry, units: DisplayUnits.current)
            else { return }
            entry.notified = true
        } else {
            return
        }
        // Answered or dropped while the notification was being handed over.
        guard entries[workoutId] != nil else { return }
        entries[workoutId]?.notified = entry.notified
        save()
    }

    private func clearNotification(for workoutId: UUID) {
        notificationManager?.clearRunCheckInNotification(workoutId: workoutId)
    }

    // MARK: - The plan

    /// The session as this phone has it: on the watch, or kept after it was
    /// taken off. Asked of WorkoutKit directly when the schedule hasn't been
    /// read yet, as on a launch in the background.
    private func plan(for sessionId: UUID) async -> WorkoutPlan? {
        if let known = scheduleManager?.scheduledWorkouts.first(where: { $0.plan.id == sessionId }) {
            return known.plan
        }
        return await WorkoutScheduler.shared.scheduledWorkouts.first { $0.plan.id == sessionId }?.plan
    }

    // MARK: - Storage

    private static func load(from defaults: UserDefaults) -> [UUID: RunCheckIn] {
        guard let data = defaults.data(forKey: storageKey),
              let stored = try? JSONDecoder().decode([RunCheckIn].self, from: data)
        else { return [:] }
        let cutoff = Date().addingTimeInterval(-keepFor)
        return Dictionary(
            stored.filter { $0.workoutEnd > cutoff }.map { ($0.workoutId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Array(entries.values)) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
