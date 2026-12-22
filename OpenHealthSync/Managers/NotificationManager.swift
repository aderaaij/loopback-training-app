//
//  NotificationManager.swift
//  OpenHealthSync
//
//  Manages local notification scheduling for missed workout prompts.
//  Notification timing is based on the user's preferred run time
//  stored in @AppStorage("preferredRunTime").
//

import Foundation
import UserNotifications
import SwiftUI
import os

enum PreferredRunTime: String, CaseIterable, Identifiable {
    case morning
    case midday
    case evening

    var id: String { rawValue }

    var label: String {
        switch self {
        case .morning: return String(localized: "Morning")
        case .midday: return String(localized: "Midday")
        case .evening: return String(localized: "Evening")
        }
    }

    /// "Around 8 AM", or "Around 08:00" where the clock runs to 24.
    var description: String {
        let time = Calendar.current.date(bySettingHour: notificationHour, minute: 0, second: 0, of: Date()) ?? Date()
        let twelveHour = [.oneToTwelve, .zeroToEleven].contains(Locale.current.hourCycle)
        let clock = twelveHour
            ? time.formatted(.dateTime.hour())
            : time.formatted(.dateTime.hour().minute())
        return String(
            localized: "Around \(clock)",
            comment: "Under Morning, Midday or Evening: roughly when the athlete runs. The placeholder is a time of day, as '8 AM' or '08:00'."
        )
    }

    /// The hour (0-23) to fire missed workout notifications.
    var notificationHour: Int {
        switch self {
        case .morning: return 8
        case .midday: return 12
        case .evening: return 18
        }
    }
}

@MainActor
@Observable
class NotificationManager {
    var isAuthorized = false

    private let center = UNUserNotificationCenter.current()
    private let missedWorkoutCategoryId = "MISSED_WORKOUT"
    private let missedWorkoutRequestPrefix = "missed-workout-"
    private let planCelebrationRequestPrefix = "plan-celebration-"
    private let runCheckInRequestPrefix = "run-checkin-"
    private let analysisNudgeRequestPrefix = "analysis-nudge-"
    private static let notifiedPlansKey = "celebrationNotifiedPlanIds"

    // MARK: - Permission

