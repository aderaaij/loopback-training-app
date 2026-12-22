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
            let task = Task {
                defer { self.current = nil }
                try await pass()
            }
            self.current = task
            return try await task.value
        }

        let task = Task {
            _ = await current.result
            self.current = self.next
            self.next = nil
            defer { self.current = nil }
            try await pass()
        }
        next = task
        try await task.value
    }
}
