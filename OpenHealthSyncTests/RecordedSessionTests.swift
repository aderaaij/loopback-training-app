//
//  RecordedSessionTests.swift
//  OpenHealthSyncTests
//
//  Which session a workout was run as, by the plan WorkoutKit kept with it
//  (Models/RecordedSession.swift), and which workouts that went out counting
//  for no session are worth asking about again.
//

import Foundation
import Testing
@testable import OpenHealthSync

@MainActor
@Suite("The session a workout was run as")
struct RecordedSessionTests {
    private let session = UUID()
    private let workout = UUID()

    private func match(
        ranAs plan: UUID?,
        sessions: Set<UUID>,
        counted: [UUID: UUID] = [:]
    ) -> UUID? {
        RecordedSession.session(
            ranAs: plan,
            workout: workout,
            isSession: { sessions.contains($0) },
            countedWorkout: { counted[$0] }
        )
    }

    @Test("A workout run from one of our sessions counts for it")
    func runFromASession() {
        #expect(match(ranAs: session, sessions: [session]) == session)
    }

    @Test("A workout run without a plan says nothing")
    func runWithoutAPlan() {
        #expect(match(ranAs: nil, sessions: [session]) == nil)
    }

    @Test("A plan that isn't one of our sessions says nothing")
    func runFromAnotherAppsPlan() {
        #expect(match(ranAs: UUID(), sessions: [session]) == nil)
    }

    @Test("A session another workout counts for is not taken over")
    func sessionDoneAlready() {
        #expect(match(ranAs: session, sessions: [session], counted: [session: UUID()]) == nil)
    }

    @Test("A session this workout counts for already stays its own")
    func sessionCountedForThisWorkout() {
        #expect(match(ranAs: session, sessions: [session], counted: [session: workout]) == session)
    }
}

@MainActor
@Suite("Workouts asked about their session again")
struct RecordedSessionAskAgainTests {
    private let now = Date(timeIntervalSince1970: 1_797_500_000)

    private func summary(_ id: UUID = UUID(), daysAgo: Double) -> WorkoutSummary {
        WorkoutSummary(
            id: id,
            activityType: "running",
            activityName: "Running",
            startDate: now.addingTimeInterval(-daysAgo * 86_400),
            duration: 2_700,
            distance: 8_000
        )
    }

    @Test("A recent workout sent counting for no session is asked about")
    func sentUncounted() {
        let run = summary(daysAgo: 0.2)
        let ids = RecordedSession.worthAskingAgain(
            [run], sent: [run.id.uuidString], counted: [], found: [], now: now
        )
        #expect(ids == [run.id])
    }

    @Test("Not one that hasn't been sent, counts already, or was found before")
    func skipped() {
        let unsent = summary(daysAgo: 1)
        let counted = summary(daysAgo: 1)
        let found = summary(daysAgo: 1)
        let ids = RecordedSession.worthAskingAgain(
            [unsent, counted, found],
            sent: [counted.id.uuidString, found.id.uuidString],
            counted: [counted.id],
            found: [found.id.uuidString],
            now: now
        )
        #expect(ids.isEmpty)
    }

    @Test("Not one from more than two weeks ago")
    func tooOld() {
        let old = summary(daysAgo: 15)
        let recent = summary(daysAgo: 13)
        let ids = RecordedSession.worthAskingAgain(
            [old, recent], sent: [old.id.uuidString, recent.id.uuidString], counted: [], found: [], now: now
        )
        #expect(ids == [recent.id])
    }
}
