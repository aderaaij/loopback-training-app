//
//  StandInServer.swift
//  OpenHealthSync
//
//  Lets a part of the app answer the requests to one address itself, where a
//  server would. With nothing registered, which is how it is for an athlete
//  with a server, nothing here does anything.
//

import Foundation
import SwiftUI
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

// MARK: - What a screen may ask

extension StandInServer {
    /// What `hasServer` is to a screen, for code that is no view: an action
    /// for Siri answers by it. False while the address the app is signed in
    /// to is answered here.
    @MainActor static var hasServer: Bool {
        !isAddress(UserDefaults.standard.string(forKey: SessionStore.baseURLKey) ?? "")
    }
}

nonisolated private struct HasServerKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False while a part of the app answers in a server's place. A screen
    /// reads it for one thing only: to leave out what nothing but a server
    /// can offer, or a sentence that would be untrue without one. It never
    /// does anything differently for an athlete with a server.
    nonisolated var hasServer: Bool {
        get { self[HasServerKey.self] }
        set { self[HasServerKey.self] = newValue }
    }
}
