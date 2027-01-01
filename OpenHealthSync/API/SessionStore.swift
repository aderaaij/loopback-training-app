//
//  SessionStore.swift
//  OpenHealthSync
//
//  Owns the authenticated session: the bearer token (Keychain), the signed-in
//  user's display info (UserDefaults), and the derived `isAuthenticated` flag
//  the app root branches on. All credential changes flow through here so the
//  live API clients stay in sync.
//

import Foundation
import Observation
import UIKit
import WidgetKit

@MainActor
@Observable
final class SessionStore {
    private(set) var isAuthenticated = false
    private(set) var serverURL = ""
    private(set) var username = ""
    private(set) var displayName = ""
    private(set) var role = ""

    /// The version reported by the server's `/api/health` on the last setup /
    /// login handshake; nil for a legacy server without the endpoint.
    private(set) var serverVersion: ServerVersion?
    /// How that version compares to what this app build supports. Purely
    /// advisory — a warning never blocks sign-in.
    private(set) var serverCompatibility: ServerCompatibility = .unknown

    /// An account that skips onboarding has never been asked what health data
    /// to share: the app root asks that before it shows the app.
    private(set) var asksWhatToShare = false

    private let apiClient: WorkoutAPIClient
    private weak var workoutManager: WorkoutManager?

    /// Drops what the phone keeps for the account from before. Set by the
    /// app, which has the stores; called while a sign-in to another account
    /// is under way, before anything is sent with its token.
    var onAccountChange: (() async -> Void)?

    /// The token was there but couldn't be read: the app was started in the
    /// background after a restart, before the phone was unlocked.
    private var isAwaitingUnlock = false

    // MARK: Storage keys

    static let tokenKey = "trainingAPIToken"          // Keychain
    static let baseURLKey = "trainingAPIBaseURL"      // UserDefaults
    static let alternativeURLKey = "trainingAPIAlternativeURL" // UserDefaults
    static let tokenIdKey = "trainingAPITokenId"      // UserDefaults
    static let userIdKey = "trainingAPIUserId"        // UserDefaults (the server's id for the account)
    static let usernameKey = "trainingAPIUsername"    // UserDefaults
    static let displayNameKey = "trainingAPIDisplayName" // UserDefaults
    static let roleKey = "trainingAPIRole"            // UserDefaults
    static let serverVersionKey = "trainingAPIServerVersion" // UserDefaults (last /api/health version)
    static let legacyKeyKey = "trainingAPIKey"        // legacy UserDefaults API key
    static let onboardedKey = "hasCompletedOnboarding" // UserDefaults (@AppStorage in app root)

    init(apiClient: WorkoutAPIClient, workoutManager: WorkoutManager) {
        self.apiClient = apiClient
        self.workoutManager = workoutManager

        let creds = Self.resolveCredentials()
        let defaults = UserDefaults.standard
        serverURL = creds.serverURL
        username = defaults.string(forKey: Self.usernameKey) ?? ""
        displayName = defaults.string(forKey: Self.displayNameKey) ?? ""
        role = defaults.string(forKey: Self.roleKey) ?? ""
        serverVersion = defaults.string(forKey: Self.serverVersionKey).flatMap(ServerVersion.init)
        serverCompatibility = ServerCompatibility.evaluate(serverVersion)
        isAuthenticated = !creds.token.isEmpty && !creds.serverURL.isEmpty
        isAwaitingUnlock = !isAuthenticated && Keychain.isLocked(Self.tokenKey)

        // A session restored from the Keychain means this account already used
        // the app (e.g. a reinstall wiped UserDefaults but not the Keychain) —
        // never re-run first-athlete onboarding for it.
        // Only what to share is asked again, when the app was quit before
        // that was answered.
        if isAuthenticated {
            defaults.set(true, forKey: Self.onboardedKey)
            asksWhatToShare = DataConsent.isQuestionDue()
        }

        // Lives as long as the app, so the observer is never removed.
        NotificationCenter.default.addObserver(
            forName: .trainingAPIServerURLUpgraded, object: nil, queue: .main
        ) { [weak self] note in
            guard let old = note.userInfo?[ServerURLUpgrade.fromKey] as? URL,
                  let secure = note.userInfo?[ServerURLUpgrade.toKey] as? URL else { return }
            Task { @MainActor in
                await self?.adoptUpgradedURL(secure, inPlaceOf: old)
            }
        }
    }

