//
//  RouteClimbTests.swift
//  OpenHealthSyncTests
//
//  A route's climb without the wavering of its heights, over the whole route
//  and per split. The rule and its cases are Loopback Server's
//  (backend/tests/test_elevation.py).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The climb of a route") struct RouteClimbTests {
    private static let start = Date(timeIntervalSince1970: 1_780_000_000)

    /// One point a second straight north at 4 m/s, for 5 km, at these heights.
    private static func route(_ height: (Int) -> Double) -> [RoutePoint] {
        (0...1250).map { second in
            RoutePoint(timestamp: start.addingTimeInterval(Double(second)),
                       latitude: 10 + Double(second) * 4 / 110_606, longitude: 20, altitude: height(second),
                       speed: 4, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
        }
    }

    /// Heights wavering by 40 cm, as they do on a flat road.
    private static func waver(_ point: Int) -> Double { 0.4 * Double(point % 2) }

    private func splits(_ route: [RoutePoint]) async throws -> [Split] {
        try #require(await WorkoutExtractor().computeSplits(route: route, heartRate: nil, cadence: nil, power: nil))
    }

    @Test func heightsThatWaverAreNoClimb() {
        #expect(RouteClimb.moves(along: (0...300).map { 10 + Self.waver($0) }).isEmpty)
        #expect(RouteClimb.moves(along: []).isEmpty)
        #expect(RouteClimb.moves(along: [10]).isEmpty)
    }

    @Test func aMoveCountsOnceItReachesTwoMeters() {
        #expect(RouteClimb.moves(along: [10, 11, 12, 13, 14, 12, 11, 10]) == [
            .init(at: 2, meters: 2), .init(at: 4, meters: 2), .init(at: 5, meters: -2), .init(at: 7, meters: -2),
        ])
        // The price: a rise and a dip under two meters are missing.
        #expect(RouteClimb.moves(along: [10, 11.5, 10, 8.5, 10]).isEmpty)
    }

    @Test func aMoveOnABorderIsTheEarlierSplits() {
        let moves: [RouteClimb.Move] = [.init(at: 5, meters: 2), .init(at: 6, meters: -3), .init(at: 9, meters: 2.5)]
        #expect(RouteClimb.total(of: moves, after: 0, through: 5) == (2, 0))
        #expect(RouteClimb.total(of: moves, after: 5, through: 10) == (2.5, 3))
        #expect(RouteClimb.total(of: [], after: 0, through: 10) == (0, 0))
    }

    @Test func aFlatRunHasNoClimbInItsSplits() async throws {
        let splits = try await splits(Self.route { 8 + Self.waver($0) })
        #expect(splits.count >= 5)
        #expect(splits.allSatisfy { $0.elevationGain == nil && $0.elevationLoss == nil })
    }

    /// Up 30 m through the first two kilometers, level in the third and
    /// down 15 m in the fourth, with heights that waver all the way.
    @Test func theSplitsAddUpToTheRoute() async throws {
        let route = Self.route { point in
            let climbed = min(Double(point), 500) * 0.06
            let dropped = min(max(Double(point) - 750, 0), 250) * 0.06
            return 8 + climbed - dropped + Self.waver(point)
        }
        let splits = try await splits(route)
        let up = splits.map { $0.elevationGain ?? 0 }
        let down = splits.map { $0.elevationLoss ?? 0 }

        // Every change added up would be over 250 m up and over 240 m down.
        #expect(up.reduce(0, +) > 27 && up.reduce(0, +) <= 30.4)
        #expect(down.reduce(0, +) > 12 && down.reduce(0, +) <= 15.4)
        // A slow climb is not lost at the border between two splits.
        #expect(up[0] > 13 && up[1] > 13)
        #expect(splits[2].elevationGain == nil && splits[2].elevationLoss == nil)
        #expect(down[3] > 12)

        let whole = RouteClimb.total(of: RouteClimb.moves(along: route.map(\.altitude)), after: 0, through: route.count - 1)
        #expect(abs(up.reduce(0, +) - whole.up) < 0.001)
        #expect(abs(down.reduce(0, +) - whole.down) < 0.001)
    }
}
