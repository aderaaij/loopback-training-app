//
//  SwitchedOffDuringSyncTests.swift
//  OpenHealthSyncTests
//
//  A history upload goes in parts and can take minutes. A kind of data that
//  is switched off meanwhile stops at the part under way.
//

import Foundation
import Synchronization
import Testing
@testable import OpenHealthSync

@Suite("Switched off while it is being sent")
struct SwitchedOffDuringSyncTests {
    /// What the athlete shares, for the syncer and the server of a test.
    private final class Choice: Sendable {
        private let domains = Mutex(DataDomains.all)
        var now: DataDomains { domains.withLock { $0 } }
        func switchOff(_ domain: DataDomains) { domains.withLock { _ = $0.remove(domain) } }
    }

    /// Answers every upload, and has the athlete switch `domain` off as the
    /// first one comes in.
    private func syncer(
        switchingOff domain: DataDomains, _ answer: String
    ) async throws -> (LocalHTTPServer, HealthMetricsSyncer) {
        let choice = Choice()
        let server = try await LocalHTTPServer { _ in
            choice.switchOff(domain)
            return .respond(status: 200, body: answer)
        }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        return (server, HealthMetricsSyncer(apiClient: client, shared: { choice.now }))
    }

    /// Made-up days, more than go in one request.
    private let days = (0..<500).map { index in
        DailyNutrition(
            date: "2026-01-01", energyKcal: Double(2000 + index), carbsG: nil, proteinG: nil, fatG: nil,
            saturatedFatG: nil, fiberG: nil, sugarG: nil, sodiumMg: nil, potassiumMg: nil, cholesterolMg: nil,
            waterMl: nil, caffeineMg: nil, micros: nil, entryCount: nil, sources: nil, partial: false
        )
    }

    private let samples = (0..<2500).map { index in
        let start = Date(timeIntervalSince1970: 1_790_000_000 + Double(index) * 60)
        return SleepSamplePayload(start: start, end: start.addingTimeInterval(60), stage: "core", source: "test")
    }

    @Test("Nutrition")
    func nutrition() async throws {
        let (server, syncer) = try await syncer(switchingOff: .nutrition, #"{"upserted": 400}"#)
        defer { server.stop() }
        await #expect(throws: CancellationError.self) { try await syncer.uploadNutrition(days) }
        #expect(server.requests.count == 1)
    }

    @Test("Sleep")
    func sleep() async throws {
        let (server, syncer) = try await syncer(switchingOff: .recovery, #"{"stored": 2000, "days_updated": []}"#)
        defer { server.stop() }
        await #expect(throws: CancellationError.self) { try await syncer.uploadSleepSamples(samples) }
        #expect(server.requests.count == 1)
    }

    @Test("Another kind of data goes on")
    func theOthers() async throws {
        let (server, syncer) = try await syncer(switchingOff: .body, #"{"upserted": 400}"#)
        defer { server.stop() }
        try await syncer.uploadNutrition(days)
        #expect(server.requests.count == 2)
    }
}
