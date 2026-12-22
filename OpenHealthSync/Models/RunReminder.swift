//
//  RunReminder.swift
//  OpenHealthSync
//
//  The reminder of what is planned next: when it goes and what it says.
//  `Managers/RunReminderScheduler.swift` hands the notifications to iOS.
//

import Foundation
import UserNotifications

/// When the athlete is reminded of a planned session. Off until chosen.
nonisolated enum RunReminder: String, CaseIterable, Identifiable, Sendable {
    case off
    case eveningBefore
    case morning

    /// `@AppStorage` key for the setting.
    static let storageKey = "runReminder"

    static func stored(in defaults: UserDefaults = .standard) -> RunReminder {
        defaults.string(forKey: storageKey).flatMap(RunReminder.init(rawValue:)) ?? .off
    }

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off:
            String(localized: "reminder.off", defaultValue: "Off", comment: "A choice for the reminder of planned sessions: none.")
        case .eveningBefore:
            String(localized: "The evening before", comment: "A choice for the reminder of planned sessions: the evening before the day of the session.")
        case .morning:
            String(localized: "On the morning", comment: "A choice for the reminder of planned sessions: in the morning of the day itself.")
        }
    }

    /// Late enough to know tomorrow, early enough to lay the kit out.
    static let eveningHour = 20
    /// Before most people leave the house.
    static let morningHour = 7

    /// Each notification of ours is named by the day of its session.
    static let identifierPrefix = "run-reminder-"
    /// The key in a notification's `userInfo` that holds the link to its run.
    static let linkKey = "runReminderLink"
    /// iOS keeps 64 waiting notifications for an app, and the others need
    /// room too. The set is made anew each time the schedule is read.
    static let limit = 7

    /// A planned session that is still to do.
    struct Session: Equatable, Sendable {
        /// The run's id; nil for a strength session, which has no screen of
        /// its own to open.
        let runId: UUID?
        let title: String
        let date: Date
        /// "8 km" or "45 min", when the total is known.
        var length: String? = nil
    }

    /// One notification.
    struct Notice: Equatable, Sendable {
        let identifier: String
        /// The moment on the phone's clock, to the minute.
        let fires: DateComponents
        let title: String
        let body: String
        let link: URL?
    }

    /// The name of a day's notification.
    static func identifier(for date: Date, calendar: Calendar) -> String {
        identifierPrefix + ScheduleDay.formatter(timeZone: calendar.timeZone).string(from: date)
    }

    /// How a notification of the app shows while the app is open: a reminder
    /// of a planned session as usual, any other not at all.
    static func presentation(of identifier: String) -> UNNotificationPresentationOptions {
        identifier.hasPrefix(identifierPrefix) ? [.banner, .list, .sound] : []
    }

    /// The notifications for what is planned: one per day, however many
    /// sessions it has, soonest first, and none whose moment has passed.
    func notices(for sessions: [Session], now: Date, calendar: Calendar) -> [Notice] {
        guard self != .off else { return [] }
        let days = Dictionary(grouping: sessions) { calendar.startOfDay(for: $0.date) }
        return Array(days.keys.sorted().lazy.compactMap { day -> Notice? in
            guard let moment = moment(for: day, calendar: calendar), moment > now,
                  let sessions = days[day] else { return nil }
            // A run first: it is what the notification can open.
            let ordered = sessions.enumerated().sorted { first, second in
                let (a, b) = (first.element, second.element)
                if (a.runId != nil) != (b.runId != nil) { return a.runId != nil }
                return a.date == b.date ? first.offset < second.offset : a.date < b.date
            }.map(\.element)
            return Notice(
                identifier: Self.identifier(for: day, calendar: calendar),
                fires: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: moment),
                title: title(for: ordered[0].title),
                body: Self.body(for: ordered),
                link: ordered[0].runId.flatMap(SessionLink.url(forRun:))
            )
        }.prefix(Self.limit))
    }

    private func moment(for day: Date, calendar: Calendar) -> Date? {
        switch self {
        case .off:
            return nil
        case .eveningBefore:
            guard let before = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
            return calendar.date(bySettingHour: Self.eveningHour, minute: 0, second: 0, of: before)
        case .morning:
            return calendar.date(bySettingHour: Self.morningHour, minute: 0, second: 0, of: day)
        }
    }

    private func title(for name: String) -> String {
        self == .eveningBefore
            ? String(localized: "Tomorrow: \(name)", comment: "Title of a notification the evening before a planned session. The placeholder is the session's name, as in Tomorrow: Easy Run.")
            : String(localized: "Today: \(name)", comment: "Title of a notification on the morning of a planned session. The placeholder is the session's name, as in Today: Easy Run.")
    }

    /// "8 km · Upper Body": the first session's length, then whatever else
    /// the day holds. Names and figures only, so nothing for the catalog.
    private static func body(for sessions: [Session]) -> String {
        let others = sessions.dropFirst().map { [$0.title, $0.length].compactMap(\.self).joined(separator: ", ") }
        return ([sessions[0].length].compactMap(\.self) + others).joined(separator: " · ")
    }
}
