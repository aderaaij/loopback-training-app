//
//  HealthHistoryLimits.swift
//  OpenHealthSync
//
//  From iOS 27 on, the athlete can share only the recent part of what Apple
//  Health holds: the past 30 days and everything after. Health then says from
//  which moment on each kind of data can be read. This file holds what follows
//  from that: which days can be sent whole, what to tell the athlete, and what
//  is still to be sent once more is shared. Reading Health is up to
//  `Managers/HealthHistoryAccess.swift`.
//
//  Two things Health does (tried in the iOS 27.3 simulator):
//    - The limit is a moment in the middle of a day, the one the athlete
//      answered at, and stays there. A sample that ends after it can be read,
//      also when it began before.
//    - A kind of data with no limit is shared in full, or not at all. Health
//      doesn't say which.
//

import Foundation

/// From when on each kind of data can be read, by the identifier of its
/// Health type. A kind that isn't in here has no limit that Health tells of.
nonisolated struct HealthHistoryLimits: Equatable, Sendable {
    private(set) var earliest: [String: Date] = [:]

    subscript(type: String) -> Date? { earliest[type] }

    /// Takes over what was just read about `types`, and leaves the rest.
    mutating func update(_ types: Set<String>, with new: HealthHistoryLimits) {
        for type in types { earliest[type] = new[type] }
    }

    // MARK: - Whole days

    /// The start of the first day that can be read from its first moment on.
    /// A total for the day the limit falls in would be the tail of that day,
    /// and the server would put it in place of a whole one it has.
    static func firstWholeDay(from limit: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: limit)
        guard day < limit, let next = calendar.date(byAdding: .day, value: 1, to: day) else { return day }
        // Not every day begins at 00:00: where the clocks go forward at
        // midnight it begins at 01:00.
        return calendar.startOfDay(for: next)
    }

    /// The start of the first night that can be read whole. The server counts
    /// a night from noon to noon.
    static func firstWholeNight(from limit: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: limit)
        for offset in 0...1 {
            guard let on = calendar.date(byAdding: .day, value: offset, to: day),
                  let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: on),
                  noon >= limit
            else { continue }
            return noon
        }
        return firstWholeDay(from: limit, calendar: calendar)
    }

    /// Where reading daily totals of `type` begins, when `start` was asked for.
    func firstDay(of type: String, from start: Date, calendar: Calendar) -> Date {
        guard let limit = earliest[type] else { return start }
        return max(start, Self.firstWholeDay(from: limit, calendar: calendar))
    }

    // MARK: - What the athlete is told

    /// How much of a domain is held back.
    struct Notice: Equatable, Sendable {
        let from: Date
        /// Every kind of data in the domain begins on that day. Otherwise it
        /// is true of some, the others being shared from an earlier day, in
        /// full, or not at all.
        let isAll: Bool
    }

    /// Nil when Health tells of no limit for any of `types`.
    func notice(for types: Set<String>, calendar: Calendar) -> Notice? {
        let limits = types.compactMap { earliest[$0] }
        guard let latest = limits.max() else { return nil }
        let sameDay = limits.allSatisfy { calendar.isDate($0, inSameDayAs: latest) }
        return Notice(from: latest, isAll: sameDay && limits.count == types.count)
    }
}

/// How far back each kind of data had been shared when it was last sent, kept
/// so that the older part goes once it is shared as well.
nonisolated struct HealthHistorySent: Equatable, Codable, Sendable {
    /// The limit at the time, by the identifier of the Health type.
    private(set) var back: [String: Date] = [:]

    /// A limit seen for the first time. One noted earlier stays: what lies
    /// before it is still to be sent, whatever the limit is now.
    mutating func note(_ limits: HealthHistoryLimits) {
        back.merge(limits.earliest) { noted, _ in noted }
    }

    /// The kinds of data that may be shared from further back than when they
    /// were sent, with the stretch to look for a sample in. "May", because a
    /// limit that is gone can also mean that nothing is shared any more. Only
    /// a sample from that stretch tells the two apart.
    ///
    /// The stretch ends where the days that were sent begin, which is after
    /// the limit: the day the limit fell in was held back.
    ///
    /// `start` is where the history to be sent begins.
    func toLookInto(
        _ types: Set<String>, now limits: HealthHistoryLimits, from start: Date, calendar: Calendar
    ) -> [String: DateInterval] {
        var stretches: [String: DateInterval] = [:]
        for type in types {
            guard let noted = back[type] else { continue }
            let limit = limits[type]
            if let limit, limit >= noted { continue }
            let from = max(start, limit ?? start)
            guard from < noted else { continue }
            stretches[type] = DateInterval(
                start: from, end: HealthHistoryLimits.firstWholeDay(from: noted, calendar: calendar)
            )
        }
        return stretches
    }

    /// The history of `types` was sent as far as it can be read now.
    /// `readable` are those in which an older sample was found.
    mutating func sent(_ types: Set<String>, now limits: HealthHistoryLimits, readable: Set<String>) {
        for type in types {
            if let limit = limits[type] {
                back[type] = min(back[type] ?? limit, limit)
            } else if readable.contains(type) {
                back[type] = nil
            }
        }
    }

    /// When the workouts began that are to go once more, because something
    /// recorded in them that wasn't shared when they went can be read now. Nil
    /// when there are none.
    ///
    /// The server puts what comes in place of what it has, and it may have a
    /// workout whole, from before the athlete set a limit. So one goes again
    /// only if nothing in it is still held back: it began after every limit
    /// there is now. A limit that is gone can also mean that nothing is shared
    /// any more. For the types in `expected`, those that nearly every workout
    /// has, it is taken to mean that until an older sample turns up. The other
    /// types may simply have none.
    ///
    /// The workouts themselves (`workouts`) being shared from further back is
    /// no reason: those that went are on the server.
    func toSendAgain(
        workouts: String, expected: Set<String>, now limits: HealthHistoryLimits, readable: Set<String>
    ) -> Range<Date>? {
        guard let before = readable.filter({ $0 != workouts }).compactMap({ back[$0] }).max() else { return nil }
        let unproven = expected.subtracting(readable).compactMap { back[$0] }
        let from = (Array(limits.earliest.values) + unproven).max() ?? .distantPast
        return from < before ? from..<before : nil
    }

    // MARK: - Kept between launches

    init() {}

    init(key: String, in defaults: UserDefaults = .standard) {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(Self.self, from: data) else { return }
        self = stored
    }

    /// Goes through `SyncPositions`: it is about one account on one server.
    func save(key: String, in defaults: UserDefaults = .standard) {
        guard self != Self(key: key, in: defaults), let data = try? JSONEncoder().encode(self) else { return }
        SyncPositions.write(data, forKey: key, in: defaults)
    }
}
