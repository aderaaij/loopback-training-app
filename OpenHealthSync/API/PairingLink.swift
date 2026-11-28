//
//  PairingLink.swift
//  OpenHealthSync
//
//  What the QR code in the server's dashboard carries (Settings → Connect the
//  iPhone app): the server's address, the account, and a code that works
//  once, for a few minutes. The app trades the code for a token of its own, so
//  signing in takes no typing. The server's half is `backend/app/pairing.py`,
//  and the dashboard builds the link in `frontend/src/lib/phonePairing.ts`:
//  the two sides have to agree on its shape.
//
//      https://loopback.ardenlab.dev/connect/#server=https%3A%2F%2Fhost%3A8443&user=arden&code=…
//
//  The link is on the app's own site, not on the app's URL scheme, because
//  it carries a live code. iOS hands a scheme to any app that claims it, so
//  another app on the phone could register `loopbacktraining` and be given
//  the code. A link on a domain goes only to the app that domain vouches for
//  (the associated-domains entitlement here, and the site's
//  `/.well-known/apple-app-site-association`). Without the app installed it
//  opens a page on the site that says how to get it.
//
//  The three values sit after the `#`, which a browser keeps to itself: when
//  that page is loaded, the site is not sent the server's address or the code.
//
//  The account is there so the athlete can be asked "connect as … to …?"
//  before anything is sent. On a server with several athletes the address
//  alone does not say whose code this is, and a phone signed in to the wrong
//  account would upload its owner's health data into it. A link can claim any
//  name, so `SessionStore.connect` holds the server's answer to it.
//
//  The same link reaches the app two ways: read by the scanner on the sign-in
//  screen, or opened by the system (the Camera app, or a tap in the dashboard
//  on the phone itself).
//

import Foundation

nonisolated struct PairingLink: Equatable, Sendable {
    /// The server's base address, as the phone should reach it.
    let serverURL: URL
    /// The account the code is said to be for, as the server spells it.
    let username: String
    let code: String

    /// Where the link lives. The same host is in the entitlements file, and
    /// the path is in the site's apple-app-site-association.
    private static let host = "loopback.ardenlab.dev"
    private static let path = "/connect"
    /// The server refuses anything longer; a real code is 43 characters.
    private static let maxCodeLength = 200
    /// Twice what the server allows a username to be.
    private static let maxUsernameLength = 64

    /// Reads a link, or returns nil for anything that isn't one: another QR
    /// code, this app's own calendar links, a link with a part missing.
    init?(_ text: String) {
        guard let components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == Self.host,
              components.port == nil || components.port == 443,
              components.user == nil, components.password == nil,
              components.path == Self.path || components.path == Self.path + "/",
              let fragment = components.percentEncodedFragment else {
            return nil
        }
        // The part after the # is written like a query, and read as one.
        var values = URLComponents()
        values.percentEncodedQuery = fragment
        func value(_ name: String) -> String? {
            values.queryItems?.first { $0.name == name }?.value
        }
        guard let code = value("code"), !code.isEmpty, code.count <= Self.maxCodeLength,
              let username = value("user")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !username.isEmpty, username.count <= Self.maxUsernameLength,
              let server = value("server"), let serverURL = Self.serverURL(from: server) else {
            return nil
        }
        self.serverURL = serverURL
        self.username = username
        self.code = code
    }

    init?(url: URL) {
        self.init(url.absoluteString)
    }

    /// The address to show before connecting: no trailing slash.
    var displayAddress: String {
        WorkoutAPIClient.displayString(serverURL)
    }

    /// An http(s) address with a host and nothing a server address has no
    /// use for: sign-in details, a query, a fragment.
    private static func serverURL(from text: String) -> URL? {
        guard var components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else {
            return nil
        }
        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        return components.url
    }
}
