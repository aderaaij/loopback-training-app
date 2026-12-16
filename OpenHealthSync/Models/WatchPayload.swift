//
//  WatchPayload.swift
//  OpenHealthSync
//
//  What the phone hands the watch app: the Next Run snapshot, or the word
//  that it has none. The watch app can't read the schedule the phone made
//  and holds no token for the server, so this is all it knows.
//
//  It travels as an "application context" of Watch Connectivity: the phone
//  sets the latest one, and the watch gets it when it can. A later one
//  replaces an earlier one that hasn't arrived yet.
//
//  This file is compiled into the app and into the watch app.
//

import Foundation

nonisolated enum WatchPayload {
    /// What one delivery tells the watch.
    enum Update: Equatable, Sendable {
        /// The runs to show from now on.
        case runs(NextRunSnapshot)
        /// The phone has none to give: nobody is signed in there, or the app
        /// hasn't looked at the schedule yet.
        case nothing
    }

    static let runsKey = "nextRuns"
    static let sentKey = "sent"

    /// - Parameter sentAt: goes along so that no two deliveries are equal.
    ///   Watch Connectivity doesn't send a context that equals the last one,
    ///   and a watch app that was installed since still has to be told.
    static func context(for snapshot: NextRunSnapshot?, sentAt: Date) -> [String: Any] {
        var runs = Data()
        if let snapshot, let encoded = try? JSONEncoder().encode(snapshot) {
            runs = encoded
        }
        return [runsKey: runs, sentKey: sentAt.timeIntervalSince1970]
    }

    /// Nil for a context that says nothing the watch app can use: one that
    /// isn't ours, or runs written in a way this build can't read. What the
    /// watch shows then stays as it is.
    static func update(from context: [String: Any]) -> Update? {
        guard let runs = context[runsKey] as? Data else { return nil }
        if runs.isEmpty { return .nothing }
        guard let snapshot = try? JSONDecoder().decode(NextRunSnapshot.self, from: runs) else { return nil }
        return .runs(snapshot)
    }

    /// What the store holds, as the watch would be told it.
    static func update(for snapshot: NextRunSnapshot?) -> Update {
        snapshot.map(Update.runs) ?? .nothing
    }
}
