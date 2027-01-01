//
//  SiteLinkRow.swift
//  OpenHealthSync
//
//  The ways out of the app to a page of its website, and to its page on
//  the App Store.
//

import SwiftUI

/// A row that leaves the app for a page of its website or of the App Store,
/// with an arrow where a row that stays in the app has its chevron.
struct SiteLinkRow: View {
    let url: URL
    let systemImage: String
    let tint: Color
    let title: LocalizedStringKey
    let subtitle: String

    var body: some View {
        Link(destination: url) {
            HStack(spacing: LB.Space.md) {
                PreferenceRow(systemImage: systemImage, tint: tint, title: title, subtitle: subtitle)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.lbBody(.secondary, .semibold))
                    .foregroundStyle(LB.textMuted)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(.isLink)
    }
}

extension SiteLinkRow {
    /// The guide to setting up Loopback Server, as Settings has it with a
    /// server and without one.
    static var setupGuide: SiteLinkRow {
        SiteLinkRow(
            url: SiteLinks.setupGuide,
            systemImage: "server.rack",
            tint: LB.amber,
            title: "Server Setup Guide",
            subtitle: String(localized: "Installing & running Loopback Server", comment: "Under “Server Setup Guide” in Settings: what that page is about.")
        )
    }

    /// The App Store's page for a rating or a review. It is always there
    /// for whoever wants it; the app itself asks rarely (`RatingAsk`).
    static var rating: SiteLinkRow {
        SiteLinkRow(
            url: RatingAsk.storePage,
            systemImage: "star.fill",
            tint: LB.accent,
            title: "Rate Loopback",
            subtitle: String(localized: "Stars or a review on the App Store", comment: "Under “Rate Loopback” in Settings: what the athlete can leave on the app's page there.")
        )
    }
}

/// The guide to setting up Loopback Server as one line, for the screens a
/// person sees before they are signed in anywhere: the server is what they
/// may not have yet, and nothing else in the app says how to get one.
struct SetupGuideLink: View {
    var body: some View {
        Link(destination: SiteLinks.setupGuide) {
            HStack(spacing: LB.Space.xs) {
                Text("Server Setup Guide")
                Image(systemName: "arrow.up.right")
                    .accessibilityHidden(true)
            }
            .font(.lbBody(.secondary, .semibold))
        }
        .tint(LB.accent)
    }
}
