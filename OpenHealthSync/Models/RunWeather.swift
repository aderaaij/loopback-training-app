//
//  RunWeather.swift
//  OpenHealthSync
//
//  How warm and how humid it was on a workout, as the watch noted it with
//  the workout in Health. The figures as they are, and nothing about what
//  they did to the run.
//

import Foundation

nonisolated struct RunWeather: Equatable, Sendable {
    let temperature: Measurement<UnitTemperature>?
    /// A share, from 0 to 1.
    let humidity: Double?

    /// Reads a workout's metadata as the extractor keeps it, where a
    /// quantity is text: "64.4 degF", "5600 %". Nil without either figure,
    /// and for a workout done indoors, where the weather outside says
    /// nothing.
    init?(metadata: [String: String]?) {
        guard let metadata, metadata["HKIndoorWorkout"] != "1" else { return nil }
        temperature = Self.quantity(metadata["HKWeatherTemperature"]).flatMap(Self.temperature)
        humidity = Self.quantity(metadata["HKWeatherHumidity"]).flatMap(Self.humidity)
        if temperature == nil, humidity == nil { return nil }
    }

    /// "18°C · 56% humidity", the temperature in the unit the phone shows
    /// the weather in.
    func line(locale: Locale = .current) -> String {
        var parts: [String] = []
        if let temperature {
            var shown = temperature.converted(to: UnitTemperature(forLocale: locale, usage: .weather))
            // Rounded here, and the zero added, or just under zero is "-0".
            shown.value = shown.value.rounded() + 0
            parts.append(shown.formatted(.measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0))
            ).locale(locale)))
        }
        if let humidity {
            let share = humidity.formatted(.percent.precision(.fractionLength(0)).locale(locale))
            parts.append(String(
                localized: "\(share) humidity",
                comment: "On a finished workout, beside the temperature: how humid the air was. The placeholder is a percentage with its sign, as in 56% humidity."
            ))
        }
        return parts.joined(separator: " · ")
    }

    private static func quantity(_ text: String?) -> (value: Double, unit: Substring)? {
        guard let parts = text?.split(separator: " "), parts.count == 2,
              let value = Double(parts[0]), value.isFinite else { return nil }
        return (value, parts[1])
    }

    private static func temperature(_ value: Double, unit: Substring) -> Measurement<UnitTemperature>? {
        let units: [Substring: UnitTemperature] = ["degC": .celsius, "degF": .fahrenheit, "K": .kelvin]
        guard let unit = units[unit] else { return nil }
        let temperature = Measurement(value: value, unit: unit)
        // Beyond any weather there is a mistake, not a temperature.
        return (-60...60).contains(temperature.converted(to: .celsius).value) ? temperature : nil
    }

    /// Health counts a percentage as a share, so 56% is 0.56. The watch
    /// writes 56 instead, which then reads as "5600 %". Another app may do
    /// it as Health means it, "56 %", so the size tells which it is. What is
    /// no humidity either way is left out.
    private static func humidity(_ value: Double, unit: Substring) -> Double? {
        guard unit == "%" else { return nil }
        let percent = value > 100 ? value / 100 : value
        return (1...100).contains(percent) ? percent / 100 : nil
    }
}
