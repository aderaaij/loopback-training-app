//
//  RaceGoalLineTests.swift
//  OpenHealthSyncTests
//
//  The line under a race among a plan's goals (Models/RaceGoalLine.swift):
//  which of the plan's races a goal is, and what the line says of it.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("A race among a plan's goals")
struct RaceGoalLineTests {
    private static func calendar(_ zone: String = "Europe/Lisbon") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func plan(goals: String, races: String) throws -> TrainingPlan {
        let json = """
        {"id":"7d8e4c1a-0b2f-4e5d-9a6c-3f1e2d4b5a69","name":"Road to the half","activity_type":"running",
         "status":"active","start_date":"2026-11-02","metadata":{"goals":[\(goals)]},"races":[\(races)]}
        """
        return try WorkoutAPIClient.decoder.decode(TrainingPlan.self, from: Data(json.utf8))
    }

    /// The day of the race found for each goal of the plan.
    private func days(_ plan: TrainingPlan) -> [Int?] {
        (plan.metadata?.goals ?? []).map { plan.race(for: $0)?.day }
    }

    private func line(
        _ title: String = "Harbour Half", time: Double? = 6900,
        zone: String = "Europe/Lisbon", locale: String = "en_GB"
    ) throws -> RaceGoalLine {
        let race = try #require(PlanRace(isoDate: "2027-02-07", name: "Harbour Half", targetTime: time))
        return RaceGoalLine(race, title: title, calendar: Self.calendar(zone), locale: Locale(identifier: locale))
    }

    // MARK: - Which race

    private let half = #"{"name":"Harbour Half","date":"2027-02-07","priority":"A","target_time":6900}"#
    private let tuneUp = #"{"name":"Riverside 10K","date":"2027-01-10","priority":"B"}"#

    @Test func eachGoalFindsItsOwnRaceByName() throws {
        let read = try plan(
            goals: #"""
            {"type":"race","name":"Harbour Half","priority":"A"},
            {"type":"weekly_volume","target":31,"unit":"km"},
            {"type":"Race","detail":"A hard effort on the way","race":" Riverside 10K ","priority":"B"}
            """#,
            races: "\(tuneUp),\(half)"
        )
        #expect(days(read) == [7, nil, 10])
    }

    @Test func aGoalOfAnotherKindIsNoRace() throws {
        #expect(days(try plan(goals: #"{"type":"habit","name":"Harbour Half"}"#, races: half)) == [nil])
    }

    /// The server lists no race without a day, so another race's must not
    /// stand in for it.
    @Test func aRaceWithoutADayHasNone() throws {
        #expect(days(try plan(goals: #"{"type":"race","name":"Spring Marathon"}"#, races: "")) == [nil])
        #expect(days(try plan(goals: #"{"type":"race","name":"Spring Marathon"}"#, races: half)) == [nil])
        #expect(days(try plan(goals: #"{"type":"race","detail":"A marathon one day"}"#, races: half)) == [nil])
    }

    @Test func aNameThatIsThereTwiceIsNotGuessedAt() throws {
        let goal = #"{"type":"race","name":"Riverside 10K"}"#
        let later = #"{"name":"Riverside 10K","date":"2027-01-24","priority":"B"}"#
        #expect(days(try plan(goals: "\(goal),\(goal)", races: "\(tuneUp),\(later)")) == [nil, nil])
        #expect(days(try plan(goals: goal, races: "\(tuneUp),\(later)")) == [nil])
    }

    @Test func withoutANameOnlyTheOneRaceIsCertain() throws {
        let goal = #"{"type":"race","detail":"Under two hours"}"#
        let unnamed = #"{"name":null,"date":"2027-02-07","priority":"A"}"#
        #expect(days(try plan(goals: goal, races: unnamed)) == [7])
        #expect(days(try plan(goals: goal, races: "\(tuneUp),\(unnamed)")) == [nil])
        #expect(days(try plan(goals: "\(goal),\(goal)", races: unnamed)) == [nil, nil])
    }

    /// The plans are kept on the phone for offline, as the app encodes them.
    @Test func theCopyKeptOnThePhoneStillFindsIt() throws {
        let read = try plan(goals: #"{"type":"race","detail":"Under 1:55","name":"Harbour Half"}"#, races: half)
        let kept = try JSONDecoder().decode(TrainingPlan.self, from: JSONEncoder().encode(read))
        #expect(days(kept) == [7])
        #expect(kept.metadata?.goals?.first?.description == "Under 1:55")
    }

    // MARK: - What the line says

    @Test func saysTheDayAndTheGoalTime() throws {
        let line = try line()
        #expect(line.text == "7 Feb 2027 · Goal time: 1:55:00")
        #expect(line.spoken == "Harbour Half, 7 February 2027, Goal time: 1 hour, 55 minutes")
    }

    @Test func withoutAGoalTimeSaysTheDayAlone() throws {
        let line = try line(time: nil)
        #expect(line.text == "7 Feb 2027")
        #expect(line.spoken == "Harbour Half, 7 February 2027")
    }

    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago", "America/New_York"])
    func theDayIsTheSameInEveryTimeZone(zone: String) throws {
        #expect(try line(zone: zone).text?.hasPrefix("7 Feb 2027") == true)
    }

    @Test func theDayFollowsTheRegion() throws {
        #expect(try line(time: nil, locale: "en_US").text == "Feb 7, 2027")
        #expect(try line(time: nil, locale: "nl_NL").text == "7 feb 2027")
    }

    @Test(arguments: [
        "Harbour Half on 7 February", "Harbour Half (7 Feb 2027)", "Harbour Half 2027-02-07",
    ])
    func aDayInTheNameIsNotRepeated(title: String) throws {
        #expect(try line(title).text == "Goal time: 1:55:00")
    }

    @Test(arguments: ["Harbour Half in 1:55:00", "Sub-1:55 at the Harbour Half"])
    func aTimeInTheNameIsNotRepeated(title: String) throws {
        let line = try line(title)
        #expect(line.text == "7 Feb 2027")
        #expect(line.spoken == "\(title), 7 February 2027")
    }

    @Test func nothingIsLeftToAddToANameWithBoth() throws {
        let line = try line("Harbour Half, 7 February, 1:55")
        #expect(line.text == nil)
        #expect(line.spoken == "Harbour Half, 7 February, 1:55")
    }

    /// Something that only looks like the day or the time.
    @Test(arguments: ["After 17 February", "Faster than 7 Feb 2026", "Beat 11:55:00", "At 1:55/km", "Under 1:55:30"])
    func anotherDayOrTimeIsNoRepetition(title: String) throws {
        #expect(try line(title).text == "7 Feb 2027 · Goal time: 1:55:00")
    }
}
