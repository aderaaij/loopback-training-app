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
    private let missedWorkoutRequestId = "missed-workout-batch"
    private let planCelebrationRequestPrefix = "plan-celebration-"
    private let runCheckInRequestPrefix = "run-checkin-"
    private let analysisNudgeRequestPrefix = "analysis-nudge-"
    private static let notifiedPlansKey = "celebrationNotifiedPlanIds"

    // MARK: - Permission

    func requestPermission() async {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            isAuthorized = granted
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

    /// Schedule a local notification for missed workouts, for the next time
    /// the clock reaches the user's preferred run time. Replaces the one from
    /// before.
    func scheduleMissedWorkoutNotification(
        workouts: [MissedWorkoutInfo],
        preferredRunTime: PreferredRunTime
    ) async {
        guard isAuthorized, !workouts.isEmpty else { return }

        clearMissedWorkoutNotification()

        let now = Date()
        guard let fireDate = MissedWorkoutReminder.fireDate(hour: preferredRunTime.notificationHour, after: now)
        else { return }

        let content = UNMutableNotificationContent()
        content.sound = .default
        let account = SessionStore.lastAccount
        content.userInfo = MissedWorkoutReply.Notice(
            workout: workouts.count == 1 ? workouts[0] : nil,
            accountId: account.id, accountName: account.username
        ).userInfo

        if workouts.count == 1 {
            let workout = workouts[0]
            content.categoryIdentifier = MissedWorkoutReply.oneWorkoutCategory
            content.title = String(localized: "Missed workout")
            content.body = MissedWorkoutReminder.body(for: workout, firing: fireDate)
        } else {
            content.categoryIdentifier = MissedWorkoutReply.severalWorkoutsCategory
            content.title = String(localized: "Missed workouts")
            content.body = String(
                localized: "You have \(workouts.count) missed workouts — want to check in?",
                comment: "Notification. The count is always two or more."
            )
        }

        // With the day in it: the text names the workout's day as seen from
        // this one.
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate),
            repeats: false
        )

        let request = UNNotificationRequest(
            identifier: missedWorkoutRequestId,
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
    /// at `date`, or right away once that has passed. Sent from a background
    /// sync, so it reads the notification settings itself. One per workout:
    /// a second would replace the first. False when nothing was set.
    func sendAnalysisNudge(workoutId: UUID, title: String, at date: Date) async -> Bool {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return false }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = AnalysisNudge.body
        content.sound = .default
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

    /// The coach wrote about these workouts: a reminder still to come is
    /// dropped, and one that came is cleared from Notification Center.
    func clearAnalysisNudges(workoutIds: some Sequence<UUID>) {
        let identifiers = workoutIds.map { "\(analysisNudgeRequestPrefix)\($0.uuidString)" }
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// The account went: every notification, waiting or shown, was about its
    /// runs and plans.
    func clearAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Takes the missed-workout notification back, waiting or shown: the
    /// athlete has checked in, or is looking at the same question in the app.
    func clearMissedWorkoutNotification() {
        center.removePendingNotificationRequests(withIdentifiers: [missedWorkoutRequestId])
        center.removeDeliveredNotifications(withIdentifiers: [missedWorkoutRequestId])
    }

    /// Asks what should happen with a missed workout, right after its reason
    /// was given on a notification. Without a sound, and it can be left: the
    /// coach has the reason. One at a time, the last.
    func askWhatNext(
        about workout: MissedWorkoutInfo, reason: MissedWorkoutReason, tomorrow: MissedWorkoutReply.Tomorrow
    ) async {
        let content = UNMutableNotificationContent()
        let account = SessionStore.lastAccount
        content.userInfo = MissedWorkoutReply.Notice(
            workout: workout, accountId: account.id, accountName: account.username
        ).userInfo
        content.categoryIdentifier = tomorrow == .free
            ? MissedWorkoutReply.whatNextCategory : MissedWorkoutReply.whatNextOtherDayCategory
        content.title = String(
            localized: "Noted: \(reason.label)",
            comment: "Title of the notification after the athlete gave the reason for a missed run on the one before it. The placeholder is that reason, as 'Too busy' or 'Weather'."
        )
        if case .taken(let names) = tomorrow {
            content.body = String(
                localized: "You already have \(names.formatted(.list(type: .and))) tomorrow. Pick another day for \(workout.displayName), or skip it.",
                comment: "Notification after the reason for a missed run was given. First placeholder: what is planned tomorrow. Second: the missed run."
            )
        } else {
            content.body = String(
                localized: "What should happen with \(workout.displayName)? If you leave it, your coach brings it up.",
                comment: "Notification after the reason for a missed run was given, with buttons to move the run or skip it. The placeholder is the run's name."
            )
        }
        do {
            try await center.add(UNNotificationRequest(
                identifier: MissedWorkoutReply.whatNextRequestId, content: content, trigger: nil
            ))
        } catch {
            AppLog.notifications.error("Couldn't ask what to do with a missed workout: \(String(describing: error), privacy: .public)")
        }
    }

    /// Takes that question back once there is nothing left to decide.
    func clearWhatNext(unless stillOpen: (MissedWorkoutInfo) -> Bool) async {
        let id = MissedWorkoutReply.whatNextRequestId
        guard let shown = await center.deliveredNotifications().first(where: { $0.request.identifier == id }),
              let workout = MissedWorkoutReply.Notice(userInfo: shown.request.content.userInfo).workout,
              !stillOpen(workout) else { return }
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    // MARK: - Categories

    /// The buttons on the notifications about missed workouts. Registered at
    /// every launch: iOS keeps their titles in the language of the last time.
    func registerCategories() {
        // Without `.authenticationRequired`: a reason can be given from the
        // Lock Screen, and says nothing about the workout to whoever taps it.
        let reasons = MissedWorkoutReply.quickReasons.map { reason in
            UNNotificationAction(
                identifier: MissedWorkoutReply.Button.identifier(for: reason), title: reason.label, options: []
            )
        }
        let anotherReason = UNNotificationAction(
            identifier: MissedWorkoutReply.Button.openIdentifier,
            title: String(
                localized: "Another reason…",
                comment: "Last button on a notification about a missed workout, under 'Too busy', 'Tired / low energy' and 'Weather': opens the app to pick another reason."
            ),
            options: [.foreground]
        )
        let checkIn = UNNotificationAction(
            identifier: MissedWorkoutReply.Button.openIdentifier,
            title: String(localized: "Check in", comment: "Button on a notification about a missed workout: opens the app to say why."),
            options: [.foreground]
        )
        // These change the plan, so not from a locked phone, as in Siri.
        let moveToTomorrow = UNNotificationAction(
            identifier: MissedWorkoutReply.Button.moveToTomorrowIdentifier,
            title: String(
                localized: "Move to tomorrow",
                comment: "Button on a notification about a missed run."
            ),
            options: [.authenticationRequired]
        )
        let pickDay = UNNotificationAction(
            identifier: MissedWorkoutReply.Button.pickDayIdentifier,
            title: String(
                localized: "Pick another day…",
                comment: "Button on a notification about a missed run: opens the app on the choice of a new day."
            ),
            options: [.foreground]
        )
        let skip = UNNotificationAction(
            identifier: MissedWorkoutReply.Button.skipIdentifier,
            title: String(
                localized: "Skip it for good",
                comment: "Button on a notification about a missed run: takes the run off the plan, which can't be undone."
            ),
            options: [.authenticationRequired, .destructive]
        )
        let dismiss = UNNotificationAction(
            identifier: MissedWorkoutReply.Button.dismissIdentifier,
            title: String(localized: "Dismiss"),
            options: []
        )

        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: MissedWorkoutReply.oneWorkoutCategory,
                actions: reasons + [anotherReason], intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: MissedWorkoutReply.severalWorkoutsCategory,
                actions: [checkIn, dismiss], intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: MissedWorkoutReply.whatNextCategory,
                actions: [moveToTomorrow, pickDay, skip], intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: MissedWorkoutReply.whatNextOtherDayCategory,
                actions: [pickDay, skip], intentIdentifiers: []
            ),
        ])
    }
}