    /// The saved name of the signed-in account, or nil when there is none (a
    /// pasted token whose account could not be read). For a sentence that
    /// names the account: without a name it needs other words, not a stand-in.
    var accountName: String? {
        if !displayName.isEmpty { return displayName }
        if !username.isEmpty { return username }
        return nil
    }

    /// The account beside a label ("Signed in as …"): its name, or a
    /// stand-in when none is saved.
    var accountLabel: String {
        accountName ?? String(
            localized: "your account",
            comment: "Stands in for the account's name when it isn't known, beside the label “Signed in as”."
        )
    }

    /// Whether someone signed in on this phone before, signed out since or
    /// not: the server's address stays when the rest of a session goes, for
    /// the sign-in form. A new install has none until its first sign-in.
    static func hasSignedInBefore(defaults: UserDefaults = .standard) -> Bool {
        !(defaults.string(forKey: baseURLKey) ?? "").isEmpty
    }

    /// The app came to the front. When it was started before the phone's
    /// first unlock it took itself for signed out; the token can be read now.
    func restoreAfterUnlock() async {
        guard isAwaitingUnlock, !isAuthenticated else { return }
        let creds = Self.resolveCredentials()
        guard !creds.token.isEmpty, !creds.serverURL.isEmpty else { return }
        isAwaitingUnlock = false
        let defaults = UserDefaults.standard
        username = defaults.string(forKey: Self.usernameKey) ?? ""
        displayName = defaults.string(forKey: Self.displayNameKey) ?? ""
        role = defaults.string(forKey: Self.roleKey) ?? ""
        serverVersion = defaults.string(forKey: Self.serverVersionKey).flatMap(ServerVersion.init)
        serverCompatibility = ServerCompatibility.evaluate(serverVersion)
        await configureClients(serverURL: creds.serverURL, token: creds.token)
        defaults.set(true, forKey: Self.onboardedKey)
        asksWhatToShare = DataConsent.isQuestionDue()
        serverURL = creds.serverURL
        isAuthenticated = true
    }

    /// Asks the server for the id of an account that signed in with a build
    /// that didn't keep it, so that a later sign-in can be compared. Tried
    /// whenever the app comes to the front, until it is known.
    func rememberAccountId() async {
        let defaults = UserDefaults.standard
        guard isAuthenticated, defaults.string(forKey: Self.userIdKey) == nil,
              let user = (try? await apiClient.fetchMe())?.user,
              isAuthenticated, username.isEmpty || user.username.caseInsensitiveCompare(username) == .orderedSame
        else { return }
        defaults.set(user.id, forKey: Self.userIdKey)
    }

    // MARK: - Sign in

