//
//  AlertRebuild.swift
//  OpenHealthSync
//
//  Whether the runs on the watch are still to be rebuilt for a changed
//  distance or pace alert setting. Kept between launches, so that a change
//  made while the server can't be reached reaches the watch with a later
//  sync.
//

import Foundation

nonisolated enum AlertRebuild {
    private static let key = "alertRebuildOwed"

    /// A setting changed. Each change is another one to do.
    static func owe(in defaults: UserDefaults = .standard) {
        defaults.set(UUID().uuidString, forKey: key)
    }

    /// The change that is still to reach the watch, if any.
    static func owed(in defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: key)
    }

    /// Every run was rebuilt for `change`. A setting changed again
    /// meanwhile is still to be done.
    static func settle(_ change: String, in defaults: UserDefaults = .standard) {
        if owed(in: defaults) == change { forget(in: defaults) }
    }

    static func forget(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
