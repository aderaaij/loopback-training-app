//
//  HealthRecordIndex.swift
//  OpenHealthSync
//
//  What the readings in Apple Health were, so that a deletion can be passed
//  on. Health names a deleted reading by its id and says nothing else about
//  it: not the night it was in, not the day it was weighed. So the app keeps
//  a list of ids with what each stood for, and looks a deleted one up there.
//
//  A deletion is only ever taken from Health saying so. A reading that is not
//  in an answer proves nothing: the permission can be off, the phone locked,
//  or a new phone still filling from iCloud.
//

import Foundation

nonisolated struct HealthRecordIndex: Codable, Equatable, Sendable {
    /// Goes up when the file is laid out differently; an older one is then
    /// filled anew.
    static let currentVersion = 1

    /// A night is some tens of samples, so sleep goes back less far than the
    /// rest: 90 nights are a few thousand entries, a few hundred kB. What is
    /// deleted or rewritten by hand or by an app is mostly the last weeks.
    static let sleepReach = 90
    /// A reading or two a day, so these can go back as far as the history
    /// push does.
    static let valueReach = 366
    /// How long to wait before asking a server again that doesn't know
    /// deletions. It can be updated any day.
    static let pause: TimeInterval = 6 * 3600

    /// The daily figures a deletion is passed on for, by their column on the
    /// server. All of them are the body domain's.
    enum Value: String, Codable, CaseIterable, Sendable {
        case weight
        case bodyFat = "body_fat_percentage"
        case leanMass = "lean_body_mass"
        case vo2Max = "vo2_max"
    }

    /// One figure of one day on the server.
    struct Figure: Codable, Hashable, Sendable {
        let value: Value
        let date: String                    // yyyy-MM-dd
    }

    /// The day a reading was filed under, and the zone that made it that day.
    struct Filed: Codable, Hashable, Sendable {
        let figure: Figure
        let zone: String
    }

    private(set) var version = HealthRecordIndex.currentVersion

    /// How far Health's list of changes has been read. Kept in the same file
    /// as what was read, so that neither can be there without the other.
    private(set) var sleepAnchor: Data?
    private(set) var valueAnchors: [String: Data] = [:]

    private(set) var sleep: [UUID: SleepSamplePayload] = [:]
    private(set) var values: [UUID: Filed] = [:]

    /// Deleted in Health, and not yet at the server.
    private(set) var waitingSleep: Set<SleepSamplePayload> = []
    /// Figures that lost a reading and have to be read again.
    private(set) var waitingValues: Set<Filed> = []
    /// Figures the server emptied. An app that takes a reading out and puts
    /// it back later would otherwise leave the day empty: the usual sync does
    /// not reach back to an old one.
    private(set) var emptied: Set<Figure> = []

    /// Set when the server turned out not to know deletions.
    private(set) var askAgain: Date?

    // MARK: - What Health reported

    /// `mayGo` leaves out what this account never got from this phone
    /// (`SyncPositions`).
    mutating func noteSleep(
        added: [UUID: SleepSamplePayload], deleted: [UUID], anchor: Data,
        mayGo: (SleepSamplePayload) -> Bool = { _ in true }
    ) {
        sleep.merge(added) { $1 }
        waitingSleep.subtract(added.values)
        let gone = deleted.compactMap { sleep.removeValue(forKey: $0) }
        if !gone.isEmpty {
            // Health swaps a sample for the same one under another id, and
            // two apps' copies can be alike to the second. The server holds
            // those once.
            let left = Set(sleep.values)
            waitingSleep.formUnion(gone.filter { !left.contains($0) && mayGo($0) })
        }
        sleepAnchor = anchor
    }

    mutating func note(
        _ value: Value, added: [UUID: Date], deleted: [UUID], anchor: Data,
        in timeZone: TimeZone, mayGo: (_ date: String) -> Bool = { _ in true }
    ) {
        let formatter = ScheduleDay.formatter(timeZone: timeZone)
        for (id, date) in added where values[id] == nil {
            let filed = Filed(
                figure: Figure(value: value, date: formatter.string(from: date)), zone: timeZone.identifier
            )
            values[id] = filed
            if emptied.remove(filed.figure) != nil { waitingValues.insert(filed) }
        }
        for id in deleted {
            guard let filed = values.removeValue(forKey: id), mayGo(filed.figure.date) else { continue }
            waitingValues.insert(filed)
        }
        valueAnchors[value.rawValue] = anchor
    }

    func anchor(for value: Value) -> Data? { valueAnchors[value.rawValue] }

    // MARK: - What to do about a figure

    /// A day of Health, read again.
    enum Reading: Equatable, Sendable {
        case found(Double)
        case nothing
        /// Health did not answer.
        case closed
    }

    enum Decision: Equatable, Sendable {
        case send(Double)
        case clear
        case wait
    }

    /// The day is read in the zone it was filed in and in the phone's, which
    /// can differ after a trip. It is only cleared when neither has a reading
    /// and the list knows of none either: a list that does, next to a Health
    /// that shows nothing, is what a permission switched off looks like.
    func decide(_ figure: Figure, readings: [Reading]) -> Decision {
        if readings.isEmpty || readings.contains(.closed) { return .wait }
        for case .found(let value) in readings { return .send(value) }
        return values.values.contains { $0.figure == figure } ? .wait : .clear
    }

    /// The zones a waiting figure was filed in, the phone's own first.
    func waitingFigures(phone: TimeZone) -> [Figure: [TimeZone]] {
        waitingValues.reduce(into: [:]) { found, filed in
            var zones = found[filed.figure] ?? [phone]
            if let zone = TimeZone(identifier: filed.zone), !zones.contains(zone) { zones.append(zone) }
            found[filed.figure] = zones
        }
    }

    // MARK: - What became of it

    mutating func sleepIsSettled(_ samples: some Sequence<SleepSamplePayload>) {
        waitingSleep.subtract(samples)
    }

    mutating func settle(sent: Set<Figure>, cleared: Set<Figure>) {
        waitingValues = waitingValues.filter { !sent.contains($0.figure) && !cleared.contains($0.figure) }
        emptied.formUnion(cleared)
    }

    /// Whether to send a deletion now. A date further off than the pause was
    /// written while the phone's clock was ahead.
    func mayAsk(at now: Date) -> Bool {
        guard let askAgain else { return true }
        return now >= askAgain || askAgain.timeIntervalSince(now) > Self.pause
    }

    mutating func serverKnowsDeletions(_ knows: Bool, at now: Date) {
        askAgain = knows ? nil : now.addingTimeInterval(Self.pause)
    }

    // MARK: - What to let go of

    /// A kind of data that is no longer shared is not kept here either. When
    /// it is shared again, the list is filled anew.
    mutating func keep(only domains: DataDomains) {
        if !domains.contains(.recovery) {
            sleepAnchor = nil
            sleep = [:]
            waitingSleep = []
        }
        if !domains.contains(.body) {
            valueAnchors = [:]
            values = [:]
            waitingValues = []
            emptied = []
        }
    }

    static func start(of days: Int, before now: Date) -> Date {
        now.addingTimeInterval(-Double(days) * 86_400)
    }

    /// Drops what is too long ago. A deletion that waits for a newer server
    /// is kept as long as the figures are.
    mutating func forget(before now: Date) {
        let sleepBegins = Self.start(of: Self.sleepReach, before: now)
        let valuesBegin = Self.start(of: Self.valueReach, before: now)
        let firstDay = ScheduleDay.formatter(timeZone: .gmt).string(from: valuesBegin)
        sleep = sleep.filter { $0.value.end >= sleepBegins }
        waitingSleep = waitingSleep.filter { $0.end >= valuesBegin }
        values = values.filter { $0.value.figure.date >= firstDay }
        waitingValues = waitingValues.filter { $0.figure.date >= firstDay }
        emptied = emptied.filter { $0.date >= firstDay }
    }
}
