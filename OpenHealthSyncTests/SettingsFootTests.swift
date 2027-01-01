//
//  SettingsFootTests.swift
//  OpenHealthSyncTests
//
//  The line at the foot of Settings names the version the build carries.
//  It stood written out as "v1.0" through versions 1.0.1 and 1.1.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct TheFootOfSettings {
    @Test func namesTheVersionItIsGiven() {
        #expect(SettingsSheet.tagline(words: "SELF-HOSTED TRAINING", version: "1.1", hasServer: true) == "SELF-HOSTED TRAINING · v1.1")
        #expect(SettingsSheet.tagline(words: "SELF-HOSTED TRAINING", version: "2.0.3", hasServer: true) == "SELF-HOSTED TRAINING · v2.0.3")
    }

    /// Without a server nothing is hosted, so the words are left out.
    @Test func isTheVersionAloneWithoutAServer() {
        #expect(SettingsSheet.tagline(words: "SELF-HOSTED TRAINING", version: "1.1", hasServer: false) == "v1.1")
    }

    /// The tests run inside the app, so its bundle is the app's.
    @Test func theVersionIsTheOneTheBuildCarries() {
        let carried = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        #expect(carried != nil)
        #expect(AppIdentity.version == carried)
        #expect(!AppIdentity.version.isEmpty)
    }
}
