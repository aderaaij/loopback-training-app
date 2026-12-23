//
//  DataCoverageTests.swift
//  OpenHealthSyncTests
//
//  What data has been arriving (Models/DataCoverageModels.swift): reading the
//  server's answer, which kinds are listed, and how a day is written. The
//  answer is made up, in the shape the server gives.
//

import Foundation
import Testing
@testable import OpenHealthSync

private func answer() throws -> DataCoverage {
    let json = #"""
    {"today":"2026-05-14","windowDays":30,"kinds":[
      {"kind":"workouts","firstDay":"2025-06-02","lastDay":"2026-05-14","recentDays":17},
      {"kind":"sleep","firstDay":"2025-06-01","lastDay":"2026-04-25","recentDays":11},
      {"kind":"steps","firstDay":"2025-06-01","lastDay":"2026-05-13","recentDays":29},
      {"kind":"bodyFat","firstDay":null,"lastDay":null,"recentDays":0},
      {"kind":"nutrition","firstDay":"2025-11-03","lastDay":"2025-12-28","recentDays":0},
      {"kind":"somethingNew","firstDay":"2026-05-01","lastDay":"2026-05-14","recentDays":14}]}
    """#
    return try WorkoutAPIClient.decoder.decode(DataCoverage.self, from: Data(json.utf8))
}

@Suite("Data received")
struct DataCoverageTests {
    @Test func everySharedKindThatArrivedIsListedInTheServersOrder() throws {
        let received = try answer().received(sharing: .all)
        #expect(received.map(\.kind) == [.workouts, .sleep, .steps, .nutrition])
        #expect(received.map(\.recentDays) == [17, 11, 29, 0])
        #expect(received[1].lastDay == "2026-04-25")
        #expect(try answer().neverReceived(sharing: .all) == [.bodyFat])
    }

    @Test func whatIsNotSharedIsNotListed() throws {
        let coverage = try answer()
        #expect(coverage.received(sharing: .required).map(\.kind) == [.workouts])
        #expect(coverage.neverReceived(sharing: .required).isEmpty)
        #expect(coverage.received(sharing: [.training, .activity]).map(\.kind) == [.workouts, .steps])
    }

    @Test func aDayIsWrittenWithItsYearOnlyWhenItIsAnother() throws {
        let coverage = try answer()
        let dutch = Locale(identifier: "nl_NL")
        #expect(coverage.dayText("2026-05-13", locale: dutch) == "13 mei")
        #expect(coverage.dayText("2025-12-28", locale: dutch) == "28 dec 2025")
        #expect(coverage.dayText("2026-05-14", locale: dutch) != coverage.dateText("2026-05-14", locale: dutch))
        #expect(coverage.dateText("2026-05-14", locale: dutch) == "14 mei")
    }

    /// The names are the server's, and every one of them has a switch.
    @Test func theKindsAreTheServers() {
        #expect(DataKind.allCases.map(\.rawValue) == [
            "workouts", "sleep", "restingHeartRate", "hrv", "respiratoryRate", "bloodOxygen", "wristTemperature",
            "steps", "activeEnergy", "restingEnergy", "weight", "bodyFat", "leanMass", "vo2Max", "nutrition",
        ])
        #expect(DataKind.allCases.allSatisfy { DataDomains.ordered.contains($0.domain) })
    }
}
