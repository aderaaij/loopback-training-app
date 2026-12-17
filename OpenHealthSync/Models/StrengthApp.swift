//
//  StrengthApp.swift
//  OpenHealthSync
//
//  The app the athlete logs strength training in, when they say so in
//  Settings. Loopback never talks to that app: the server tells the coach
//  which app it is, and the coach reads the sets, reps and weights through
//  that app's own connector in the same assistant. A strength workout the
//  server finds to be from it is then offered the sentence that asks the
//  coach to go through it (`AnalysisAsk`).
//
//  The choice belongs to the account (`/api/me/strength-app`, see
//  `StrengthAppSync`); `@AppStorage` holds this device's copy.
//

import Foundation
import os

nonisolated enum StrengthApp: String, CaseIterable, Identifiable, Sendable {
    case hevy

    /// `@AppStorage` key. Absent until a choice is made here or adopted from
    /// the account; an empty string is the choice of no app.
    static let storageKey = "strengthApp"

    var id: String { rawValue }

    /// The app's own name, the same in every language.
    var name: String {
        switch self {
        case .hevy: "Hevy"
        }
    }

    /// The choice of no app, as Settings names it.
    static var noneLabel: String {
        String(localized: "strengthApp.none", defaultValue: "None",
               comment: "Choice of strength app in Settings: the athlete logs strength training in none of the apps listed.")
    }
}

/// Body of `GET` and `PUT /api/me/strength-app`. Null is a choice too: the
/// athlete uses none of the apps. `updatedAt` tells it apart from nobody
/// having chosen, which is null as well.
nonisolated struct StrengthAppPayload: Codable, Sendable {
    /// The app's wire value, or null for none.
    let strengthApp: String?
    /// When the choice was last made; null while nobody ever made one. The
    /// server stamps it, so it is never sent.
    let updatedAt: String?

    init(_ app: StrengthApp?) {
        strengthApp = app?.rawValue
        updatedAt = nil
    }

    /// The chosen app. Nil for none, and for an app this build doesn't know,
    /// which a newer server may hold.
    var app: StrengthApp? { strengthApp.flatMap(StrengthApp.init(rawValue:)) }

    /// The account holds a choice, none included.
    var isChosen: Bool { updatedAt != nil || strengthApp != nil }

    enum CodingKeys: String, CodingKey {
        case strengthApp, updatedAt
    }

    /// Writes the null for none, which the synthesized encoder would leave
    /// out, and nothing else.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(strengthApp, forKey: .strengthApp)
    }
}

/// Keeps this device's strength app in step with the account's.
///
/// As with the units (`UnitsSync`), the server wins once it holds a choice,
/// and until then this device offers its own, if the athlete made one here.
/// Unlike the units, none is a choice that is sent too, and there is no
/// default to offer.
///
/// Only the athlete's own change in Settings is sent (`push`). Adopting the
/// account's choice is not, so an app that a newer build chose, which this
/// build reads as none, stays on the account.
///
/// Every failure is silent. A server that predates the endpoint, or no
/// network, leaves the local choice exactly as it was.
enum StrengthAppSync {
    /// Launch and foreground: adopt the account's choice, or offer ours.
    static func reconcile(with client: WorkoutAPIClient) async {
        let defaults = UserDefaults.standard
        do {
            let remote = try await client.fetchStrengthApp()
            let local = defaults.string(forKey: StrengthApp.storageKey)
            if remote.isChosen {
                let adopted = remote.app?.rawValue ?? ""
                if adopted != local {
                    defaults.set(adopted, forKey: StrengthApp.storageKey)
                }
            } else if let local {
                try await client.sendStrengthApp(StrengthApp(rawValue: local))
            }
        } catch {
            AppLog.sync.info("Strength app sync skipped: \(String(describing: error), privacy: .public)")
        }
    }

    /// The athlete changed the choice in Settings.
    static func push(_ app: StrengthApp?, with client: WorkoutAPIClient) async {
        do {
            try await client.sendStrengthApp(app)
        } catch {
            AppLog.sync.info("Strength app push failed: \(String(describing: error), privacy: .public)")
        }
    }
}
