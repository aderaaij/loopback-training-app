//
//  SyncTurns.swift
//  OpenHealthSync
//
//  Has the passes that bring the phone and the server in step run one after
//  the other. The launch, a return to the app and a pull to refresh can each
//  start one within the same second.
//

import Foundation

@MainActor
final class SyncTurns {
    private var last: Task<Void, Never>?
    private var underWay = 0

    /// Runs `work` once every pass before it has ended. In a task of its own,
    /// so a pull to refresh whose screen goes away doesn't stop it halfway.
    func run(_ work: @escaping @MainActor () async -> Void) async {
        let previous = last
        underWay += 1
        let turn = Task {
            await previous?.value
            await work()
            underWay -= 1
        }
        last = turn
        await turn.value
    }

    /// Runs `work`, or with a pass under way waits for that one to end and
    /// leaves it at that.
    func runOrJoin(_ work: @escaping @MainActor () async -> Void) async {
        if underWay > 0, let last {
            await last.value
        } else {
            await run(work)
        }
    }
}

/// Has the changes to one planned session run one after the other, each from
/// its request to the server up to the watch. A move, a skip, an edit of the
/// coach's and the treadmill switch each read the session, or take it off
/// the watch for a moment, and must not find it halfway another one. Other
/// sessions don't wait. A change must not start another on the same session:
/// that one would wait for the first to end.
@MainActor
final class SessionTurns {
    private var last: [UUID: Task<Void, Never>] = [:]

    /// Runs `work` once every change to the session before it has ended.
    func run<T>(_ session: UUID, _ work: () async throws -> T) async rethrows -> T {
        let previous = last[session]
        let (ended, end) = AsyncStream.makeStream(of: Void.self)
        let turn = Task { for await _ in ended {} }
        last[session] = turn
        defer {
            end.finish()
            if last[session] == turn { last[session] = nil }
        }
        await previous?.value
        return try await work()
    }
}

/// Waits for `task`, but no longer than `seconds`. Unlike `withTimeLimit` it
/// leaves the task running: for work that is worth a wait and has to be
/// finished either way.
@MainActor
func waitAtMost(_ seconds: Double, for task: Task<Void, Never>) async {
    let (moments, moment) = AsyncStream.makeStream(of: Void.self)
    let done = Task {
        await task.value
        moment.finish()
    }
    let timer = Task {
        try? await Task.sleep(for: .seconds(seconds))
        moment.finish()
    }
    for await _ in moments {}
    timer.cancel()
    done.cancel()
}
