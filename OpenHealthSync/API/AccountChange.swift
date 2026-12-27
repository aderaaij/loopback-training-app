//
//  AccountChange.swift
//  OpenHealthSync
//
//  Whether a sign-in is the account this phone was signed in to before. The
//  phone keeps things that belong to one account: the runs on the watch, the
//  check-ins, and which workouts and health data that server already has.
//  Signing back in must keep them, and another account must not get them.
//

import Foundation

nonisolated enum AccountChange: Equatable {
    /// The account from before, or nothing to say it isn't.
    case same
    /// Another account, on the server from before as far as the app can tell.
    /// It can be somebody else's, so it never gets this phone's history
    /// without a question.
    case otherAccount
    /// The athlete's account on another server, which holds nothing this
    /// phone sent.
    case otherServer
    /// The same name at another address, after a build that didn't keep the
    /// id: a second way to the same server, or another one. The uploads
    /// start over, which costs time and nothing else.
    case sameNameElsewhere

    /// Whether what the phone keeps for the account has to go: its runs on
    /// the watch, and check-ins that may not have been sent yet. Only when
    /// it is certain that the account is another one.
    var isAnotherAccount: Bool { self == .otherAccount || self == .otherServer }

    /// An account as the phone remembers it.
    struct Account: Equatable {
        /// The server's own id for it. Nil when a build from before it was
        /// kept signed in, or when the account couldn't be read.
        let id: String?
        let username: String
        let serverURL: String
    }

    /// The id decides whether it is the same account. The name decides what
    /// another one is: a server holds a name once, so the same name under
    /// another id is on another server, or on one that was started over. The
    /// address can't say that, since one server can be reached at several.
    /// Another name can be anybody's, wherever it is.
    static func from(_ previous: Account?, to next: Account) -> AccountChange {
        guard let previous, !previous.serverURL.isEmpty else { return .same }
        // To or from the phone standing in for a server: the athlete's own
        // runs, and nothing of them has been sent where they are going.
        if StandInServer.isAddress(previous.serverURL) != StandInServer.isAddress(next.serverURL) { return .otherServer }
        let sameAddress = SessionStore.sameAddress(previous.serverURL, next.serverURL)

        if let old = previous.id, let new = next.id, old.caseInsensitiveCompare(new) == .orderedSame {
            return .same
        }
        guard !previous.username.isEmpty, !next.username.isEmpty else {
            return sameAddress ? .same : .otherAccount
        }
        guard previous.username.caseInsensitiveCompare(next.username) == .orderedSame else { return .otherAccount }
        if previous.id != nil, next.id != nil { return .otherServer }
        return sameAddress ? .same : .sameNameElsewhere
    }
}
