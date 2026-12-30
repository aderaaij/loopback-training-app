//
//  WaysInTests.swift
//  OpenHealthSyncTests
//
//  Which screen a phone that is signed in nowhere opens on: the choice
//  between a server and none, or the sign-in screen (WithoutServerViews.swift),
//  and what the sign-in form starts with.
//

import Testing
@testable import OpenHealthSync

@Suite("The first screen")
struct WaysInTests {
    @Test("A phone that knows no server opens on the choice")
    func newPhone() {
        #expect(!WaysIn.startsAtSignIn(serverURL: "", hasLink: false))
    }

    @Test("A phone that was signed in to a server opens on the sign-in screen")
    func returning() {
        #expect(WaysIn.startsAtSignIn(serverURL: "https://runs.example.com", hasLink: false))
        #expect(WaysIn.startsAtSignIn(serverURL: "http://192.168.1.20:8001", hasLink: false))
    }

    @Test("The phone's own address is no server to return to")
    func afterTryingWithout() {
        #expect(!WaysIn.startsAtSignIn(serverURL: WithoutServer.address, hasLink: false))
    }

    @Test("A sign-in link goes to the sign-in screen, whatever the phone knows")
    func link() {
        #expect(WaysIn.startsAtSignIn(serverURL: "", hasLink: true))
        #expect(WaysIn.startsAtSignIn(serverURL: WithoutServer.address, hasLink: true))
    }

    @Test("The sign-in form starts with the server from before, and not with the phone's own address")
    func form() {
        // The app the tests run in answers for the phone's own address
        // when the way without a server is offered.
        #expect(WithoutServer.isOffered)
        let server = LoginView.remembered(serverURL: "https://runs.example.com", username: "robin")
        #expect(server.serverURL == "https://runs.example.com")
        #expect(server.username == "robin")
        let phone = LoginView.remembered(serverURL: WithoutServer.address, username: "on-this-phone")
        #expect(phone.serverURL.isEmpty)
        #expect(phone.username.isEmpty)
        let new = LoginView.remembered(serverURL: "", username: "")
        #expect(new.serverURL.isEmpty)
    }
}
