//
//  DataConsentTests.swift
//  OpenHealthSyncTests
//
//  What an athlete shares stays with the account: a phone that hasn't asked
//  takes over the choice made on the one before, and never replaces it.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("What the account shares, on a phone that hasn't asked")
struct DataConsentTests {
    private let defaults: UserDefaults

    init() throws {
        let name = "DataConsentTests-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    private func answering(_ status: Int, _ body: String) async throws -> (LocalHTTPServer, WorkoutAPIClient) {
        let server = try await LocalHTTPServer { _ in .respond(status: status, body: body) }
        return (server, WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))
    }

    private let reported = #"{"domains": ["training", "recovery", "activity", "something new"], "updatedAt": null, "reportedAt": "2026-01-05T08:00:00Z"}"#

    @Test("After a reinstall the account's choice comes back")
    func comesBack() async throws {
        let (server, client) = try await answering(200, reported)
        defer { server.stop() }
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(DataConsent.current(in: defaults) == .required)

        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == [.training, .recovery, .activity])

        // Asked once: from here on the phone's own setting counts.
        DataConsent.set(.required, in: defaults)
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
        #expect(server.requests.count == 1)
    }

    @Test("An account that never chose shares training only, whatever the server fills in")
    func neverChosen() async throws {
        let (server, client) = try await answering(
            200, #"{"domains": ["training", "recovery", "body", "activity", "nutrition"], "updatedAt": null, "reportedAt": null}"#
        )
        defer { server.stop() }
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
        #expect(!DataConsent.isUnasked(in: defaults))
    }

    @Test("Without an answer the choice stays open, to be read later and not reported over")
    func noAnswer() async throws {
        let (server, client) = try await answering(503, "{}")
        defer { server.stop() }
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(await !DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.isUnasked(in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
    }

    @Test("A server that keeps no choice leaves the floor")
    func olderServer() async throws {
        let (server, client) = try await answering(404, "{}")
        defer { server.stop() }
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
    }

    @Test("A choice made on this phone is not replaced")
    func chosenHere() async throws {
        let (server, client) = try await answering(200, reported)
        defer { server.stop() }
        DataConsent.set([.training, .nutrition], in: defaults)
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == [.training, .nutrition])

        // Switched on in Settings, which writes the value alone, before the
        // account's choice could be read.
        DataConsent.forget(in: defaults)
        defaults.set(DataDomains([.training, .body]).rawValue, forKey: DataConsent.appStorageKey)
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == [.training, .body])
        #expect(server.requests.isEmpty)
    }

    @Test("Switched on and off again before the account's choice was read is an answer too")
    func narrowedHere() async throws {
        let (server, client) = try await answering(200, reported)
        defer { server.stop() }
        DataConsent.forget(in: defaults)
        DataConsent.set([.training, .body], in: defaults)
        DataConsent.set(.required, in: defaults)
        #expect(!DataConsent.isUnasked(in: defaults))
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
        #expect(server.requests.isEmpty)
    }

    @Test("An install from before there was a choice keeps sharing what it did")
    func olderInstall() {
        defaults.set(true, forKey: "hasCompletedOnboarding")
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(DataConsent.current(in: defaults) == .all)
        #expect(!DataConsent.isUnasked(in: defaults))
    }
}
