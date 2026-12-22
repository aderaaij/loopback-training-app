//
//  SyncPositionsTests.swift
//  OpenHealthSyncTests
//
//  When the app starts its uploads over: for another server or account, and
//  not for signing back in.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Sync positions")
struct SyncPositionsTests {
    private func startsOver(_ url: String, _ username: String?, after previousURL: String?, _ previousUsername: String?) -> Bool {
        SyncPositions.belongElsewhere(
            previousURL: previousURL, previousUsername: previousUsername, url: url, username: username
        )
    }

    @Test func signingBackInGoesOnWhereItWas() {
        #expect(!startsOver("https://run.example.com", "sam", after: "https://run.example.com", "sam"))
        #expect(!startsOver("https://run.example.com/", "Sam", after: "https://RUN.example.com", "sam"))
    }

    @Test func anotherServerOrAccountStartsOver() {
        #expect(startsOver("https://new.example.com", "sam", after: "https://run.example.com", "sam"))
        #expect(startsOver("https://run.example.com", "alex", after: "https://run.example.com", "sam"))
        #expect(startsOver("https://run.example.com", "sam", after: nil, nil))
    }

    @Test func aPastedTokenWithoutANameGoesByTheAddress() {
        #expect(!startsOver("https://run.example.com", nil, after: "https://run.example.com", "sam"))
        #expect(startsOver("https://new.example.com", nil, after: "https://run.example.com", "sam"))
    }

    @Test func forgettingLeavesTheSettingsAlone() throws {
        let suite = "SyncPositionsTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["a"], forKey: "sentWorkoutUUIDs")
        defaults.set(true, forKey: "healthHistoryBackfillDone")
        defaults.set(3, forKey: DataConsent.appStorageKey)

        SyncPositions.forget(in: defaults)

        #expect(defaults.object(forKey: "sentWorkoutUUIDs") == nil)
        #expect(!defaults.bool(forKey: "healthHistoryBackfillDone"))
        #expect(defaults.integer(forKey: DataConsent.appStorageKey) == 3)
    }
}
