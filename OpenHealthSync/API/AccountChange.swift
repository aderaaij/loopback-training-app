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
    /// Somebody else's account, or another of the athlete's own, on the
    /// server from before.
    case otherAccount
    /// An account on another server, which holds nothing this phone sent.
    case otherServer

    /// An account as the phone remembers it.
    struct Account: Equatable {
        /// The server's own id for it. Nil when a build from before it was
        /// kept signed in, or when the account couldn't be read.
        let id: String?
        let username: String
        let serverURL: String
    }

    /// The id decides. One server can be reached at several addresses, and a
    /// server set up anew has the same address and usually the same name
    /// with another id behind them. Without two ids to compare, another name
    /// means another account; another address alone says nothing.
    static func from(_ previous: Account?, to next: Account) -> AccountChange {
        guard let previous, !previous.serverURL.isEmpty else { return .same }
        let sameAddress = SessionStore.sameAddress(previous.serverURL, next.serverURL)

        if let old = previous.id, let new = next.id {
            if old.caseInsensitiveCompare(new) == .orderedSame { return .same }
            // The same name at the same address under a new id: the server
            // was started over, so it is a new one.
            let sameName = previous.username.caseInsensitiveCompare(next.username) == .orderedSame
            return sameAddress && !sameName ? .otherAccount : .otherServer
        }
        guard !previous.username.isEmpty, !next.username.isEmpty,
              previous.username.caseInsensitiveCompare(next.username) != .orderedSame
        else { return .same }
        return sameAddress ? .otherAccount : .otherServer
    }
}