    /// Server-version handshake before adopting a URL (doc §1–2). Confirms the
    /// address is a healthy Loopback server — throwing `.notLoopbackServer` /
    /// `.databaseUnavailable` when it isn't — and records the reported version.
    /// A transport failure rethrows: the follow-up sign-in would only time out
    /// against the same dead address, so surface it now. A server that answers
    /// without a health payload (pre-0.1.0, non-JSON) degrades to `.unknown`
    /// so the caller can still try to sign in. Returns the compatibility
    /// verdict; a warning is advisory, never fatal. Alongside it, reports the
    /// base URL the probe effectively reached — an http:// address behind a
    /// proxy that redirects to https is adopted as https, since URLSession
    /// drops the Bearer header across that redirect.
    ///
    /// `requiringHealth` is for a caller that knows the server is recent
    /// enough to have the endpoint: an answer without a health payload is
    /// then refused as `.notLoopbackServer` instead of being let through.
    @discardableResult
    func probeServerHealth(serverURL rawURL: String, requiringHealth: Bool = false) async throws -> (compatibility: ServerCompatibility, serverURL: URL) {
        let url = Self.normalizedURL(rawURL)
        let result: (health: ServerHealth, baseURL: URL)
        do {
            result = try await apiClient.fetchHealth(on: url)
        } catch let error as URLError {
            // Unreachable — nothing was learned about the server, so the last
            // known version stays.
            throw error
        } catch WorkoutAPIError.redirected(let target) {
            // Another host answered. Signing in here would work and then
            // fail on the next request, so stop and name the address.
            throw WorkoutAPIError.redirected(to: target)
        } catch {
            // The server answered, but not with a health payload (pre-0.1.0
            // server or a non-JSON response). Don't block on it — clear the
            // stale version and sign in without one.
            if requiringHealth {
                // A 5xx is a server having a bad moment (a proxy in front
                // of one that is restarting), which says nothing about what
                // lives at the address.
                if case WorkoutAPIError.serverError(let code) = error, code >= 500 {
                    throw error
                }
                throw WorkoutAPIError.notLoopbackServer(service: "")
            }
            storeServerVersion(nil)
            return (.unknown, url)
        }
        let health = result.health
        guard health.isLoopbackServer else {
            throw WorkoutAPIError.notLoopbackServer(service: health.service)
        }
        guard health.databaseOK else {
            throw WorkoutAPIError.databaseUnavailable
        }
        storeServerVersion(health.semanticVersion)
        return (serverCompatibility, result.baseURL)
    }

    /// Silent version refresh for an established session, each time the app
    /// comes to the front and when Settings → Account opens, so the version
    /// and the note that goes by it don't go stale on a server upgraded since
    /// login. Uses the configured route — failover included — and records only
    /// a successful Loopback answer; any failure keeps the last known version.
    func refreshServerHealth() async {
        guard isAuthenticated else { return }
        guard let result = try? await apiClient.fetchHealth(),
              result.health.isLoopbackServer else { return }
        storeServerVersion(result.health.semanticVersion)
    }

    func login(serverURL rawURL: String, username: String, password: String, deviceName: String) async throws {
        let url = Self.normalizedURL(rawURL)
        // Adopt the URL login effectively reached: if the server redirected
        // http→https, persisting the https base is what keeps later
        // authenticated requests signed in (the Bearer header survives).
        let (response, effectiveURL) = try await apiClient.login(
            baseURL: url,
            username: username,
            password: password,
            deviceName: deviceName
        )
        await establish(
            serverURL: effectiveURL.absoluteString,
            token: response.token,
            tokenId: response.tokenId,
            user: response.user
        )
    }

    /// Signs in with the QR code from the server's dashboard: the address
    /// comes from the code, and the token from trading in the one-time code
    /// it carries. Nothing is typed.
    func connect(with link: PairingLink, deviceName: String) async throws {
        // The handshake comes first, as it does for a password, so the code
        // only ever goes to a Loopback server, and over https when the
        // address redirects there. Any server that hands out these codes has
        // the health endpoint, so an address that cannot show one is refused:
        // the address came out of a QR code, and the code must not be posted
        // to whatever happens to answer there. A version warning does not
        // stop this path (there is no "anyway" step to offer while a
        // short-lived code is waiting); Settings → Account shows it after.
        let (_, reached) = try await probeServerHealth(
            serverURL: link.serverURL.absoluteString,
            requiringHealth: true
        )
        let (response, effectiveURL) = try await apiClient.redeemPairingCode(
            baseURL: reached,
            code: link.code,
            deviceName: deviceName
        )
        // The athlete agreed to an account by name, and the name came from
        // the link, which anyone can write. If the code turns out to be
        // someone else's, the session is not adopted: this phone's health
        // data would go into their account. The token just issued is dropped
        // unused; it stays listed in that account's dashboard, whose owner
        // made the code.
        guard response.user.username.caseInsensitiveCompare(link.username) == .orderedSame else {
            throw WorkoutAPIError.pairingAccountMismatch
        }
        await establish(
            serverURL: effectiveURL.absoluteString,
            token: response.token,
            tokenId: response.tokenId,
            user: response.user
        )
    }

