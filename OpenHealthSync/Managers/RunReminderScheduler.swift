//
//  RunReminderScheduler.swift
//  OpenHealthSync
//
//  Keeps the reminders of planned sessions in step with the schedule. Told
//  whenever the schedule has been read again, it works out the whole set
//  (`Models/RunReminder.swift`) and, when that differs from what iOS holds,
//  clears the old one and sets the new one.
//

import Foundation
import UserNotifications
import WorkoutKit
import os

@MainActor
final class RunReminderScheduler {
    weak var scheduleManager: WorkoutScheduleManager?
    /// Signed out, nothing is set: the watch's schedule may still hold the
    /// runs of the account that left.
    var isSignedIn: () -> Bool = { false }

    private let center = UNUserNotificationCenter.current()
    /// One at a time and in order, so an older set never lands on a newer.
    private var last: Task<Void, Never>?

    func refresh() {
        let previous = last
        last = Task {
            await previous?.value
            await apply()
        }
    }

    /// Returns once what `refresh` was last asked for is done. For a pass in
    /// the background, where iOS may stop the app as soon as it says it is
    /// ready and a run just done would still be announced.
    func settled() async {
        await last?.value
    }

    /// Asks for permission when it was never asked. False when notifications
    /// are off for the app.
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    func isAllowed() async -> Bool {
        await center.notificationSettings().authorizationStatus == .authorized
    }

    /// Every reminder, waiting or shown: the account went.
    static func removeAll() {
        Task { await clear(keeping: []) }
    }

    // MARK: - Private

    private func apply() async {
        let choice = RunReminder.stored()
        guard isSignedIn(), choice != .off else {
            await Self.clear(keeping: [])
            return
        }
        // Until the schedule has been read this launch, an empty list means
        // "not known yet", not "nothing planned".
        guard let scheduleManager, scheduleManager.didLoadScheduledWorkouts else { return }

        let sessions = Self.sessions(in: scheduleManager)
        let notices = choice.notices(for: sessions, now: Date(), calendar: .current)
        // One already shown stays while its session is still to do.
        await Self.clear(
            keeping: Set(sessions.map { RunReminder.identifier(for: $0.date, calendar: .current) }),
            pending: notices
        )
        let waiting = await Self.waiting()
        guard !notices.allSatisfy({ notice in waiting.contains { Self.matches($0, notice) } }) else { return }
        for notice in notices {
            guard isSignedIn() else { return }
            do {
                try await center.add(Self.request(for: notice))
            } catch {
                AppLog.notifications.error("Failed to set run reminder: \(String(describing: error), privacy: .public)")
                return
            }
        }
        AppLog.notifications.info("Run reminders set: \(notices.count, privacy: .public)")
    }

    /// The runs still to do, from the watch's schedule, and the strength
    /// sessions, from the agenda. Until the agenda has been read this launch
    /// the ones last written for the widget stand in, as they do there.
    private static func sessions(in manager: WorkoutScheduleManager) -> [RunReminder.Session] {
        let calendar = Calendar.current
        let units = DisplayUnits.current
        let runs = manager.upcomingWorkouts.compactMap { scheduled in
            calendar.date(from: scheduled.date).map {
                RunReminder.Session(
                    runId: scheduled.plan.id,
                    title: scheduled.plan.displayTitle,
                    date: $0,
                    length: scheduled.plan.workout.plannedAmount?.length(units: units)
                )
            }
        }
        let strength = manager.didLoadAgenda
            ? NextRunSnapshot.Strength.ahead(in: manager.calendarEntries, at: Date(), calendar: calendar)
            : NextRunStore.read()?.strength ?? []
        return runs + strength.compactMap { session in
            // The day as the server writes it, which is a Gregorian one.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            return gregorian.date(from: DateComponents(year: session.year, month: session.month, day: session.day))
                .map { RunReminder.Session(runId: nil, title: session.title, date: $0) }
        }
    }

    private static func waiting() async -> [UNNotificationRequest] {
        await UNUserNotificationCenter.current().pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(RunReminder.identifierPrefix) }
    }

    /// Takes away what is not in the new set, and shown reminders of days
    /// that have nothing left to do.
    private static func clear(keeping shown: Set<String>, pending notices: [RunReminder.Notice] = []) async {
        let center = UNUserNotificationCenter.current()
        let stale = await waiting()
            .filter { request in !notices.contains { matches(request, $0) } }
            .map(\.identifier)
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        let done = await center.deliveredNotifications()
            .map(\.request.identifier)
            .filter { $0.hasPrefix(RunReminder.identifierPrefix) && !shown.contains($0) }
        if !done.isEmpty { center.removeDeliveredNotifications(withIdentifiers: done) }
    }

    static func request(for notice: RunReminder.Notice) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        if let link = notice.link {
            content.userInfo = [RunReminder.linkKey: link.absoluteString]
        }
        return UNNotificationRequest(
            identifier: notice.identifier,
            content: content,
            // By the phone's clock, wherever it is by then.
            trigger: UNCalendarNotificationTrigger(dateMatching: notice.fires, repeats: false)
        )
    }

    /// Whether iOS already holds this notification as it should be.
    static func matches(_ request: UNNotificationRequest, _ notice: RunReminder.Notice) -> Bool {
        guard let fires = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents else { return false }
        return request.identifier == notice.identifier
            && request.content.title == notice.title
            && request.content.body == notice.body
            && request.content.userInfo[RunReminder.linkKey] as? String == notice.link?.absoluteString
            && [fires.year, fires.month, fires.day, fires.hour, fires.minute]
                == [notice.fires.year, notice.fires.month, notice.fires.day, notice.fires.hour, notice.fires.minute]
    }
}
