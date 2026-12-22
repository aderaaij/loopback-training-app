//
//  PlanReturnTests.swift
//  OpenHealthSyncTests
//
//  Going on with a plan after an illness or injury (Models/PlanReturn.swift):
//  the server's choices as the app reads them, and the message each gives the
//  athlete for their coach.
//

import Foundation
import Testing
@testable import OpenHealthSync

private func options(_ json: String) throws -> PlanReturnOptions {
    try WorkoutAPIClient.decoder.decode(PlanReturnOptions.self, from: Data(json.utf8))
}

private let moving = #"""
{"planId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","planName":"Spring Base","suggested":"continue","race":null,"options":[
{"choice":"continue","fromWeek":5,"resumesOn":"2027-01-18","easyWeeks":2,"weeksMoved":4,"endDate":"2027-03-14"},
{"choice":"step_back","fromWeek":4,"resumesOn":"2027-01-18","easyWeeks":2,"weeksMoved":5,"endDate":"2027-03-21"},
{"choice":"sideways","fromWeek":1,"resumesOn":null,"easyWeeks":0,"weeksMoved":0,"endDate":null},
{"choice":"keep","fromWeek":null,"resumesOn":null,"easyWeeks":0,"weeksMoved":0,"endDate":"2027-02-14"}]}
"""#

private let english = Locale(identifier: "en_GB")

@Suite("Going on with the plan")
struct PlanReturnTests {
    @Test("the choices are read, and one a newer server adds is left out")
    func choices() throws {
        let read = try options(moving)
        #expect(read.choices.map(\.choice) == [.continueWhereLeft, .stepBack, .keepDates])
        #expect(read.initial?.choice == .continueWhereLeft)
        #expect(read.initial?.resumeDay == SetbackDay(text: "2027-01-18"))
    }

    @Test("nothing to choose")
    func nothing() throws {
        let read = try options(#"{"planId":null,"planName":null,"suggested":null,"race":null,"options":[]}"#)
        #expect(read.choices.isEmpty)
        #expect(read.initial == nil)
    }

    @Test("a plan that moved: the message names the week and the day it starts again")
    func movedSentence() throws {
        let read = try options(moving)
        let sentence = PlanReturnAsk.sentence(for: read.choices[1], race: nil, locale: english)
        #expect(sentence.contains("4"))
        #expect(sentence.contains("18 January"))
    }

    @Test("with a race ahead the message names the race day, and keeping the dates names neither")
    func raceSentence() throws {
        let read = try options(#"""
        {"planName":"Half","suggested":"continue","race":{"name":"Harbour Half","date":"2027-02-07"},"options":[
        {"choice":"continue","fromWeek":5,"resumesOn":null,"easyWeeks":0,"weeksMoved":0,"endDate":"2027-02-07"},
        {"choice":"keep","fromWeek":null,"resumesOn":null,"easyWeeks":0,"weeksMoved":0,"endDate":"2027-02-07"}]}
        """#)
        let goOn = PlanReturnAsk.sentence(for: read.choices[0], race: read.race, locale: english)
        #expect(goOn.contains("7 February"))
        let keep = PlanReturnAsk.sentence(for: read.choices[1], race: read.race, locale: english)
        #expect(!keep.contains("February"))
    }

    @Test("a setback says whether the choice was made", arguments: [
        (#","planReturn":{"choice":"keep"}"#, true), (#","planReturn":null"#, false), ("", false),
    ])
    func chosen(field: String, expected: Bool) throws {
        let json = #"{"id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1","kind":"illness","severity":"moderate","startDate":"2027-01-01","endDate":"2027-01-08","checkins":[]\#(field)}"#
        let setback = try WorkoutAPIClient.decoder.decode(Setback.self, from: Data(json.utf8))
        #expect(setback.planReturnChosen == expected)
    }
}
