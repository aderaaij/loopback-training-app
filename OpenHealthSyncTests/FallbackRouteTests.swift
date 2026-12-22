//
//  FallbackRouteTests.swift
//  OpenHealthSyncTests
//
//  What happens to a request when one of the server's two addresses doesn't
//  work. One suite, one test at a time: which address worked last is shared
//  by every client.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The fallback address", .serialized)
struct FallbackRouteTests {
    private func client(_ first: LocalHTTPServer, _ second: LocalHTTPServer) -> WorkoutAPIClient {
        WorkoutAPIClient(baseURL: first.url, alternativeURL: second.url, apiKey: "made-up")
    }

    @Test("A write whose answer got lost is not sent again on the other address")
    func lostAnswer() async throws {
        // Carries out the write, and the connection drops before the answer.
        let first = try await LocalHTTPServer { $0.method == "POST" ? .hangUp : .respond(status: 200, body: "{}") }
        let second = try await LocalHTTPServer { _ in .respond(status: 201, body: "{}") }
        defer { first.stop(); second.stop() }

        await #expect(throws: URLError.self) {
            try await client(first, second).choosePlanReturn(setbackId: UUID(), choice: .keepDates)
        }
        #expect(first.requests.filter { $0.method == "POST" }.count == 1)
        #expect(second.requests.isEmpty)
    }

    @Test("With the first address down, a write goes once, to the other one")
    func firstAddressDown() async throws {
        let first = try await LocalHTTPServer { _ in .hangUp }
        let second = try await LocalHTTPServer { _ in .respond(status: 500, body: "{}") }
        defer { first.stop(); second.stop() }

        await #expect(throws: WorkoutAPIError.self) {
            try await client(first, second).choosePlanReturn(setbackId: UUID(), choice: .keepDates)
        }
        #expect(first.requests.filter { $0.method == "POST" }.isEmpty)
        #expect(second.requests.filter { $0.method == "POST" }.count == 1)
    }

    @Test("A read still tries the other address")
    func read() async throws {
        let first = try await LocalHTTPServer { _ in .hangUp }
        let second = try await LocalHTTPServer { _ in .respond(status: 200, body: "[]") }
        defer { first.stop(); second.stop() }

        #expect(try await client(first, second).fetchShoes().isEmpty)
        #expect(second.requests.map(\.path) == ["/api/shoes"])
    }
}
