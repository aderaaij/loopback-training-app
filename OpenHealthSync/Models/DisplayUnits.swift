//
//  DisplayUnits.swift
//  OpenHealthSync
//
//  Display-unit preference (metric / imperial). Display only: HealthKit, the
//  API and everything stored stay metric, and nothing is converted on the
//  wire. Mirrors the dashboard's `format.ts`. The choice belongs to the
//  account (`/api/me/units`, see `UnitsSync`), so the dashboard and the coach
//  follow it too; `@AppStorage` holds this device's copy.
//

import Foundation
import os

enum DisplayUnits: String, CaseIterable, Identifiable, Sendable {
    case metric
    case imperial

    /// `@AppStorage` key. Unset until the user picks, so the default keeps
    /// following the device's measurement system.
    static let storageKey = "displayUnits"

    /// The device's Measurement System setting (Language & Region), which
    /// defaults from the region and is independent of language. The UK system
    /// counts as imperial: it is its own, but runners there think in miles.
    static var deviceDefault: DisplayUnits {
        Locale.current.measurementSystem == .metric ? .metric : .imperial
    }

    /// The athlete's choice, or the device's while they haven't made one: for
    /// code outside a view, where `@AppStorage` isn't to be had.
    static var current: DisplayUnits {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DisplayUnits.init(rawValue:)) ?? deviceDefault
    }

    var id: String { rawValue }

    var label: String {
        switch self {
        case .metric: String(localized: "Kilometers")
        case .imperial: String(localized: "Miles")
        }
    }

    // MARK: - Unit labels

    /// "km" / "mi"
    var distanceUnit: String { self == .imperial ? "mi" : "km" }

    /// "/km" / "/mi"
    var paceUnit: String { "/" + distanceUnit }

    private static let metersPerMile = 1609.344

    private var metersPerUnit: Double { self == .imperial ? Self.metersPerMile : 1000 }

    private var lengthUnit: UnitLength { self == .imperial ? .miles : .kilometers }

    // MARK: - Distance

    /// Meters → km or miles.
    func distanceValue(meters: Double) -> Double {
        meters / metersPerUnit
    }

    /// km or miles → meters, for distances the user types in.
    func meters(fromDistanceValue value: Double) -> Double {
        value * metersPerUnit
    }

    /// Kilometers → km or miles, for values the server authors in km.
    func distanceValue(km: Double) -> Double {
        distanceValue(meters: km * 1000)
    }

    /// "8.42" — the bare number, for tiles that show the unit separately.
    /// "8,42" where the region writes a decimal comma.
    func distanceNumber(meters: Double) -> String {
        distanceValue(meters: meters).formatted(decimals: 2)
    }

    /// "8.42 km" / "5.23 mi"
    func distance(meters: Double) -> String {
        "\(distanceNumber(meters: meters)) \(distanceUnit)"
    }

    /// A goal distance in the user's unit. The coach often authors a long run
    /// in meters (11600), which nobody reads as a distance, so a kilometer or
    /// more converts whatever it was written in. Shorter meter distances are
    /// track reps (400 m, 800 m) and read as written in either system.
    func preferred(_ distance: Measurement<UnitLength>) -> Measurement<UnitLength> {
        switch distance.unit {
        case .kilometers, .miles:
            return distance.converted(to: lengthUnit)
        case .meters where distance.value >= 1000:
            return distance.converted(to: lengthUnit)
        default:
            return distance
        }
    }

    // MARK: - Pace

    /// "5:42" per km or per mile, from a pace in seconds per km.
    func paceNumber(secondsPerKm: Double) -> String {
        guard secondsPerKm > 0, secondsPerKm.isFinite else { return "--" }
        // Rounded, as the dashboard and the pace calculator do. Cut off, a
        // target written as 5:00 came out as 4:59: the watch keeps it as a
        // speed, and the way back ends a hair below the whole second.
        let perUnit = Int((secondsPerKm * metersPerUnit / 1000).rounded())
        return "\(perUnit / 60):\(String(format: "%02d", perUnit % 60))"
    }

    /// "5:42" per km or per mile, from a duration over a distance in meters.
    func paceNumber(duration: TimeInterval, meters: Double) -> String {
        guard meters > 0 else { return "--" }
        return paceNumber(secondsPerKm: duration / (meters / 1000))
    }

    /// "5:42 /km" / "9:10 /mi"
    func pace(duration: TimeInterval, meters: Double) -> String {
        guard meters > 0 else { return "--" }
        return "\(paceNumber(duration: duration, meters: meters)) \(paceUnit)"
    }

    /// "5:03 – 5:33 /km" from a speed range in m/s, faster end first — the
    /// way a runner reads a target, where the watch alert is stored as speed.
    func paceRange(metersPerSecond slow: Double, _ fast: Double) -> String {
        guard slow > 0, fast > 0 else { return "--" }
        let fastPace = paceNumber(secondsPerKm: 1000 / max(slow, fast))
        let slowPace = paceNumber(secondsPerKm: 1000 / min(slow, fast))
        return "\(fastPace) – \(slowPace) \(paceUnit)"
    }

    // MARK: - Elevation

    /// "m" / "ft"
    var elevationUnit: String { self == .imperial ? "ft" : "m" }

    /// "124": meters or feet climbed, as a whole number.
    func elevationNumber(meters: Double) -> String {
        (self == .imperial ? meters / 0.3048 : meters).formatted(decimals: 0)
    }

    // MARK: - Temperature

    /// "°C" / "°F"
    var temperatureUnit: String { self == .imperial ? "°F" : "°C" }

    func temperature(celsius: Double) -> Double {
        self == .imperial ? celsius * 9 / 5 + 32 : celsius
    }

    // MARK: - Speed

    /// "km/h" / "mph"
    var speedUnit: String {
        self == .imperial
            ? String(localized: "mph", comment: "Unit of speed, abbreviated: miles per hour.")
            : String(localized: "km/h", comment: "Unit of speed, abbreviated: kilometers per hour.")
    }

    /// km/h or mph from a speed in m/s.
    func speedValue(metersPerSecond: Double) -> Double {
        metersPerSecond * 3600 / metersPerUnit
    }

    /// "28.5 – 32 km/h" from a speed range in m/s, for activities where
    /// speed, not pace, is the working number (cycling).
    func speedRange(metersPerSecond lower: Double, _ upper: Double) -> String {
        func number(_ mps: Double) -> String {
            speedValue(metersPerSecond: mps).formatted(upTo: 1)
        }
        return "\(number(min(lower, upper))) – \(number(max(lower, upper))) \(speedUnit)"
    }
}

