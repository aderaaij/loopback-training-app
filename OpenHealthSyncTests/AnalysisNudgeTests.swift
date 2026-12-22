//
//  AnalysisNudgeTests.swift
//  OpenHealthSyncTests
//
//  When the notification that reminds the athlete to ask the coach about a
//  fresh run goes, what its title says, and how the workouts it went out for
//  are remembered (Models/AnalysisNudge.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let minute: TimeInterval = 60
private let hour: TimeInterval = 60 * 60
private let day: TimeInterval = 24 * hour

/// A 50-minute run that ended `endedAgo` before `now`.
private func sendDate(
    activityType: String = "running",
    strengthApp: StrengthApp? = nil,
    endedAgo: TimeInterval,
    awaitsAnalysis: Bool = true,
    alreadySent: Bool = false
) -> Date? {
    let ended = now - endedAgo
    return AnalysisNudge.sendDate(
        activityType: activityType,
        strengthApp: strengthApp,
        started: ended - 50 * minute,
        ended: ended,
        awaitsAnalysis: awaitsAnalysis,
        alreadySent: alreadySent,
        now: now
    )
}

private func scratchDefaults() -> UserDefaults {
    let name = "AnalysisNudgeTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Suite("Reminding the athlete to ask for an analysis")
struct AnalysisNudgeTests {
    @Test("a run that reaches the phone at once is reminded of two minutes after its end")
    func twoMinutesAfterTheEnd() {
        #expect(sendDate(endedAgo: 30) == now - 30 + 2 * minute)
    }

    @Test("a run that reaches the phone later is reminded of right away")
    func lateRunRightAway() {
        #expect(sendDate(endedAgo: 2 * minute) == now)
        #expect(sendDate(endedAgo: 3 * hour) == now)
        #expect(sendDate(endedAgo: 11 * hour) == now)
    }

    @Test("a run that reaches the phone half a day after its end is not reminded of")
    func staleRun() {
        #expect(sendDate(endedAgo: 12 * hour) == nil)
        #expect(sendDate(endedAgo: 3 * day) == nil)
    }

    @Test("a reminder goes once per workout")
    func once() {
        #expect(sendDate(endedAgo: 5 * minute, alreadySent: true) == nil)
    }

    @Test("nothing when the run's screen would not offer to ask")
    func followsTheCard() {
        // The server has an analysis, or keeps none.
        #expect(sendDate(endedAgo: 5 * minute, awaitsAnalysis: false) == nil)
        // Not a run, and no strength app.
        #expect(sendDate(activityType: "walking", endedAgo: 5 * minute) == nil)
        #expect(sendDate(activityType: "traditionalStrength", endedAgo: 5 * minute) == nil)
    }

    @Test("a strength session from the athlete's strength app is reminded of too")
    func strengthApp() {
        #expect(sendDate(activityType: "traditionalStrength", strengthApp: .hevy, endedAgo: 5 * minute) == now)
        #expect(sendDate(activityType: "traditionalStrength", strengthApp: .hevy, endedAgo: 5 * minute, awaitsAnalysis: false) == nil)
    }

    @Test("the server is asked about runs, and about anything once a strength app is chosen")
    func worthAsking() {
        #expect(AnalysisNudge.mayBeOffered(activityType: "running", strengthAppChosen: false))
        #expect(!AnalysisNudge.mayBeOffered(activityType: "walking", strengthAppChosen: false))
        #expect(!AnalysisNudge.mayBeOffered(activityType: "traditionalStrength", strengthAppChosen: false))
        #expect(AnalysisNudge.mayBeOffered(activityType: "traditionalStrength", strengthAppChosen: true))
    }

    @Test("the workout is named by its session, else by the strength app's title, else by its kind")
    func name() {
        #expect(AnalysisNudge.name(sessionTitle: "Easy Run", strengthAppTitle: "Push Day", activityName: "Run") == "Easy Run")
        #expect(AnalysisNudge.name(sessionTitle: nil, strengthAppTitle: "Push Day", activityName: "Strength") == "Push Day")
        #expect(AnalysisNudge.name(sessionTitle: "  ", strengthAppTitle: nil, activityName: "Run") == "Run")
        #expect(AnalysisNudge.name(sessionTitle: " Long Run\n", strengthAppTitle: nil, activityName: "Run") == "Long Run")
    }

    @Test("the title gives the distance in the athlete's units, or the time when there is no distance")
    func title() {
        let metric = AnalysisNudge.title(name: "Easy Run", distance: 8210, duration: 50 * minute, units: .metric)
        #expect(metric == "Easy Run · \(DisplayUnits.metric.distance(meters: 8210))")
        #expect(metric.hasSuffix(" km"))
        let imperial = AnalysisNudge.title(name: "Easy Run", distance: 8210, duration: 50 * minute, units: .imperial)
        #expect(imperial.hasSuffix(" mi"))
        #expect(AnalysisNudge.title(name: "Push Day", distance: nil, duration: 44 * minute + 10, units: .metric) == "Push Day · 44:10")
        #expect(AnalysisNudge.title(name: "Push Day", distance: 0, duration: 44 * minute + 10, units: .metric) == "Push Day · 44:10")
    }

    @Test("a workout the reminder went out for is remembered, and old ones are forgotten")
    func log() {
        let defaults = scratchDefaults()
        let log = AnalysisNudgeLog(defaults: defaults)
        let old = UUID()
        let fresh = UUID()
        #expect(!log.contains(fresh))

        log.insert(old, ended: now - 40 * day, now: now - 40 * day)
        #expect(log.contains(old))
        log.insert(fresh, ended: now - hour, now: now)
        #expect(log.contains(fresh))
        #expect(!log.contains(old))
        // Read back by a fresh process.
        #expect(AnalysisNudgeLog(defaults: defaults).contains(fresh))
    }

    @Test("the number on the icon counts the last week's workouts without an analysis")
    func pendingCount() {
        let log = AnalysisNudgeLog(defaults: scratchDefaults())
        let analysed = UUID()
        let waiting = UUID()
        let older = UUID()
        log.insert(analysed, ended: now - day, now: now)
        log.insert(waiting, ended: now - 2 * day, now: now)
        log.insert(older, ended: now - 8 * day, now: now)

        #expect(log.pendingCount(excluding: [], now: now) == 2)
        #expect(log.pendingCount(excluding: [analysed], now: now) == 1)
        #expect(log.pendingCount(excluding: [analysed, waiting], now: now) == 0)
    }
}
