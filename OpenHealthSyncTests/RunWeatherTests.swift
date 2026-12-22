//
//  RunWeatherTests.swift
//  OpenHealthSyncTests
//
//  The temperature and humidity on a workout's page, from the text Health's
//  metadata is kept as.
//

import Foundation
import HealthKit
import Testing
@testable import OpenHealthSync

@Suite("Weather on a workout")
struct RunWeatherTests {
    private func weather(_ temperature: String? = nil, _ humidity: String? = nil, indoor: String? = nil) -> RunWeather? {
        var metadata: [String: String] = [:]
        metadata["HKWeatherTemperature"] = temperature
        metadata["HKWeatherHumidity"] = humidity
        metadata["HKIndoorWorkout"] = indoor
        return RunWeather(metadata: metadata)
    }

    @Test func readsBothFigures() throws {
        let found = try #require(weather("64.4 degF", "5600 %", indoor: "0"))
        #expect(abs(try #require(found.temperature).converted(to: .celsius).value - 18) < 0.01)
        #expect(found.humidity == 0.56)
    }

    /// The names and the text this relies on are Health's own, so ask it.
    @Test func readsWhatHealthWrites() throws {
        #expect(HKMetadataKeyWeatherTemperature == "HKWeatherTemperature")
        #expect(HKMetadataKeyWeatherHumidity == "HKWeatherHumidity")
        #expect(HKMetadataKeyIndoorWorkout == "HKIndoorWorkout")
        #expect("\(true as NSNumber)" == "1")
        let warm = "\(HKQuantity(unit: .degreeCelsius(), doubleValue: 18))"
        // As the watch writes 56%, and as Health means it to be written.
        let asWritten = "\(HKQuantity(unit: .percent(), doubleValue: 56))"
        let asMeant = "\(HKQuantity(unit: .percent(), doubleValue: 0.56))"
        #expect(asWritten == "5600 %")
        #expect(weather(warm, asWritten)?.temperature == Measurement(value: 18, unit: .celsius))
        #expect(weather(warm, asWritten)?.humidity == 0.56)
        #expect(weather(warm, asMeant)?.humidity == 0.56)
    }

    @Test(arguments: [("100 %", 1.0), ("10000 %", 1.0), ("3 %", 0.03), ("900 %", 0.09)])
    func humidityInEitherScale(_ text: String, _ share: Double) {
        #expect(weather(nil, text)?.humidity == share)
    }

    @Test(arguments: ["0 %", "0.56 %", "-20 %", "560000 %", "56", "56 g", "nan %", ""])
    func whatIsNoHumidityIsLeftOut(_ text: String) {
        #expect(weather(nil, text) == nil)
        #expect(weather("18 degC", text)?.humidity == nil)
    }

    @Test(arguments: ["18", "18 m", "900 degC", "inf degC", "warm degC"])
    func whatIsNoTemperatureIsLeftOut(_ text: String) {
        #expect(weather(text) == nil)
    }

    @Test func nothingIndoorsOrWithoutFigures() {
        #expect(weather("18 degC", "5600 %", indoor: "1") == nil)
        #expect(weather() == nil)
        #expect(RunWeather(metadata: nil) == nil)
    }

    @Test func theTemperatureIsInTheReadersUnit() throws {
        let found = try #require(weather("18 degC"))
        #expect(found.line(locale: Locale(identifier: "nl_NL")).contains("18"))
        #expect(found.line(locale: Locale(identifier: "en_US")) == "64°F")
        #expect(try #require(weather("-0.3 degC")).line(locale: Locale(identifier: "en_GB")) == "0°C")
        #expect(try #require(weather("-4.6 degC")).line(locale: Locale(identifier: "en_GB")) == "-5°C")
    }

    @Test func oneFigureStandsAlone() throws {
        let line = try #require(weather(nil, "5600 %")).line(locale: Locale(identifier: "en_GB"))
        #expect(line.hasPrefix("56%"))
        #expect(!line.contains("·"))
    }
}
