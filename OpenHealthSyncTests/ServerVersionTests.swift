//
//  ServerVersionTests.swift
//  OpenHealthSyncTests
//
//  The server-version handshake (API/ServerHealth.swift): reading a version,
//  and the gate that decides whether to warn. The gate's three constants move
//  with releases, so these tests are written against them, not against today's
//  numbers.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct ServerVersionParsing {
    @Test func readsThreeNumbers() {
        #expect(ServerVersion("0.1.14") == ServerVersion(0, 1, 14))
        #expect(ServerVersion("12.0.3") == ServerVersion(12, 0, 3))
    }

    @Test func toleratesALeadingVAndSpaces() {
        #expect(ServerVersion("v0.1.42") == ServerVersion(0, 1, 42))
        #expect(ServerVersion("V1.2.3") == ServerVersion(1, 2, 3))
        #expect(ServerVersion("  0.1.42 ") == ServerVersion(0, 1, 42))
    }

    @Test func dropsPrereleaseAndBuildSuffixes() {
        #expect(ServerVersion("0.2.0-rc.1") == ServerVersion(0, 2, 0))
        #expect(ServerVersion("0.1.42+build.7") == ServerVersion(0, 1, 42))
        #expect(ServerVersion("1.0.0-beta+exp.sha.5114f85") == ServerVersion(1, 0, 0))
    }

    @Test func missingPartsCountAsZero() {
        #expect(ServerVersion("1") == ServerVersion(1, 0, 0))
        #expect(ServerVersion("0.2") == ServerVersion(0, 2, 0))
    }

    @Test func refusesWhatHasNoLeadingNumber() {
        #expect(ServerVersion("") == nil)
        #expect(ServerVersion("latest") == nil)
        #expect(ServerVersion("dev-0.1.2") == nil)
        #expect(ServerVersion(".1.2") == nil)
    }

    @Test func ordersByMajorThenMinorThenPatch() {
        #expect(ServerVersion(0, 1, 9) < ServerVersion(0, 1, 10))
        #expect(ServerVersion(0, 1, 99) < ServerVersion(0, 2, 0))
        #expect(ServerVersion(0, 9, 9) < ServerVersion(1, 0, 0))
        #expect(!(ServerVersion(0, 1, 14) < ServerVersion(0, 1, 14)))
    }

    @Test func printsAsDottedTriple() {
        #expect(ServerVersion("v0.1").map(\.description) == "0.1.0")
    }
}

@Suite struct ServerCompatibilityGate {
    private let minimum = ServerCompatibility.minimumServerVersion
    private let required = ServerCompatibility.requiredServerVersion
    private let known = ServerCompatibility.latestKnownServerVersion

    /// The three constants only make sense in this order: a server can't be
    /// required to be newer than the line the app was written against.
    @Test func constantsAreInOrder() {
        #expect(minimum <= required)
        #expect((required.major, required.minor) <= (known.major, known.minor))
    }

    /// A screen that needs a newer server than most says so itself. None of
    /// them may ask for more than the app as a whole does: that is how the
    /// required version fell behind before, with Shoes at 0.1.19 and the app
    /// still at 0.1.14.
    @MainActor @Test func noFeatureNeedsMoreThanTheAppSaysItNeeds() {
        #expect(ShoesView.requiredServerVersion <= required)
        #expect(SetbacksView.requiredServerVersion <= required)
        #expect(FuelProductsView.requiredServerVersion <= required)
    }

    @Test func noVersionIsUnknownAndNeverWarns() {
        let verdict = ServerCompatibility.evaluate(nil)
        #expect(verdict == .unknown)
        #expect(!verdict.isWarning)
        #expect(verdict.message == nil)
    }

    @Test func theRequiredVersionItselfIsCompatible() {
        let verdict = ServerCompatibility.evaluate(required)
        #expect(verdict == .compatible)
        #expect(!verdict.isWarning)
        #expect(!verdict.isSevere)
        #expect(verdict.message == nil)
    }

    /// Patch releases never break the wire contract, so a server any number
    /// of patches ahead on the known line is fine.
    @Test func laterPatchesOnTheKnownLineAreCompatible() {
        let later = ServerVersion(known.major, known.minor, max(known.patch, required.patch) + 40)
        #expect(ServerCompatibility.evaluate(later) == .compatible)
    }

