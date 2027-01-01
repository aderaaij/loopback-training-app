//
//  WhatsNew.swift
//  OpenHealthSync
//
//  What a version of the app brought, in a few lines: told once, on the
//  first open after an update, and kept under Settings → About to read
//  again. Someone who installs the app new is told nothing, since to them
//  all of it is new.
//

import Foundation

/// The news of one version.
nonisolated struct WhatsNew: Identifiable, Equatable, Sendable {
    /// The version that brought it, as the App Store names it: "1.1".
    let version: String
    let items: [Item]

    var id: String { version }

    /// One thing a person will notice: a symbol, a name and a sentence.
    ///
    /// The words are kept as the catalog's entries and read where they are
    /// shown, so that a test can read them in every language.
    struct Item: Identifiable, Equatable, Sendable {
        /// Its own within the version, and never shown.
        let id: String
        /// An SF Symbol.
        let symbol: String
        let title: LocalizedStringResource
        let text: LocalizedStringResource
        /// About something only a server offers, so left out without one.
        var needsServer = false
    }

    /// The items for this phone: without a server, those that need none.
    func items(hasServer: Bool) -> [Item] {
        hasServer ? items : items.filter { !$0.needsServer }
    }
}

// MARK: - The news

nonisolated extension WhatsNew {
    /// Every version that had something to tell. A version of fixes has no
    /// entry, and an update to it tells nothing.
    ///
    /// Three or four items a version, in the words its text on the App Store
    /// has (`AppStore/listing.md`): both tell the same news. At least one
    /// of them needs no server.
    static let all: [WhatsNew] = [
        WhatsNew(version: "1.1", items: [
            Item(
                id: "without-a-server",
                symbol: "iphone",
                title: LocalizedStringResource("Loopback without a server", comment: "What's New, version 1.1: the name of a piece of news."),
                text: LocalizedStringResource("The first screen now offers two ways in: set up with your own Loopback Server, or try without one.", comment: "What's New, version 1.1, under “Loopback without a server”. The two ways are the buttons “Set Up with a Server” and “Try Without a Server”.")
            ),
            Item(
                id: "optional-runs",
                symbol: "circle.dashed",
                title: LocalizedStringResource("Optional runs", comment: "What's New, version 1.1: the name of a piece of news."),
                text: LocalizedStringResource("A run your coach planned as optional says so, and leaving it out doesn't count as missed.", comment: "What's New, version 1.1, under “Optional runs”.")
            ),
            Item(
                id: "race-countdown",
                symbol: "flag.checkered",
                title: LocalizedStringResource("Race Countdown widget", comment: "What's New, version 1.1: the name of a piece of news. Race Countdown is the widget's name."),
                text: LocalizedStringResource("Choose the race to count down to, under Edit Widget.", comment: "What's New, version 1.1, under “Race Countdown widget”. Edit Widget is what iOS calls the menu entry on a widget.")
            ),
            Item(
                id: "workouts-sent",
                symbol: "arrow.triangle.2.circlepath",
                title: LocalizedStringResource("Workouts sent", comment: "What's New, version 1.1: the name of a piece of news."),
                text: LocalizedStringResource("Settings → Sync shows how many of your workouts this phone has sent.", comment: "What's New, version 1.1, under “Workouts sent”. Settings and Sync are the names of the app's own pages."),
                needsServer: true
            ),
        ]),
    ]
}

// MARK: - When it is told

nonisolated extension WhatsNew {
    /// Where the phone keeps the version whose news it was last told, or
    /// the one it started with.
    static let toldKey = "whatsNewToldVersion"

    /// The last version that kept no such record. A phone that had the app
    /// before the record is taken to come from this one: which version it
    /// really had is not known, and what it may have lived with for weeks is
    /// not told as news.
    static let lastVersionWithoutRecord = "1.1"

    /// As the app comes to the front: a phone without a record gets one. On
    /// a new install it is the version that runs, so that nothing is news
    /// there.
    static func noteStart(
        usedBefore: Bool, version: String = AppIdentity.version, defaults: UserDefaults = .standard
    ) {
        guard defaults.string(forKey: toldKey) == nil else { return }
        defaults.set(usedBefore ? lastVersionWithoutRecord : version, forKey: toldKey)
    }

    /// The news to tell now: the newest the running version has, when this
    /// phone hasn't been told it. Nil on nearly every launch.
    static func due(
        version: String = AppIdentity.version, defaults: UserDefaults = .standard, among entries: [WhatsNew] = all
    ) -> WhatsNew? {
        // Without a record nobody said whether the install is new.
        guard let told = defaults.string(forKey: toldKey),
              let newest = latest(version: version, among: entries),
              number(newest.version) > number(told)
        else { return nil }
        return newest
    }

    /// The news was on screen: nothing up to the version that runs is news
    /// any more.
    static func noteTold(version: String = AppIdentity.version, defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: toldKey)
    }

    /// The newest news the running version has, which Settings keeps within
    /// reach. An entry written for a version still to come waits for it.
    static func latest(version: String = AppIdentity.version, among entries: [WhatsNew] = all) -> WhatsNew? {
        entries
            .filter { number($0.version) <= number(version) }
            .max { number($0.version) < number($1.version) }
    }

    /// The app's versions are numbered as the server's are, so they compare
    /// the same way: 1.10 comes after 1.9, and 1.1 is 1.1.0.
    private static func number(_ version: String) -> ServerVersion {
        ServerVersion(version) ?? ServerVersion(0, 0, 0)
    }

    #if DEBUG
    /// For trying the sheet: the next launch tells the newest news again.
    static func tellAgain(defaults: UserDefaults = .standard) {
        defaults.set("0", forKey: toldKey)
    }
    #endif
}
