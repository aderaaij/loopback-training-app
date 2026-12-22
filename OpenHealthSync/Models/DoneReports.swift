//
//  DoneReports.swift
//  OpenHealthSync
//
//  Which of the watch's finished sessions the server still has to hear of.
//  WorkoutKit never drops a finished session by itself, so the watch can hold
//  dozens, and all but the last were reported long ago.
//

import Foundation

nonisolated struct DoneReports {
    private var sent: Set<UUID> = []
    /// Open again on the server since the app last read its list, which may
    /// still have them as completed.
    private var reopened: Set<UUID> = []

    /// - Parameters:
    ///   - done: the sessions the watch ticked off.
    ///   - completedOnServer: those the server listed as completed.
    func toSend(done: [UUID], completedOnServer: Set<UUID>) -> [UUID] {
        done.filter { reopened.contains($0) || (!sent.contains($0) && !completedOnServer.contains($0)) }
    }

    mutating func noteSent(_ id: UUID) {
        sent.insert(id)
        reopened.remove(id)
    }

    mutating func noteReopened(_ id: UUID) {
        reopened.insert(id)
    }
}
