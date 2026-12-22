//
//  SharedRunTests.swift
//  OpenHealthSyncTests
//
//  Asking twice for a refresh does it once (Models/SharedRun.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@MainActor
@Suite("One refresh at a time")
struct SharedRunTests {
    /// Work that waits until the test lets it finish.
    @MainActor
    private final class Work {
        var started = 0
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func run() async {
            started += 1
            await withCheckedContinuation { waiting.append($0) }
        }

        func finish() {
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private func until(_ condition: () -> Bool) async {
        while !condition() { await Task.yield() }
    }

    @Test("Asked for twice at once, it runs once, and again the next time")
    func shared() async {
        let shared = SharedRun()
        let work = Work()
        let first = Task { await shared.run { await work.run() } }
        await until { work.started == 1 }
        let second = Task { await shared.run { await work.run() } }
        for _ in 0..<20 { await Task.yield() }
        #expect(work.started == 1)

        work.finish()
        await first.value
        await second.value

        let later = Task { await shared.run { await work.run() } }
        await until { work.started == 2 }
        work.finish()
        await later.value
    }

    @Test("After a reset the next one doesn't wait for the old run")
    func reset() async {
        let shared = SharedRun()
        let old = Work(), new = Work()
        let first = Task { await shared.run { await old.run() } }
        await until { old.started == 1 }

        shared.reset()
        let second = Task { await shared.run { await new.run() } }
        await until { new.started == 1 }

        // The old one ending must not let go of the new one.
        old.finish()
        await first.value
        let third = Task { await shared.run { await new.run() } }
        for _ in 0..<20 { await Task.yield() }
        #expect(new.started == 1)
        new.finish()
        await second.value
        await third.value
    }
}