    /// The case the gate was once blind to: same minor line, but older than
    /// the patch release that added endpoints the app calls. It compared on
    /// major.minor only, so every such server read as compatible.
    @Test func aPatchBehindTheRequiredVersionIsMissingFeatures() throws {
        try #require(required.patch > 0, "no older patch on this line to test with")
        let behind = ServerVersion(required.major, required.minor, required.patch - 1)
        let verdict = ServerCompatibility.evaluate(behind)
        #expect(verdict == .serverMissingFeatures(current: behind, required: required))
        #expect(verdict.isWarning)
        // The app works, some features don't: a note, not an alarm.
        #expect(!verdict.isSevere)
        let message = try #require(verdict.message)
        #expect(message.contains(behind.description))
        #expect(message.contains(required.description))
    }

    @Test func aMinorBehindTheMinimumIsTooOld() throws {
        try #require(minimum.minor > 0 || minimum.major > 0, "nothing is older than the minimum line")
        let old = minimum.minor > 0
            ? ServerVersion(minimum.major, minimum.minor - 1, 99)
            : ServerVersion(minimum.major - 1, 99, 99)
        let verdict = ServerCompatibility.evaluate(old)
        #expect(verdict == .serverTooOld(current: old, minimum: minimum))
        #expect(verdict.isWarning)
        #expect(verdict.isSevere)
        #expect(try #require(verdict.message).contains(old.description))
    }

    /// Under 0.x rules a minor bump is a breaking change the app can't know
    /// about, but the likely fix is an app update: the quieter note.
    @Test func aMinorAheadIsNewerButNotSevere() throws {
        let ahead = ServerVersion(known.major, known.minor + 1, 0)
        let verdict = ServerCompatibility.evaluate(ahead)
        #expect(verdict == .serverNewer(current: ahead, appSupports: known))
        #expect(verdict.isWarning)
        #expect(!verdict.isSevere)
        let message = try #require(verdict.message)
        #expect(message.contains(ahead.description))
        #expect(message.contains(known.description))
    }

    @Test func aMajorAheadIsSevere() {
        let ahead = ServerVersion(known.major + 1, 0, 0)
        let verdict = ServerCompatibility.evaluate(ahead)
        #expect(verdict == .serverNewer(current: ahead, appSupports: known))
        #expect(verdict.isSevere)
    }
}

/// The note at the top of the Training tab: shown while the verdict warns,
/// put away by the athlete for that pair of versions and no longer.
@Suite struct ServerNoteOnTheTrainingTab {
    private let minimum = ServerCompatibility.minimumServerVersion
    private let required = ServerCompatibility.requiredServerVersion
    private let known = ServerCompatibility.latestKnownServerVersion

    private func behind(by patches: Int = 1) -> ServerVersion {
        ServerVersion(required.major, required.minor, required.patch - patches)
    }

    @Test func nothingToSayIsNoNote() {
        for verdict in [ServerCompatibility.compatible, .unknown] {
            #expect(verdict.noteID == nil)
            #expect(!verdict.showsNote(putAway: nil))
            #expect(!verdict.showsNote(putAway: ""))
            #expect(verdict.noteLink == nil)
        }
    }

    @Test func aServerBehindShowsTheNoteWithTheGuide() throws {
        try #require(required.patch > 0, "no older patch on this line to test with")
        let verdict = ServerCompatibility.evaluate(behind())
        #expect(verdict.showsNote(putAway: nil))
        // An empty value is what the phone holds before any note was put away.
        #expect(verdict.showsNote(putAway: ""))
        #expect(verdict.noteLink == ServerCompatibility.updateGuide)
    }

    @Test func aNotePutAwayStaysAway() throws {
        try #require(required.patch > 0, "no older patch on this line to test with")
        let verdict = ServerCompatibility.evaluate(behind())
        let putAway = try #require(verdict.noteID)
        #expect(!verdict.showsNote(putAway: putAway))
        // And is still away the next time the server gives the same answer.
        #expect(!ServerCompatibility.evaluate(behind()).showsNote(putAway: putAway))
    }

    /// The server was updated, but not far enough: that is news.
    @Test func itIsBackWhenTheServerMovedAndIsStillBehind() throws {
        try #require(required.patch > 1, "no two older patches on this line to test with")
        let putAway = try #require(ServerCompatibility.evaluate(behind(by: 2)).noteID)
        #expect(ServerCompatibility.evaluate(behind(by: 1)).showsNote(putAway: putAway))
    }

