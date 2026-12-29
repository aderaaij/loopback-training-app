//
//  PhoneRacesTests.swift
//  OpenHealthSyncTests
//
//  The races of a plan kept on the phone, read from its goals as a server
//  reads them (WithoutServer/PhoneRaces.swift; the server's own tests are in
//  backend/tests/test_plan_races.py). Every race and figure is made up.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The races of a plan on the phone")
struct PhoneRacesTests {
    private func races(_ goals: String) throws -> [PlanRace] {
        let metadata = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"goals":\#(goals)}"#.utf8))
        return PhoneRaces.races(in: metadata)
    }

    private func race(
        _ day: String, _ name: String?, main: Bool, distance: Double? = nil, time: Double? = nil, pace: Double? = nil
    ) throws -> PlanRace {
        try #require(PlanRace(isoDate: day, name: name, isMain: main, distance: distance, targetTime: time, targetPace: pace))
    }

    private func value(_ json: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    @Test("a race goal as a plan file is asked for, with the pace worked out from its time and length")
    func asAsked() throws {
        let found = try races(#"""
        [{"type":"race","name":"Harbour Half","race_date":"2027-02-07","distance":"half_marathon","target_time":"1:55:00","priority":"A"},
         {"type":"weekly_volume","target":40,"unit":"km","by_week":5}]
        """#)
        #expect(found == [try race("2027-02-07", "Harbour Half", main: true, distance: 21_097.5, time: 6_900, pace: 327.1)])
    }

    @Test("a race on the way comes first and is no main race")
    func tuneUp() throws {
        let found = try races(#"""
        [{"type":"race","name":"Harbour Half","race_date":"2027-02-07","priority":"A"},
         {"type":"race","name":"Bay 10K","race_date":"2027-01-17","priority":"b"}]
        """#)
        #expect(found.map(\.name) == ["Bay 10K", "Harbour Half"])
        #expect(found.map(\.isMain) == [false, true])
    }

    @Test("with none marked the plan builds to its last race, and a marked one wins over a later one")
    func whichIsMain() throws {
        let unmarked = try races(#"""
        [{"type":"race","name":"Spring Marathon","race_date":"2027-04-11"},{"type":"race","name":"Valley Half","race_date":"2027-02-07"}]
        """#)
        #expect(unmarked.map(\.name) == ["Valley Half", "Spring Marathon"])
        #expect(unmarked.map(\.isMain) == [false, true])

        let marked = try races(#"""
        [{"type":"race","name":"Harbour Half","race_date":"2027-02-07","priority":" a "},{"type":"race","name":"Hill Run","race_date":"2027-03-01"}]
        """#)
        #expect(marked.map(\.isMain) == [true, false])
    }

    @Test("a goal counts as a race by its type or by its race date, and a timestamp keeps its day")
    func whatIsARace() throws {
        let found = try races(#"""
        [{"type":" Race ","name":"By Its Type","date":"2027-03-07T09:00:00Z"},
         {"type":"event","race":"By Its Date","raceDate":"2027-02-07"},
         {"type":"event","name":"No race","date":"2027-01-10"},
         {"type":"race","name":"No day"},
         {"type":"race","name":"Not a day","race_date":"2027-02-30"},
         "half marathon in spring", 7]
        """#)
        #expect(found.map(\.name) == ["By Its Date", "By Its Type"])
        #expect(found.map { [$0.year, $0.month, $0.day] } == [[2027, 2, 7], [2027, 3, 7]])
    }

    @Test("two races on one day are one, with the first name and aim of each kind and an A where either has one")
    func oneDayOnce() throws {
        let found = try races(#"""
        [{"type":"race","race_date":"2027-02-07","priority":"B","distance":"10k"},
         {"type":"race","name":"Harbour 10K","race_date":"2027-02-07","priority":"A","distance":"5k","target_time":"50:00"}]
        """#)
        #expect(found == [try race("2027-02-07", "Harbour 10K", main: true, distance: 10_000, time: 3_000, pace: 300)])
    }

    @Test("a plan without a list of goals names no race")
    func noGoals() throws {
        #expect(PhoneRaces.races(in: nil).isEmpty)
        #expect(PhoneRaces.races(in: try value(#"{"phases":[]}"#)).isEmpty)
        #expect(PhoneRaces.races(in: try value(#"{"goals":{"race_date":"2027-02-07"}}"#)).isEmpty)
        #expect(PhoneRaces.races(in: try value(#"[1,2]"#)).isEmpty)
    }

    @Test("a length by its name or as a number with a unit", arguments: [
        (#""5k""#, 5_000.0), (#""Half Marathon""#, 21_097.5), (#""marathon""#, 42_195), (#""15k""#, 15_000),
        (#""15 km""#, 15_000), (#""21,1 km""#, 21_100), (#""10 mi""#, 16_093.44), (#""10 miles""#, 16_093.44),
        (#""800 m""#, 800), (#"15"#, 15_000), (#"21.1"#, 21_100), (#"5000"#, 5_000), (#""5000""#, 5_000),
    ])
    func lengths(json: String, meters: Double) throws {
        let read = try #require(PhoneRaces.distance(try value(json)))
        #expect(abs(read - meters) < 0.001)
    }

    @Test("what is no length is left out, not guessed", arguments: [#""a long way""#, #""-5 km""#, #"0"#, #"true"#, #"500000"#, #"null"#])
    func noLength(json: String) throws {
        #expect(PhoneRaces.distance(try value(json)) == nil)
    }

    @Test("a number of kilometres stays kilometres however large")
    func kilometres() throws {
        #expect(PhoneRaces.distance(.integer(42), bareIsKilometers: true) == 42_000)
        #expect(PhoneRaces.distance(.number(21.1), bareIsKilometers: true) == 21_100)
        let found = try races(#"[{"type":"race","race_date":"2027-02-07","distance_km":21.1}]"#)
        #expect(found.first?.distance == 21_100)
    }

    @Test("a finish time with hours or without", arguments: [
        ("1:55:00", 6_900.0), ("24:30", 1_470), ("sub-3:50:00", 13_800), ("Sub 1:55:00", 6_900), ("< 0:55:00", 3_300), (" 3:05:09 ", 11_109),
    ])
    func finishTimes(text: String, seconds: Double) {
        #expect(PhoneRaces.finishTime(.string(text)) == seconds)
    }

    @Test("what is no finish time is left out", arguments: ["1:75:00", "1:55:61", "24:61", "0:00", "fast", "1h55", ""])
    func noFinishTime(text: String) {
        #expect(PhoneRaces.finishTime(.string(text)) == nil)
        #expect(PhoneRaces.finishTime(.integer(6_900)) == nil)
    }

    @Test("a pace per kilometre, or per mile when it says so", arguments: [
        ("5:27", 327.0), ("5:27/km", 327), ("5:27 per km", 327), ("8:45/mi", 326.2), ("8:45 per mile", 326.2),
    ])
    func paces(text: String, perKm: Double) throws {
        let read = try #require(PhoneRaces.pace(.string(text)))
        #expect(abs(read - perKm) < 0.001)
    }

    @Test("the pace that was written stands, also beside a time and a length")
    func writtenPace() throws {
        let found = try races(#"""
        [{"type":"race","race_date":"2027-02-07","distance":"10k","target_time":"50:00","target_pace":"4:58/km"}]
        """#)
        #expect(found.first?.targetPace == 298)
        #expect(PhoneRaces.pace(.string("5:75")) == nil)
        #expect(PhoneRaces.pace(.string("0:00")) == nil)
    }

    @Test("a plan read's races are written as a server writes them, and read back the same")
    func wire() throws {
        let races = try races(#"""
        [{"type":"race","name":"Harbour Half","race_date":"2027-02-07","distance":"half_marathon","target_time":"1:55:00","priority":"A"},
         {"type":"race","race_date":"2027-01-17"}]
        """#)
        let wire = PhoneRaces.wire(races)
        #expect(wire.first?["date"] as? String == "2027-01-17")
        #expect(wire.first?["priority"] as? String == "B")
        #expect(wire.first?["name"] is NSNull)
        let data = try JSONSerialization.data(withJSONObject: wire)
        #expect(try JSONDecoder().decode(PlanRaces.self, from: data).list == races)
    }
}
