//
//  IdentityTests.swift
//  OpenHealthSyncTests
//
//  The names Loopback and Loopback Dev go by are written down twice: in
//  `Identity.xcconfig`, for the project and the entitlements, and in the
//  code. They have to agree, or a widget finds no App Group folder and a
//  link opens nothing. This reads the settings file from the checkout the
//  tests were built in.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite struct IdentityTests {
    /// The settings of `Identity.xcconfig` as written, comments left out.
    private static func settings(filePath: String = #filePath) throws -> [String: String] {
        let file = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Identity.xcconfig")
        var settings: [String: String] = [:]
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
            // A name can carry conditions, `[config=Debug]`, with an equals
            // sign of their own: the one that counts stands between spaces.
            guard !line.hasPrefix("//"), let equals = line.range(of: " =") else { continue }
            let name = line[..<equals.lowerBound].trimmingCharacters(in: .whitespaces)
            settings[name] = line[equals.upperBound...].trimmingCharacters(in: .whitespaces)
        }
        return settings
    }

    @Test func theAppGroupIsTheOneInTheSettings() throws {
        let settings = try Self.settings()
        #expect(settings["LOOPBACK_APP_GROUP_NO"] == NextRunStore.appGroup(dev: false))
        #expect(settings["LOOPBACK_APP_GROUP_YES"] == NextRunStore.appGroup(dev: true))
    }

    @Test func theLinkSchemeIsTheOneInTheSettings() throws {
        let settings = try Self.settings()
        #expect(settings["LOOPBACK_URL_SCHEME_NO"] == SessionLink.scheme(dev: false))
        #expect(settings["LOOPBACK_URL_SCHEME_YES"] == SessionLink.scheme(dev: true))
    }

    /// Whatever the two could share by name has to differ, or Loopback Dev
    /// writes over what the app keeps.
    @Test func loopbackDevSharesNothingWithTheApp() throws {
        let settings = try Self.settings()
        for name in ["BUNDLE_ID", "APP_GROUP", "DISPLAY_NAME", "URL_SCHEME", "APP_ICON"] {
            let app = try #require(settings["LOOPBACK_\(name)_NO"])
            let dev = try #require(settings["LOOPBACK_\(name)_YES"])
            #expect(!app.isEmpty && !dev.isEmpty && app != dev, "\(name)")
        }
        #expect(NextRunStore.appGroup(dev: true) != NextRunStore.appGroup(dev: false))
        #expect(SessionLink.scheme(dev: true) != SessionLink.scheme(dev: false))
    }

    /// Only a Debug build for a real phone or watch is Loopback Dev. A
    /// Release build is the app whatever it is built for, and the simulator
    /// the tests run in has the app too.
    @Test func onlyADebugBuildForADeviceIsLoopbackDev() throws {
        let settings = try Self.settings()
        #expect(settings["LOOPBACK_DEV"] == "NO")
        #expect(settings["LOOPBACK_DEV[config=Debug][sdk=iphoneos*]"] == "YES")
        #expect(settings["LOOPBACK_DEV[config=Debug][sdk=watchos*]"] == "YES")
        #expect(settings.keys.filter { $0.hasPrefix("LOOPBACK_DEV[") }.count == 2)
        #expect(!AppIdentity.isDev)
        #expect(SessionLink.scheme == "loopbacktraining")
    }

    /// The entitlements name the group by the setting, so a target can't be
    /// left behind in the other app's group.
    @Test func everyTargetTakesItsAppGroupFromTheSettings() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = [
            "OpenHealthSync/OpenHealthSync.entitlements",
            "LoopbackWidgets/LoopbackWidgets.entitlements",
            "LoopbackWatch/LoopbackWatch.entitlements",
            "LoopbackWatchWidgets/LoopbackWatchWidgets.entitlements",
        ]
        for file in files {
            let data = try Data(contentsOf: root.appendingPathComponent(file))
            let list = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            #expect(list["com.apple.security.application-groups"] as? [String] == ["$(LOOPBACK_APP_GROUP)"], "\(file)")
        }
    }
}
