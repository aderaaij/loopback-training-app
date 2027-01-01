//
//  WhatsNewTests.swift
//  OpenHealthSyncTests
//
//  What a version brought (Models/WhatsNew.swift): when a phone is told,
//  which news it is told, and what the news the app carries has to have.
//

import Foundation
import Testing
import UIKit
@testable import OpenHealthSync

private func scratchDefaults() -> UserDefaults {
    let name = "WhatsNewTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// A version with one thing to tell.
private func news(_ version: String) -> WhatsNew {
    WhatsNew(version: version, items: [
        WhatsNew.Item(id: "one", symbol: "star", title: "A thing", text: "What it does."),
    ])
}

@Suite struct WhenTheNewsOfAnUpdateIsTold {
    /// To someone who installs the app new, all of it is new.
    @Test func aNewInstallIsToldNothing() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: false, version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.1"), news("1.2")]) == nil)
    }

    @Test func andIsToldTheNewsOfTheVersionAfter() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: false, version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.3", defaults: defaults, among: [news("1.2"), news("1.3")])?.version == "1.3")
    }

    /// Versions up to 1.1 kept no record of what was told.
    @Test func aPhoneThatHadTheAppBeforeTheRecordIsToldWhatCameAfter() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.1"), news("1.2")])?.version == "1.2")
    }

    @Test func butNotWhatItMayHaveHadForWeeks() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.1.1", defaults: defaults)
        #expect(WhatsNew.due(version: "1.1.1", defaults: defaults, among: [news("1.1")]) == nil)
    }

    @Test func itIsToldOnce() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.2")]) != nil)

        WhatsNew.noteTold(version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.2")]) == nil)
    }

    @Test func anUpdateOfFixesTellsNothing() {
        let defaults = scratchDefaults()
        WhatsNew.noteTold(version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2.1", defaults: defaults, among: [news("1.1"), news("1.2")]) == nil)
    }

    /// Someone who goes from 1.1 straight to 1.2.1 hasn't heard of 1.2.
    @Test func newsIsStillToldWhenFixesCameOnTopOfIt() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.2.1", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2.1", defaults: defaults, among: [news("1.2")])?.version == "1.2")

        WhatsNew.noteTold(version: "1.2.1", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2.1", defaults: defaults, among: [news("1.2")]) == nil)
    }

    @Test func versionsThatWereSkippedLeaveTheNewestToTell() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.4", defaults: defaults)
        let entries = [news("1.3"), news("1.4"), news("1.2")]
        #expect(WhatsNew.due(version: "1.4", defaults: defaults, among: entries)?.version == "1.4")
    }

    /// An entry can be written before its version is out.
    @Test func newsOfAVersionStillToComeWaitsForIt() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.2", defaults: defaults)
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.3")]) == nil)
        #expect(WhatsNew.latest(version: "1.2", among: [news("1.1"), news("1.3")])?.version == "1.1")
        #expect(WhatsNew.latest(version: "1.0.1", among: [news("1.1")]) == nil)
    }

    @Test func versionsGoByTheirNumbers() {
        let defaults = scratchDefaults()
        // 1.10 comes after 1.9, though not in the alphabet.
        WhatsNew.noteTold(version: "1.9", defaults: defaults)
        #expect(WhatsNew.due(version: "1.10", defaults: defaults, among: [news("1.10")])?.version == "1.10")
        WhatsNew.noteTold(version: "1.10", defaults: defaults)
        #expect(WhatsNew.due(version: "1.10", defaults: defaults, among: [news("1.9")]) == nil)
        #expect(WhatsNew.latest(version: "1.10", among: [news("1.9"), news("1.10")])?.version == "1.10")

        // 1.1 and 1.1.0 are one version.
        WhatsNew.noteTold(version: "1.1.0", defaults: defaults)
        #expect(WhatsNew.due(version: "1.1.0", defaults: defaults, among: [news("1.1")]) == nil)
    }

    @Test func aRecordThatIsThereIsLeftAlone() {
        let defaults = scratchDefaults()
        WhatsNew.noteTold(version: "1.3", defaults: defaults)
        WhatsNew.noteStart(usedBefore: true, version: "1.4", defaults: defaults)
        #expect(defaults.string(forKey: WhatsNew.toldKey) == "1.3")
    }

    /// Nobody has said yet whether the install is new.
    @MainActor
    @Test func aPhoneThatWasSignedOutWhenTheUpdateCameIsStillTold() {
        let defaults = scratchDefaults()
        // What signing out leaves behind: the address, for the sign-in form.
        defaults.set("https://loopback.example", forKey: SessionStore.baseURLKey)
        WhatsNew.noteStart(
            usedBefore: SessionStore.hasSignedInBefore(defaults: defaults), version: "1.2", defaults: defaults
        )
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.1"), news("1.2")])?.version == "1.2")
    }

    @MainActor
    @Test func aPhoneNobodySignedInOnIsNewToTheApp() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(
            usedBefore: SessionStore.hasSignedInBefore(defaults: defaults), version: "1.2", defaults: defaults
        )
        #expect(WhatsNew.due(version: "1.2", defaults: defaults, among: [news("1.1"), news("1.2")]) == nil)
    }

    @Test func withoutARecordNothingIsTold() {
        #expect(WhatsNew.due(version: "1.2", defaults: scratchDefaults(), among: [news("1.2")]) == nil)
    }
}

@Suite struct TheNewsTheAppCarries {
    @Test func everyVersionHasAFewItemsOfItsOwn() {
        #expect(Set(WhatsNew.all.map(\.version)).count == WhatsNew.all.count)
        for news in WhatsNew.all {
            #expect((1...5).contains(news.items.count), "\(news.version)")
            #expect(Set(news.items.map(\.id)).count == news.items.count, "\(news.version)")
        }
    }

    @Test func everySymbolExists() {
        for item in WhatsNew.all.flatMap(\.items) {
            #expect(UIImage(systemName: item.symbol) != nil, "\(item.symbol)")
        }
    }

    /// A sheet with nothing on it would come up otherwise.
    @Test func aPhoneWithoutAServerHasSomethingToRead() {
        for news in WhatsNew.all {
            let shown = news.items(hasServer: false)
            #expect(!shown.isEmpty, "\(news.version)")
            #expect(shown.allSatisfy { !$0.needsServer })
            #expect(news.items(hasServer: true) == news.items)
        }
    }

    @Test(arguments: ["nl", "es-ES", "pt-PT"])
    func everyItemIsTranslated(language: String) {
        for item in WhatsNew.all.flatMap(\.items) {
            for words in [item.title, item.text] {
                var english = words
                english.locale = Locale(identifier: "en")
                var translated = words
                translated.locale = Locale(identifier: language)
                #expect(String(localized: translated) != String(localized: english), "\(item.id) in \(language)")
            }
        }
    }

    /// 1.1 is the last version that kept no record, and it has an entry: a
    /// phone that had it is not told its news as if it had just come.
    @Test func aPhoneThatHad1Point1IsNotToldItsNews() {
        let defaults = scratchDefaults()
        WhatsNew.noteStart(usedBefore: true, version: "1.1", defaults: defaults)
        #expect(WhatsNew.due(version: "1.1", defaults: defaults) == nil)
        #expect(WhatsNew.latest(version: "1.1")?.version == "1.1")
    }
}
