//
//  SharedRun.swift
//  OpenHealthSync
//
//  One run of a piece of work at a time, shared by everyone who asks for it
//  while it is under way. Opening the app asks for a refresh twice, once
//  because the screen appears and once because the app came to the front.
//

import Foundation

@MainActor
final class SharedRun {
    private var current: Task<Void, Never>?

    /// Starts `work`, or waits for the run that is already under way.
    func run(_ work: @escaping @MainActor () async -> Void) async {
        if let current { return await current.value }
        let task = Task { await work() }
        current = task
        await task.value
        if current == task { current = nil }
    }

    /// Lets go of the run under way, so that the next one asked for starts
    /// anew. For another account signing in while the last one's refresh
    /// still waits on an answer.
    func reset() {
        current = nil
    }
}
