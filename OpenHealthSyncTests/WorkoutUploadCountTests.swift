//
//  WorkoutUploadCountTests.swift
//  OpenHealthSyncTests
//
//  How many of the workouts that are to go this phone has marked as sent,
//  the line under Settings → Sync (Models/WorkoutUploadCount.swift). Every
//  workout is made up.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Workouts sent, of those that are to go")
struct WorkoutUploadCountTests {
    /// 9 March 2027, 18:00 UTC.
    private let signIn = Date(timeIntervalSince1970: 1_804_615_200)
    private let day: TimeInterval = 24 * 3600

    private func untouched() -> UserDefaults {
        UserDefaults(suiteName: "WorkoutUploadCountTests-\(UUID().uuidString)")!
    }

    /// One workout a day, the newest first as the list has them: the first
    /// began `newest` days after the sign-in, each next one a day earlier.
    private func workouts(_ count: Int, newest: Int = -1) -> [(id: UUID, started: Date)] {
        (0..<count).map { (id: UUID(), started: signIn + Double(newest - $0) * day) }
    }

    private func marked(_ workouts: [(id: UUID, started: Date)]) -> Set<String> {
        Set(workouts.map(\.id.uuidString))
    }

    @Test("A fresh install has sent none of the workouts it lists")
    func noneSent() {
        let count = WorkoutUploadCount(of: workouts(126), sent: [], in: untouched())
        #expect(count.sent == 0)
        #expect(count.total == 126)
    }

    @Test("The count follows the record as workouts are marked one by one")
    func followsTheRecord() {
        let defaults = untouched()
        let list = workouts(5)
        var sent: Set<String> = []
        for (index, workout) in list.enumerated() {
            sent.insert(workout.id.uuidString)
            let count = WorkoutUploadCount(of: list, sent: sent, in: defaults)
            #expect(count.sent == index + 1)
            #expect(count.total == 5)
        }
    }

    @Test("A sent workout that is no longer in the list isn't counted")
    func shorterWindow() {
        // Two years of them went; the window is three months now.
        let all = workouts(40)
        let listed = Array(all.prefix(12))
        let count = WorkoutUploadCount(of: listed, sent: marked(all), in: untouched())
        #expect(count == WorkoutUploadCount(of: listed, sent: marked(listed), in: untouched()))
        #expect(count.sent == 12)
        #expect(count.total == 12)
    }

    @Test("Workouts from before the sign-in to another account are not to go")
    func fromTheSignInOn() {
        let defaults = untouched()
        // As `SyncPositions.startOver` leaves it for another account on the
        // same server, written here by name: starting over is for the whole
        // app, and other suites run beside this one.
        defaults.set(signIn, forKey: "workoutUploadsBegin")
        // Begun two days and one day after the sign-in, at its very moment,
        // and on the three days before it.
        let list = workouts(6, newest: 2)
        let fromThenOn = Array(list.prefix(3))

        #expect(WorkoutUploadCount(of: list, sent: [], in: defaults).total == 3)
        // One from before it, sent by hand from its page, adds nothing.
        let count = WorkoutUploadCount(of: list, sent: marked([fromThenOn[0], list[4]]), in: defaults)
        #expect(count.sent == 1)
        #expect(count.total == 3)
    }

    @Test("Once the earlier data is to go as well, all of them count")
    func earlierDataToo() {
        let defaults = untouched()
        defaults.set(signIn, forKey: "workoutUploadsBegin")
        let list = workouts(6, newest: 2)
        SyncPositions.sendEverything(in: defaults)

        let count = WorkoutUploadCount(of: list, sent: [], in: defaults)
        #expect(count.sent == 0)
        #expect(count.total == 6)
    }

    @Test("The workout under way when Apple Health's limit fell is in the list and never goes")
    func healthLimit() {
        let list = workouts(10)
        // Shared from the start of the eighth: the two older ones can only
        // be in the list as the tail Health hands over.
        let sharedFrom = list[7].started
        let whole = Array(list.prefix(8))

        let count = WorkoutUploadCount(of: list, sent: marked(whole), sharedFrom: sharedFrom, in: untouched())
        #expect(count.sent == 8)
        #expect(count.total == 8)
    }

    @Test("No workouts, nothing to count")
    func none() {
        let count = WorkoutUploadCount(of: [], sent: [UUID().uuidString], in: untouched())
        #expect(count.sent == 0)
        #expect(count.total == 0)
    }
}
