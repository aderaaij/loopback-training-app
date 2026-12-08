//
//  ServerReach.swift
//  OpenHealthSync
//
//  What a server's address says about the network it is on, for the moment
//  nothing answers there. A server on a tailnet is silent in two cases that
//  look the same from here: Tailscale is off on this phone, or it is on and
//  the tailnet's access rules do not let this phone through. "Check your
//  VPN" covers the first and leaves someone who is plainly on the tailnet
//  with nothing to try, so the sign-in screen names both.
//
//  The dashboard says the same before a link is handed out
//  (`frontend/src/lib/reach.ts` in loopback-training-server), with the same
//  test of what counts as a Tailscale address.
//

import Foundation

nonisolated enum ServerReach {
    /// Whether `url` is a Tailscale name (`….ts.net`) or one of the addresses
    /// Tailscale hands out: 100.64.0.0/10, or its own IPv6 range.
    static func isTailnet(_ url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false)?.lowercased() else { return false }
        if host.hasSuffix(".ts.net") || host.hasPrefix("fd7a:115c:a1e0:") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 4, !parts.contains(nil), let first = parts[0], let second = parts[1] else {
            return false
        }
        return first == 100 && (64...127).contains(second)
    }

    /// What to check when nothing answered at a Tailscale address, or nil for
    /// any other address. Names the port because that is what a rule on the
    /// tailnet is written for.
    static func tailnetAdvice(for url: URL) -> String? {
        guard isTailnet(url) else { return nil }
        let port = url.port ?? (url.scheme?.lowercased() == "http" ? 80 : 443)
        // The port goes in as text: as a number, 8443 would come out with a
        // thousands separator.
        return String(
            localized: "It is a Tailscale address, so check that this phone has Tailscale installed, signed in and switched on. If it has, whoever runs the tailnet has to allow this phone to reach port \(String(port)).",
            comment: "Follows a sentence saying the server could not be reached; “It” is the server's address. The placeholder is a port number, as in 8443. A tailnet is a private Tailscale network."
        )
    }
}
