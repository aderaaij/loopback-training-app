//
//  WorkoutCopiesTests.swift
//  OpenHealthSyncTests
//
//  Which workouts in Health are the same session from two apps, and which of
//  the copies is kept (Models/WorkoutCopies.swift). Every workout is made up.
//

import Foundation
import HealthKit
import Testing
@testable import OpenHealthSync

/// Through the function the list, the uploads and the latest run go by.
/// Workouts made here all come from one source, this app: another source
/// can't be made up in a test.
@Suite("Workouts from Health, without the copies")
struct WorkoutsWithoutCopiesTests {
    private func workout(_ activity: HKWorkoutActivityType, _ from: Double, _ to: Double) -> HKWorkout {
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        return HKWorkout(activityType: activity, start: day + from * 60, end: day + to * 60)
    }

    private func kept(_ workouts: [HKWorkout]) -> Set<UUID> {
        Set(WorkoutManager.deduplicateWorkouts(workouts, onServer: []).map(\.uuid))
    }

    @Test("A warm-up inside a longer strength session doesn't make either disappear")
    func warmUpInsideStrength() {
        let strength = workout(.traditionalStrengthTraining, 0, 60)
        let warmUp = workout(.running, 2, 12)
        #expect(kept([warmUp, strength]) == [warmUp.uuid, strength.uuid])
        #expect(kept([strength, warmUp]) == [warmUp.uuid, strength.uuid])
    }

    @Test("Two workouts of one source both stay")
    func oneSource() {
        let long = workout(.running, 0, 60)
        let short = workout(.running, 5, 55)
        #expect(kept([short, long]) == [short.uuid, long.uuid])
    }

    @Test("What is left keeps its order, newest first")
    func order() {
        let workouts = [workout(.running, 200, 230), workout(.yoga, 100, 130), workout(.running, 0, 30)]
        #expect(WorkoutManager.deduplicateWorkouts(workouts, onServer: []).map(\.uuid) == workouts.map(\.uuid))
    }

    @Test("The server has what was sent, also after everything is to be sent again")
    func onServer() {
        let defaults = UserDefaults(suiteName: "WorkoutCopiesTests-\(UUID().uuidString)")!
        let sent = UUID(), before = UUID()
        #expect(WorkoutManager.workoutsOnServer(in: defaults).isEmpty)
        defaults.set([sent.uuidString], forKey: "sentWorkoutUUIDs")
        defaults.set([before.uuidString], forKey: "workoutsOnServer")
        #expect(WorkoutManager.workoutsOnServer(in: defaults) == [sent, before])
    }
}

@Suite("Copies of a session in Health")
struct WorkoutCopiesTests {
    private static let watch = "com.apple.health.0000-MADE-UP"
    private static let rides = "example.rides"
    private static let gym = "example.gym"

    /// From and to in minutes.
    private func workout(_ activity: String?, _ from: Double, _ to: Double, _ source: String) -> WorkoutCopy {
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        return WorkoutCopy(id: UUID(), activity: activity, start: day + from * 60, end: day + to * 60, source: source)
    }

