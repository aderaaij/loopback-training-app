//
//  RunFiguresTests.swift
//  OpenHealthSyncTests
//
//  Figures of a run and a plan as the screens write them: paces, splits per
//  kilometer and per mile, and what became of a goal.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct ListDays {
    /// A day this year has its weekday; one in another year, its year.
    @Test func theYearComesOnlyWithAnotherYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let now = try Date("2027-01-02T09:00:00Z", strategy: .iso8601)
        let newYear = try Date("2027-01-01T08:00:00Z", strategy: .iso8601)
        let lastYear = try Date("2026-12-23T08:00:00Z", strategy: .iso8601)

        func text(_ date: Date, _ language: String) -> String {
            DayText.inList(date, now: now, calendar: calendar, locale: Locale(identifier: language))
        }
        #expect(text(newYear, "nl_NL") == "vr 1 jan")
        #expect(text(lastYear, "en_GB") == "23 Dec 2026")
        #expect(text(lastYear, "nl_NL") == "23 dec 2026")
    }
}

@Suite struct PaceFigures {
    /// A target pace reaches the watch as a speed. Read back, it is the pace
    /// the coach wrote.
    @Test func aPaceSurvivesTheWayThroughSpeed() {
        for seconds in 150...720 {
            let speed = 1000 / Double(seconds)
            let clock = PaceCalculator.clock(Double(seconds))
            #expect(DisplayUnits.metric.paceRange(metersPerSecond: speed, speed) == "\(clock) – \(clock) /km")
        }
        // Speeds as a coach writes them down: 5:00, 4:35 and 6:00 per km.
        #expect(DisplayUnits.metric.paceNumber(secondsPerKm: 1000 / 3.334) == "5:00")
        #expect(DisplayUnits.metric.paceNumber(secondsPerKm: 1000 / 3.637) == "4:35")
        #expect(DisplayUnits.metric.paceNumber(secondsPerKm: 1000 / 2.778) == "6:00")
        #expect(DisplayUnits.imperial.paceNumber(duration: 540, meters: 1609.344) == "9:00")
        #expect(DisplayUnits.metric.paceNumber(secondsPerKm: 359.7) == "6:00")
    }

    @Test func anAbsurdDistanceHasNoSplits() {
        let far = PaceCalculator.Result(meters: 1e22, seconds: 1e22)
        #expect(PaceCalculator.splits(for: far, unitMeters: 1000).isEmpty)
        #expect(PaceCalculator.clock(1e22) == "--")
    }
}

@Suite struct SplitTables {
    private static let start = Date(timeIntervalSince1970: 1_780_000_000)

    private static func split(_ distance: Double, pace: Double) -> Split {
        Split(index: 1, distance: distance, duration: pace * distance / 1000, pace: pace,
              averageHeartRate: nil, averageCadence: nil, averagePower: nil,
              elevationGain: nil, elevationLoss: nil, startDate: start, endDate: start)
    }

    /// A last 60 meters at a sprint is not the fastest kilometer.
    @Test func aLeftoverDoesNotCompete() throws {
        let table = SplitTable(
            splits: [Self.split(1003, pace: 330), Self.split(1001, pace: 310), Self.split(60, pace: 200)],
            splitMeters: 1000
        )
        #expect(table.splits.map(table.isFastest) == [false, true, false])
        #expect(table.splits.map(table.barFraction)[1...] == [1, 1])
        #expect(table.splits.indices.map(table.label) == ["1", "2", 0.1.formatted(decimals: 1)])
        // By length: a plain mean of the three paces would say 280.
        let average = try #require(table.averagePace)
        #expect(abs(average - 316.6) < 0.2)
    }

    /// Seconds apart look like seconds apart, and a hard kilometer next to a
    /// jogged one like that.
    @Test func theBarsShowHowEvenARunWas() throws {
        func bars(_ paces: Double...) -> [Double] {
            let table = SplitTable(splits: paces.map { Self.split(1000, pace: $0) }, splitMeters: 1000)
            return table.splits.map(table.barFraction)
        }
        let even = bars(388, 387, 390, 391)
        #expect(even[1] == 1)
        #expect(even.allSatisfy { $0 > 0.9 })
        #expect(even[3] < even[2] && even[2] < even[0])

        let intervals = bars(270, 390, 330)
        #expect(intervals[0] == 1)
        #expect(abs(intervals[1] - 0.45) < 0.001)
        #expect(abs(intervals[2] - 0.725) < 0.001)

        #expect(bars(300, 300) == [1, 1])
    }

    /// One point a second straight north at 4 m/s, for 5 km.
    private static let route: [RoutePoint] = (0...1250).map { second in
        RoutePoint(timestamp: start.addingTimeInterval(Double(second)),
                   latitude: 10 + Double(second) * 4 / 110_606, longitude: 20, altitude: 0,
                   speed: 4, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
    }

    @Test func splitsAreMadePerKilometerAndPerMile() async throws {
        let extractor = WorkoutExtractor()
        let perKm = try #require(await extractor.computeSplits(route: Self.route, heartRate: nil, cadence: nil, power: nil))
        let perMile = try #require(await extractor.computeSplits(
            route: Self.route, heartRate: nil, cadence: nil, power: nil, every: 1609.344
        ))
        #expect(perKm.count(where: { $0.distance >= 1000 }) == 4 || perKm.count(where: { $0.distance >= 1000 }) == 5)
        #expect(perMile.count == 4)
        #expect(perMile.prefix(3).allSatisfy { $0.distance >= 1609 && $0.distance < 1614 })
        #expect(perMile.allSatisfy { abs($0.pace - 250) < 2 })
    }

    @Test func theServerGetsNoMileSplits() throws {
        let workout = DetailedWorkout(
            id: UUID(), planWorkoutId: nil, activityType: "running", startDate: Self.start, endDate: Self.start,
            duration: 600, totalDistance: 2000, totalEnergyBurned: nil, source: "test", sourceName: nil, route: nil,
            heartRate: nil, cadence: nil, power: nil, speed: nil, strideLength: nil, verticalOscillation: nil,
            groundContactTime: nil, splits: [Self.split(1000, pace: 300)], activities: nil, events: nil, metadata: nil,
            effortScore: 4, estimatedEffortScore: 5, endHeartRate: 150, heartRateAfter1Min: 120,
            heartRateAfter2Min: 100, vo2Max: 40, mileSplits: [Self.split(1609, pace: 300)]
        )
        let sent = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(workout)) as? [String: Any])
        #expect(Set(sent.keys) == [
            "id", "activityType", "startDate", "endDate", "duration", "totalDistance", "source", "splits",
            "effortScore", "estimatedEffortScore", "endHeartRate", "heartRateAfter1Min", "heartRateAfter2Min", "vo2Max",
        ])
        #expect(SplitTable(workout, units: .imperial)?.splits.first?.distance == 1609)
        #expect(SplitTable(workout, units: .metric)?.splits.first?.distance == 1000)
    }
}

@Suite struct GoalResults {
    /// The server's week is the first that got there; its figure is the best
    /// of the plan, from any week.
    @Test func aReachedGoalDoesNotPutTheBestInTheWeekItWasReached() {
        let reached = PlanGoalText.result(.init(actual: 31, met: true, week: 3), unit: "km")
        #expect(!reached.contains("31 km in week 3"))
        #expect(reached == String(localized: "Reached in week \(3) · best: \("31 km")"))
        let short = PlanGoalText.result(.init(actual: 22, met: false, week: 5), unit: "km")
        #expect(short == String(localized: "Best: \("22 km") in week \(5)"))
    }
}
