//
//  RecoveryTrendsTests.swift
//  OpenHealthSyncTests
//
//  The Recovery part of Trends (Models/RecoveryTrendsModels.swift): reading
//  the server's two answers, which metrics are shown, how figures are
//  written, and where a night goes on the chart. The answers are made up, in
//  the shape the server gives.
//

import Foundation
import Testing
@testable import OpenHealthSync

private func usual(_ metrics: String) throws -> MetricsUsual {
    let json = #"{"timezone":"Europe/Amsterdam","recent":{"start_date":"2026-05-07","end_date":"2026-05-13","days":7,"min_readings":3},"usual":{"start_date":"2026-04-09","end_date":"2026-05-06","days":28,"min_readings":7},"metrics":{\#(metrics)}}"#
    return try WorkoutAPIClient.decoder.decode(MetricsUsual.self, from: Data(json.utf8))
}

private let restingHeartRate = #""resting_heart_rate":{"unit":"bpm","status":"ok","recent":{"mean":55.9,"readings":7},"usual":{"median":53.2,"spread":1.3,"low":51.9,"high":54.5,"readings":28},"difference":2.7}"#
private let bloodOxygen = #""spo2":{"unit":"%","status":"not_enough_readings","recent":{"mean":null,"readings":2},"usual":{"median":96.5,"spread":0.4,"low":96.1,"high":96.9,"readings":28},"difference":null}"#
private let wristTemperature = #""wrist_temperature":{"unit":"°C","status":"not_enough_readings","recent":{"mean":35.47,"readings":5},"usual":{"median":null,"spread":null,"low":null,"high":null,"readings":0},"difference":null}"#
private let hrvNeverMeasured = #""hrv_sdnn":{"unit":"ms","status":"not_enough_readings","recent":{"mean":null,"readings":0},"usual":{"median":null,"spread":null,"low":null,"high":null,"readings":0},"difference":null}"#
private let steps = #""steps":{"unit":"steps","status":"ok","recent":{"mean":8371.0,"readings":7},"usual":{"median":10240.0,"spread":1892.0,"low":8348.0,"high":12132.0,"readings":28},"difference":-1869.0}"#

private let night14 = #"{"date":"2026-05-14","fell_asleep":"2026-05-13T23:26:00+02:00","woke_up":"2026-05-14T07:06:00+02:00","asleep_seconds":25380.0,"awake_seconds":1500.0,"unrecorded_seconds":720.0,"awakenings":3,"other_sleep_seconds":2400.0,"counted":true}"#
private let night13 = #"{"date":"2026-05-13","fell_asleep":"2026-05-13T00:19:00+02:00","woke_up":"2026-05-13T06:50:00+02:00","asleep_seconds":21780.0,"awake_seconds":1200.0,"unrecorded_seconds":480.0,"awakenings":2,"other_sleep_seconds":0.0,"counted":true}"#
private let nap11 = #"{"date":"2026-05-11","fell_asleep":"2026-05-11T14:00:00+02:00","woke_up":"2026-05-11T14:45:00+02:00","asleep_seconds":2700.0,"awake_seconds":0.0,"unrecorded_seconds":0.0,"awakenings":0,"other_sleep_seconds":0.0,"counted":false}"#

private let enoughNights = #"{"status":"ok","nights":26,"min_nights":5,"fell_asleep":"23:27","fell_asleep_spread_minutes":26,"woke_up":"06:56","woke_up_spread_minutes":24}"#
private let tooFewNights = #"{"status":"not_enough_nights","nights":2,"min_nights":5,"fell_asleep":null,"fell_asleep_spread_minutes":null,"woke_up":null,"woke_up_spread_minutes":null}"#

private func sleep(_ nights: [String], typical: String = enoughNights) throws -> SleepNights {
    let json = #"{"timezone":"Europe/Amsterdam","timezone_is_athletes":true,"start_date":"2026-05-10","end_date":"2026-05-14","typical":\#(typical),"nights":[\#(nights.joined(separator: ","))]}"#
    return try WorkoutAPIClient.decoder.decode(SleepNights.self, from: Data(json.utf8))
}

private let english = Locale(identifier: "en_US")
private let dutch = Locale(identifier: "nl_NL")

@Suite("The last week against the usual")
@MainActor
struct MetricsUsualTests {
    @Test func aMetricWithEnoughReadings() throws {
        let metric = try #require(try usual(restingHeartRate).metrics["resting_heart_rate"])
        #expect(metric.recent.mean == 55.9)
        #expect(metric.usual.low == 51.9)
        #expect(metric.usual.high == 54.5)
        #expect(!metric.isEmpty)
    }

