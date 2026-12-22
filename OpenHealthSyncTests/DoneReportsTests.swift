//
//  DoneReportsTests.swift
//  OpenHealthSyncTests
//
//  Which finished sessions the server is told of (Models/DoneReports.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Finished sessions to report")
struct DoneReportsTests {
    private let old = UUID()
    private let new = UUID()

    @Test("Only what the server doesn't have as completed, and once")
    func onlyNews() {
        var reports = DoneReports()
        #expect(reports.toSend(done: [old, new], completedOnServer: [old]) == [new])
        reports.noteSent(new)
        // The server's list may not have been read again yet.
        #expect(reports.toSend(done: [old, new], completedOnServer: [old]).isEmpty)
    }

    @Test("A session its workout was taken off is reported again")
    func reopened() {
        var reports = DoneReports()
        reports.noteReopened(old)
        #expect(reports.toSend(done: [old], completedOnServer: [old]) == [old])
        reports.noteSent(old)
        #expect(reports.toSend(done: [old], completedOnServer: [old]).isEmpty)
    }
}
