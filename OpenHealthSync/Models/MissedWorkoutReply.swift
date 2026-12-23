//
//  MissedWorkoutReply.swift
//  OpenHealthSync
//
//  What a button on the notification about a missed workout does. Told apart
//  from doing it (`Managers/MissedWorkoutAnswers.swift`), because iOS may start
//  the app in the background for one tap, hours after the notification was
//  made, and by then the workout may be done, moved or answered.
//

import Foundation
import UserNotifications

nonisolated enum MissedWorkoutReply {
    // MARK: - The notification

    /// About one workout: its buttons give the reason.
    static let oneWorkoutCategory = "MISSED_WORKOUT_REASON"
    /// About several, where one tap can't say which. Notifications of builds
    /// from before the reasons carry this one too.
    static let severalWorkoutsCategory = "MISSED_WORKOUT"

    /// The reasons that are a button, in order. iOS shows four buttons, and
    /// the last one opens the app for every other reason. Never one that
    /// opens a setback: being ill or injured has questions of its own.
    static let quickReasons: [MissedWorkoutReason] = [.busy, .tired, .weather]

    /// What was tapped, on the phone or on the watch.
    enum Button: Equatable, Sendable {
        case reason(MissedWorkoutReason)
        /// "Another reason…", "Check in", or the notification itself.
        case open
        case dismiss

        static let openIdentifier = "CHECK_IN"
        static let dismissIdentifier = "DISMISS"
        private static let reasonPrefix = "REASON_"

        static func identifier(for reason: MissedWorkoutReason) -> String {
            reasonPrefix + reason.rawValue
        }

        /// Anything this build doesn't know settles nothing.
        init(identifier: String) {
            if [UNNotificationDefaultActionIdentifier, Self.openIdentifier].contains(identifier) {
                self = .open
            } else if identifier.hasPrefix(Self.reasonPrefix),
                      let reason = MissedWorkoutReason(rawValue: String(identifier.dropFirst(Self.reasonPrefix.count))),
                      quickReasons.contains(reason) {
                self = .reason(reason)
            } else {
                self = .dismiss
            }
        }
    }

    /// What the notification carries for its answer.
    struct Notice: Equatable, Sendable {
        /// Nil when it is about several workouts.
        let workout: MissedWorkoutInfo?
        /// Whose workout it is, by the server's id and by name. Either can be
        /// missing (`AccountChange.Account`).
        let accountId: String?
        let accountName: String?

        private enum Key {
            static let id = "missedWorkoutId"
            static let name = "missedWorkoutName"
            static let date = "missedWorkoutDate"
            static let accountId = "missedWorkoutAccountId"
            static let accountName = "missedWorkoutAccountName"
        }

        init(workout: MissedWorkoutInfo?, accountId: String?, accountName: String?) {
            self.workout = workout
            self.accountId = accountId
            self.accountName = accountName
        }

        init(userInfo: [AnyHashable: Any]) {
            if let id = (userInfo[Key.id] as? String).flatMap(UUID.init(uuidString:)),
               let name = userInfo[Key.name] as? String,
               let seconds = userInfo[Key.date] as? Double {
                workout = MissedWorkoutInfo(
                    id: id, displayName: name, scheduledDate: Date(timeIntervalSince1970: seconds)
                )
            } else {
                workout = nil
            }
            accountId = userInfo[Key.accountId] as? String
            accountName = userInfo[Key.accountName] as? String
        }

        var userInfo: [AnyHashable: Any] {
            var info: [AnyHashable: Any] = [:]
            if let workout {
                info[Key.id] = workout.id.uuidString
                info[Key.name] = workout.displayName
                info[Key.date] = workout.scheduledDate.timeIntervalSince1970
            }
            info[Key.accountId] = accountId
            info[Key.accountName] = accountName
            return info
        }

        /// Whether the phone's account is still the one this was about. Goes
        /// by the same rule as the check-ins the phone keeps, so an answer is
        /// saved exactly when they still are this account's.
        func isFor(_ account: AccountChange.Account) -> Bool {
            let before = AccountChange.Account(
                id: accountId, username: accountName ?? "", serverURL: account.serverURL
            )
            return !AccountChange.from(before, to: account).isAnotherAccount
        }
    }

    // MARK: - The answer

    /// Whether the workout still waits for a reason. `schedule` is nil when
    /// the watch's schedule can't be read: then the notification is believed.
    static func isStillMissed(
        _ workout: MissedWorkoutInfo,
        in schedule: [MissedWorkoutBadge.Session]?,
        isAnswered: Bool,
        calendar: Calendar
    ) -> Bool {
        guard !isAnswered else { return false }
        guard let schedule else { return true }
        // Taken off the schedule, done after all, or on another day now.
        guard let session = schedule.first(where: { $0.id == workout.id }), !session.isDone,
              let date = session.date else { return false }
        return calendar.isDate(date, inSameDayAs: workout.scheduledDate)
    }

    enum Outcome: Equatable {
        /// Keep the reason on the phone, and send it when `sending`. Signed
        /// out, as after a token that ran out, it waits for the account's
        /// return like every unsent check-in.
        case save(MissedWorkoutInfo, MissedWorkoutReason, sending: Bool)
        /// Put this workout's question on screen.
        case ask(MissedWorkoutInfo)
        /// Put the check-in on screen for whatever is missed by now.
        case askAboutAll
        case nothing
    }

    static func outcome(
        of button: Button,
        on notice: Notice,
        isStillMissed: Bool,
        isSignedIn: Bool,
        isSameAccount: Bool
    ) -> Outcome {
        guard isSameAccount else { return .nothing }
        switch button {
        case .dismiss:
            return .nothing
        case .reason(let reason):
            guard let workout = notice.workout, isStillMissed else { return .nothing }
            return .save(workout, reason, sending: isSignedIn)
        case .open:
            guard isSignedIn else { return .nothing }
            guard let workout = notice.workout else { return .askAboutAll }
            return isStillMissed ? .ask(workout) : .nothing
        }
    }
}

extension WorkoutFeedback {
    /// The check-in one tap on a reason files. Its action is "adjust": the
    /// server only records it and the coach brings it up, where a skip would
    /// take the workout off the plan for good and a move needs a day. Neither
    /// is something the athlete said.
    convenience init(quickReason reason: MissedWorkoutReason, for workout: MissedWorkoutInfo) {
        self.init(
            workoutId: workout.id,
            workoutName: workout.displayName,
            scheduledDate: workout.scheduledDate,
            reason: reason,
            action: .adjust
        )
    }
}
