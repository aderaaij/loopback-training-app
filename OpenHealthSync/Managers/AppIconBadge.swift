//
//  AppIconBadge.swift
//  OpenHealthSync
//
//  Puts the number of missed workouts without a reason on the app's icon
//  (`Models/MissedWorkoutBadge.swift` says which count). Only from here: no
//  notification carries a number, since one fixed when the notification was
//  scheduled would replace a newer one. Whether it shows is the athlete's
//  choice in iOS Settings; without permission iOS leaves the icon alone.
//

import UIKit
import UserNotifications
import os

@MainActor
final class AppIconBadge {
    static let shared = AppIconBadge()

    static let countedKey = "missedWorkoutsOnIcon"

    private let defaults: UserDefaults
    private let appIsOpen: () -> Bool
    private let write: (Int) async -> Void
    /// One at a time and in order, so an older number never lands on a newer.
    private var last: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        appIsOpen: @escaping () -> Bool = { UIApplication.shared.applicationState != .background },
        write: @escaping (Int) async -> Void = AppIconBadge.setOnIcon
    ) {
        self.defaults = defaults
        self.appIsOpen = appIsOpen
        self.write = write
    }

    /// The missed workouts as they are now. None takes the number off, as
    /// when the account signs out.
    func show(_ missed: [MissedWorkoutInfo]) {
        let before = counted
        let now = MissedWorkoutBadge.counted(missed: Set(missed.map(\.id)), before: before, appIsOpen: appIsOpen())
        // No number and none to come: nothing to tell iOS.
        guard !now.isEmpty || !before.isEmpty else { return }
        count(now)
    }

    /// One workout got its reason while the list of missed ones isn't known,
    /// as when iOS starts the app for a button on a notification.
    func takeOff(_ id: UUID) {
        let before = counted
        guard before.contains(id) else { return }
        count(before.subtracting([id]))
    }

    private func count(_ now: Set<UUID>) {
        counted = now
        let previous = last
        last = Task {
            await previous?.value
            await write(now.count)
        }
    }

    /// Returns once iOS has the number. For a pass in the background, where
    /// the app may be stopped as soon as it says it is ready.
    func settled() async {
        await last?.value
    }

    /// The workouts in the number. Kept, because iOS starts the app anew in
    /// the background and then only these may still be taken off.
    private var counted: Set<UUID> {
        get { Set((defaults.stringArray(forKey: Self.countedKey) ?? []).compactMap(UUID.init(uuidString:))) }
        set { defaults.set(newValue.map(\.uuidString).sorted(), forKey: Self.countedKey) }
    }

    private static func setOnIcon(_ count: Int) async {
        do {
            try await UNUserNotificationCenter.current().setBadgeCount(count)
        } catch {
            // Notifications or badges are off for the app, most likely.
            AppLog.notifications.info("Couldn't set the number on the icon: \(String(describing: error), privacy: .public)")
        }
    }
}
