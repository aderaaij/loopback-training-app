//
//  AlertRebuildTests.swift
//  OpenHealthSyncTests
//
//  A changed alert setting stays to be done until the runs on the watch were
//  rebuilt for it (Models/AlertRebuild.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Runs still to be rebuilt for the alert settings", .serialized)
struct AlertRebuildTests {
    @Test("A change stays until it is done, and one made meanwhile stays after that")
    func settled() throws {
        let name = "AlertRebuildTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(AlertRebuild.owed(in: defaults) == nil)
        AlertRebuild.owe(in: defaults)
        let first = try #require(AlertRebuild.owed(in: defaults))
        AlertRebuild.owe(in: defaults)
        AlertRebuild.settle(first, in: defaults)
        let second = try #require(AlertRebuild.owed(in: defaults))
        #expect(second != first)
        AlertRebuild.settle(second, in: defaults)
        #expect(AlertRebuild.owed(in: defaults) == nil)
    }

    /// The simulator has no watch schedule either, so nothing can be done.
    @MainActor
    @Test("A change that couldn't reach the watch is kept, and goes with the account")
    func kept() async throws {
        defer { AlertRebuild.forget() }
        let server = try await LocalHTTPServer { _ in .hangUp }
        defer { server.stop() }
        let manager = WorkoutScheduleManager(apiClient: WorkoutAPIClient(baseURL: server.url, apiKey: "made-up"))
        AlertRebuild.owe()
        await manager.reapplyAlertSettings()
        #expect(AlertRebuild.owed() != nil)
        await manager.forgetAccount()
        #expect(AlertRebuild.owed() == nil)
    }
}