    @Test func onlyWhatIsSharedAndMeasuredIsShown() throws {
        let answer = try usual([steps, wristTemperature, hrvNeverMeasured, restingHeartRate, #""new_metric":\#(restingHeartRate.split(separator: ":", maxSplits: 1)[1])"#].joined(separator: ","))
        let trends = RecoveryTrends(usual: .loaded(answer), sleep: .unavailable)
        let both: DataDomains = [.training, .recovery, .activity]
        #expect(trends.metrics(of: .recovery, sharing: both).map(\.metric) == [.restingHeartRate, .wristTemperature])
        #expect(trends.metrics(of: .activity, sharing: both).map(\.metric) == [.steps])
        #expect(trends.metrics(of: .activity, sharing: [.training, .recovery]).isEmpty)
        #expect(trends.metrics(of: .recovery, sharing: [.training, .activity]).isEmpty)
    }

    @Test func figuresAreWrittenInTheReadersWay() {
        func number(_ metric: RecoveryMetric, _ value: Double, _ units: DisplayUnits = .metric, _ locale: Locale = english) -> String {
            metric.number(value, units: units, locale: locale)
        }
        #expect(number(.restingHeartRate, 55.9) == "56")
        #expect(number(.breathingRate, 14.4, .metric, dutch) == "14,4")
        #expect(number(.bloodOxygen, 96.5) == "96.5%")
        #expect(number(.steps, 10240) == "10240")
        #expect(number(.wristTemperature, 35.47) == "35.5")
        #expect(number(.wristTemperature, 35, .imperial) == "95.0")
        #expect(RecoveryMetric.wristTemperature.unit(.imperial) == "°F")
        #expect(RecoveryMetric.hrv.range(50.9, 65.5, units: .metric, locale: english) == "51 – 66 ms")
        #expect(RecoveryMetric.bloodOxygen.range(96.1, 96.9, units: .metric, locale: english) == "96.1% – 96.9%")
    }

    @Test func theBarHoldsTheMarkerHoweverFarOffItIs() throws {
        for mean in [20.0, 51.9, 53.2, 56, 90] {
            let metric = MetricsUsual.Metric(recent: .init(mean: mean, readings: 7), usual: .init(low: 51.9, high: 54.5, readings: 28))
            let track = try #require(UsualTrack(metric))
            let recent = try #require(track.recent)
            #expect((0...1).contains(recent))
            #expect(track.low < track.high)
            #expect((track.low <= recent && recent <= track.high) == (51.9...54.5).contains(mean))
        }
    }

    @Test func theBarWithoutAWeekOrWithoutAUsual() throws {
        let oxygen = try #require(try usual(bloodOxygen).metrics["spo2"])
        #expect(try #require(UsualTrack(oxygen)).recent == nil)
        let temperature = try #require(try usual(wristTemperature).metrics["wrist_temperature"])
        #expect(UsualTrack(temperature) == nil)
        // Every day the same: a band without any width, still in its place.
        let flat = MetricsUsual.Metric(recent: .init(mean: 97, readings: 7), usual: .init(low: 97, high: 97, readings: 28))
        #expect(try #require(UsualTrack(flat)).recent == 0.5)
    }
}

@Suite("Sleep nights")
struct SleepNightsTests {
    @Test func aNightIsPlacedOnItsOwnDay() throws {
        let chart = try #require(SleepChart(try sleep([night14, night13])))
        #expect(chart.days == 5)
        #expect(chart.bars.map(\.day) == [3, 4])
        // 00:19 to 06:50, and 23:26 the evening before to 07:06.
        #expect(chart.bars.map(\.start) == [19, -34])
        #expect(chart.bars.map(\.end) == [410, 426])
        #expect(chart.from == -60)
        #expect(chart.to == 480)
        #expect(chart.ticks == [0, 120, 240, 360, 480])
        #expect(chart.usual == [-33, 416])
    }

    @Test func aNapIsLeftOutUnlessItIsTheNewest() throws {
        #expect(try #require(SleepChart(try sleep([night14, nap11]))).bars.count == 1)
        #expect(SleepChart(try sleep([nap11])) == nil)
        #expect(SleepChart(try sleep([])) == nil)
    }

    @Test func tooFewNightsHaveNoUsualTimes() throws {
        let data = try sleep([night14, night13], typical: tooFewNights)
        #expect(data.typical.fellAsleep == nil)
        #expect(try #require(SleepChart(data)).usual.isEmpty)
    }

    @Test func aClockTimeIsPutOnTheNearestSideOfMidnight() {
        #expect(SleepChart.clock("23:50", near: 10) == -10)
        #expect(SleepChart.clock("00:10", near: -20) == 10)
        #expect(SleepChart.clock("07:00", near: 430) == 420)
        // Somebody who sleeps after a night shift.
        #expect(SleepChart.clock("08:30", near: 500) == 510)
        #expect(SleepChart.clock("25:00", near: 0) == nil)
    }

    @Test func timesFollowThePhonesClock() {
        #expect(SleepText.clock(minutes: -50, locale: dutch) == "23:10")
        #expect(SleepText.clock(minutes: 426, locale: english).hasPrefix("7:06"))
        #expect(SleepText.hour(minutes: -60, locale: dutch) == "23")
        #expect(SleepText.length(1500) == "25 \(UnitLabel.minutes)")
        #expect(SleepText.length(25380) == DurationText.compact(25380))
    }
}

@Suite("What the server gave for Recovery")
struct RecoveryTrendsOfferTests {
    @Test func aServerWithoutTheRoutesGetsNoTab() async {
        let usual = await TrendsPart<MetricsUsual>.load { nil }
        let nights = await TrendsPart<SleepNights>.load { nil }
        #expect(usual == .unavailable)
        #expect(!RecoveryTrends(usual: usual, sleep: nights).isOffered)
    }

    @Test func noConnectionIsNotAnOldServer() async {
        let usual = await TrendsPart<MetricsUsual>.load { throw URLError(.notConnectedToInternet) }
        let trends = RecoveryTrends(usual: usual, sleep: .failed)
        #expect(trends.isOffered)
        #expect(trends.hasFailure)
    }

    @Test func oneOfTheTwoIsEnough() throws {
        let trends = RecoveryTrends(usual: .unavailable, sleep: .loaded(try sleep([night14])))
        #expect(trends.isOffered)
        #expect(!trends.hasFailure)
    }
}
