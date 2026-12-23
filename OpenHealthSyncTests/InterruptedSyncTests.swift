//
//  InterruptedSyncTests.swift
//  OpenHealthSyncTests
//
//  What is tried again after a failed sync, and that syncs asked for at the
//  same time are not run at the same time.
//

import Foundation
import HealthKit
import Synchronization
import Testing
@testable import OpenHealthSync

@Suite("Trying again later")
struct TryAgainLaterTests {
    private let locked = HKError(.errorDatabaseInaccessible)

    @Test func aLockedPhoneIsNotAPhoneWithoutTheData() async throws {
        await #expect(throws: HKError.self) {
            _ = try await TryAgainLater.unlessClosed { () async throws -> [Double] in throw locked }
        }
    }

    @Test func dataThatCannotBeHadIsLeftOut() async throws {
        for code in [HKError.errorAuthorizationNotDetermined, .errorAuthorizationDenied, .errorNoData] {
            let found = try await TryAgainLater.unlessClosed { () async throws -> [Double] in throw HKError(code) }
            #expect(found == nil)
        }
        #expect(try await TryAgainLater.unlessClosed { [1.0] } == [1.0])
    }

    @Test func whatPassesByItselfIsWorthAnotherTry() {
        #expect(TryAgainLater.isWorthIt(locked))
        #expect(TryAgainLater.isWorthIt(URLError(.timedOut)))
        #expect(TryAgainLater.isWorthIt(WorkoutAPIError.serverError(502)))
        #expect(!TryAgainLater.isWorthIt(WorkoutAPIError.serverError(422)))
        #expect(!TryAgainLater.isWorthIt(HKError(.errorNoData)))
    }

    @Test func aWorkoutTheServerBreaksOnIsTriedLessOften() {
        #expect(TryAgainLater.canBeTheWorkoutItself(WorkoutAPIError.serverError(500)))
        #expect(TryAgainLater.canBeTheWorkoutItself(URLError(.timedOut)))
        #expect(!TryAgainLater.canBeTheWorkoutItself(URLError(.notConnectedToInternet)))
        #expect(!TryAgainLater.canBeTheWorkoutItself(locked))

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var tries = TryAgainLater.Tries()
        for _ in 0..<3 {
            #expect(tries.mayGo(at: start))
            tries.note(at: start)
        }
        #expect(!tries.mayGo(at: start.addingTimeInterval(3599)))
        #expect(tries.mayGo(at: start.addingTimeInterval(3600)))
        // One more failure, and it waits again.
        tries.note(at: start.addingTimeInterval(3600))
        #expect(!tries.mayGo(at: start.addingTimeInterval(3700)))
    }

    @Test func oneSlowUploadDoesNotStopTheOthers() {
        #expect(TryAgainLater.serverIsOutOfReach(URLError(.cannotConnectToHost)))
        #expect(!TryAgainLater.serverIsOutOfReach(URLError(.timedOut)))
        #expect(!TryAgainLater.serverIsOutOfReach(WorkoutAPIError.serverError(503)))
    }
}

@Suite("One pass at a time")
struct OnePassAtATimeTests {
    private struct Failure: Error {}

    /// Counts passes, and the most that ran at once.
    private final class Counter: Sendable {
        let state = Mutex((started: 0, running: 0, most: 0))
        func pass() async throws {
            state.withLock { $0.started += 1; $0.running += 1; $0.most = max($0.most, $0.running) }
            try await Task.sleep(for: .milliseconds(50))
            state.withLock { $0.running -= 1 }
        }
    }

    @Test func aBurstTakesTwoPasses() async throws {
        let passes = OnePassAtATime(), counter = Counter()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<10 { group.addTask { try await passes.run { try await counter.pass() } } }
            try await group.waitForAll()
        }
        let seen = counter.state.withLock { $0 }
        // The first, and one for everyone who came while it ran.
        #expect(seen.started == 2)
        #expect(seen.most == 1)
    }

    @Test func aLaterCallRunsAgain() async throws {
        let passes = OnePassAtATime(), counter = Counter()
        for _ in 0..<3 { try await passes.run { try await counter.pass() } }
        #expect(counter.state.withLock { $0.started } == 3)
    }

    /// Joined by everyone who asks, so it isn't tied to the sync that asked
    /// first, whose account may be gone by the time it runs.
    @Test func aPassDoesNotCarryWhatItsCallerHad() async throws {
        let passes = OnePassAtATime()
        let carried = Mutex<[Int?]>([])
        let look: @Sendable () async throws -> Void = {
            carried.withLock { $0.append(Caller.mark) }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Caller.$mark.withValue(1) {
            async let first: Void = passes.run(look)
            async let second: Void = passes.run(look)
            _ = try await (first, second)
        }
        #expect(carried.withLock { $0 } == [nil, nil])
    }

    private nonisolated enum Caller {
        @TaskLocal static var mark: Int?
    }

    @Test func aFailureReachesItsCallerAndStopsNothing() async throws {
        let passes = OnePassAtATime(), counter = Counter()
        await #expect(throws: Failure.self) { try await passes.run { throw Failure() } }
        try await passes.run { try await counter.pass() }
        #expect(counter.state.withLock { $0.started } == 1)
    }
}