    func requestPermission() async {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            isAuthorized = granted
            if granted {
                registerCategories()
            }
        } catch {
            AppLog.notifications.error("Notification permission error: \(String(describing: error), privacy: .public)")
            isAuthorized = false
        }
    }

    func checkAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        isAuthorized = settings.authorizationStatus == .authorized
    }

    // MARK: - Scheduling

    /// Schedule a local notification for missed workouts, timed to the next morning
    /// at the user's preferred run time.
    func scheduleMissedWorkoutNotification(
        workouts: [MissedWorkoutInfo],
        preferredRunTime: PreferredRunTime
    ) async {
        guard isAuthorized, !workouts.isEmpty else { return }

        // Cancel any existing missed workout notifications first
        await cancelPendingMissedWorkoutNotifications()

        let content = UNMutableNotificationContent()
        content.categoryIdentifier = missedWorkoutCategoryId
        content.sound = .default

        if workouts.count == 1 {
            let workout = workouts[0]
            content.title = String(localized: "Missed workout")
            content.body = String(
                localized: "You had \(workout.displayName) scheduled yesterday — want to check in?",
                comment: "Notification. The placeholder is the name of a workout."
            )
        } else {
            content.title = String(localized: "Missed workouts")
            content.body = String(
                localized: "You have \(workouts.count) missed workouts — want to check in?",
                comment: "Notification. The count is always two or more."
            )
        }

        // Schedule for the next occurrence of the preferred time
        var dateComponents = DateComponents()
        dateComponents.hour = preferredRunTime.notificationHour
        dateComponents.minute = 0

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)

        let request = UNNotificationRequest(
            identifier: "\(missedWorkoutRequestPrefix)batch",
            content: content,
            trigger: trigger
        )

        do {
            try await center.add(request)
        } catch {
            AppLog.notifications.error("Failed to schedule missed workout notification: \(String(describing: error), privacy: .public)")
        }
    }

    /// Fires an immediate local notification when a plan becomes finishable
    /// while the app is backgrounded (a HealthKit background sync just landed
    /// the final run). Tapping it opens the app, which auto-presents the
    /// celebration sheet. Deduplicated per plan in UserDefaults rather than in
    /// memory: background wakes can spawn a fresh process each time.
    ///
    /// Checks the notification-center settings directly instead of
    /// `isAuthorized` — that flag is only populated by the foreground
    /// permission flow, which never runs in a background launch.
    func notifyPlanFinishable(_ plan: TrainingPlan) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }

        var notifiedIds = Set(UserDefaults.standard.stringArray(forKey: Self.notifiedPlansKey) ?? [])
        guard !notifiedIds.contains(plan.id.uuidString) else { return }

        let content = UNMutableNotificationContent()
        content.title = String(
            localized: "You finished \(plan.name) 🎉",
            comment: "Notification title. The placeholder is the name of a training plan."
        )
        content.body = String(localized: "Tap to celebrate and leave feedback for your coach.")
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "\(planCelebrationRequestPrefix)\(plan.id.uuidString)",
            content: content,
            trigger: nil // deliver immediately
        )

        do {
            try await center.add(request)
            notifiedIds.insert(plan.id.uuidString)
            UserDefaults.standard.set(Array(notifiedIds), forKey: Self.notifiedPlansKey)
        } catch {
            AppLog.notifications.error("Failed to schedule plan celebration notification: \(String(describing: error), privacy: .public)")
        }
    }

    /// Clears a delivered celebration notification once its plan is completed,
    /// so a stale "you finished" doesn't linger in Notification Center.
    func clearPlanFinishableNotification(planId: UUID) {
        center.removeDeliveredNotifications(
            withIdentifiers: ["\(planCelebrationRequestPrefix)\(planId.uuidString)"]
        )
    }

    /// Asks, right away, why a run didn't match its session. Sent from a
    /// background sync, so like `notifyPlanFinishable` it reads the
    /// notification settings itself. The caller remembers that it asked;
    /// the identifier is per workout, so asking twice would replace the
    /// first rather than stack. False when nothing was sent.
    func notifyRunCheckIn(_ checkIn: RunCheckIn, units: DisplayUnits) async -> Bool {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return false }

        let content = UNMutableNotificationContent()
        content.title = checkIn.deviation.headline(for: checkIn.sessionName)
        content.body = String(
            localized: "\(checkIn.deviation.summary(units: units)). Tell your coach why?",
            comment: "Notification about a run that differed from its plan. The placeholder says how, without a full stop, as '5.20 km of 8.00 km planned' or 'Most of the paced steps were slower than their target'."
        )
        content.sound = .default
        // Stacked with the reminder to ask for the same run's analysis.
        content.threadIdentifier = checkIn.workoutId.uuidString
        content.userInfo = [RunCheckInStore.notificationWorkoutKey: checkIn.workoutId.uuidString]

        let request = UNNotificationRequest(
            identifier: "\(runCheckInRequestPrefix)\(checkIn.workoutId.uuidString)",
            content: content,
            trigger: nil // deliver immediately
        )
        do {
            try await center.add(request)
            return true
        } catch {
            AppLog.notifications.error("Failed to send run check-in notification: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Answered or waved away in the app: the question shouldn't linger in
    /// Notification Center.
    func clearRunCheckInNotification(workoutId: UUID) {
        center.removeDeliveredNotifications(
            withIdentifiers: ["\(runCheckInRequestPrefix)\(workoutId.uuidString)"]
        )
    }

    /// Reminds the athlete to go through a fresh workout with their coach,
    /// at `date`, or right away once that has passed, and puts `badge` on the
    /// app's icon with it. Sent from a background sync, so it reads the
    /// notification settings itself. One per workout: a second would replace
    /// the first. False when nothing was set.
    func sendAnalysisNudge(workoutId: UUID, title: String, at date: Date, badge: Int) async -> Bool {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return false }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = AnalysisNudge.body
        content.sound = .default
        content.badge = NSNumber(value: max(0, badge))
        // Stacked with the check-in for the same run, when there is one.
        content.threadIdentifier = workoutId.uuidString
        content.userInfo = [AnalysisNudge.notificationWorkoutKey: workoutId.uuidString]

        let wait = date.timeIntervalSinceNow
        let request = UNNotificationRequest(
            identifier: "\(analysisNudgeRequestPrefix)\(workoutId.uuidString)",
            content: content,
            trigger: wait >= 1 ? UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) : nil
        )
        do {
            try await center.add(request)
            AppLog.notifications.info("Analysis reminder set for \(workoutId, privacy: .public), due in \(Int(max(0, wait)), privacy: .public) s")
            return true
        } catch {
            AppLog.notifications.error("Failed to set analysis reminder: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// The number on the app's icon: the workouts still waiting for their
    /// analysis. Zero takes it off. Nothing happens without permission.
    func setBadge(_ count: Int) async {
        try? await center.setBadgeCount(max(0, count))
    }

    /// The coach wrote about these workouts: a reminder still to come is
    /// dropped, and one that came is cleared from Notification Center.
    func clearAnalysisNudges(workoutIds: some Sequence<UUID>) {
        let identifiers = workoutIds.map { "\(analysisNudgeRequestPrefix)\($0.uuidString)" }
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// Every reminder to ask for an analysis, waiting or shown.
    func clearAllAnalysisNudges() async {
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(analysisNudgeRequestPrefix) }
        let delivered = await center.deliveredNotifications()
            .map(\.request.identifier)
            .filter { $0.hasPrefix(analysisNudgeRequestPrefix) }
        if !pending.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pending) }
        if !delivered.isEmpty { center.removeDeliveredNotifications(withIdentifiers: delivered) }
    }

    /// Cancel all pending missed workout notifications.
    func cancelPendingMissedWorkoutNotifications() async {
        let pending = await center.pendingNotificationRequests()
        let missedIds = pending
            .filter { $0.identifier.hasPrefix(missedWorkoutRequestPrefix) }
            .map(\.identifier)
        if !missedIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: missedIds)
        }
    }

    // MARK: - Categories

    private func registerCategories() {
        let checkInAction = UNNotificationAction(
            identifier: "CHECK_IN",
            title: String(localized: "Check in", comment: "Button on a notification about a missed workout: opens the app to say why."),
            options: [.foreground]
        )

        let dismissAction = UNNotificationAction(
            identifier: "DISMISS",
            title: String(localized: "Dismiss"),
            options: []
        )

        let category = UNNotificationCategory(
            identifier: missedWorkoutCategoryId,
            actions: [checkInAction, dismissAction],
            intentIdentifiers: []
        )

        center.setNotificationCategories([category])
    }
}
