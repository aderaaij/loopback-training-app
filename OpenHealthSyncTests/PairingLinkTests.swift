//
//  PairingLinkTests.swift
//  OpenHealthSyncTests
//
//  The link in the dashboard's QR code (API/PairingLink.swift). The server's
//  dashboard writes it in `frontend/src/lib/phonePairing.ts`:
//
//      https://loopback.ardenlab.dev/connect/#server=…&user=…&code=…
//
//  with each value passed through JavaScript's encodeURIComponent. A link
//  carries a live code and decides which server a phone uploads health data
//  to, so what is refused matters as much as what is read.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct PairingLinkTests {
    /// A code as the server makes them: `secrets.token_urlsafe(32)`, 43
    /// characters of letters, digits, "-" and "_".
    private let code = "q3ZxT9-e_Vb1LkR7yUo2NnA5sDfGhJ8wPcM4iXtB6-E"

    /// JavaScript's encodeURIComponent: everything but these is escaped.
    private func encodeURIComponent(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// The link as the dashboard builds it.
    private func link(server: String = "https://run.example.com:8443", user: String = "sofia", code: String? = nil) -> String {
        "https://loopback.ardenlab.dev/connect/#server=\(encodeURIComponent(server))"
            + "&user=\(encodeURIComponent(user))&code=\(encodeURIComponent(code ?? self.code))"
    }

    // MARK: - What is read

    @Test func readsTheDashboardsLink() throws {
        let parsed = try #require(PairingLink(link()))
        #expect(parsed.serverURL == URL(string: "https://run.example.com:8443"))
        #expect(parsed.username == "sofia")
        #expect(parsed.code == code)
        #expect(parsed.displayAddress == "https://run.example.com:8443")
    }

    @Test func theServerAddressArrivesPercentEncoded() throws {
        let text = link()
        // The dashboard escapes ":" and "/" inside the value.
        #expect(text.contains("server=https%3A%2F%2Frun.example.com%3A8443"))
        #expect(PairingLink(text) != nil)
    }

    @Test func readsTheSameLinkOpenedByTheSystem() throws {
        let url = try #require(URL(string: link()))
        #expect(PairingLink(url: url) == PairingLink(link()))
        #expect(PairingLink(url: url) != nil)
    }

    @Test func theOrderOfTheValuesDoesNotMatter() {
        let reordered = "https://loopback.ardenlab.dev/connect/#code=\(code)&server=https%3A%2F%2Frun.example.com%3A8443&user=sofia"
        #expect(PairingLink(reordered) == PairingLink(link()))
        #expect(PairingLink(reordered) != nil)
    }

    @Test func acceptsThePathWithOrWithoutItsSlash() {
        let noSlash = link().replacingOccurrences(of: "/connect/#", with: "/connect#")
        #expect(PairingLink(noSlash) == PairingLink(link()))
        #expect(PairingLink(noSlash) != nil)
    }

    @Test func hostAndSchemeAreReadWithoutRegardToCase() {
        let shouted = link().replacingOccurrences(of: "https://loopback.ardenlab.dev", with: "HTTPS://Loopback.ArdenLab.dev")
        #expect(PairingLink(shouted) != nil)
    }

    @Test func surroundingWhitespaceIsIgnored() {
        #expect(PairingLink("  \(link())\n") == PairingLink(link()))
        #expect(PairingLink("  \(link())\n") != nil)
    }

    @Test func aUsernameKeepsItsOwnSpelling() throws {
        // A name with characters that mean something in a link.
        let parsed = try #require(PairingLink(link(user: "José & Ana+1=2")))
        #expect(parsed.username == "José & Ana+1=2")
    }

    @Test func aUsernameIsTrimmed() throws {
        let parsed = try #require(PairingLink(link(user: " sofia ")))
        #expect(parsed.username == "sofia")
    }

    @Test func aPlainHTTPServerIsAllowed() throws {
        // Self-hosted servers on a home network or a tailnet often are.
        let parsed = try #require(PairingLink(link(server: "http://192.168.1.20:8001")))
        #expect(parsed.serverURL.absoluteString == "http://192.168.1.20:8001")
    }

    @Test func theServerAddressLosesTrailingSlashesQueryAndFragment() throws {
        let slashes = try #require(PairingLink(link(server: "https://run.example.com/loopback//")))
        #expect(slashes.serverURL.absoluteString == "https://run.example.com/loopback")
        #expect(slashes.displayAddress == "https://run.example.com/loopback")

        let extras = try #require(PairingLink(link(server: "https://run.example.com/?next=/admin#top")))
        #expect(extras.serverURL.absoluteString == "https://run.example.com")
    }

    @Test func theServersSchemeIsLowercased() throws {
        let parsed = try #require(PairingLink(link(server: "HTTPS://run.example.com")))
        #expect(parsed.serverURL.scheme == "https")
    }

    // MARK: - What is refused

    @Test(arguments: ["server", "user", "code"])
    func aLinkMissingOneOfItsThreeValuesIsRefused(missing: String) {
        let values = [
            "server": "https%3A%2F%2Frun.example.com",
            "user": "sofia",
            "code": code,
        ]
        let fragment = values.filter { $0.key != missing }.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "&")
        #expect(PairingLink("https://loopback.ardenlab.dev/connect/#\(fragment)") == nil)
        // The same three, all present, do read: the refusal is for the gap.
        let whole = values.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "&")
        #expect(PairingLink("https://loopback.ardenlab.dev/connect/#\(whole)") != nil)
    }

    @Test func emptyValuesAreRefused() {
        #expect(PairingLink(link(code: "")) == nil)
        #expect(PairingLink(link(user: "")) == nil)
        #expect(PairingLink(link(user: "   ")) == nil)
        #expect(PairingLink(link(server: "")) == nil)
    }

    @Test func valuesBeforeTheHashAreNotRead() {
        // A query would be sent to the site; the dashboard never writes one.
        let asQuery = link().replacingOccurrences(of: "/connect/#", with: "/connect/?")
        #expect(PairingLink(asQuery) == nil)
        #expect(PairingLink("https://loopback.ardenlab.dev/connect/") == nil)
    }

    @Test func anotherHostIsRefused() {
        #expect(PairingLink(link().replacingOccurrences(of: "loopback.ardenlab.dev", with: "loopback.example.com")) == nil)
        #expect(PairingLink(link().replacingOccurrences(of: "loopback.ardenlab.dev", with: "evil.loopback.ardenlab.dev")) == nil)
        #expect(PairingLink(link().replacingOccurrences(of: "loopback.ardenlab.dev", with: "loopback.ardenlab.dev.example.com")) == nil)
    }

    @Test func anythingButHTTPSOnTheUsualPortIsRefused() {
        #expect(PairingLink(link().replacingOccurrences(of: "https://loopback", with: "http://loopback")) == nil)
        #expect(PairingLink(link().replacingOccurrences(of: "ardenlab.dev/", with: "ardenlab.dev:8443/")) == nil)
        // Port 443 spelled out is the same address.
        #expect(PairingLink(link().replacingOccurrences(of: "ardenlab.dev/", with: "ardenlab.dev:443/")) != nil)
    }

    @Test func aLinkWithSignInDetailsIsRefused() {
        #expect(PairingLink(link().replacingOccurrences(of: "https://loopback", with: "https://someone@loopback")) == nil)
        #expect(PairingLink(link().replacingOccurrences(of: "https://loopback", with: "https://someone:secret@loopback")) == nil)
    }

    @Test func anotherPageOfTheSiteIsRefused() {
        #expect(PairingLink(link().replacingOccurrences(of: "/connect/", with: "/privacy/")) == nil)
        #expect(PairingLink(link().replacingOccurrences(of: "/connect/", with: "/connect/more/")) == nil)
        #expect(PairingLink(link().replacingOccurrences(of: "/connect/", with: "/")) == nil)
    }

    @Test func otherCodesAndLinksAreNotPairingLinks() {
        #expect(PairingLink("") == nil)
        #expect(PairingLink("WIFI:T:WPA;S:home;P:password;;") == nil)
        #expect(PairingLink("https://example.com/") == nil)
        // The app's own URL scheme, which calendar entries use, never
        // carries a code: any app can claim a scheme.
        #expect(PairingLink("loopbacktraining://connect#server=https%3A%2F%2Frun.example.com&user=sofia&code=\(code)") == nil)
    }

    @Test func aServerAddressThatIsNotOneIsRefused() {
        #expect(PairingLink(link(server: "run.example.com")) == nil)
        #expect(PairingLink(link(server: "ftp://run.example.com")) == nil)
        #expect(PairingLink(link(server: "https://")) == nil)
        #expect(PairingLink(link(server: "https://user:pass@run.example.com")) == nil)
        #expect(PairingLink(link(server: "javascript:alert(1)")) == nil)
    }

    @Test func overlongValuesAreRefused() {
        // The server refuses a code over 200 characters, so the app does too.
        #expect(PairingLink(link(code: String(repeating: "a", count: 200))) != nil)
        #expect(PairingLink(link(code: String(repeating: "a", count: 201))) == nil)
        #expect(PairingLink(link(user: String(repeating: "u", count: 64))) != nil)
        #expect(PairingLink(link(user: String(repeating: "u", count: 65))) == nil)
    }
}
