//
//  RouteProfileTests.swift
//  OpenHealthSyncTests
//
//  A run to explore: its speed smoothed, its pauses left out, the moment
//  under a finger and the colours of its paces. The routes are made up.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("A route to explore")
struct RouteProfileTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private static let metersPerDegree = 111_195.0

    /// A fix every `every` seconds, heading north at the speeds given.
    private func route(_ speeds: [Double], every: TimeInterval = 1, from offset: TimeInterval = 0,
                       at meters: Double = 0, writesSpeed: Bool = true) -> [RoutePoint] {
        var along = meters
        return speeds.enumerated().map { index, speed in
            defer { along += speed * every }
            return fix(at: offset + Double(index) * every, meters: along, speed: writesSpeed ? speed : -1)
        }
    }

    private func fix(at seconds: TimeInterval, meters: Double, speed: Double = -1, accuracy: Double = 5) -> RoutePoint {
        RoutePoint(timestamp: start.addingTimeInterval(seconds), latitude: meters / Self.metersPerDegree, longitude: 10,
                   altitude: 0, speed: speed, course: 0, horizontalAccuracy: accuracy, verticalAccuracy: 5)
    }

    private func readings(_ values: [Double], every: TimeInterval = 5, from offset: TimeInterval = 0) -> [TimeSeries] {
        values.enumerated().map {
            TimeSeries(timestamp: start.addingTimeInterval(offset + Double($0.offset) * every), value: $0.element)
        }
    }

    private func profile(_ route: [RoutePoint], heartRate: [TimeSeries] = [], lasting: TimeInterval,
                         pauses: [ClosedRange<TimeInterval>] = [], distance: Double? = nil) -> RouteProfile {
        RouteProfile(route: route, heartRate: heartRate, start: start, end: start.addingTimeInterval(lasting),
                     pauses: pauses.map { DateInterval(start: start.addingTimeInterval($0.lowerBound),
                                                       end: start.addingTimeInterval($0.upperBound)) },
                     totalDistance: distance)
    }

    // MARK: Speed

    @Test func aWildReadingDoesNotShow() {
        var speeds = [Double](repeating: 3, count: 121)
        speeds[60] = 11
        let points = profile(route(speeds), lasting: 120).stretches.joined()
        #expect(points.allSatisfy { abs($0.speed - 3) < 0.01 })
    }

    @Test func aRepOfAMinuteDoes() {
        let speeds = [Double](repeating: 2.5, count: 120) + [Double](repeating: 5, count: 60) + [Double](repeating: 2.5, count: 120)
        let run = profile(route(speeds), lasting: 299)
        #expect(abs(run.moment(at: 150).speed! - 5) < 0.01)
        #expect(abs(run.moment(at: 60).speed! - 2.5) < 0.01)
    }

    @Test func withoutSpeedsThePlacesGiveThem() {
        let run = profile(route([Double](repeating: 3, count: 61), writesSpeed: false), lasting: 60)
        #expect(run.stretches.joined().allSatisfy { abs($0.speed - 3) < 0.01 })
    }

    // MARK: The line

    @Test func aFixFarOffIsLeftOut() {
        var fixes = route([Double](repeating: 3, count: 61))
        fixes[30] = fix(at: 30, meters: 900, speed: 3)
        let run = profile(fixes, lasting: 60)
        #expect(run.stretches.count == 1)
        #expect(run.stretches[0].count == 60)
        #expect(abs(run.stretches[0].last!.distance - 180) < 0.5)
    }

    @Test func aFixThatIsUnsureIsLeftOut() {
        var fixes = route([Double](repeating: 3, count: 21))
        fixes[10] = fix(at: 10, meters: 30, speed: 3, accuracy: 80)
        fixes[11] = fix(at: 11, meters: 33, speed: 3, accuracy: -1)
        #expect(profile(fixes, lasting: 20).stretches[0].count == 19)
    }

    @Test func aRouteWithoutAccuraciesIsStillARoute() {
        let fixes = (0...20).map { fix(at: Double($0), meters: Double($0) * 3, accuracy: -1) }
        #expect(profile(fixes, lasting: 20).stretches.first?.count == 21)
    }

    @Test func theRouteEndsOnTheDistanceOfTheRun() {
        let fixes = route([Double](repeating: 3, count: 101))
        #expect(abs(profile(fixes, lasting: 100, distance: 306).stretches[0].last!.distance - 306) < 0.01)
        // Half of the route is missing: no reason to stretch the rest.
        #expect(abs(profile(fixes, lasting: 100, distance: 600).stretches[0].last!.distance - 300) < 0.5)
    }

    // MARK: Pauses and gaps

    @Test func nothingIsDrawnAcrossAPause() {
        // Walked 100 meters while paused.
        let fixes = route([Double](repeating: 3, count: 61))
            + route([Double](repeating: 1, count: 100), from: 61, at: 180)
            + route([Double](repeating: 4, count: 61), from: 360, at: 280)
        let heartRate = readings([Double](repeating: 150, count: 13)) + readings([Double](repeating: 100, count: 40), from: 80)
            + readings([Double](repeating: 160, count: 13), from: 360)
        let run = profile(fixes, heartRate: heartRate, lasting: 420, pauses: [60...360])

        #expect(run.activeDuration == 120)
        #expect(run.pauses == [60])
        #expect(run.stretches.count == 2)
        #expect(run.speedTrace.count == 2)
        #expect(run.heartRateTrace.count == 2)
        #expect(run.stretches[0].allSatisfy { abs($0.speed - 3) < 0.01 && $0.elapsed <= 60 })
        #expect(run.stretches[1].allSatisfy { abs($0.speed - 4) < 0.01 && $0.elapsed >= 60 })
        #expect(run.heartRateTrace.joined().allSatisfy { $0.value >= 150 })
        // The way walked in the pause is not part of the run.
        #expect(abs(run.moment(at: 120).distance! - 420) < 1)
        // Map and chart are at the same place a second after it.
        #expect(abs(run.moment(at: 61).place!.latitude * Self.metersPerDegree - 284) < 0.5)
        #expect(run.moment(at: 61).bpm == 160)
    }

    @Test func lostGPSLeavesTheHeartRate() {
        let fixes = route([Double](repeating: 3, count: 61)) + route([Double](repeating: 3, count: 61), from: 180, at: 540)
        let run = profile(fixes, heartRate: readings([Double](repeating: 150, count: 49)), lasting: 240)
        #expect(run.stretches.count == 2)
        let lost = run.moment(at: 120)
        #expect(lost.place == nil && lost.speed == nil && lost.distance == nil)
        #expect(lost.bpm == 150)
        // The run went on meanwhile, so its distance did too.
        #expect(abs(run.moment(at: 240).distance! - 720) < 1)
    }

    @Test func aFixNowAndThenIsStillALine() {
        let run = profile(route([Double](repeating: 3, count: 21), every: 30), lasting: 600)
        #expect(run.stretches.count == 1)
    }

    // MARK: A moment

    @Test func aMomentLiesBetweenItsNeighbours() {
        let run = profile(route([Double](repeating: 3, count: 13), every: 10), heartRate: readings([100, 110], every: 10), lasting: 120)
        let moment = run.moment(at: 5)
        #expect(abs(moment.distance! - 15) < 0.1)
        #expect(moment.bpm == 105)
        #expect(run.moment(at: 60).bpm == nil)
        #expect(run.moment(at: -10).elapsed == 0)
        #expect(run.moment(at: 1000).elapsed == 120)
    }

    @Test func aRunWithNothingInIt() {
        let empty = profile([], lasting: 0)
        #expect(empty.stretches.isEmpty && empty.speedTrace.isEmpty)
        #expect(empty.moment(at: 10) == RouteProfile.Moment(elapsed: 0))
        #expect(profile([fix(at: 0, meters: 0)], lasting: 60).stretches.isEmpty)
        #expect(PaceScale(empty, metersPerUnit: 1000) == nil)
    }

    @Test func aLongRunIsAShortLine() {
        let run = profile(route([Double](repeating: 3, count: 2000), every: 6), lasting: 11_994)
        #expect(run.speedTrace.joined().count < 260)
        #expect(run.speedTrace[0].first?.elapsed == 0)
        #expect(run.speedTrace[0].last?.elapsed == 11_994)
    }

    // MARK: Steps of pace

    @Test func theStepsFollowTheRunAndNotItsOutliers() throws {
        // From 6:40 to 5:00 per kilometer, a minute at a crossing, and a leap.
        let paces = (0...1000).map { 400 - Double($0) / 10 }
        let speeds = paces.map { 1000 / $0 } + [Double](repeating: 0.1, count: 45) + [Double](repeating: 11, count: 10)
        let scale = try #require(PaceScale(profile(route(speeds), lasting: 1055), metersPerUnit: 1000))
        #expect(scale.bounds == [380, 360, 340, 320])
        #expect([0, 2.4, 2.7, 2.85, 3.05, 3.2, 11].map(scale.level(speed:)) == [1, 1, 2, 3, 4, 5, 5])
    }

    @Test func anEvenRunLooksEven() throws {
        let speeds = (0...600).map { 1000 / (330 + 3 * sin(Double($0) / 20)) }
        let run = profile(route(speeds), lasting: 600)
        let scale = try #require(PaceScale(run, metersPerUnit: 1000))
        #expect(scale.bounds == [345, 335, 325, 315])
        #expect(PacedPiece.pieces(of: run, scale: scale).map(\.level) == [3])
    }

    @Test func milesHaveRoundPacesOfTheirOwn() throws {
        let run = profile(route([Double](repeating: 3, count: 601)), lasting: 600)
        let scale = try #require(PaceScale(run, metersPerUnit: 1609.344))
        #expect(scale.bounds.allSatisfy { $0.truncatingRemainder(dividingBy: 5) == 0 })
        #expect(scale.level(speed: 3) == 3)
    }

    @Test func aVeryShortRunHasNoSteps() {
        #expect(PaceScale(profile(route([Double](repeating: 3, count: 30)), lasting: 29), metersPerUnit: 1000) == nil)
    }

    // MARK: Colours

    @Test func piecesMeetWithinAStretchAndNotAcrossAPause() throws {
        let fixes = route([Double](repeating: 2.5, count: 200) + [Double](repeating: 4, count: 200))
            + route([Double](repeating: 4, count: 200), from: 1000, at: 1300)
        let run = profile(fixes, lasting: 1199, pauses: [399...1000])
        let pieces = PacedPiece.pieces(of: run, scale: try #require(PaceScale(run, metersPerUnit: 1000)))
        #expect(pieces.first?.level == 1)
        #expect(pieces.last?.level == 5)
        let breaks = zip(pieces, pieces.dropFirst()).count { $0.places.last != $1.places.first }
        #expect(breaks == 1)
        #expect(pieces.reduce(0) { $0 + $1.places.count } == run.stretches.joined().count + pieces.count - 2)
    }

    @Test func aSpeckTakesTheColourAroundIt() throws {
        // Four seconds of a faster pace, which the smoothing spreads to twenty.
        let scale = try #require(PaceScale(
            profile(route((0...600).map { $0 < 300 ? 2.5 : 4 }), lasting: 600), metersPerUnit: 1000))
        var speeds = [Double](repeating: 2.5, count: 300)
        for index in 150..<154 { speeds[index] = 4 }
        #expect(PacedPiece.pieces(of: profile(route(speeds), lasting: 299), scale: scale).count == 1)
    }

    @Test func theAxisHoldsEveryPace() throws {
        let speeds = (0...600).map { $0 < 300 ? 2.5 : 4 } + [Double](repeating: 0, count: 20)
        let run = profile(route(speeds), lasting: 620)
        let scale = try #require(PaceScale(run, metersPerUnit: 1000))
        let axis = PaceAxis(run, scale: scale)
        #expect(axis.slowest > scale.bounds[0] && axis.fastest < scale.bounds[3])
        for speed in [0, 0.3, 1, 2.5, 4, 12] {
            #expect((0...1).contains(axis.height(of: axis.pace(speed: speed, scale: scale))))
        }
        #expect(axis.pace(speed: 4, scale: scale) < axis.pace(speed: 2.5, scale: scale))
    }

    @Test(arguments: LBTheme.allCases, [true, false])
    func theColoursOfPaceAreToldApart(theme: LBTheme, isDark: Bool) {
        let palette = theme.palette(dark: isDark)
        let colors = theme.paceColors(dark: isDark)
        #expect(colors.count == PaceScale.count)
        #expect(colors.last == palette.accent)
        for (one, next) in zip(colors, colors.dropFirst()) {
            #expect(OKLab(one).distance(to: OKLab(next)) >= 0.04, "\(theme)")
        }
        // Against the edge around the line, and the chart's background.
        for color in colors { #expect(contrast(color, palette.bg) >= 3, "\(theme)") }
    }

    private func contrast(_ one: UInt, _ other: UInt) -> Double {
        func luminance(_ hex: UInt) -> Double {
            func linear(_ shift: UInt) -> Double {
                let value = Double((hex >> shift) & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        }
        let (a, b) = (luminance(one), luminance(other))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