    /// Advanced path: apply a pasted token directly (same Bearer credential as a
    /// logged-in token). Verifies it before persisting, and has to learn whose
    /// it is: taken on without that, another account's token would pass for the
    /// one from before and get its check-ins and runs.
    func applyManualToken(serverURL rawURL: String, token: String) async throws {
        // Handshake first: reject a non-Loopback or DB-down address before
        // adopting the token, and record the server version. A warning here is
        // advisory (this path has no "anyway" step), so the verdict is ignored.
        // Adopt the URL the probe effectively reached so an http:// address
        // behind an http→https redirect is configured as https.
        let (_, effectiveURL) = try await probeServerHealth(serverURL: rawURL)
        let serverURL = effectiveURL.absoluteString

        // Tried on a client of its own. The live ones keep the token they
        // have until this one has proved itself: with a mistyped token in
        // them the next request would come back 401 and sign the app out.
        // Throws on an unreachable host or a bad token.
        let candidate = WorkoutAPIClient(baseURL: serverURL, apiKey: token)
        try await candidate.checkConnection()

        let user: AuthUser
        do {
            user = try await candidate.fetchMe().user
        } catch {
            throw WorkoutAPIError.accountUnknown
        }
        await establish(serverURL: serverURL, token: token, tokenId: nil, user: user)
    }

    // MARK: - Sign out

