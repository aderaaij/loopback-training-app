//
//  SharedRun.swift
//  OpenHealthSync
//
//  One run of a piece of work at a time, shared by everyone who asks for it
//  while it is under way. Opening the app asks for a refresh twice, once
//  because the screen appears and once because the app came to the front.
//

import SwiftUI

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

    /// Waits for the run that is already under way and then does the work
    /// again, for when something it needed has only now become possible. Not
    /// beside it: a sync turns away a second one.
    func runAgain(_ work: @escaping @MainActor () async -> Void) async {
        if let earlier = current {
            await earlier.value
            if current == earlier { current = nil }
        }
        await run(work)
    }

    /// A run the app was suspended in the middle of may have lost some of its
    /// steps by then. Coming back has to do all of them, not wait for the
    /// rest of that one. A look at the app switcher or a system question
    /// (`.inactive`) suspends nothing.
    func sceneEntered(_ phase: ScenePhase) {
        if phase == .background { reset() }
    }

    /// Lets go of the run under way, so that the next one asked for starts
    /// anew. For another account signing in while the last one's refresh
    /// still waits on an answer.
    func reset() {
        current = nil
    }
}
