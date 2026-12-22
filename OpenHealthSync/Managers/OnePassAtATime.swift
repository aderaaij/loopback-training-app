//
//  OnePassAtATime.swift
//  OpenHealthSync
//
//  Health reports one change through several observers at once, and each of
//  them asks for the same pass over the same data. This runs one pass at a
//  time and has everyone who asks during it share a single next one.
//

import Foundation

actor OnePassAtATime {
    private var current: Task<Void, any Error>?
    private var next: Task<Void, any Error>?

    /// Returns when a pass that began after this call has ended, and throws
    /// what that pass threw. The pass under way is not enough: it may have
    /// read Health just before the change this call is about.
    func run(_ pass: @escaping @Sendable () async throws -> Void) async throws {
        if let next { return try await next.value }

        guard let current else {
            let task = Task.detached(priority: Task.currentPriority) { try await self.go(pass) }
            self.current = task
            return try await task.value
        }

        let task = Task.detached(priority: Task.currentPriority) { try await self.go(pass, after: current) }
        next = task
        try await task.value
    }

    /// Always in a detached task. A pass is shared, so it must not carry
    /// what only its first caller has: called from a sync of the account
    /// before, it would do nothing for the new one's callers that joined it
    /// (`SyncPositions.asOnePass`).
    private func go(
        _ pass: @Sendable () async throws -> Void,
        after earlier: Task<Void, any Error>? = nil
    ) async throws {
        if let earlier {
            _ = await earlier.result
            current = next
            next = nil
        }
        defer { current = nil }
        try await pass()
    }
}
