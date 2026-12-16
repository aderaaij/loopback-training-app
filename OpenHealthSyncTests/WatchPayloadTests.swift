//
//  WatchPayloadTests.swift
//  OpenHealthSyncTests
//
//  What the phone hands the watch app, there and back: a snapshot, the word
//  that there is none, and what the watch makes of a delivery it can't read.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("What the phone hands the watch app")
struct WatchPayloadTests {
    private static let sent = Date(timeIntervalSince1970: 1_780_000_000)

    private static var snapshot: NextRunSnapshot {
        NextRunSnapshot(runs: [
            NextRunSnapshot.Run(
                id: UUID(), title: "Long run",
                date: DateComponents(year: 2026, month: 3, day: 14, hour: 7, minute: 30),
                length: "18 km", shoe: "Daily trainer"
            ),
            NextRunSnapshot.Run(
                id: UUID(), title: "Easy run",
                date: DateComponents(year: 2026, month: 3, day: 16),
                length: "45 min"
            ),
        ])
    }

    @Test func aSnapshotArrivesAsItWasSent() {
        let snapshot = Self.snapshot
        let context = WatchPayload.context(for: snapshot, sentAt: Self.sent)
        #expect(WatchPayload.update(from: context) == .runs(snapshot))
    }

    @Test func aRunsStepsAndItsSessionArriveToo() {
        // What the watch app lists under the next run, and what its Start
        // button hands the Workout app.
        var snapshot = Self.snapshot
        snapshot.runs[0].steps = [
            NextRunSnapshot.Block(times: 1, steps: [.init(kind: .warmup, goal: "10 min")]),
            NextRunSnapshot.Block(times: 3, steps: [
                .init(kind: .work, goal: "2 km", target: "HR Zone 4"),
                .init(kind: .recovery, goal: "2 min"),
            ]),
        ]
        snapshot.runs[0].workout = Data([0x4A, 0x24, 0x00, 0xFF, 0x10])
        let context = WatchPayload.context(for: snapshot, sentAt: Self.sent)
        #expect(WatchPayload.update(from: context) == .runs(snapshot))
        #expect(WatchPayload.update(from: context) != .runs(snapshot.withoutWorkouts))
    }

    @Test func aSnapshotWithNoRunsIsStillASnapshot() {
        // "Nothing planned" is something the phone knows; it is not the same
        // as the phone having nothing to tell.
        let empty = NextRunSnapshot(runs: [])
        let context = WatchPayload.context(for: empty, sentAt: Self.sent)
        #expect(WatchPayload.update(from: context) == .runs(empty))
    }

    @Test func noSnapshotArrivesAsNothing() {
        let context = WatchPayload.context(for: nil, sentAt: Self.sent)
        #expect(WatchPayload.update(from: context) == .nothing)
        #expect(WatchPayload.update(for: nil) == .nothing)
    }

    @Test func aContextThatIsNotOursSaysNothing() {
        // What a watch app holds before the phone has ever sent anything.
        #expect(WatchPayload.update(from: [:]) == nil)
        #expect(WatchPayload.update(from: ["something": "else"]) == nil)
        #expect(WatchPayload.update(from: [WatchPayload.runsKey: "not data"]) == nil)
    }

    @Test func runsThisBuildCannotReadLeaveThingsAsTheyAre() {
        let context: [String: Any] = [WatchPayload.runsKey: Data("{\"runs\": 3}".utf8)]
        #expect(WatchPayload.update(from: context) == nil)
    }

    @Test func aFieldFromANewerBuildIsReadPast() throws {
        // A phone app that is newer than the watch app may write more than
        // this build knows of.
        let run = Self.snapshot.runs[0]
        let json = """
        {"runs": [{"id": "\(run.id.uuidString)", "title": "Long run", "year": 2026, "month": 3, "day": 14,
                   "length": "18 km", "surface": "trail"}], "writtenBy": 99}
        """
        let context: [String: Any] = [WatchPayload.runsKey: Data(json.utf8)]
        guard case .runs(let snapshot) = WatchPayload.update(from: context) else {
            Issue.record("the snapshot wasn't read")
            return
        }
        #expect(snapshot.runs.map(\.title) == ["Long run"])
        #expect(snapshot.runs.first?.length == "18 km")
        #expect(snapshot.runs.first?.hour == nil)
    }

    @Test func twoDeliveriesOfTheSameRunsDiffer() {
        // Watch Connectivity doesn't send a context that equals the last
        // one, and a watch app installed anew still has to be told.
        let snapshot = Self.snapshot
        let first = WatchPayload.context(for: snapshot, sentAt: Self.sent)
        let second = WatchPayload.context(for: snapshot, sentAt: Self.sent.addingTimeInterval(60))
        #expect(!NSDictionary(dictionary: first).isEqual(to: second))
        #expect(WatchPayload.update(from: first) == WatchPayload.update(from: second))
    }

    @Test func theContextHoldsOnlyWhatWatchConnectivityCarries() {
        // Property list values and nothing else: anything more is refused
        // when it is sent.
        let context = WatchPayload.context(for: Self.snapshot, sentAt: Self.sent)
        #expect(PropertyListSerialization.propertyList(context, isValidFor: .binary))
    }
}
