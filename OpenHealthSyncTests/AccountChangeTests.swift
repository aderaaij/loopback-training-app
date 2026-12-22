//
//  AccountChangeTests.swift
//  OpenHealthSyncTests
//
//  Which sign-ins are the account from before (API/AccountChange.swift), and
//  that nothing goes out or comes in for a session that ended.
//

import Foundation
import Synchronization
import Testing
@testable import OpenHealthSync

private func account(_ id: String?, _ name: String, _ url: String = "https://runs.example.com") -> AccountChange.Account {
    AccountChange.Account(id: id, username: name, serverURL: url)
}

@Suite("Another account signs in")
struct AccountChangeTests {
    @Test("A first sign-in replaces nobody")
    func first() {
        #expect(AccountChange.from(nil, to: account("a", "robin")) == .same)
    }

    @Test("The same account keeps what it had, also at another address")
    func same() {
        let before = account("a", "robin")
        #expect(AccountChange.from(before, to: account("A", "robin")) == .same)
        #expect(AccountChange.from(before, to: account("a", "robin", "http://192.168.1.20:8001")) == .same)
        #expect(AccountChange.from(before, to: account("a", "robin-renamed")) == .same)
    }

    @Test("Another account on the same server")
    func otherAccount() {
        #expect(AccountChange.from(account("a", "robin"), to: account("b", "kim")) == .otherAccount)
    }

    @Test("The same name under another id is another server, or one that was started over")
    func otherServer() {
        let before = account("a", "robin")
        #expect(AccountChange.from(before, to: account("b", "robin", "https://new.example.com")) == .otherServer)
        #expect(AccountChange.from(before, to: account("b", "robin")) == .otherServer)
    }

    @Test("Another name at another address can still be the same server")
    func otherNameElsewhere() {
        let before = account("a", "robin")
        #expect(AccountChange.from(before, to: account("b", "kim", "http://192.168.1.20:8001")) == .otherAccount)
    }

    @Test("Without both ids the name and the address decide")
    func withoutIds() {
        let before = account(nil, "robin")
        #expect(AccountChange.from(before, to: account("a", "Robin")) == .same)
        #expect(AccountChange.from(before, to: account("a", "robin", "https://RUNS.example.com/")) == .same)
        #expect(AccountChange.from(before, to: account("a", "kim")) == .otherAccount)
    }

    @Test("Without the old id, another address costs no check-ins and no runs on the watch")
    func sameNameElsewhere() {
        // From the address at home to the one through a tunnel, on the
        // first day with a build that keeps the id.
        let change = AccountChange.from(account(nil, "robin", "http://192.168.1.20:8001"), to: account("a", "robin"))
        #expect(change == .sameNameElsewhere)
        #expect(!change.isAnotherAccount)
        // Certain to be another one, these do clear the phone.
        #expect(AccountChange.otherAccount.isAnotherAccount)
        #expect(AccountChange.otherServer.isAnotherAccount)
    }

    @Test("An account from before that was never read goes by the address")
    func unknownBefore() {
        let before = account(nil, "")
        #expect(AccountChange.from(before, to: account("a", "robin")) == .same)
        #expect(AccountChange.from(before, to: account("a", "robin", "https://new.example.com")) == .otherAccount)
    }

    @MainActor
    @Test("A pasted token whose account can't be read is not taken on")
    func unreadableAccount() async throws {
        let server = try await LocalHTTPServer { request in
            switch request.path {
            case "/api/health":
                .respond(status: 200, body: #"{"service":"training-api","version":"9.0.0","database":"ok"}"#)
            case "/api/auth/me": .respond(status: 500, body: "{}")
            default: .respond(status: 200, body: "[]")
            }
        }
        defer { server.stop() }
        let versionBefore = UserDefaults.standard.string(forKey: SessionStore.serverVersionKey)
        defer { UserDefaults.standard.set(versionBefore, forKey: SessionStore.serverVersionKey) }

        let live = WorkoutAPIClient(baseURL: server.url, apiKey: "")
        let manager = WorkoutManager()
        let session = SessionStore(apiClient: live, workoutManager: manager)
        var error: WorkoutAPIError?
        do {
            try await session.applyManualToken(serverURL: server.url, token: "made-up")
        } catch let thrown as WorkoutAPIError {
            error = thrown
        }
        guard case .accountUnknown = error else {
            Issue.record("Taken on, or refused for another reason: \(String(describing: error))")
            return
        }
        #expect(!session.isAuthenticated)
        #expect(await !live.isConfigured)
    }
}

@Suite("A session that ended")
struct EndedSessionTests {
    @Test("Without a token nothing is sent")
    func nothingGoesOut() async throws {
        let server = try await LocalHTTPServer { _ in .respond(status: 200, body: "[]") }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        _ = try await client.fetchShoes()
        await client.endSession()

        await #expect(throws: WorkoutAPIError.self) { try await client.send(data: Data("{}".utf8)) }
        #expect(await client.isConfigured == false)
        #expect(server.requests.map(\.method) == ["GET"])
    }

    @Test("An answer to the previous account's request is dropped, and its 401 ends no session")
    func lateAnswer() async throws {
        let server = try await LocalHTTPServer { request in
            request.token == "first"
                ? .respond(status: 401, body: "{}", after: .milliseconds(400))
                : .respond(status: 200, body: "[]")
        }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "first")

        let signedOut = Mutex(false)
        let observer = NotificationCenter.default.addObserver(
            forName: .trainingAPIUnauthorized, object: nil, queue: nil
        ) { _ in signedOut.withLock { $0 = true } }
        defer { NotificationCenter.default.removeObserver(observer) }

        let late = Task { try await client.fetchShoes() }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        await client.configure(baseURL: URL(string: server.url)!, alternativeURL: nil, apiKey: "second")

        await #expect(throws: CancellationError.self) { try await late.value }
        #expect(signedOut.withLock { $0 } == false)
        #expect(try await client.fetchShoes().isEmpty)
    }
}
