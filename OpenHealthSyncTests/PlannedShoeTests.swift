//
//  PlannedShoeTests.swift
//  OpenHealthSyncTests
//
//  The pair planned on a session still to be run: reading the server's
//  answer, and the line that says what the run will get.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("A pair of shoes planned on a session")
struct PlannedShoeTests {
    private static let sessionId = "0B1D6A52-3F1E-4C0A-9A53-5B1F1E0C7A11"
    private static let pairId = "5E0C8A0E-7B1C-4E55-8F0E-2A6B1D3C4E21"

    private func decode(_ json: String) throws -> PlannedShoe {
        try JSONDecoder().decode(PlannedShoe.self, from: Data(json.utf8))
    }

    private func shoe(_ name: String, isDefault: Bool = false, retired: Bool = false) throws -> Shoe {
        let json = """
        {"id": "\(UUID().uuidString)", "name": "\(name)", "startDistance": 0,
         "targetDistance": null, "isDefault": \(isDefault),
         "retiredAt": \(retired ? "\"2026-01-01T00:00:00.000000Z\"" : "null"),
         "distance": 120000, "workoutCount": 12}
        """
        return try JSONDecoder().decode(Shoe.self, from: Data(json.utf8))
    }

    @Test func readsThePlannedPair() throws {
        let planned = try decode(#"{"sessionId": "\#(Self.sessionId)", "plannedShoeId": "\#(Self.pairId)"}"#)
        #expect(planned.shoeId == UUID(uuidString: Self.pairId))
    }

    @Test func readsNoPair() throws {
        let planned = try decode(#"{"sessionId": "\#(Self.sessionId)", "plannedShoeId": null}"#)
        #expect(planned.shoeId == nil)
    }

    @Test func aPlannedPairGoesOnTheRun() throws {
        let pair = try shoe("Daily trainer")
        let line = PlannedShoeChoice.outcome(planned: pair, shoes: [pair])
        #expect(line == String(localized: "This pair goes on the run when it syncs."))
    }

    @Test func withoutAPlanTheDefaultPairIsNamed() throws {
        let shoes = [try shoe("Daily trainer", isDefault: true), try shoe("Race pair")]
        let line = PlannedShoeChoice.outcome(planned: nil, shoes: shoes)
        #expect(line.contains("Daily trainer"))
        #expect(!line.contains("Race pair"))
    }

    @Test func aRetiredDefaultIsNotPromised() throws {
        let shoes = [try shoe("Old pair", isDefault: true, retired: true), try shoe("Race pair")]
        let line = PlannedShoeChoice.outcome(planned: nil, shoes: shoes)
        #expect(!line.contains("Old pair"))
        #expect(line == String(localized: "No pair planned. Pick the one you mean to wear."))
    }
}
