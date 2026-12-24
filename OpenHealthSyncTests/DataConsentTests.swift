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

    private let unreported = #"{"domains": ["training", "recovery", "body", "activity", "nutrition"], "updatedAt": null, "reportedAt": null}"#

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

    @Test("An account that never chose is asked, and shares training only until then, whatever the server fills in")
    func neverChosen() async throws {
        let (server, client) = try await answering(200, unreported)
        defer { server.stop() }
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(!DataConsent.isQuestionDue(in: defaults))
        #expect(await DataConsentSync.settle(with: client, in: defaults))
        #expect(DataConsent.isQuestionDue(in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
        // Unanswered, so the floor is not reported as a choice.
        #expect(DataConsent.isUnasked(in: defaults))

        // Quitting the app is no answer: the next launch finds it as it was.
        DataConsent.migrateIfNeeded(in: defaults)
        #expect(DataConsent.isQuestionDue(in: defaults))
    }

    @Test("Any answer ends the question, choosing little too", arguments: [DataDomains.required, [.training, .body], .all])
    func answered(_ choice: DataDomains) async throws {
        let (server, client) = try await answering(200, unreported)
        defer { server.stop() }
        DataConsent.migrateIfNeeded(in: defaults)
        await DataConsentSync.settle(with: client, in: defaults)
        DataConsent.set(choice, in: defaults)
        #expect(!DataConsent.isQuestionDue(in: defaults))

        // Nor does the next sign-in ask, before the answer reached the server.
        DataConsent.openQuestion(in: defaults)
        await DataConsentSync.settle(with: client, in: defaults)
        #expect(!DataConsent.isQuestionDue(in: defaults))
        #expect(DataConsent.current(in: defaults) == choice)
        #expect(server.requests.count == 1)
    }

    /// What this phone has of a choice when somebody signs in.
    enum Phone: CaseIterable {
        case fresh, anotherAccountBefore, neverAnsweredOnOlderBuild, choseLittle, choseMore
    }

    enum Reply: CaseIterable {
        case chose, choseLittle, neverChose, noEndpoint, fault, signedOut, notJSON, hungUp

        var answer: LocalHTTPServer.Answer {
            switch self {
            case .chose: .respond(status: 200, body: #"{"domains": ["training", "recovery"], "reportedAt": "2026-01-05T08:00:00Z"}"#)
            case .choseLittle: .respond(status: 200, body: #"{"domains": ["training"], "reportedAt": "2026-01-05T08:00:00Z"}"#)
            case .neverChose: .respond(status: 200, body: #"{"domains": ["training", "recovery", "body", "activity", "nutrition"], "reportedAt": null}"#)
            case .noEndpoint: .respond(status: 404, body: "{}")
            case .fault: .respond(status: 500, body: "{}")
            case .signedOut: .respond(status: 403, body: "{}")
            case .notJSON: .respond(status: 200, body: "<html>")
            case .hungUp: .hangUp
            }
        }
    }

    @Test("At a sign-in: asked only when the server says the account never chose and the phone has no choice", arguments: Phone.allCases, Reply.allCases)
    func signIn(_ phone: Phone, _ reply: Reply) async throws {
        let server = try await LocalHTTPServer { _ in reply.answer }
        defer { server.stop() }
        let client = WorkoutAPIClient(baseURL: server.url, apiKey: "made-up")
        var chosenHere: DataDomains?
        switch phone {
        case .fresh:
            DataConsent.migrateIfNeeded(in: defaults)
        case .anotherAccountBefore:
            DataConsent.set(.all, in: defaults)
            DataConsent.forget(in: defaults)
        case .neverAnsweredOnOlderBuild:
            asOlderBuildLeftIt()
        case .choseLittle:
            chosenHere = .required
        case .choseMore:
            chosenHere = [.training, .nutrition]
        }
        if let chosenHere { DataConsent.set(chosenHere, in: defaults) }

        DataConsent.openQuestion(in: defaults)
        await DataConsentSync.settle(with: client, in: defaults)

        #expect(DataConsent.isQuestionDue(in: defaults) == (chosenHere == nil && reply == .neverChose))
        let expected = chosenHere ?? (reply == .chose ? [.training, .recovery] : .required)
        #expect(DataConsent.current(in: defaults) == expected)
        // Held open, and so neither reported nor settled, while it isn't known.
        let open: [Reply] = [.neverChose, .fault, .signedOut, .notJSON, .hungUp]
        #expect(DataConsent.isUnasked(in: defaults) == (chosenHere == nil && open.contains(reply)))
    }

    @Test("A failed request at the sign-in is asked again later, and then the answer counts", arguments: [Reply.neverChose, .choseLittle])
    func laterAnswer(_ reply: Reply) async throws {
        DataConsent.migrateIfNeeded(in: defaults)
        let (down, failing) = try await answering(503, "{}")
        defer { down.stop() }
        #expect(await !DataConsentSync.settle(with: failing, in: defaults))
        #expect(!DataConsent.isQuestionDue(in: defaults))

        let up = try await LocalHTTPServer { _ in reply.answer }
        defer { up.stop() }
        await DataConsentSync.settle(with: WorkoutAPIClient(baseURL: up.url, apiKey: "made-up"), in: defaults)
        #expect(DataConsent.isQuestionDue(in: defaults) == (reply == .neverChose))
    }

    @Test("Answered on another phone while the question waited here")
    func answeredElsewhere() async throws {
        DataConsent.migrateIfNeeded(in: defaults)
        let (before, first) = try await answering(200, unreported)
        defer { before.stop() }
        await DataConsentSync.settle(with: first, in: defaults)
        #expect(DataConsent.isQuestionDue(in: defaults))

        let (after, second) = try await answering(200, reported)
        defer { after.stop() }
        await DataConsentSync.settle(with: second, in: defaults)
        #expect(!DataConsent.isQuestionDue(in: defaults))
        #expect(DataConsent.current(in: defaults) == [.training, .recovery, .activity])
    }

    @Test("A signed-in phone that only gets the update is not asked")
    func updated() async throws {
        let (server, client) = try await answering(200, unreported)
        defer { server.stop() }
        asOlderBuildLeftIt()
        defaults.set(true, forKey: "hasCompletedOnboarding")
        DataConsent.migrateIfNeeded(in: defaults)
        await DataConsentSync.settle(with: client, in: defaults)
        #expect(!DataConsent.isQuestionDue(in: defaults))
        #expect(!DataConsent.isUnasked(in: defaults))
        #expect(DataConsent.current(in: defaults) == .required)
    }

    @MainActor
    @Test("With a plan, only the question what to share; without one, that question only when it is due")
    func steps() {
        let client = WorkoutAPIClient(baseURL: "http://127.0.0.1:1", apiKey: "")
        func steps(sharingOnly: Bool, due: Bool) -> [OnboardingStep] {
            OnboardingModel(
                apiClient: client, healthMetricsSyncer: HealthMetricsSyncer(apiClient: client),
                sharingOnly: sharingOnly, asksWhatToShare: due
            ).steps
        }
        #expect(steps(sharingOnly: true, due: true) == [.dataSharing])
        #expect(steps(sharingOnly: false, due: true)
            == [.welcome, .goal, .dataSharing, .thirtyMin, .injuries, .availability, .finishing])
        #expect(steps(sharingOnly: false, due: false)
            == [.welcome, .goal, .thirtyMin, .injuries, .availability, .finishing])
    }

    /// Unasked, from before the phone kept whether to ask.
    private func asOlderBuildLeftIt() {
        DataConsent.forget(in: defaults)
        defaults.removeObject(forKey: "dataDomainsQuestion")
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
        #expect(!DataConsent.isQuestionDue(in: defaults))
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
