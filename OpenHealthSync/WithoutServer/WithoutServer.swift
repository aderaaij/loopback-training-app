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

    /// Whether the app offers the mode: its way in on the sign-in screen,
    /// and the address it answers for. The one switch: with it off a build
    /// shows none of the mode and answers for no address.
    static let isOffered = true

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

    /// The first day a session of a plan that goes on can be on: tomorrow.
    /// Today's session stays as the athlete has it.
    static func firstDay(now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    /// Goes on with the plan the athlete has, or takes its place
    /// (`PhoneStore.Contents.take`).
    @discardableResult
    static func take(_ file: PlanFile, now: Date = Date()) async throws -> PhoneStore.Taking {
        try await store.take(plan: file.plan, sessions: file.sessions, now: now, from: firstDay(now: now))
    }

    /// What taking it would do.
    static func taking(_ file: PlanFile, now: Date = Date()) async throws -> PhoneStore.Taking {
        try await store.read().taking(plan: file.plan, sessions: file.sessions, now: now, from: firstDay(now: now))
    }
}