    /// Checks what is kept for every order the workouts can come in.
    private func expect(
        _ kept: [WorkoutCopy], of workouts: [WorkoutCopy], onServer: [WorkoutCopy] = [],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for order in orders(workouts) {
            #expect(
                WorkoutCopies.kept(of: order, onServer: Set(onServer.map(\.id))) == Set(kept.map(\.id)),
                sourceLocation: sourceLocation
            )
        }
    }

    private func orders(_ workouts: [WorkoutCopy]) -> [[WorkoutCopy]] {
        guard workouts.count > 1 else { return [workouts] }
        return workouts.indices.flatMap { index in
            var rest = workouts
            let first = rest.remove(at: index)
            return orders(rest).map { [first] + $0 }
        }
    }

    // MARK: - Copies

    @Test("The same session, a little earlier or later, is one: the watch's", arguments: [
        (0.0, 30.0), (-1, 31), (2, 29), (4, 35), (-5, 26), (0, 50),
    ])
    func sameSession(from: Double, to: Double) {
        let watch = workout("running", 0, 30, Self.watch)
        expect([watch], of: [watch, workout("running", from, to, Self.rides)])
        expect([watch], of: [watch, workout(nil, from, to, Self.rides)])
    }

    @Test("The copy that names the activity stays, also when the other is the watch's")
    func namedActivity() {
        let named = workout("cycling", 1, 59, Self.rides)
        expect([named], of: [workout(nil, 0, 60, Self.watch), named])
    }

    @Test("Three copies of one session are one")
    func threeCopies() {
        let watch = workout("running", 0, 30, Self.watch)
        expect([watch], of: [watch, workout("running", 0, 31, Self.rides), workout(nil, 1, 30, Self.gym)])
    }

    @Test("Without the watch's, the longer copy stays")
    func neitherFromTheWatch() {
        let longer = workout("running", 0, 31, Self.rides)
        expect([longer], of: [longer, workout("running", 0, 30, Self.gym)])
    }

    @Test("A copy cut in two is a copy")
    func cutInTwo() {
        let watch = workout("running", 0, 60, Self.watch)
        expect([watch], of: [watch, workout("running", 0, 28, Self.rides), workout("running", 32, 61, Self.rides)])
    }

    @Test("Cut in two on the watch, its two stay and the other app's whole goes")
    func watchCutInTwo() {
        let first = workout("running", 0, 28, Self.watch), second = workout("running", 32, 60, Self.watch)
        expect([first, second], of: [first, second, workout("running", 0, 61, Self.rides)])
    }

    // MARK: - Not copies

    @Test("A short workout inside a longer one stays, whatever the activity", arguments: ["running", "strength", nil])
    func shortInsideLong(activity: String?) {
        let gym = workout("strength", 0, 60, Self.gym), short = workout(activity, 2, 12, Self.watch)
        expect([gym, short], of: [gym, short])
    }

    @Test("Two different activities at the same time both stay")
    func differentActivities() {
        let run = workout("running", 0, 45, Self.watch), gym = workout("strength", 0, 45, Self.gym)
        expect([run, gym], of: [run, gym])
        // One without a name is a copy of either, and takes neither along.
        expect([run, gym], of: [run, gym, workout(nil, 0, 45, Self.rides)])
    }

    @Test("Two workouts of one source both stay")
    func oneSource() {
        let long = workout("running", 0, 60, Self.gym), short = workout("running", 1, 59, Self.gym)
        expect([long, short], of: [long, short])
    }

    @Test("Workouts one after the other, and one without a length, all stay")
    func noSharedTime() {
        let run = workout("running", 0, 30, Self.watch), next = workout("running", 30, 60, Self.rides)
        let empty = workout("running", 10, 10, Self.gym)
        expect([run, next, empty], of: [run, next, empty])
    }

    // MARK: - Sent before

    @Test("The copy the server has stays, so that the other isn't counted next to it")
    func sentBefore() {
        let watch = workout("running", 0, 30, Self.watch), other = workout("running", 0, 31, Self.rides)
        expect([other], of: [watch, other], onServer: [other])
        expect([watch], of: [watch, other], onServer: [watch, other])
    }

    @Test("A run still goes when a copy without its activity went before")
    func sentWithoutAName() {
        let watch = workout("running", 0, 30, Self.watch), other = workout(nil, 0, 31, Self.rides)
        expect([watch], of: [watch, other], onServer: [other])
    }

    @Test("Years of workouts take no time to go through")
    func manyWorkouts() {
        let all = (0..<10_000).flatMap { day -> [WorkoutCopy] in
            let start = Double(day) * 1440
            return [
                workout("running", start, start + 30, Self.watch),
                workout("running", start + 1, start + 31, Self.rides),
            ]
        }
        let clock = ContinuousClock()
        var kept: Set<UUID> = []
        let time = clock.measure { kept = WorkoutCopies.kept(of: all) }
        #expect(kept.count == 10_000)
        #expect(time < .seconds(10))
    }
}
