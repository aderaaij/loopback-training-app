//
//  AnalysisNudger.swift
//  OpenHealthSync
//
//  Shortly after a run reaches the server, reminds the athlete with a
//  notification to go through it with their coach while it's fresh. A tap
//  opens the run's screen, where the Analysis card has the sentence to send.
//  The rule and the wording are in `Models/AnalysisNudge.swift`.
//
//  The app only hears of a workout once Health hands it over, and Health
//  can't be read while the phone is locked. A run that ends with the phone
//  locked is reminded of once the phone is unlocked and Health has handed it
//  over, not two minutes after its end.
//

import Foundation
import HealthKit
import os

@MainActor
final class AnalysisNudger {
    weak var notificationManager: NotificationManager?
    /// Where the app learns which workouts have an analysis.
    weak var scheduleManager: WorkoutScheduleManager?

    private let apiClient: WorkoutAPIClient
    private let defaults: UserDefaults
    private let log: AnalysisNudgeLog

    init(apiClient: WorkoutAPIClient, defaults: UserDefaults = .standard) {
        self.apiClient = apiClient
        self.defaults = defaults
        self.log = AnalysisNudgeLog(defaults: defaults)
    }

    /// A workout reached the server. Sends the notification, or sets it for
    /// two minutes after the workout's end, when the athlete wants these and
    /// the workout's screen would offer to ask for an analysis. Runs after
    /// every upload of the workout; it goes out once.
    func consider(_ workout: HKWorkout) async {
        let id = workout.uuid
        let activityType = WorkoutManager.activityTypeName(workout.workoutActivityType)
        let strengthAppChosen = StrengthApp(rawValue: defaults.string(forKey: StrengthApp.storageKey) ?? "") != nil
        guard defaults.object(forKey: AnalysisNudge.notifyKey) as? Bool ?? true,
              !log.contains(id),
              Date.now.timeIntervalSince(workout.endDate) < AnalysisNudge.freshFor,
              AnalysisNudge.mayBeOffered(activityType: activityType, strengthAppChosen: strengthAppChosen)
        else { return }

        // Whether the server keeps analyses and has none for it, and whether
        // it came from the athlete's strength app: the card's own question.
        let context: WorkoutContext?
        do {
            context = try await apiClient.fetchWorkoutContext(id: id)
        } catch {
            AppLog.notifications.info("Analysis reminder: no context for \(id, privacy: .public): \(String(describing: error), privacy: .public)")
            return
        }
        guard let context,
              let date = AnalysisNudge.sendDate(
                  activityType: activityType,
                  strengthApp: context.strengthApp,
                  started: workout.startDate,
                  ended: workout.endDate,
                  awaitsAnalysis: context.awaitsAnalysis,
                  // Asked again: another upload may have got here first.
                  alreadySent: log.contains(id)
              )
        else { return }

        let name = AnalysisNudge.name(
            sessionTitle: context.queueItem?.title,
            strengthAppTitle: context.strengthAppWorkout?.title,
            activityName: WorkoutManager.activityDisplayName(workout.workoutActivityType)
        )
        let title = AnalysisNudge.title(
            name: name,
            distance: workout.totalDistance?.doubleValue(for: .meter()),
            duration: workout.duration,
            units: DisplayUnits.current
        )
        // The number the icon shows when it goes: the workouts still waiting,
        // and this one. A background wake may not have heard of an analysis
        // written since; the next time the app reads the list it is put right.
        let waiting = log.pendingCount(excluding: scheduleManager?.analysedWorkoutIds ?? []) + 1
        guard let notificationManager,
              await notificationManager.sendAnalysisNudge(workoutId: id, title: title, at: date, badge: waiting)
        else { return }
        log.insert(id, ended: workout.endDate)
    }

    /// Puts the number of workouts waiting for their analysis on the app's
    /// icon, or takes it off when the reminders are switched off. Called
    /// whenever the app learns something about the analyses.
    func refreshBadge() {
        let on = defaults.object(forKey: AnalysisNudge.notifyKey) as? Bool ?? true
        let count = on ? log.pendingCount(excluding: scheduleManager?.analysedWorkoutIds ?? []) : 0
        Task { await notificationManager?.setBadge(count) }
    }

    /// The account went: what is waiting or showing was about its runs.
    func reset() {
        Task {
            await notificationManager?.clearAllAnalysisNudges()
            await notificationManager?.setBadge(0)
        }
    }
}
