//
//  SplitMarksTests.swift
//  OpenHealthSyncTests
//
//  The splits of a run as the watch marked them: which of its marks are the
//  kilometers and which the miles, when they say nothing, and the splits
//  built from them.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The watch's own splits") struct SplitMarksTests {
    private static let start = Date(timeIntervalSince1970: 1_780_000_000)
    private static let mile = 1609.344

    /// The marks a watch leaves over a run at an even pace: one for every so
    /// many meters and one for what is left.
    private static func chain(
        every unit: Double, over distance: Double, secondsPerKilometer: Double = 360, from start: Date = start
    ) -> [DateInterval] {
        var marks: [DateInterval] = []
        var done = 0.0
        while done < distance {
            let next = min(done + unit, distance)
            marks.append(DateInterval(
                start: start.addingTimeInterval(done * secondsPerKilometer / 1000),
                end: start.addingTimeInterval(next * secondsPerKilometer / 1000)
            ))
            done = next
        }
        return marks
    }

    private func marks(every unit: Double = 1000, among segments: [DateInterval], distance: Double) -> [SplitMarks.Mark]? {
        SplitMarks.marks(every: unit, among: segments, start: Self.start, distance: distance)
    }

    // MARK: - Which marks

    @Test func kilometersAndMilesAreToldApart() throws {
        // As the watch keeps them: both chains among each other.
        let segments = Array((Self.chain(every: Self.mile, over: 8020) + Self.chain(every: 1000, over: 8020)).reversed())

        let kilometers = try #require(marks(among: segments, distance: 8020))
        #expect(kilometers.map(\.meters) == Array(repeating: 1000, count: 8) + [20])
        #expect(kilometers.first?.start == Self.start)
        #expect(zip(kilometers, kilometers.dropFirst()).allSatisfy { $0.end == $1.start })
        #expect(kilometers[1].end.timeIntervalSince(kilometers[1].start) == 360)

        let miles = try #require(marks(every: Self.mile, among: segments, distance: 8020))
        #expect(miles.count == 5)
        #expect(miles.prefix(4).allSatisfy { $0.meters == Self.mile })
        #expect(abs(miles[4].meters - (8020 - 4 * Self.mile)) < 0.001)
        #expect(miles.last?.end == kilometers.last?.end)
    }

    @Test func marksThatDoNotCountUpToTheDistanceSayNothing() {
        let kilometers = Self.chain(every: 1000, over: 8020)
        #expect(marks(among: kilometers, distance: 9500) == nil)
        #expect(marks(among: kilometers, distance: 6990) == nil)
        // Only the miles were kept.
        #expect(marks(among: Self.chain(every: Self.mile, over: 8020), distance: 8020) == nil)
        #expect(marks(among: [], distance: 8020) == nil)
        #expect(marks(among: kilometers, distance: 0) == nil)
    }

    @Test func aRunShorterThanOneSplitIsOneMark() throws {
        let segments = Self.chain(every: 1000, over: 640) + Self.chain(every: Self.mile, over: 640)
        #expect(try #require(marks(among: segments, distance: 640)).map(\.meters) == [640])
        #expect(try #require(marks(every: Self.mile, among: segments, distance: 640)).map(\.meters) == [640])
    }

    /// The Workout app's own distance alerts leave marks that look the same.
    @Test func marksOfAnAlertDoNotConfuse() throws {
        let segments = Self.chain(every: 1000, over: 12_019) + Self.chain(every: Self.mile, over: 12_019)
            + Self.chain(every: 5000, over: 12_019) + Self.chain(every: 1000, over: 12_019)
        let kilometers = try #require(marks(among: segments, distance: 12_019))
        #expect(kilometers.count == 13)
        #expect(kilometers.allSatisfy { $0.end.timeIntervalSince($0.start) <= 360 })
        #expect(try #require(marks(every: Self.mile, among: segments, distance: 12_019)).count == 8)
        // An alert every 5 km on a marathon: many ways through the marks, one that fits.
        let marathon = Self.chain(every: 1000, over: 42_260) + Self.chain(every: 5000, over: 42_260)
        #expect(try #require(marks(among: marathon, distance: 42_260)).count == 43)
    }

    @Test func aRunThatEndsOnAMark() throws {
        // Nothing left after the ninth kilometer, and the recorded distance a little over it.
        let nine = Self.chain(every: 1000, over: 9000)
        #expect(try #require(marks(among: nine, distance: 9000.4)).map(\.meters) == Array(repeating: 1000, count: 9))
        // A mark more than the recorded distance has room for: not this run's marks.
        let withTail = nine + [DateInterval(start: nine[8].end, duration: 3)]
        #expect(marks(among: withTail, distance: 8999.7) == nil)
        #expect(try #require(marks(among: withTail, distance: 9004)).map(\.meters) == Array(repeating: 1000, count: 9) + [4])
    }

    /// A run that stops just short of a mile has two kilometer marks, and
    /// the watch may have kept no mark for the mile.
    @Test func theKilometersOfARunJustUnderAMileAreNotMiles() throws {
        let kilometers = Self.chain(every: 1000, over: 1604)
        #expect(try #require(marks(among: kilometers, distance: 1604)).map(\.meters) == [1000, 604])
        #expect(marks(every: Self.mile, among: kilometers, distance: 1604) == nil)
        // With the mile's own mark it is that one.
        let both = kilometers + Self.chain(every: Self.mile, over: 1604)
        let miles = try #require(marks(every: Self.mile, among: both, distance: 1604))
        #expect(miles.map(\.meters) == [1604])
        #expect(miles.first?.end == kilometers.last?.end)
    }

    @Test func theMarksBeginWithTheWorkoutAndFollowEachOther() {
        let late = Self.chain(every: 1000, over: 8020, from: Self.start.addingTimeInterval(30))
        #expect(marks(among: late, distance: 8020) == nil)

        var broken = Self.chain(every: 1000, over: 8020)
        broken.remove(at: 3)
        #expect(marks(among: broken, distance: 8020) == nil)

        var gap = Self.chain(every: 1000, over: 8020)
        for index in 4..<gap.count { gap[index] = DateInterval(start: gap[index].start.addingTimeInterval(3), duration: gap[index].duration) }
        #expect(marks(among: gap, distance: 8020) == nil)
    }

    @Test func aMarkWithoutLengthIsNoMark() throws {
        let kilometers = Self.chain(every: 1000, over: 8020)
        let points = kilometers.map { DateInterval(start: $0.end, duration: 0) }
        #expect(try #require(marks(among: kilometers + points, distance: 8020)).count == 9)
    }

    @Test func twoChainsThatBothFitSayNothing() {
        let segments = Self.chain(every: 1000, over: 8020) + Self.chain(every: 1000, over: 8020, secondsPerKilometer: 372)
        #expect(marks(among: segments, distance: 8020) == nil)
    }

    @Test func onlySegmentsAreMarks() {
        func event(_ type: String, from: Double, to: Double) -> WorkoutEventData {
            WorkoutEventData(type: type, startDate: Self.start.addingTimeInterval(from),
                             endDate: Self.start.addingTimeInterval(to), metadata: nil)
        }
        let events = [event("pause", from: 60, to: 60), event("segment", from: 0, to: 360),
                      event("resume", from: 90, to: 90), event("segment", from: 400, to: 380), event("lap", from: 0, to: 100)]
        #expect(WorkoutExtractor.splitMarks(among: events) == [DateInterval(start: Self.start, duration: 360)])
        #expect(WorkoutExtractor.splitMarks(among: nil).isEmpty)
    }

    // MARK: - The splits

    /// One point a second straight north at 4 m/s, for 5 km of route. The
    /// watch made 5.15 km of the same run, as it does.
    private static let route: [RoutePoint] = (0...1250).map { second in
        let north: Double = 10 + Double(second) * 4 / 110_606
        return RoutePoint(timestamp: start.addingTimeInterval(Double(second)),
                          latitude: north, longitude: 20, altitude: height(at: second),
                          speed: 4, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
    }
    /// Level at 8 m, but for a climb of 10 m from the 300th second to the 400th.
    private static func height(at second: Int) -> Double {
        let climbed = Double(max(0, second - 300)) * 0.1
        return 8 + min(10, climbed)
    }
    private static let watched = 5150.0
    private static let pace = 1250 / 5.15   // seconds per kilometer by the watch

    private func splits(
        marks: [DateInterval], distance: Double? = watched, pauses: [DateInterval] = [], every unit: Double = 1000
    ) async -> [Split]? {
        await WorkoutExtractor().splits(
            marks: marks, start: Self.start, distance: distance, route: Self.route,
            heartRate: nil, cadence: nil, power: nil, pauses: pauses, every: unit
        )
    }

    @Test func theSplitsAreTheWatchsAndAddUpToTheRun() async throws {
        let marks = Self.chain(every: 1000, over: Self.watched, secondsPerKilometer: Self.pace)
            + Self.chain(every: Self.mile, over: Self.watched, secondsPerKilometer: Self.pace)
        let splits = try #require(await splits(marks: marks))
        #expect(splits.map(\.distance) == [1000, 1000, 1000, 1000, 1000, 150])
        #expect(splits.map(\.index) == [1, 2, 3, 4, 5, 6])
        #expect(splits.allSatisfy { abs($0.pace - Self.pace) < 0.01 })
        #expect(splits[2].startDate == splits[1].endDate)
        #expect(abs(splits.reduce(0) { $0 + $1.duration } - 1250) < 0.01)

        let miles = try #require(await self.splits(marks: marks, every: Self.mile))
        #expect(miles.count == 4)
        #expect(abs(miles.reduce(0) { $0 + $1.distance } - Self.watched) < 0.001)

        // Cut from the route they end later and read slower.
        let cut = try #require(await self.splits(marks: []))
        #expect(cut[0].endDate > splits[0].endDate)
        #expect(cut[0].pace > splits[0].pace + 5)
    }

    @Test func aPauseIsInTheSplitItFellInAndNotInItsTime() async throws {
        // A minute at a standstill in the first kilometer.
        var marks = Self.chain(every: 1000, over: Self.watched, secondsPerKilometer: Self.pace, from: Self.start.addingTimeInterval(60))
        marks[0] = DateInterval(start: Self.start, end: marks[0].end)
        let pause = DateInterval(start: Self.start.addingTimeInterval(100), duration: 60)
        let splits = try #require(await splits(marks: marks, pauses: [pause]))
        #expect(abs(splits[0].duration - Self.pace) < 0.01)
        #expect(abs(splits[0].endDate.timeIntervalSince(splits[0].startDate) - (Self.pace + 60)) < 0.01)
        #expect(abs(splits[0].pace - splits[1].pace) < 0.01)
    }

    @Test func aRemainderUnderFiftyMetersIsLeftOut() async throws {
        let marks = Self.chain(every: 1000, over: 5020, secondsPerKilometer: 1250 / 5.02)
        #expect(try #require(await splits(marks: marks, distance: 5020)).map(\.distance) == [1000, 1000, 1000, 1000, 1000])
    }

    @Test func aClimbIsInTheSplitItWasMadeIn() async throws {
        // The route climbs 10 m from its 300th second to its 400th: the watch's second kilometer.
        let marks = Self.chain(every: 1000, over: Self.watched, secondsPerKilometer: Self.pace)
        let splits = try #require(await splits(marks: marks))
        #expect(splits[0].elevationGain == nil)
        #expect(try #require(splits[1].elevationGain) >= 8)
        #expect(splits[2].elevationGain == nil)
        #expect(splits.allSatisfy { $0.elevationLoss == nil })
    }

    @Test func whereTheMarksSayNothingTheRouteIsCut() async throws {
        let cut = try #require(await WorkoutExtractor().computeSplits(route: Self.route, heartRate: nil, cadence: nil, power: nil))
        let marks = Self.chain(every: 1000, over: Self.watched, secondsPerKilometer: Self.pace)
        for splits in [await splits(marks: []), await splits(marks: marks, distance: nil), await splits(marks: marks, distance: 7000)] {
            #expect(try #require(splits).map(\.distance) == cut.map(\.distance))
        }
    }
}
