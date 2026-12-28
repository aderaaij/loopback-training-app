//
//  PhoneStore.swift
//  OpenHealthSync
//
//  What a server would hold for one athlete, in one file on the phone: the
//  plan, its sessions, what the athlete told about themselves, and of each
//  run what ties it to a session. The samples and the route of a run are
//  never written here.
//

import Foundation

actor PhoneStore {
    /// Of the file. One written by a later build is left as it is.
    static let version = 1

    nonisolated struct Plan: Codable, Sendable {
        var id = UUID()
        var name: String
        var activity = "running"
        var status = "active"
        /// "yyyy-MM-dd", as a server gives them.
        var start: String
        var end: String?
        var description: String?
        var metadata: JSONValue?
    }

    nonisolated struct Session: Codable, Sendable {
        var id = UUID()
        var plan: UUID
        var note: String?
        /// As a server's queue has it: pending until the phone has put it on
        /// the watch, then synced, then completed or skipped.
        var status = "pending"
        var completedAt: Date?
        /// As the watch gets it, in the wire format.
        var composition: QueuedWorkoutComposition
        var date: Date
        /// Set when a newer plan took its place: the id of the request to
        /// take it off the watch.
        var leavesWatch: UUID?
    }

    nonisolated struct Run: Codable, Sendable {
        var id: UUID
        var session: UUID?
        var manual = false
        var activityType: String
        var start: Date
        var end: Date
        var duration: Double
        var distance: Double?
        var effort: Double?
        var splits: [Split]?
        /// Nil for a run that matched its session, and in a file from
        /// before this was kept.
        var deviation: Deviation?
    }

    /// How a run differed from the session it counts for, as the app
    /// compared the two, and the athlete's answer once there is one.
    nonisolated struct Deviation: Codable, Sendable, Equatable {
        var kind: String
        var difference: String?
        var measure: String
        var planned: Double
        var actual: Double
        var estimated: Bool?
        var stepsPlanned: Int?
        var stepsCompleted: Int?
        var sessionName: String?
        var reason: String?
        var note: String?
    }

    /// What the athlete told for the coach: the answers of the first
    /// questions, and time away. A server hands these to the coach.
    nonisolated struct Note: Codable, Sendable {
        var id = UUID()
        var kind: String
        var summary: String
        var body: String?
        var importance: Int
        /// What the app finds its own note again by.
        var conversation: String?
        /// After this it is no longer listed.
        var expires: Date?
        var written: Date
    }

    nonisolated struct Contents: Codable, Sendable {
        var version = PhoneStore.version
        /// Stands for the account. A store that was deleted and begun again
        /// has another one, so the app clears what it kept for the last.
        var account = UUID()
        var plans: [Plan] = []
        var sessions: [Session] = []
        var runs: [Run] = []
        var feedback: [WorkoutFeedbackPayload] = []
        var consent: [String]?
        /// Nil in a file from before the notes were kept.
        var notes: [Note]?
    }

    nonisolated enum Failure: Error, Equatable {
        /// Written by a later build of the app.
        case newer(Int)
    }

    private let file: URL
    private var loaded: Contents?

    init(file: URL) { self.file = file }

    /// A file that is there and can't be read is an error, never an empty
    /// store: writing over it would lose the plan.
    func read() throws -> Contents {
        if let loaded { return loaded }
        guard FileManager.default.fileExists(atPath: file.path) else {
            let fresh = Contents()
            try write(fresh)
            return fresh
        }
        let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: file))
        guard contents.version <= Self.version else { throw Failure.newer(contents.version) }
        loaded = contents
        return contents
    }

    @discardableResult
    func change<T: Sendable>(_ work: @Sendable (inout Contents) throws -> T) throws -> T {
        var contents = try read()
        let result = try work(&contents)
        try write(contents)
        return result
    }

    /// Readable once the phone has been unlocked after a restart: Health
    /// wakes the app for a finished run while it is locked.
    private func write(_ contents: Contents) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(contents)
            .write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        loaded = contents
    }

    /// The athlete signed out.
    func delete() throws {
        loaded = nil
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    /// Takes a plan an assistant wrote. See `Contents.take`.
    @discardableResult
    func take(plan: Plan, sessions: [Session], now: Date, from: Date) throws -> Taking {
        try change { $0.take(plan: plan, sessions: sessions, now: now, from: from) }
    }

    /// What taking a plan does, to say before it is done and after.
    nonisolated struct Taking: Equatable, Sendable {
        /// True when it is the plan the athlete has, going on: the same
        /// first day. False for a plan that takes the place of the last.
        var goesOn = false
        /// Sessions that came with it.
        var added = 0
        /// Sessions that were still to come, and go.
        var replaced = 0
        /// Sessions in the file from before the day it counts from: what
        /// the phone has of those days stays as it is.
        var leftOut = 0
    }
}

nonisolated extension PhoneStore.Contents {
    /// What `take` would do, with nothing changed.
    func taking(plan: PhoneStore.Plan, sessions: [PhoneStore.Session], now: Date, from: Date) -> PhoneStore.Taking {
        var copy = self
        return copy.take(plan: plan, sessions: sessions, now: now, from: from)
    }

    /// A plan with the first day of the one the athlete has is that plan
    /// going on: the coach sent its next weeks, or changed what lies ahead.
    /// It keeps what was run, skipped and missed, and its sessions from
    /// `from` on make way for the ones that came. Any other plan takes the
    /// place of the last one's sessions that are still to come, and what was
    /// run or skipped stays with its plan, which is put away. Sessions that
    /// go and are on the watch already are listed to come off it.
    /// - Parameter from: The first day a session of a plan going on can be
    ///   on: tomorrow.
    mutating func take(
        plan: PhoneStore.Plan, sessions new: [PhoneStore.Session], now: Date, from: Date
    ) -> PhoneStore.Taking {
        if let i = plans.firstIndex(where: { $0.status == "active" && $0.start == plan.start }) {
            let id = plans[i].id
            plans[i].name = plan.name
            plans[i].end = plan.end
            plans[i].description = plan.description
            plans[i].metadata = plan.metadata

            var replaced = 0
            for j in sessions.indices
            where sessions[j].plan == id && sessions[j].date >= from && sessions[j].leavesWatch == nil {
                switch sessions[j].status {
                case "pending": replaced += 1
                case "synced":
                    sessions[j].leavesWatch = UUID()
                    replaced += 1
                default: break
                }
            }
            sessions.removeAll { $0.plan == id && $0.date >= from && $0.status == "pending" }

            let added = new.filter { $0.date >= from }.map { session in
                var session = session
                session.plan = id
                return session
            }
            sessions += added
            return PhoneStore.Taking(goesOn: true, added: added.count, replaced: replaced, leftOut: new.count - added.count)
        }

        for i in plans.indices where plans[i].status == "active" {
            plans[i].status = "archived"
        }
        var replaced = sessions.count { $0.status == "pending" }
        sessions.removeAll { $0.status == "pending" }
        for i in sessions.indices where sessions[i].status == "synced" && sessions[i].date >= now && sessions[i].leavesWatch == nil {
            sessions[i].leavesWatch = UUID()
            replaced += 1
        }
        // A plan that nothing was run of leaves nothing to look back on.
        let kept = Set(sessions.filter { $0.leavesWatch == nil }.map(\.plan))
        plans.removeAll { !kept.contains($0.id) }
        plans.append(plan)
        sessions += new
        return PhoneStore.Taking(goesOn: false, added: new.count, replaced: replaced, leftOut: 0)
    }
}
