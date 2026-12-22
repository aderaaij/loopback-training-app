//
//  ScheduleSyncTests.swift
//  OpenHealthSyncTests
//
//  What keeps the planned sessions coming: a list with one unreadable
//  session in it (ReadableItems), passes that overlap (SyncTurns), and the
//  check-ins that couldn't be sent when they were given
//  (FeedbackSyncService.unsent).
//

import Foundation
import SwiftData
import Testing
@testable import OpenHealthSync

@MainActor
@Suite("Schedule sync")
struct ScheduleSyncTests {
    // MARK: Lists

    private func session(_ name: String, date: String) -> String {
        """
        {"id":"\(UUID().uuidString)","displayName":"\(name)","activityType":"running","location":"outdoor",
         "scheduledDate":"\(date)","blocks":[{"iterations":1,"steps":[{"purpose":"work","goal":{"type":"open"}}]}]}
        """
    }

    private func read(_ sessions: [String]) throws -> ReadableItems<QueuedWorkoutComposition> {
        try WorkoutAPIClient.decoder.decode(
            ReadableItems<QueuedWorkoutComposition>.self, from: Data("[\(sessions.joined(separator: ","))]".utf8)
        )
    }

    @Test("A session with an unreadable date doesn't hide the others")
    func oneBadDate() throws {
        let list = try read([
            session("Easy Run", date: "2027-03-01T07:00:00Z"),
            session("No Zone", date: "2027-03-02T07:00:00"),
            session("Long Run", date: "2027-03-03T07:00:00Z"),
        ])
        #expect(list.items.map(\.displayName) == ["Easy Run", "Long Run"])
        #expect(list.problems.count == 1)
    }

    @Test("An unreadable edit doesn't hold up the other changes")
    func oneBadAction() throws {
        func action(_ kind: String, _ composition: String) -> String {
            """
            {"id":"\(UUID().uuidString)","workoutId":"\(UUID().uuidString)","action":"\(kind)","composition":\(composition)}
            """
        }
        let json = "[\(action("edit", session("Tempo", date: "tomorrow"))),\(action("delete", "null"))]"
        let list = try WorkoutAPIClient.decoder.decode(ReadableItems<PendingWorkoutAction>.self, from: Data(json.utf8))
        #expect(list.items.map(\.action) == ["delete"])
    }

    @Test("An unreadable session that is alone in the queue doesn't stop the sync")
    func aloneInTheQueue() throws {
        let list = try read([session("No Zone", date: "2027-03-02")])
        #expect(list.items.isEmpty)
        #expect(list.problems.count == 1)
    }

    @Test("A list that replaces another: an empty one is empty, one with nothing readable in it is an error")
    func nothingReadable() throws {
        func replacing(_ sessions: [String]) throws -> [QueuedWorkoutComposition] {
            try WorkoutAPIClient.decoder.decode(
                ReplacingItems<QueuedWorkoutComposition>.self, from: Data("[\(sessions.joined(separator: ","))]".utf8)
            ).list.items
        }
        #expect(try replacing([]).isEmpty)
        #expect(throws: (any Error).self) { try replacing([session("No Zone", date: "2027-03-02")]) }
    }

    // MARK: Turns

    @Test("A refresh asked for during another runs after it")
    func takesTurns() async {
        let turns = SyncTurns()
        var events: [String] = []
        let first = Task {
            await turns.run {
                events.append("first in")
                try? await Task.sleep(for: .milliseconds(50))
                events.append("first out")
            }
        }
        while events.isEmpty { await Task.yield() }
        await turns.run { events.append("second") }
        await first.value
        #expect(events == ["first in", "first out", "second"])
    }

    @Test("An automatic check joins the pass under way, and runs when there is none")
    func joins() async {
        let turns = SyncTurns()
        var ended = false
        var checks = 0
        let first = Task {
            await turns.run {
                try? await Task.sleep(for: .milliseconds(50))
                ended = true
            }
        }
        await Task.yield()
        while !ended {
            await turns.runOrJoin { checks += 1 }
            #expect(ended)
        }
        #expect(checks == 0)
        await first.value
        await turns.runOrJoin { checks += 1 }
        #expect(checks == 1)
    }

    @Test("A wait that runs out leaves the work running")
    func waitRunsOut() async {
        var finished = false
        let work = Task {
            try? await Task.sleep(for: .milliseconds(300))
            finished = !Task.isCancelled
        }
        await waitAtMost(0.02, for: work)
        #expect(!finished)
        await waitAtMost(10, for: work)
        #expect(finished)
    }

    // MARK: Check-ins

    private let monday = Date(timeIntervalSince1970: 1_803_798_000)

    private func checkIn(_ run: UUID, _ action: MissedWorkoutAction, hour: Double, synced: Bool) -> WorkoutFeedback {
        let feedback = WorkoutFeedback(
            workoutId: run, workoutName: "Easy Run", scheduledDate: monday, reason: .busy, action: action
        )
        feedback.detectedAt = monday.addingTimeInterval(hour * 3600)
        feedback.synced = synced
        return feedback
    }

    @Test("Unsent check-ins go oldest first, without those a later one overtook")
    func unsentCheckIns() throws {
        let container = try ModelContainer(
            for: WorkoutFeedback.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let (moved, other) = (UUID(), UUID())
        // Moved while the server was away, then moved again once it was back.
        let overtaken = checkIn(moved, .move, hour: 1, synced: false)
        let reached = checkIn(moved, .move, hour: 2, synced: true)
        let later = checkIn(moved, .skip, hour: 4, synced: false)
        let first = checkIn(other, .move, hour: 3, synced: false)
        let entries = [later, overtaken, first, reached]
        entries.forEach(context.insert)

        let result = FeedbackSyncService.unsent(in: entries)
        #expect(result.send.map(\.id) == [first.id, later.id])
        #expect(result.overtaken.map(\.id) == [overtaken.id])
    }
}
