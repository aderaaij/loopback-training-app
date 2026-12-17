//
//  AnalysisAskTests.swift
//  OpenHealthSyncTests
//
//  When a run's screen, or that of a strength session from the athlete's
//  strength app, offers the sentence that asks the coach for an analysis
//  (Models/WorkoutAnalysisModels.swift), and how the workout's context tells
//  a server that has none for this run from a server that does not keep
//  analyses at all (Models/WorkoutContextModels.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

private func context(_ analysis: String?) throws -> WorkoutContext {
    let tail = analysis.map { #","analysis":\#($0)"# } ?? ""
    let json = #"{"workout_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1","plan_workout_id":null,"plan_link_manual":false,"queue_item":null,"plan":null,"feedback":null,"plan_deviation":null\#(tail)}"#
    return try JSONDecoder().decode(WorkoutContext.self, from: Data(json.utf8))
}

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 24 * 60 * 60

@Suite("Asking the coach for an analysis")
struct AnalysisAskTests {
    @Test("a server that keeps analyses and has none for the run sends null")
    func awaitsOnNull() throws {
        let read = try context("null")
        #expect(read.awaitsAnalysis)
        #expect(read.analysis == nil)
    }

    @Test("a server from before analyses sends no key, and nothing is asked")
    func olderServer() throws {
        let read = try context(nil)
        #expect(!read.awaitsAnalysis)
        #expect(read.analysis == nil)
    }

    @Test("a run that has an analysis is not waiting for one")
    func hasOne() throws {
        let read = try context(#"{"headline":"Steady","summary":"Even pace throughout.","created_at":"2027-01-15T08:00:00Z","updated_at":"2027-01-15T08:00:00Z"}"#)
        #expect(!read.awaitsAnalysis)
        #expect(read.analysis?.summary == "Even pace throughout.")
    }

    @Test("an analysis that cannot be read is not asked for again")
    func unreadable() throws {
        let read = try context(#"{"summary":42}"#)
        #expect(!read.awaitsAnalysis)
        #expect(read.analysis == nil)
    }

    @Test("the rest of the context reads as it did")
    func restOfContext() throws {
        let json = """
        {"workout_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1","plan_workout_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
         "plan_link_manual":true,
         "queue_item":{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","title":"Long Run","description":null,
                       "activity_type":"running","status":"completed","scheduled_date":"2027-01-15T07:00:00Z",
                       "plan_id":null,"workout_data":null,"completed_at":null},
         "plan":null,"feedback":null,"plan_deviation":null,"analysis":null}
        """
        let read = try JSONDecoder().decode(WorkoutContext.self, from: Data(json.utf8))
        #expect(read.planWorkoutId == "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")
        #expect(read.planLinkManual == true)
        #expect(read.queueItem?.title == "Long Run")
        #expect(read.awaitsAnalysis)
    }

    @Test("offered on a recent run the server has no analysis for")
    func offered() {
        #expect(AnalysisAsk.isOffered(activityType: "running", started: now - 2 * 60 * 60, awaitsAnalysis: true, now: now))
        #expect(AnalysisAsk.isOffered(activityType: "running", started: now - 13 * day, awaitsAnalysis: true, now: now))
    }

    @Test("not on an old run, another kind of workout, or without the server's word")
    func notOffered() {
        #expect(!AnalysisAsk.isOffered(activityType: "running", started: now - 15 * day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "walking", started: now - day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "running", started: now - day, awaitsAnalysis: false, now: now))
    }

    @Test("the sentence names the run by its day and start time")
    func sentence() {
        let started = now - day
        let said = AnalysisAsk.sentence(started: started)
        #expect(said.contains(started.formatted(.dateTime.weekday(.wide).day().month(.wide))))
        #expect(said.contains(started.formatted(date: .omitted, time: .shortened)))
        #expect(!said.contains(StrengthApp.hevy.name))
    }

    // MARK: Strength sessions from the athlete's strength app

    @Test("offered on a recent strength session from the chosen app")
    func offeredFromStrengthApp() {
        #expect(AnalysisAsk.isOffered(activityType: "traditionalStrength", strengthApp: .hevy, started: now - 2 * 60 * 60, awaitsAnalysis: true, now: now))
        #expect(AnalysisAsk.isOffered(activityType: "traditionalStrength", strengthApp: .hevy, started: now - 13 * day, awaitsAnalysis: true, now: now))
    }

    @Test("not on a strength workout from no chosen app, an old one, or without the server's word")
    func notOfferedForStrength() {
        #expect(!AnalysisAsk.isOffered(activityType: "traditionalStrength", started: now - day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "traditionalStrength", strengthApp: nil, started: now - day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "traditionalStrength", strengthApp: .hevy, started: now - 15 * day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "traditionalStrength", strengthApp: .hevy, started: now - day, awaitsAnalysis: false, now: now))
    }

    @Test("a run is offered as it was, whatever the strength app")
    func runUnchanged() {
        #expect(AnalysisAsk.isOffered(activityType: "running", strengthApp: nil, started: now - day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "running", strengthApp: nil, started: now - 15 * day, awaitsAnalysis: true, now: now))
        #expect(!AnalysisAsk.isOffered(activityType: "running", strengthApp: nil, started: now - day, awaitsAnalysis: false, now: now))
    }

    @Test("the workout's context decides: a session from the chosen app is offered, one without the field is not")
    func offeredByContext() throws {
        let base = #""workout_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2","plan_workout_id":null,"plan_link_manual":false,"queue_item":null,"plan":null,"feedback":null,"plan_deviation":null,"analysis":null"#
        let fromApp = try JSONDecoder().decode(WorkoutContext.self, from: Data(#"{\#(base),"strength_app_workout":{"app":"hevy","workout_id":null,"title":null}}"#.utf8))
        let without = try JSONDecoder().decode(WorkoutContext.self, from: Data(#"{\#(base)}"#.utf8))
        let notFromApp = try JSONDecoder().decode(WorkoutContext.self, from: Data(#"{\#(base),"strength_app_workout":null}"#.utf8))

        for (read, offered) in [(fromApp, true), (without, false), (notFromApp, false)] {
            #expect(AnalysisAsk.isOffered(
                activityType: "traditionalStrength",
                strengthApp: read.strengthApp,
                started: now - day,
                awaitsAnalysis: read.awaitsAnalysis,
                now: now
            ) == offered)
        }
    }

    @Test("the strength sentence names the session by its day, start time and app")
    func strengthSentence() {
        let started = now - day
        let said = AnalysisAsk.sentence(started: started, strengthApp: .hevy)
        #expect(said.contains(started.formatted(.dateTime.weekday(.wide).day().month(.wide))))
        #expect(said.contains(started.formatted(date: .omitted, time: .shortened)))
        #expect(said.contains("Hevy"))
        #expect(said != AnalysisAsk.sentence(started: started))
    }
}
