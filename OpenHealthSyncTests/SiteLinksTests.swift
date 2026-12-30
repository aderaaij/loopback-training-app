//
//  SiteLinksTests.swift
//  OpenHealthSyncTests
//
//  The links to the app's website: the App Store page names the same
//  addresses, so a slip here is a link that goes nowhere.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct SiteLinksOnTheWebsite {
    private let links = [SiteLinks.privacy, SiteLinks.support, SiteLinks.setupGuide]

    @Test func goToTheAppsOwnSiteOverHTTPS() {
        for link in links {
            #expect(link.scheme == "https")
            #expect(link.host() == "loopback.ardenlab.dev")
        }
    }

    /// The site answers an address without its closing slash with a
    /// redirect, which is one hop more for every tap.
    @Test func endWithTheSlashTheSiteUses() {
        for link in links {
            #expect(link.absoluteString.hasSuffix("/"))
        }
    }

    @Test func nameTheirPages() {
        #expect(SiteLinks.privacy.path() == "/privacy/")
        #expect(SiteLinks.support.path() == "/support/")
        #expect(SiteLinks.setupGuide.path() == "/docs/")
    }
}
