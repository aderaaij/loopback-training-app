//
//  WithoutServer.swift
//  OpenHealthSync
//
//  Loopback without a server: the plan is kept on the phone, and the app's
//  requests are answered from there. The app signs in to an address that
//  exists nowhere, and everything else goes on as it does with a server.
//
//  This folder is the whole of it. What the rest of the app knows is
//  `StandInServer`, and the one call that registers this.
//

import Foundation

nonisolated enum WithoutServer {
    static let host = "on-this-phone.invalid"
    static let address = "https://\(host)"
    /// What the app sends as its token. Nothing checks it: the requests never
    /// leave the app.
    static let token = "on-this-phone"

    static let store = PhoneStore(
        file: URL.applicationSupportDirectory.appending(path: "WithoutServer/store.json")
    )

    /// Before the app reads who is signed in: a phone that is signed in here
    /// asks its first questions as it starts.
    static func register() {
        let routes = PhoneRoutes(store: store)
        StandInServer.register(StandInServer(
            host: host,
            answer: { try await routes.answer($0) },
            forget: { try? await store.delete() }
        ))
    }

    static func isAddress(_ url: String) -> Bool {
        URL(string: url)?.host()?.lowercased() == host
    }

    /// Takes the place of the plan from before, if there was one.
    static func take(_ file: PlanFile, now: Date = Date()) async throws {
        try await store.replace(plan: file.plan, sessions: file.sessions, now: now)
    }
}
