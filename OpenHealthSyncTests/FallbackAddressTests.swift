//
//  FallbackAddressTests.swift
//  OpenHealthSyncTests
//
//  Which texts in the fallback server field (Settings, Sync) are an address
//  the app can use (API/SessionStore.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct FallbackAddressTests {
    @Test(arguments: [
        ("http://192.168.1.20:8000", "http://192.168.1.20:8000"),
        ("  https://coach.example.com/loopback \n", "https://coach.example.com/loopback"),
        ("http://nas:8000", "http://nas:8000"),
        ("http://nas", "http://nas"),
        ("http://[fd00::20]:8000", "http://[fd00::20]:8000"),
        // Without a scheme, as at sign-in.
        ("coach.example.com", "https://coach.example.com"),
        ("nas:8443", "https://nas:8443"),
    ])
    func completeAddresses(typed: String, used: String) {
        #expect(SessionStore.fallbackURL(from: typed)?.absoluteString == used)
    }

    @Test(arguments: [
        "", "  ", "h", "http", "http:", "http:/", "http://", "https://",
        "http://1", "http://192.168", "http://192.168.1", "http://192.168.1.", "http://192.168.1.300",
        "http://nas:", "http://nas:80000", "http://coach.", "http://.com", "nas",
        "ftp://nas.example.com", "http://my nas", "http://someone@nas.example.com", "http://nas.example.com?a=b",
    ])
    func notAnAddressYet(typed: String) {
        #expect(SessionStore.fallbackURL(from: typed) == nil)
    }
}
