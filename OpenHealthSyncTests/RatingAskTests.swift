//
//  RatingAskTests.swift
//  OpenHealthSyncTests
//
//  When the app asks for a rating on the App Store, what it keeps for that
//  on the phone, and the link Settings has (Models/RatingAsk.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 24 * 60 * 60

/// A record with `count` different workouts counted, the first at `start`
/// and one a day after that.
private func record(workouts count: Int) -> RatingAsk {
    var ask = RatingAsk()
    for index in 0..<count {
        ask.count(UUID(), now: start + Double(index) * day)
    }
    return ask
}

private func scratchDefaults() -> UserDefaults {
    let name = "RatingAskTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Suite struct WhenTheAppAsksForARating {
    @Test func notBeforeFiveWorkoutsThatCounted() {
        #expect(!RatingAsk().isDue(version: "1.1", now: start + 60 * day))
        #expect(!record(workouts: 4).isDue(version: "1.1", now: start + 60 * day))
        #expect(record(workouts: 5).isDue(version: "1.1", now: start + 60 * day))
    }

    @Test func aWorkoutCountsOnceHoweverOftenItsPageIsOpened() {
        var ask = record(workouts: 4)
        let fifth = UUID()
        let again = ask.workouts[0]
        ask.count(again, now: start + 20 * day)
        ask.count(again, now: start + 21 * day)
        #expect(ask.workouts.count == 4)
        #expect(!ask.isDue(version: "1.1", now: start + 60 * day))
        ask.count(fifth, now: start + 22 * day)
        #expect(ask.isDue(version: "1.1", now: start + 60 * day))
    }

    @Test func notWithinTwoWeeksOfTheFirstWorkout() {
        let ask = record(workouts: 5)
        #expect(!ask.isDue(version: "1.1", now: start + 5 * day))
        #expect(!ask.isDue(version: "1.1", now: start + 14 * day - 1))
        #expect(ask.isDue(version: "1.1", now: start + 14 * day))
    }

    /// A clock set back is no reason to ask.
    @Test func notWhenTheClockIsBeforeTheFirstWorkout() {
        #expect(!record(workouts: 5).isDue(version: "1.1", now: start - 30 * day))
    }

    @Test func onceForAVersion() {
        var ask = record(workouts: 5)
        ask.noteAsked(version: "1.1", now: start + 20 * day)
        #expect(!ask.isDue(version: "1.1", now: start + 21 * day))
        // Not after the rest either: the version has had its ask.
        #expect(!ask.isDue(version: "1.1", now: start + 400 * day))
    }

    @Test func aNewVersionWaitsFourMonthsAfterTheLastAsk() {
        var ask = record(workouts: 5)
        let asked = start + 20 * day
        ask.noteAsked(version: "1.1", now: asked)
        #expect(!ask.isDue(version: "1.2", now: asked + day))
        #expect(!ask.isDue(version: "1.2", now: asked + 120 * day - 1))
        #expect(ask.isDue(version: "1.2", now: asked + 120 * day))
    }

    @Test func keepsNoMoreWorkoutsThanItTakes() {
        let ask = record(workouts: 12)
        #expect(ask.workouts.count == RatingAsk.workoutsNeeded)
        #expect(ask.firstCounted == start)
    }
}

@Suite struct WhatThePhoneKeepsForTheRatingAsk {
    @Test func aPhoneThatKeptNothingStartsFresh() {
        #expect(RatingAsk.kept(in: scratchDefaults()) == RatingAsk())
    }

    @Test func whatCantBeReadIsAFreshStart() {
        let defaults = scratchDefaults()
        defaults.set(Data("not a record".utf8), forKey: RatingAsk.storageKey)
        #expect(RatingAsk.kept(in: defaults) == RatingAsk())
    }

    @Test func countedWorkoutsAreKept() {
        let defaults = scratchDefaults()
        let workout = UUID()
        RatingAsk.count(workout, now: start, defaults: defaults)
        RatingAsk.count(workout, now: start + day, defaults: defaults)
        let kept = RatingAsk.kept(in: defaults)
        #expect(kept.workouts == [workout])
        #expect(kept.firstCounted == start)
    }

    @Test func theTurnIsTakenOnce() {
        let defaults = scratchDefaults()
        for index in 0..<5 {
            RatingAsk.count(UUID(), now: start + Double(index) * day, defaults: defaults)
        }
        #expect(!RatingAsk.takeTurn(version: "1.1", now: start + 13 * day, defaults: defaults))
        #expect(RatingAsk.takeTurn(version: "1.1", now: start + 15 * day, defaults: defaults))
        #expect(!RatingAsk.takeTurn(version: "1.1", now: start + 15 * day, defaults: defaults))
        #expect(!RatingAsk.takeTurn(version: "1.1", now: start + 16 * day, defaults: defaults))
        #expect(RatingAsk.kept(in: defaults).askedVersion == "1.1")
    }

    @Test func aPhoneWithoutEnoughWorkoutsKeepsNoAsk() {
        let defaults = scratchDefaults()
        RatingAsk.count(UUID(), now: start, defaults: defaults)
        #expect(!RatingAsk.takeTurn(version: "1.1", now: start + 60 * day, defaults: defaults))
        #expect(RatingAsk.kept(in: defaults).asked == nil)
    }
}

@Suite struct TheLinkToRateTheApp {
    /// The App Store opens its page of an app on the form for a review when
    /// the link asks for that.
    @Test func opensTheAppsPageWhereAReviewIsWritten() {
        let link = RatingAsk.storePage
        #expect(link.scheme == "https")
        #expect(link.host() == "apps.apple.com")
        #expect(link.path() == "/app/id6833410252")
        #expect(link.query() == "action=write-review")
    }
}
