//
//  PhoneRaces.swift
//  OpenHealthSync
//
//  The races a plan names, read from its goals the way a server reads them
//  (`backend/app/plan_races.py`), for the plan the phone answers with. The
//  app takes a plan's races from the plan read alone (`TrainingPlan.races`):
//  the Race Countdown widget, the race goal line, the race day's pacer and
//  time away go by them. Without them a plan that was written for a race
//  shows none.
//
//  Only the shape a plan file is asked for is read: a goal of the `goals`
//  list whose type is "race", or that carries a `race_date`. The places an
//  older plan on a server kept its race are never written into a plan file.
//  What a race aims for is read as leniently as there, since an assistant
//  writes "15 km" or "sub 1:55:00" as readily as what the format names.
//

import Foundation

nonisolated enum PhoneRaces {
    /// Every race the plan's goals name, soonest first, each day once.
    ///
    /// The race the plan builds to is the one marked "A". With none marked
    /// it is the last one: a plan builds to its last race, and the ones
    /// before it are on the way.
    static func races(in metadata: JSONValue?) -> [PlanRace] {
        guard case .object(let fields)? = metadata, case .array(let goals)? = fields["goals"] else { return [] }

        struct Found {
            var name: String?
            /// "A" or "B" as written, nil when neither.
            var mark: String?
            var distance: Double?
            var time: Double?
            var pace: Double?
        }
        var byDay: [String: Found] = [:]
        for case .object(let goal) in goals {
            let isRace = text(goal["type"])?.lowercased() == "race"
            guard let day = day(in: goal, isRace ? ["race_date", "raceDate", "date"] : ["race_date", "raceDate"]) else { continue }
            let found = Found(
                name: ["name", "race"].lazy.compactMap { text(goal[$0]) }.first,
                mark: text(goal["priority"]).map { $0.uppercased() }.flatMap { ["A", "B"].contains($0) ? $0 : nil },
                distance: distance(goal["distance"]) ?? distance(goal["distance_km"], bareIsKilometers: true),
                time: finishTime(goal["target_time"]),
                pace: pace(goal["target_pace"])
            )
            // Two races on one day are one race: the first of each thing
            // written stays, and an A where either has one.
            guard let known = byDay[day] else {
                byDay[day] = found
                continue
            }
            byDay[day] = Found(
                name: known.name ?? found.name,
                mark: [known.mark, found.mark].contains("A") ? "A" : known.mark ?? found.mark,
                distance: known.distance ?? found.distance,
                time: known.time ?? found.time,
                pace: known.pace ?? found.pace
            )
        }

        // Written year first, so in order of time.
        let days = byDay.keys.sorted()
        let marked = Set(days.filter { byDay[$0]?.mark == "A" })
        let main = marked.isEmpty ? Set(days.suffix(1)) : marked
        return days.compactMap { day in
            guard let found = byDay[day] else { return nil }
            var pace = found.pace
            if pace == nil, let time = found.time, let distance = found.distance {
                pace = (time / (distance / 1000) * 10).rounded() / 10
            }
            return PlanRace(
                isoDate: day, name: found.name, isMain: main.contains(day),
                distance: found.distance, targetTime: found.time, targetPace: pace
            )
        }
    }

    /// A plan read's `races`, as a server writes them.
    static func wire(_ races: [PlanRace]) -> [[String: Any]] {
        func or(_ value: Any?) -> Any { value ?? NSNull() }
        return races.map { race in
            let row: [String: Any] = [
                "name": or(race.name),
                "date": String(format: "%04d-%02d-%02d", race.year, race.month, race.day),
                "priority": race.isMain ? "A" : "B",
                "distance": or(race.distance),
                "target_time": or(race.targetTime),
                "target_pace": or(race.targetPace),
            ]
            return row
        }
    }

    // MARK: - Reading a goal

    private static func text(_ value: JSONValue?) -> String? {
        guard case .string(let text)? = value else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The first of the keys that holds a day, written as `yyyy-MM-dd`: a
    /// timestamp keeps its day.
    private static func day(in goal: [String: JSONValue], _ keys: [String]) -> String? {
        keys.lazy.compactMap { key in
            text(goal[key]).flatMap { PlanRace(isoDate: $0) }.map { String(format: "%04d-%02d-%02d", $0.year, $0.month, $0.day) }
        }.first
    }

    private static let metersPerMile = 1609.344
    private static let namedDistances: [String: Double] = [
        "5k": 5_000, "10k": 10_000, "half": 21_097.5, "half marathon": 21_097.5, "half-marathon": 21_097.5,
        "half_marathon": 21_097.5, "halfmarathon": 21_097.5, "marathon": 42_195,
    ]

    /// Meters, from a race's name ("half_marathon") or a number with a
    /// unit. A bare number under 1000 is kilometers, from there on meters.
    static func distance(_ value: JSONValue?, bareIsKilometers: Bool = false) -> Double? {
        func within(_ meters: Double) -> Double? { meters > 0 && meters <= 400_000 ? meters : nil }
        switch value {
        case .integer(let number)?:
            return within(bareIsKilometers || number < 1000 ? Double(number) * 1000 : Double(number))
        case .number(let number)?:
            return within(bareIsKilometers || number < 1000 ? number * 1000 : number)
        case .string(let written)?:
            let text = written.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let named = namedDistances[text] { return named }
            let pattern = #/^(\d+(?:[.,]\d+)?)\s*(k|km|kms|kilometres?|kilometers?|mi|miles?|m|metres?|meters?)?$/#
            guard let match = text.wholeMatch(of: pattern),
                  let number = Double(match.1.replacingOccurrences(of: ",", with: ".")) else { return nil }
            let unit = match.2.map(String.init) ?? ""
            if unit.hasPrefix("mi") { return within(number * metersPerMile) }
            if ["m", "metre", "metres", "meter", "meters"].contains(unit) { return within(number) }
            if !unit.isEmpty { return within(number * 1000) }
            return within(number < 1000 ? number * 1000 : number)
        default:
            return nil
        }
    }

    /// Seconds, from "H:MM:SS", or "M:SS" for minutes and seconds, with a
    /// leading "sub" or "<" dropped.
    static func finishTime(_ value: JSONValue?) -> Double? {
        guard case .string(let written)? = value else { return nil }
        var text = written.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["sub", "<"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count).drop { $0 == " " || $0 == "-" })
        }
        guard let match = text.wholeMatch(of: #/^(\d{1,2}):(\d{2})(?::(\d{2}))?$/#),
              let first = Int(match.1), let second = Int(match.2), second < 60 else { return nil }
        let seconds: Int
        if let last = match.3 {
            guard let third = Int(last), third < 60 else { return nil }
            seconds = first * 3600 + second * 60 + third
        } else {
            seconds = first * 60 + second
        }
        return seconds > 0 ? Double(seconds) : nil
    }

    /// Seconds per kilometer, from "M:SS" per kilometer, or per mile when
    /// it says so.
    static func pace(_ value: JSONValue?) -> Double? {
        guard case .string(let written)? = value else { return nil }
        let text = written.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pattern = #/^(\d{1,2}):(\d{2})\s*(?:(?:/|per\s*)(km|kilometres?|kilometers?|mi|miles?))?$/#
        guard let match = text.wholeMatch(of: pattern),
              let minutes = Int(match.1), let seconds = Int(match.2), seconds < 60 else { return nil }
        let perUnit = Double(minutes * 60 + seconds)
        guard perUnit > 0 else { return nil }
        if let unit = match.3, unit.hasPrefix("mi") {
            return (perUnit / (metersPerMile / 1000) * 10).rounded() / 10
        }
        return perUnit
    }
}
