//
//  ServerHealth.swift
//  OpenHealthSync
//
//  The server-version handshake. `GET /api/health` is unauthenticated (it
//  works before login), reports the server's identity, database health, and
//  SemVer version, and this file turns that into a compatibility verdict the
//  UI can act on — graceful degradation instead of mystery failures when the
//  app and server drift, modeled on Audiobookshelf's client version checks.
//
//  Marked `nonisolated` because the project defaults types to @MainActor
//  (SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor); `ServerHealth` is decoded on
//  the WorkoutAPIClient actor and crosses back to the main actor, so it (and
//  the types it exposes) must be actor-agnostic and Sendable.
//

import Foundation

/// A parsed SemVer triple. Comparisons are used for the compatibility gate.
nonisolated struct ServerVersion: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Parses "0.1.0" (tolerating a leading `v` and any `-prerelease`/`+build`
    /// suffix). Missing components default to 0; returns nil only when there's
    /// no leading numeric major.
    init?(_ string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        let unprefixed = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        // SemVer metadata lives after the first '-' or '+'; drop it.
        let core = unprefixed.split(whereSeparator: { $0 == "-" || $0 == "+" })
            .first.map(String.init) ?? unprefixed
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard let major = parts.first.flatMap({ Int($0) }) else { return nil }
        let minor = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        let patch = parts.count > 2 ? (Int(parts[2]) ?? 0) : 0
        self.init(major, minor, patch)
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: ServerVersion, rhs: ServerVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// The `/api/health` payload: `{ "service": "training-api", "version": "0.1.0",
/// "database": "ok" }`.
nonisolated struct ServerHealth: Decodable, Sendable {
    let service: String
    let version: String
    let database: String

    /// A real Loopback server always answers with this service name; anything
    /// else means "wrong URL / some other server answered".
    var isLoopbackServer: Bool { service == "training-api" }

    /// `database` is "ok" or "error" (server up but DB unreachable).
    var databaseOK: Bool { database.caseInsensitiveCompare("ok") == .orderedSame }

    /// The reported version, parsed; nil if the server sent something we can't
    /// read as SemVer.
    var semanticVersion: ServerVersion? { ServerVersion(version) }
}

/// The verdict of comparing a server's version against what this app build
/// supports. Never blocking — the UI warns and lets the user proceed.
nonisolated enum ServerCompatibility: Sendable, Equatable {
    /// Version is in the supported range.
    case compatible
    /// No usable version (old server without `/api/health`, unreachable, or an
    /// unparseable version). Treated as "proceed, can't say".
    case unknown
    /// Server is behind the minimum — the actionable "update the server" case.
    case serverTooOld(current: ServerVersion, minimum: ServerVersion)
    /// Server is ahead of what this build knows — usually the softer "update
    /// the app" note, tinted as a warning when it's a whole major ahead.
    case serverNewer(current: ServerVersion, appSupports: ServerVersion)
    /// Wire-compatible, but behind the patch release that added endpoints this
    /// build calls. The app works; the newer features fail quietly. Warns,
    /// never blocks.
    case serverMissingFeatures(current: ServerVersion, required: ServerVersion)

    /// Oldest server this app can talk to. 0.x rule: a minor bump (0.1 → 0.2)
    /// is a breaking wire change, so the gate compares on minor, not patch.
    static let minimumServerVersion = ServerVersion(0, 1, 0)
    /// Oldest server that answers every endpoint this build depends on.
    /// Compared on the **full triple**, unlike the two gates around it: the
    /// server ships additive endpoints as patch releases (basal energy in
    /// 0.1.10, per-domain data consent in 0.1.12, the watch-schedule restore
    /// in 0.1.14, and on through the run check-in in 0.1.38, the coach's
    /// analysis in 0.1.43, the planned pair of shoes in 0.1.45, the strength
    /// app in 0.1.50 and a plan's races in 0.1.51, with what each aims for in
    /// 0.1.52, and going on with a plan after an illness or injury in
    /// 0.1.54), so a major.minor
    /// comparison can't tell a server that has them from one that answers
    /// 404/405 — and a 405 reads to the athlete as "the app is broken", not
    /// "the server is behind".
    ///
    /// Raise this in the same change that makes the app need a newer server,
    /// whether for an endpoint or for what the server does with an upload:
    /// 0.1.65 is the first that says which sessions are optional, 0.1.59
    /// the first that takes back what was deleted in Apple Health,
    /// and 0.1.56 the first that tells which data has been arriving
    /// (`/api/me/data-coverage`), sets the last week beside the athlete's
    /// usual and lists the nights (`/api/health/metrics/usual`,
    /// `/api/health/sleep/nights`), and that hands the coach a note about
    /// days still ahead however long ago it was written. It stood at
    /// 0.1.14 for three months while the app moved on, and an App Store
    /// update installs itself on phones whose servers have not been updated.
    static let requiredServerVersion = ServerVersion(0, 1, 65)
    /// Newest server line this build was written against. A server minor above
    /// this only earns the soft "app is behind" note.
    static let latestKnownServerVersion = ServerVersion(0, 1, 65)

    static func evaluate(_ version: ServerVersion?) -> ServerCompatibility {
        guard let version else { return .unknown }
        let minimum = minimumServerVersion
        let known = latestKnownServerVersion
        // Compare on major.minor only — patch releases never break the wire
        // contract, so they never warn.
        if (version.major, version.minor) < (minimum.major, minimum.minor) {
            return .serverTooOld(current: version, minimum: minimum)
        }
        if (version.major, version.minor) > (known.major, known.minor) {
            return .serverNewer(current: version, appSupports: known)
        }
        // Same minor line, so the wire contract holds — but the server may
        // predate endpoints this build calls. This one comparison is on the
        // full triple; see `requiredServerVersion`.
        if version < requiredServerVersion {
            return .serverMissingFeatures(current: version, required: requiredServerVersion)
        }
        return .compatible
    }

    var isWarning: Bool {
        switch self {
        case .serverTooOld, .serverNewer, .serverMissingFeatures: return true
        case .compatible, .unknown: return false
        }
    }

    /// The cases the UI tints as warnings: a server behind the minimum, or one
    /// a full major ahead — certainly a breaking wire change under the same
    /// rules that make a minor bump breaking. A minor-ahead server keeps the
    /// quieter "app is behind" note.
    var isSevere: Bool {
        switch self {
        case .serverTooOld:
            return true
        case let .serverNewer(current, appSupports):
            return current.major > appSupports.major
        case .serverMissingFeatures, .compatible, .unknown:
            return false
        }
    }

    // MARK: The note on the Training tab

    /// Where the note put away last is kept: the `noteID` it had.
    static let putAwayNoteKey = "serverNotePutAway"

    /// How to update a Loopback Server, on the app's website.
    static let updateGuide = URL(string: "https://loopback.ardenlab.dev/docs/upgrading/")!

    /// Names what the note is about: the server's version and the one this
    /// build holds it against. Nil when there is nothing to say.
    var noteID: String? {
        switch self {
        case .compatible, .unknown:
            return nil
        case let .serverTooOld(current, minimum):
            return "old \(current) \(minimum)"
        case let .serverMissingFeatures(current, required):
            return "behind \(current) \(required)"
        case let .serverNewer(current, appSupports):
            return "newer \(current) \(appSupports)"
        }
    }

    /// Whether the Training tab shows the note, given the one the athlete
    /// put away (`noteID` at that moment). A note put away stays away for
    /// that server version against that build's needs, and is back when
    /// either changes: an app update that needs more, or a server update
    /// that is still short of it. A severe one can't be put away: the app
    /// and that server don't understand each other.
    func showsNote(putAway: String?) -> Bool {
        guard let noteID else { return false }
        return isSevere || noteID != putAway
    }

    /// The guide the note links to when the server is the one to update;
    /// nil when it is the app that is behind.
    var noteLink: URL? {
        switch self {
        case .serverTooOld, .serverMissingFeatures: return Self.updateGuide
        case .serverNewer, .compatible, .unknown: return nil
        }
    }

    /// User-facing copy; nil when there's nothing to warn about.
    var message: String? {
        switch self {
        case .compatible, .unknown:
            return nil
        case let .serverTooOld(current, minimum):
            return String(
                localized: "This server is running v\(current.description). Loopback needs v\(minimum.description) or newer — update the server.",
                comment: "Both placeholders are version numbers, as in 0.1.14."
            )
        case let .serverNewer(current, appSupports):
            return String(
                localized: "This server (v\(current.description)) is newer than this app understands (built for v\(appSupports.description)). Consider updating the app.",
                comment: "Both placeholders are version numbers, as in 0.1.14."
            )
        case let .serverMissingFeatures(current, required):
            return String(
                localized: "This server is running v\(current.description). The app needs v\(required.description) or newer for all of its features: update the server, or some will be missing or fail quietly.",
                comment: "Both placeholders are version numbers, as in 0.1.14."
            )
        }
    }
}
