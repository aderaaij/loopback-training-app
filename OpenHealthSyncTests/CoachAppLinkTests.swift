//
//  CoachAppLinkTests.swift
//  OpenHealthSyncTests
//
//  What counts as a coach app link in Settings (Models/CoachAppLink.swift):
//  nothing until the athlete types an address with a scheme.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("The coach app link")
struct CoachAppLinkTests {
    @Test("an empty field has no link")
    func empty() {
        #expect(CoachAppLink.url(from: "") == nil)
        #expect(CoachAppLink.url(from: "   ") == nil)
    }

    @Test("an address with a scheme is opened as typed")
    func scheme() {
        #expect(CoachAppLink.url(from: "claude://")?.absoluteString == "claude://")
        #expect(CoachAppLink.url(from: "chatgpt://")?.absoluteString == "chatgpt://")
        #expect(CoachAppLink.url(from: "https://chatgpt.com")?.absoluteString == "https://chatgpt.com")
    }

    @Test("spaces around the link are dropped")
    func trimmed() {
        #expect(CoachAppLink.url(from: " claude:// \n")?.absoluteString == "claude://")
    }

    @Test("text that is not an address has no link")
    func notAnAddress() {
        #expect(CoachAppLink.url(from: "claude") == nil)
        #expect(CoachAppLink.url(from: "open the coach") == nil)
    }

    @Test("a listed app's link shows as that app, also one typed before there was a list")
    func listedApps() {
        #expect(CoachAppLink.choice(for: "claude://") == .app(.claude))
        #expect(CoachAppLink.choice(for: " ChatGPT:// ") == .app(.chatGPT))
        for app in CoachApp.allCases {
            #expect(CoachAppLink.app(for: app.link) == app)
            #expect(CoachAppLink.url(from: app.link) != nil)
        }
    }

    @Test("any other text is another app, and nothing is no choice")
    func otherApps() {
        #expect(CoachAppLink.choice(for: "") == .none)
        #expect(CoachAppLink.choice(for: "  ") == .none)
        #expect(CoachAppLink.choice(for: "https://chatgpt.com") == .other)
        #expect(CoachAppLink.choice(for: "claude") == .other)
    }

    @Test("after copying, the app that opened is named as the place to paste")
    func copiedAndOpened() {
        let said = CoachAppLink.copiedMessage(for: "claude://", opened: true)
        #expect(said.contains("Claude"))
        #expect(said != CoachAppLink.notOpened(for: "claude://"))
    }

    @Test("a chosen app or link that did not open is said, not passed over")
    func copiedNotOpened() {
        for link in ["claude://", "someassistant://"] {
            #expect(CoachAppLink.copiedMessage(for: link, opened: false) == CoachAppLink.notOpened(for: link))
        }
        #expect(CoachAppLink.notOpened(for: "claude://").contains("Claude"))
    }

    @Test("without a chosen app nothing is said about opening one")
    func copiedOnly() {
        let said = CoachAppLink.copiedMessage(for: "", opened: false)
        #expect(said != CoachAppLink.notOpened(for: ""))
        // Text without a scheme is no link, so there was nothing to open.
        #expect(CoachAppLink.copiedMessage(for: "claude", opened: false) == said)
        #expect(CoachAppLink.copiedMessage(for: "someassistant://", opened: true) == said)
    }
}
