//
//  SiteLinks.swift
//  OpenHealthSync
//
//  The pages of the app's website that the app opens in the browser.
//

import Foundation

/// Pages on loopback.ardenlab.dev. The site ends every address with a slash,
/// and an address without one answers with a redirect.
nonisolated enum SiteLinks {
    /// The privacy policy. Apple asks for a link to it inside the app as
    /// well as on the App Store page (guideline 5.1.1(i)), so it is on the
    /// first screen, on the sign-in screen and under Settings.
    static let privacy = URL(string: "https://loopback.ardenlab.dev/privacy/")!

    /// Help with the app, and where to report a problem.
    static let support = URL(string: "https://loopback.ardenlab.dev/support/")!

    /// The guide to setting up Loopback Server: what it takes, and the steps
    /// from an empty machine to a plan on the watch. It opens on the page
    /// that says what is needed, which is the question of someone who has
    /// no server yet.
    static let setupGuide = URL(string: "https://loopback.ardenlab.dev/docs/")!
}