/// Body of `GET` and `PUT /api/me/units`. `units` is null on the server until
/// someone chooses; an unknown string from a newer server reads as unset.
nonisolated struct UnitsPayload: Codable, Sendable {
    let units: String?
}

/// Keeps this device's units in step with the account's.
///
/// The server wins once it holds a choice, so a change made in the dashboard
/// or on another phone arrives here on the next launch or foreground. Until
/// then this device offers its own, with one exception: a metric *default*
/// is never offered. The server already reads "unset" as metric, so sending
/// it would add nothing, and it would overwrite a miles choice still waiting
/// in the athlete's browser from before the preference moved server-side.
///
/// Every failure is silent. A server that predates the endpoint, or no
/// network, leaves the local choice exactly as it was.
enum UnitsSync {
    /// Whether the athlete has picked, as opposed to following the device.
    private static var localChoice: DisplayUnits? {
        UserDefaults.standard.string(forKey: DisplayUnits.storageKey).flatMap(DisplayUnits.init(rawValue:))
    }

    /// Launch and foreground: adopt the account's choice, or offer ours.
    static func reconcile(with client: WorkoutAPIClient) async {
        do {
            if let remote = try await client.fetchUnits() {
                if remote != localChoice {
                    UserDefaults.standard.set(remote.rawValue, forKey: DisplayUnits.storageKey)
                }
            } else if let offer = localChoice ?? (DisplayUnits.deviceDefault == .imperial ? .imperial : nil) {
                try await client.sendUnits(offer)
            }
        } catch {
            AppLog.sync.info("Units sync skipped: \(String(describing: error), privacy: .public)")
        }
    }

    /// The athlete changed the picker in Settings.
    static func push(_ units: DisplayUnits, with client: WorkoutAPIClient) async {
        do {
            try await client.sendUnits(units)
        } catch {
            AppLog.sync.info("Units push failed: \(String(describing: error), privacy: .public)")
        }
    }
}
