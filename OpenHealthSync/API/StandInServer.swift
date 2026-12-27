//
//  StandInServer.swift
//  OpenHealthSync
//
//  Lets a part of the app answer the requests to one address itself, where a
//  server would. With nothing registered, which is how it is for an athlete
//  with a server, nothing here does anything.
//

import Foundation
import Synchronization

nonisolated struct StandInServer: Sendable {
    /// A name under `.invalid`, which never resolves: a request that got
    /// past the app would reach nobody.
    let host: String
    let answer: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    /// The athlete signed out of it, and what it kept for them goes.
    let forget: @Sendable () async -> Void

    private static let registered = Mutex<[String: StandInServer]>([:])

    static func register(_ standIn: StandInServer) {
        registered.withLock { $0[standIn.host.lowercased()] = standIn }
    }

    static func remove(host: String) {
        registered.withLock { $0[host.lowercased()] = nil }
    }

    /// The one that answers for this address, if one does.
    static func at(_ url: URL?) -> StandInServer? {
        guard let host = url?.host()?.lowercased() else { return nil }
        return registered.withLock { $0[host] }
    }

    static func isAddress(_ url: String) -> Bool {
        at(URL(string: url)) != nil
    }

    /// The session at this address ended.
    static func signedOut(of url: String?) {
        guard let url, let standIn = at(URL(string: url)) else { return }
        Task { await standIn.forget() }
    }
}
