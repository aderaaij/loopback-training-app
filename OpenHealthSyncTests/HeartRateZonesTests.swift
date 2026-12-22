//
//  HeartRateZonesTests.swift
//  OpenHealthSyncTests
//
//  Which zone a heart rate is in, how long a workout spent in each, and the
//  line that is drawn of it.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Heart-rate zones")
struct HeartRateZonesTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let zones = HeartRateZones(lowerBounds: [120, 140, 160, 180], basis: .health)!

    /// One reading every `every` seconds.
    private func readings(_ values: [Double], every: TimeInterval = 10, from offset: TimeInterval = 0) -> [TimeSeries] {
        values.enumerated().map {
            TimeSeries(timestamp: start.addingTimeInterval(offset + Double($0.offset) * every), value: $0.element)
        }
    }

    private func profile(_ samples: [TimeSeries], lasting: TimeInterval, pauses: [DateInterval] = [],
                         recorded: [TimeInterval]? = nil) -> HeartRateProfile? {
        HeartRateProfile(samples: samples, start: start, end: start.addingTimeInterval(lasting),
                         pauses: pauses, zones: zones, recordedTimes: recorded)
    }

    @Test func aBoundBelongsToTheZoneAboveIt() {
        #expect([80, 119.9, 120, 159, 160, 180, 210].map(zones.zone(for:)) == [1, 1, 2, 3, 4, 5, 5])
        #expect((1...5).map(zones.rangeText(zone:)) == ["<120", "120–139", "140–159", "160–179", "180+"])
    }

    @Test func onlyFiveRisingZonesWillDo() {
        #expect(HeartRateZones(lowerBounds: [120, 140, 160], basis: .health) == nil)
        #expect(HeartRateZones(lowerBounds: [120, 140, 140, 180], basis: .health) == nil)
    }

    @Test func theEstimateFollowsAHigherReading() {
        #expect(HeartRateZones.estimated(highestReading: 170).lowerBounds == [114, 133, 152, 171])
        #expect(HeartRateZones.estimated(highestReading: 200).basis == .estimated(maximum: 200))
    }

    @Test func aReadingStandsUntilTheNext() throws {
        let profile = try #require(profile(readings([100, 130, 130, 170]), lasting: 40))
        #expect(profile.timeInZones == [10, 20, 0, 10, 0])
        #expect(profile.share(zone: 2) == 0.5)
    }

    @Test func aPauseCountsForNoZone() throws {
        let pause = DateInterval(start: start.addingTimeInterval(20), end: start.addingTimeInterval(620))
        let samples = readings([130, 130, 130]) + readings([90, 90], from: 300) + readings([130, 130], from: 620)
        let profile = try #require(profile(samples, lasting: 640, pauses: [pause]))
        #expect(profile.activeDuration == 40)
        #expect(profile.timeInZones == [0, 40, 0, 0, 0])
        #expect(profile.trace.joined().allSatisfy { $0.bpm == 130 })
    }

    @Test func aLostHeartRateIsNotTimeInAZoneAndBreaksTheLine() throws {
        let samples = readings([130, 130, 130]) + readings([150, 150, 150], from: 1000)
        let profile = try #require(profile(samples, lasting: 1030))
        #expect(profile.timeInZones == [0, 20 + HeartRateProfile.longestHold, 30, 0, 0])
        #expect(profile.trace.count == 2)
    }

    @Test func whatHealthRecordedGoesFirst() throws {
        let recorded: [TimeInterval] = [1, 2, 3, 4, 5]
        #expect(try #require(profile(readings([130, 130]), lasting: 20, recorded: recorded)).timeInZones == recorded)
        #expect(try #require(profile(readings([130, 130]), lasting: 20, recorded: [0, 0, 0, 0, 0])).timeInZones == [0, 20, 0, 0, 0])
    }

    @Test func tooLittleToDraw() {
        #expect(profile(readings([130]), lasting: 20) == nil)
        #expect(profile(readings([0, 0, 0]), lasting: 30) == nil)
    }

    @Test func anEvenRunLooksEven() throws {
        let range = try #require(profile(readings([130, 131, 130]), lasting: 30)).bpmRange
        #expect(range.upperBound - range.lowerBound >= 50)
    }

    @Test(arguments: [(1500.0, [0.0, 600, 1200]), (3000, [0, 900, 1800, 2700]), (7200, [0, 1800, 3600, 5400, 7200])])
    func theTimesUnderTheChartAreRound(lasting: TimeInterval, marks: [TimeInterval]) throws {
        #expect(try #require(profile(readings([130, 130]), lasting: lasting)).timeMarks == marks)
    }
}
