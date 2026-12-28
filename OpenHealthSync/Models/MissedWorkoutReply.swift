//
//  MissedWorkoutReply.swift
//  OpenHealthSync
//
//  What a button on the notifications about a missed workout does: the one
//  that asks why, and the one after it that asks what now. Told apart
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
    /// The one that follows a reason: move the workout or skip it.
    static let whatNextCategory = "MISSED_WORKOUT_NEXT"
    /// The same without "Move to tomorrow", when tomorrow has a workout.
    static let whatNextOtherDayCategory = "MISSED_WORKOUT_NEXT_OTHER_DAY"

    static let whatNextRequestId = "missed-workout-what-next"

    /// Shown with the app open as well: the reason can be given with the
    /// notifications pulled down over it, or on the watch.
    static func presentation(of identifier: String) -> UNNotificationPresentationOptions {
        identifier == whatNextRequestId ? [.banner, .list] : []
    }

    static let categories = [
        oneWorkoutCategory, severalWorkoutsCategory, whatNextCategory, whatNextOtherDayCategory,
    ]

    /// The reasons that are a button, in order. iOS shows four buttons, and
    /// the last one opens the app for every other reason. Never one that
    /// opens a setback: being ill or injured has questions of its own.
    static let quickReasons: [MissedWorkoutReason] = [.busy, .tired, .weather]

    /// What was tapped, on the phone or on the watch.
    enum Button: Equatable, Sendable {
        case reason(MissedWorkoutReason)
        /// "Another reason…", "Check in", or the notification itself.
        case open
        case moveToTomorrow
        /// "Pick another day…"
        case pickDay
        case skip
        case dismiss

        /// Whether iOS brings the app to the front for it.
        var opensApp: Bool { self == .open || self == .pickDay }

        static let openIdentifier = "CHECK_IN"
        static let moveToTomorrowIdentifier = "MOVE_TOMORROW"
        static let pickDayIdentifier = "PICK_DAY"
        static let skipIdentifier = "SKIP"
        static let dismissIdentifier = "DISMISS"
        private static let reasonPrefix = "REASON_"

        static func identifier(for reason: MissedWorkoutReason) -> String {
            reasonPrefix + reason.rawValue
        }

        /// Anything this build doesn't know settles nothing.
        init(identifier: String) {
            if [UNNotificationDefaultActionIdentifier, Self.openIdentifier].contains(identifier) {
                self = .open
            } else if identifier == Self.moveToTomorrowIdentifier {
                self = .moveToTomorrow
            } else if identifier == Self.pickDayIdentifier {
                self = .pickDay
            } else if identifier == Self.skipIdentifier {
                self = .skip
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

    /// Whether the workout is still to do on the day it was missed.
    /// `schedule` is nil when the watch's schedule can't be read: then the
    /// notification is believed.
    static func isStillMissed(
        _ workout: MissedWorkoutInfo,
        in schedule: [MissedWorkoutBadge.Session]?,
        calendar: Calendar
    ) -> Bool {
        guard let schedule else { return true }
        // Taken off the schedule, done after all, skipped, made optional, or
        // on another day now.
        guard let session = schedule.first(where: { $0.id == workout.id }), session.canBeMissed,
              let date = session.date else { return false }
        return calendar.isDate(date, inSameDayAs: workout.scheduledDate)
    }

    /// How far the athlete got with a missed workout.
    enum Answer: Equatable, Sendable {
        case none
        /// Why, and not yet what now. "Adjust plan" is the same: the coach
        /// brings the workout up, and until then it can be moved or skipped.
        case reasonOnly
        /// Moved, skipped or waved away.
        case settled
    }

    /// What a workout moved to tomorrow would find there.
    enum Tomorrow: Equatable, Sendable {
        case free
        /// The names of what is planned.
        case taken([String])
        /// The watch's schedule can't be read.
        case unknown

        init(
            in schedule: [MissedWorkoutBadge.Session]?, for workout: MissedWorkoutInfo,
            now: Date, calendar: Calendar
        ) {
            guard let schedule, let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else {
                self = .unknown
                return
            }
            let names = schedule.filter { session in
                session.id != workout.id && session.isStillToDo
                    && session.date.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true
            }.map(\.name)
            self = names.isEmpty ? .free : .taken(names)
        }
    }

    enum Outcome: Equatable {
        /// Keep the reason on the phone, and send it when `sending`. Signed
        /// out, as after a token that ran out, it waits for the account's
        /// return like every unsent check-in.
        case save(MissedWorkoutInfo, MissedWorkoutReason, sending: Bool)
        /// Put this workout's question on screen, on the choice of a day when
        /// `pickingDay`.
        case ask(MissedWorkoutInfo, pickingDay: Bool)
        case moveToTomorrow(MissedWorkoutInfo)
        case skip(MissedWorkoutInfo)
        /// Tomorrow has a workout by now, or can't be looked at. Which of the
        /// two gives way is not for one tap to say, so ask once more, without
        /// tomorrow among the choices.
        case askWhatNext(MissedWorkoutInfo)
        /// Put the check-in on screen for whatever is missed by now.
        case askAboutAll
        case nothing
    }

    static func outcome(
        of button: Button,
        on notice: Notice,
        isStillMissed: Bool,
        answer: Answer,
        tomorrow: Tomorrow,
        isSignedIn: Bool,
        isSameAccount: Bool
    ) -> Outcome {
        guard isSameAccount else { return .nothing }
        // Moving and skipping change the plan, which needs an account.
        let undecided = isSignedIn && isStillMissed && answer == .reasonOnly
        switch button {
        case .dismiss:
            return .nothing
        case .reason(let reason):
            guard let workout = notice.workout, isStillMissed, answer == .none else { return .nothing }
            return .save(workout, reason, sending: isSignedIn)
        case .open:
            guard isSignedIn else { return .nothing }
            guard let workout = notice.workout else { return .askAboutAll }
            return isStillMissed && answer != .settled ? .ask(workout, pickingDay: false) : .nothing
        case .pickDay:
            guard let workout = notice.workout, undecided else { return .nothing }
            return .ask(workout, pickingDay: true)
        case .moveToTomorrow:
            guard let workout = notice.workout, undecided else { return .nothing }
            return tomorrow == .free ? .moveToTomorrow(workout) : .askWhatNext(workout)
        case .skip:
            guard let workout = notice.workout, undecided else { return .nothing }
            return .skip(workout)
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

    /// What the athlete decided after giving the reason in `given`. A
    /// check-in of its own: the upload of the first may still be under way,
    /// and the server keeps the last one per workout.
    convenience init(deciding action: MissedWorkoutAction, newDate: Date? = nil, after given: WorkoutFeedback) {
        self.init(
            workoutId: given.workoutId,
            workoutName: given.workoutName,
            scheduledDate: given.scheduledDate,
            reason: given.reason,
            action: action,
            reasonNote: given.reasonNote,
            newDate: newDate
        )
        // The same miss, also when the phone has travelled in between.
        scheduledDay = given.scheduledDay
    }

    var answer: MissedWorkoutReply.Answer {
        action == .adjust && !dismissed ? .reasonOnly : .settled
    }
}

/// A workout missed on a day. Moved and missed again, it is another one.
private nonisolated struct Miss: Hashable {
    let workoutId: UUID
    let day: String
}

extension Sequence where Element == WorkoutFeedback {
    /// The check-in that holds for the workout scheduled on `date`: the last,
    /// since one with only a reason can be followed by one that moves or
    /// skips it.
    func latest(for workoutId: UUID, scheduledOn date: Date, calendar: Calendar = .current) -> WorkoutFeedback? {
        filter { $0.covers(workoutId: workoutId, scheduledOn: date, calendar: calendar) }.max { $0.detectedAt < $1.detectedAt }
    }

    /// One check-in per missed workout, the last of each, in the order they
    /// were in: a reason and the decision after it are one missed workout.
    func lastOfEach(calendar: Calendar = .current) -> [WorkoutFeedback] {
        var last: [Miss: WorkoutFeedback] = [:]
        for entry in self {
            let miss = Miss(workoutId: entry.workoutId, day: entry.day(calendar: calendar))
            if let known = last[miss], known.detectedAt >= entry.detectedAt { continue }
            last[miss] = entry
        }
        let kept = Set(last.values.map(\.id))
        return filter { kept.contains($0.id) }
    }
}