    /// Signs out at once, and has the server drop the token after that: a
    /// server that can't be reached would otherwise hold the athlete on this
    /// screen until the request gives up. Best effort, on a client of its
    /// own, since the live ones forget the token here.
    func signOut() {
        let creds = Self.resolveCredentials()
        let tokenId = UserDefaults.standard.string(forKey: Self.tokenIdKey)
        clearSession()

        guard let tokenId, !creds.token.isEmpty else { return }
        let parting = WorkoutAPIClient(
            baseURL: creds.serverURL,
            alternativeURL: Self.storedAlternativeURL?.absoluteString,
            apiKey: creds.token
        )
        // Leaving the app right after the tap shouldn't cut it short. iOS
        // gives about half a minute, so it stops well before that.
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            _ = try? await withTimeLimit(20) { try await parting.revokeToken(id: tokenId) }
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    /// Called when any authenticated request returns 401. Clears the token and
    /// drops to the login screen; server URL + username are kept to prefill it.
    func handleUnauthorized() {
        guard isAuthenticated else { return }
        clearSession()
    }

    // MARK: - What the account shares

    /// Takes over what the account shares while that isn't known here, and
    /// has the athlete asked when the server says the account never chose.
    func settleWhatIsShared() async {
        await DataConsentSync.settle(with: apiClient)
        if isAuthenticated, DataConsent.isQuestionDue() { asksWhatToShare = true }
    }

    /// Onboarding, or the one question of it, is through.
    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardedKey)
        asksWhatToShare = DataConsent.isQuestionDue()
    }

    // MARK: - Data received

    /// What data the server has been getting, for Settings → Sync. Nil from a
    /// server that can't say.
    func dataCoverage() async throws -> DataCoverage? {
        try await apiClient.fetchDataCoverage()
    }

    // MARK: - Internals

    /// Records the server version (published + persisted) and re-derives the
    /// compatibility verdict from it. Passing nil clears both.
    private func storeServerVersion(_ version: ServerVersion?) {
        serverVersion = version
        serverCompatibility = ServerCompatibility.evaluate(version)
        let defaults = UserDefaults.standard
        if let version {
            defaults.set(version.description, forKey: Self.serverVersionKey)
        } else {
            defaults.removeObject(forKey: Self.serverVersionKey)
        }
    }

    private func establish(serverURL: String, token: String, tokenId: String?, user: AuthUser) async {
        // A different server or account invalidates cached responses from the
        // previous one — clear before any fetch below can warm the cache.
        let defaultsBefore = UserDefaults.standard
        let previousURL = defaultsBefore.string(forKey: Self.baseURLKey)
        let previousUsername = defaultsBefore.string(forKey: Self.usernameKey)
        let change = AccountChange.from(
            previousURL.map {
                AccountChange.Account(
                    id: defaultsBefore.string(forKey: Self.userIdKey),
                    username: previousUsername ?? "",
                    serverURL: $0
                )
            },
            to: AccountChange.Account(id: user.id, username: user.username, serverURL: serverURL)
        )
        if change != .same {
            // Nothing goes out while the old account's things are cleared
            // away: with a token swapped under Settings it is still signed in.
            for client in [apiClient, workoutManager?.apiClient] { await client?.endSession() }
            SyncPositions.startOver(change)
            // What was deleted before is not this account's business, and
            // another server gets the history as Health has it now.
            HealthRecordStore.shared.clear()
            if change == .otherAccount { DataConsent.forget() }
            if change.isAnotherAccount { await onAccountChange?() }
        }
        if previousURL != serverURL || previousUsername != user.username {
            await apiClient.clearCache()
        }

        forgetFallbackUnlessSameServer(as: serverURL)
        await configureClients(serverURL: serverURL, token: token)

        Keychain.set(token, for: Self.tokenKey)
        let defaults = UserDefaults.standard
        defaults.set(serverURL, forKey: Self.baseURLKey)
        if let tokenId {
            defaults.set(tokenId, forKey: Self.tokenIdKey)
        } else {
            defaults.removeObject(forKey: Self.tokenIdKey)
        }
        defaults.set(user.id, forKey: Self.userIdKey)
        defaults.set(user.username, forKey: Self.usernameKey)
        defaults.set(user.displayName, forKey: Self.displayNameKey)
        defaults.set(user.role, forKey: Self.roleKey)
        username = user.username
        displayName = user.displayName
        role = user.role

        // Before the app root starts reading Health: what the account shares
        // is taken over, and asked only when it never chose. When the server
        // doesn't say, it is asked again later (`settleWhatIsShared`).
        DataConsent.openQuestion()
        await DataConsentSync.settle(with: apiClient)
        asksWhatToShare = DataConsent.isQuestionDue()

        // An account that already has training plans is established — skip the
        // first-athlete onboarding for it. Decided before `isAuthenticated`
        // flips so the app root never flashes the onboarding branch. Best
        // effort: on failure the flag stays false and onboarding (skippable)
        // shows.
        if !defaults.bool(forKey: Self.onboardedKey),
           let plans = try? await apiClient.fetchAllPlans(), !plans.isEmpty {
            defaults.set(true, forKey: Self.onboardedKey)
        }

        self.serverURL = serverURL
        isAuthenticated = true
    }

    /// The fallback address (Settings → Sync) is a second route to one
    /// server: the one that was signed in to when it was entered. Signing
    /// out keeps it, so signing back in finds it still there. Signing in to
    /// another address has to forget it: otherwise the first request the new
    /// server is slow to answer goes to the old server's fallback with the
    /// new token, comes back 401, and that reads as a dead session and signs
    /// the app out again.
    ///
    /// "Another address" is any difference in scheme, host, port or path.
    /// The same server under another name is indistinguishable from another
    /// server here, and a fallback lost that way is typed in again, where
    /// one kept wrongly breaks the sign-in.
    private func forgetFallbackUnlessSameServer(as serverURL: String) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.alternativeURLKey) != nil,
              let previous = defaults.string(forKey: Self.baseURLKey), !previous.isEmpty,
              !Self.sameAddress(previous, serverURL) else { return }
        defaults.removeObject(forKey: Self.alternativeURLKey)
    }

    /// The account the phone is signed in to, or was last: signing out keeps
    /// who it was, since what the phone holds for it waits for its return.
    static var lastAccount: AccountChange.Account {
        let defaults = UserDefaults.standard
        return AccountChange.Account(
            id: defaults.string(forKey: userIdKey),
            username: defaults.string(forKey: usernameKey) ?? "",
            serverURL: defaults.string(forKey: baseURLKey) ?? ""
        )
    }

    /// Whether two base addresses name the same place, whatever the case of
    /// the host and with or without a trailing slash.
    nonisolated static func sameAddress(_ a: String, _ b: String) -> Bool {
        func parts(_ text: String) -> [String] {
            let url = normalizedURL(text)
            let scheme = url.scheme?.lowercased() ?? ""
            var path = url.path
            while path.hasSuffix("/") { path.removeLast() }
            return [scheme, url.host?.lowercased() ?? "", String(url.port ?? (scheme == "https" ? 443 : 80)), path]
        }
        return parts(a) == parts(b)
    }

    private func clearSession() {
        // The token goes from the live clients too, not only from the
        // Keychain: Health goes on waking the app, and what it reports must
        // not reach the server of an account that signed out. The cached
        // responses belong to the session that just ended.
        let clients = [apiClient, workoutManager?.apiClient].compactMap { $0 }
        Task { for client in clients { await client.endSession() } }

        // The status dot should not keep reporting on a connection that no
        // longer exists.
        ServerStatusMonitor.shared.reset()

        // Nor should the Home Screen widget keep showing this account's runs,
        // or the watch app.
        NextRunStore.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: NextRunStore.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: NextRunStore.raceWidgetKind)
        WatchLink.shared.send()
        // Nor a reminder name one of them.
        RunReminderScheduler.removeAll()
        // Nor the icon count its missed workouts.
        AppIconBadge.shared.show([])
        // Nor the paths of its runs stay on the phone.
        SameRouteStore.shared.clear()
        // Nor what its health readings were.
        HealthRecordStore.shared.clear()
        // Nor the plan of a phone that stood in for a server.
        StandInServer.signedOut(of: UserDefaults.standard.string(forKey: Self.baseURLKey))

        Keychain.delete(Self.tokenKey)
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.tokenIdKey)
        defaults.removeObject(forKey: Self.legacyKeyKey)
        // Reset onboarding so a different account signing in on this device is
        // evaluated fresh (an established account re-skips it via the plan
        // check on login).
        defaults.removeObject(forKey: Self.onboardedKey)
        // A note about the server that was put away was put away for that
        // server.
        defaults.removeObject(forKey: ServerCompatibility.putAwayNoteKey)
        // Keep serverURL + username to prefill the login form on the way back
        // in, and with the id to tell whether the next account is this one.
        displayName = ""
        role = ""
        asksWhatToShare = false
        isAuthenticated = false
    }

    private func configureClients(serverURL: String, token: String) async {
        let url = URL(string: serverURL) ?? URL(string: "https://localhost")!
        let alternative = Self.storedAlternativeURL
        await apiClient.configure(baseURL: url, alternativeURL: alternative, apiKey: token)
        workoutManager?.configure(
            serverURL: serverURL,
            alternativeURL: alternative?.absoluteString,
            apiKey: token
        )
    }

    /// A request found a stored http:// address answered over https by the
    /// same host, and the client that sent it has switched. Stores the https
    /// address in its place (server URL, fallback URL, or both) and hands it
    /// to the other client, so the redirect is paid for once rather than on
    /// every launch.
    private func adoptUpgradedURL(_ secure: URL, inPlaceOf old: URL) async {
        guard isAuthenticated else { return }
        let defaults = UserDefaults.standard
        var changed = false
        if URL(string: serverURL) == old {
            defaults.set(secure.absoluteString, forKey: Self.baseURLKey)
            serverURL = secure.absoluteString
            changed = true
        }
        if Self.storedAlternativeURL == old {
            defaults.set(secure.absoluteString, forKey: Self.alternativeURLKey)
            changed = true
        }
        guard changed else { return }
        await configureClients(serverURL: serverURL, token: Self.resolveCredentials().token)
    }

    /// Re-pushes the current configuration after the Settings fallback-URL
    /// field changes, so the new route applies without a sign-out.
    func applyAlternativeURL() async {
        guard isAuthenticated else { return }
        let creds = Self.resolveCredentials()
        await configureClients(serverURL: creds.serverURL, token: creds.token)
    }

    /// The optional fallback URL, normalized; nil when unset or not a
    /// complete address. The Settings field stores the raw text as typed (so
    /// editing round-trips), which is why this happens here at read time.
    static var storedAlternativeURL: URL? {
        UserDefaults.standard.string(forKey: alternativeURLKey).flatMap(fallbackURL)
    }

    /// The address typed as the fallback, or nil when it can't be one yet.
    /// Without a scheme it is taken as https, as at sign-in, but then it needs
    /// a dot or a port: "htt" is the start of a scheme, not a server.
    nonisolated static func fallbackURL(from raw: String) -> URL? {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = ["http://", "https://"].contains { typed.lowercased().hasPrefix($0) }
        guard hasScheme || (!typed.contains("://") && typed.contains(where: { $0 == "." || $0 == ":" })),
              !typed.contains(where: \.isWhitespace),
              let address = (hasScheme ? typed.split(separator: "/").dropFirst() : typed.split(separator: "/")[...]).first,
              let components = URLComponents(string: hasScheme ? typed : "https://\(typed)"),
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              let host = components.host, isCompleteHost(host),
              // "http:" without its slashes, and a colon with no port yet.
              hasScheme || !["http", "https"].contains(host.lowercased()),
              components.port.map({ (1...65535).contains($0) }) ?? !address.hasSuffix(":")
        else { return nil }
        return components.url
    }

    /// A name, or an IP address with all of its parts: "192.168.1" would be
    /// read as another machine's address.
    private nonisolated static func isCompleteHost(_ host: String) -> Bool {
        if host.hasPrefix("[") { return host.hasSuffix("]") }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ !$0.isEmpty }) else { return false }
        guard labels.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return true }
        return labels.count == 4 && labels.allSatisfy { Int($0).map { $0 <= 255 } ?? false }
    }

    // MARK: - Credential resolution (also runs one-time migration)

    /// Reads the current server URL + token, migrating a legacy pasted API key
    /// into the Keychain the first time. Safe to call repeatedly. Used by both
    /// the app init (to configure the client synchronously) and this store (to
    /// seed published state).
    static func resolveCredentials() -> (serverURL: String, token: String) {
        let defaults = UserDefaults.standard
        let serverURL = defaults.string(forKey: baseURLKey) ?? ""

        if Keychain.get(tokenKey) == nil,
           let legacy = defaults.string(forKey: legacyKeyKey), !legacy.isEmpty {
            // Migrate the previously pasted API key into the Keychain (doc §8).
            Keychain.set(legacy, for: tokenKey)
            defaults.removeObject(forKey: legacyKeyKey)
        }

        return (serverURL, Keychain.get(tokenKey) ?? "")
    }

    nonisolated static func normalizedURL(_ raw: String) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let withScheme = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"))
            ? trimmed
            : "https://\(trimmed)"
        return URL(string: withScheme) ?? URL(string: "https://localhost")!
    }
}
