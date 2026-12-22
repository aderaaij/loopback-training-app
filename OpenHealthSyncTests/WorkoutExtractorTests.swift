//
//  WorkoutExtractorTests.swift
//  OpenHealthSyncTests
//
//  The parts of a workout's upload that need no Health data.
//

import Foundation
import HealthKit
import Testing
@testable import OpenHealthSync

@Suite("Workout upload")
struct WorkoutExtractorTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    /// One point a second, heading north.
    private func piece(_ seconds: ClosedRange<Int>) -> [RoutePoint] {
        seconds.map {
            RoutePoint(
                timestamp: start.addingTimeInterval(Double($0)), latitude: Double($0) * 0.0001, longitude: 0,
                altitude: 0, speed: 0, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5
            )
        }
    }

    private func seconds(_ route: [RoutePoint]) -> [Int] {
        route.map { Int($0.timestamp.timeIntervalSince(start)) }
    }

    @Test func aRouteInPiecesIsOneRoute() {
        #expect(seconds(WorkoutExtractor.joined([piece(0...2), piece(10...12)])) == [0, 1, 2, 10, 11, 12])
        #expect(seconds(WorkoutExtractor.joined([piece(0...2)])) == [0, 1, 2])
        #expect(WorkoutExtractor.joined([]).isEmpty)
    }

    @Test func theSameMinutesCountOnce() {
        #expect(seconds(WorkoutExtractor.joined([piece(0...4), piece(3...6)])) == [0, 1, 2, 3, 4, 5, 6])
        #expect(seconds(WorkoutExtractor.joined([piece(0...4), piece(1...3)])) == [0, 1, 2, 3, 4])
        #expect(seconds(WorkoutExtractor.joined([[], piece(1...3)])) == [1, 2, 3])
    }

    @Test func eachActivityHasItsOwnDistance() {
        #expect(RecordedRun.distanceType(for: .running) == HKQuantityType(.distanceWalkingRunning))
        #expect(RecordedRun.distanceType(for: .cycling) == HKQuantityType(.distanceCycling))
        #expect(RecordedRun.distanceType(for: .swimming) == HKQuantityType(.distanceSwimming))
    }
}