    /// An update of the app that needs a newer server: the same server, held
    /// against another version. The case the note is on the Training tab for.
    @Test func itIsBackWhenTheAppNeedsMore() throws {
        try #require(required.patch > 0, "no older patch on this line to test with")
        let server = behind()
        let before = ServerCompatibility.serverMissingFeatures(current: server, required: required)
        let after = ServerCompatibility.serverMissingFeatures(
            current: server,
            required: ServerVersion(required.major, required.minor, required.patch + 1)
        )
        let putAway = try #require(before.noteID)
        #expect(!before.showsNote(putAway: putAway))
        #expect(after.showsNote(putAway: putAway))
    }

    /// Once the server has caught up there is no note, and one put away
    /// before doesn't hide a later one about another pair of versions.
    @Test func aServerThatCaughtUpHasNoNote() throws {
        try #require(required.patch > 0, "no older patch on this line to test with")
        let putAway = try #require(ServerCompatibility.evaluate(behind()).noteID)
        #expect(!ServerCompatibility.evaluate(required).showsNote(putAway: putAway))
    }

    /// The app is the one behind: nothing on the server to update, so no
    /// guide, and the note can be put away.
    @Test func aNewerServerShowsTheNoteWithoutTheGuide() throws {
        let verdict = ServerCompatibility.evaluate(ServerVersion(known.major, known.minor + 1, 0))
        #expect(verdict.showsNote(putAway: nil))
        #expect(verdict.noteLink == nil)
        #expect(!verdict.showsNote(putAway: try #require(verdict.noteID)))
    }

    /// App and server don't understand each other: that note stays.
    @Test func aSevereNoteCannotBePutAway() throws {
        let ahead = ServerCompatibility.evaluate(ServerVersion(known.major + 1, 0, 0))
        #expect(ahead.isSevere)
        #expect(ahead.showsNote(putAway: try #require(ahead.noteID)))

        let old = ServerCompatibility.serverTooOld(current: ServerVersion(0, 0, 9), minimum: minimum)
        #expect(old.showsNote(putAway: try #require(old.noteID)))
        #expect(old.noteLink == ServerCompatibility.updateGuide)
    }

    /// The three kinds of note never share a name, whatever the versions.
    @Test func eachKindOfNoteHasItsOwnName() {
        let a = ServerVersion(0, 1, 2), b = ServerVersion(0, 1, 3)
        let names = [
            ServerCompatibility.serverTooOld(current: a, minimum: b).noteID,
            ServerCompatibility.serverMissingFeatures(current: a, required: b).noteID,
            ServerCompatibility.serverNewer(current: a, appSupports: b).noteID,
        ]
        #expect(Set(names).count == 3)
        #expect(!names.contains(nil))
    }

    @Test func theGuideIsOnTheAppsOwnSite() {
        let guide = ServerCompatibility.updateGuide
        #expect(guide.scheme == "https")
        #expect(guide.host() == "loopback.ardenlab.dev")
        #expect(guide.absoluteString.hasSuffix("/"))
    }
}

@Suite struct ServerHealthPayload {
    private func decode(_ json: String) throws -> ServerHealth {
        try WorkoutAPIClient.decoder.decode(ServerHealth.self, from: Data(json.utf8))
    }

    /// As the demo server answered on 2026-12-10, with a key (`mcp`) the app
    /// doesn't know.
    @Test func decodesAServersAnswer() throws {
        let health = try decode(#"{"service":"training-api","version":"0.1.35","database":"ok","mcp":true}"#)
        #expect(health.isLoopbackServer)
        #expect(health.databaseOK)
        #expect(health.semanticVersion == ServerVersion(0, 1, 35))
    }

    @Test func anotherServiceIsNotALoopbackServer() throws {
        let health = try decode(#"{"service":"immich","version":"1.119.0","database":"ok"}"#)
        #expect(!health.isLoopbackServer)
    }

    @Test func aDatabaseErrorIsReported() throws {
        let health = try decode(#"{"service":"training-api","version":"0.1.35","database":"error"}"#)
        #expect(!health.databaseOK)
        #expect(try decode(#"{"service":"training-api","version":"0.1.35","database":"OK"}"#).databaseOK)
    }

    /// A version the app can't read must not block sign-in: it is "can't
    /// say", which never warns.
    @Test func anUnreadableVersionGivesNoVerdict() throws {
        let health = try decode(#"{"service":"training-api","version":"main","database":"ok"}"#)
        #expect(health.semanticVersion == nil)
        #expect(ServerCompatibility.evaluate(health.semanticVersion) == .unknown)
    }
}
