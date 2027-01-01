//
//  RatingAsk.swift
//  OpenHealthSync
//
//  When the app asks for a rating on the App Store, and the link to the
//  store's page that Settings has.
//

import Foundation

/// The App Store's own question for a rating, asked rarely and at a moment
/// when the app has just done what it is for: the athlete closes the page of
/// a workout that counted for a planned session. Not before five such
/// workouts, not within two weeks of the first, once for a version of the
/// app, and with four months between two asks.
///
/// iOS has limits of its own on top of these (three times a year, and never
/// for someone who switched the question off), and doesn't tell whether it
/// showed anything. So what is kept here is that the app asked, not that
/// the athlete saw it.
nonisolated struct RatingAsk: Codable, Equatable, Sendable {
    /// The workouts counted so far, each once: the ones that counted for a
    /// session and whose page the athlete opened. No more are kept than it
    /// takes to ask.
    private(set) var workouts: [UUID] = []
    /// When the first of them was counted.
    private(set) var firstCounted: Date?
    /// The last time the app asked, and the version of the app that did.
    private(set) var asked: Date?
    private(set) var askedVersion: String?

    /// How many workouts that counted for a session it takes.
    static let workoutsNeeded = 5
    /// How long after the first of them the app waits.
    static let wait: TimeInterval = 14 * 24 * 60 * 60
    /// How long the app leaves between two asks, whatever the version.
    static let rest: TimeInterval = 120 * 24 * 60 * 60

    mutating func count(_ workout: UUID, now: Date) {
        if firstCounted == nil { firstCounted = now }
        guard workouts.count < Self.workoutsNeeded, !workouts.contains(workout) else { return }
        workouts.append(workout)
    }

    /// Whether this is a moment to ask, for the version of the app that
    /// runs.
    func isDue(version: String, now: Date) -> Bool {
        guard workouts.count >= Self.workoutsNeeded,
              let firstCounted, now.timeIntervalSince(firstCounted) >= Self.wait,
              askedVersion != version
        else { return false }
        if let asked, now.timeIntervalSince(asked) < Self.rest { return false }
        return true
    }

    mutating func noteAsked(version: String, now: Date) {
        asked = now
        askedVersion = version
    }
}

// MARK: - On this phone

nonisolated extension RatingAsk {
    static let storageKey = "ratingAsk"

    /// What this phone has kept; nothing yet, or something that can't be
    /// read, is a fresh start.
    static func kept(in defaults: UserDefaults = .standard) -> RatingAsk {
        guard let data = defaults.data(forKey: storageKey),
              let kept = try? JSONDecoder().decode(RatingAsk.self, from: data)
        else { return RatingAsk() }
        return kept
    }

    func keep(in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    /// Counts a workout that counted for a session.
    static func count(_ workout: UUID, now: Date = .now, defaults: UserDefaults = .standard) {
        var ask = kept(in: defaults)
        let before = ask
        ask.count(workout, now: now)
        if ask != before { ask.keep(in: defaults) }
    }

    /// True when this is a moment to ask, and then the ask is on record as
    /// made: the answer is true once.
    static func takeTurn(version: String = appVersion, now: Date = .now, defaults: UserDefaults = .standard) -> Bool {
        var ask = kept(in: defaults)
        guard ask.isDue(version: version, now: now) else { return false }
        ask.noteAsked(version: version, now: now)
        ask.keep(in: defaults)
        return true
    }

    /// The version of the app that runs, as the App Store names it.
    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    /// The App Store's page of the app, opened where a rating or a review
    /// is written. It is the page of the app from the App Store, also in a
    /// build that is Loopback Dev.
    static let storePage = URL(string: "https://apps.apple.com/app/id6833410252?action=write-review")!
}
