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

    /// A new plan takes the place of the last one's sessions that are still
    /// to come. Those already on the watch are listed to come off it, and
    /// what was run or skipped stays with its plan, which is put away.
    func replace(plan: Plan, sessions: [Session], now: Date) throws {
        try change { store in
            for i in store.plans.indices where store.plans[i].status == "active" {
                store.plans[i].status = "archived"
            }
            store.sessions.removeAll { $0.status == "pending" }
            for i in store.sessions.indices where store.sessions[i].status == "synced" && store.sessions[i].date >= now {
                store.sessions[i].leavesWatch = UUID()
            }
            // A plan that nothing was run of leaves nothing to look back on.
            let kept = Set(store.sessions.filter { $0.leavesWatch == nil }.map(\.plan))
            store.plans.removeAll { !kept.contains($0.id) }
            store.plans.append(plan)
            store.sessions += sessions
        }
    }
}
