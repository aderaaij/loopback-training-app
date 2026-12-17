//
//  StrengthAppTests.swift
//  OpenHealthSyncTests
//
//  The strength app the athlete chose (Models/StrengthApp.swift): its wire
//  values, the account's choice as the server sends it, the body the app
//  sends, and the field in a workout's context that says the workout came
//  from that app (Models/WorkoutContextModels.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

private func payload(_ json: String) throws -> StrengthAppPayload {
    try WorkoutAPIClient.decoder.decode(StrengthAppPayload.self, from: Data(json.utf8))
}

private func sent(_ app: StrengthApp?) throws -> [String: Any] {
    let data = try WorkoutAPIClient.encoder.encode(StrengthAppPayload(app))
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func context(_ field: String?) throws -> WorkoutContext {
    let tail = field.map { #","strength_app_workout":\#($0)"# } ?? ""
    let json = #"{"workout_id":"cccccccc-cccc-4ccc-8ccc-ccccccccccc1","plan_workout_id":null,"plan_link_manual":false,"queue_item":null,"plan":null,"feedback":null,"plan_deviation":null,"analysis":null\#(tail)}"#
    return try WorkoutAPIClient.decoder.decode(WorkoutContext.self, from: Data(json.utf8))
}

@Suite("The strength app")
struct StrengthAppTests {
    @Test("Hevy is the one app, under its wire value and its own name")
    func wireValues() {
        #expect(StrengthApp.allCases == [.hevy])
        #expect(StrengthApp.hevy.rawValue == "hevy")
        #expect(StrengthApp(rawValue: "hevy") == .hevy)
        #expect(StrengthApp.hevy.name == "Hevy")
    }

    @Test("the account's choice of an app")
    func chosenApp() throws {
        let read = try payload(#"{"strengthApp":"hevy","updatedAt":"2027-01-15T08:00:00Z"}"#)
        #expect(read.app == .hevy)
        #expect(read.isChosen)
    }

    @Test("no app is a choice too")
    func chosenNone() throws {
        let read = try payload(#"{"strengthApp":null,"updatedAt":"2027-01-15T08:00:00Z"}"#)
        #expect(read.app == nil)
        #expect(read.isChosen)
    }

    @Test("an account where nobody chose")
    func neverChosen() throws {
        let read = try payload(#"{"strengthApp":null,"updatedAt":null}"#)
        #expect(read.app == nil)
        #expect(!read.isChosen)
    }

    @Test("an app from a newer server reads as none, without failing")
    func unknownApp() throws {
        let read = try payload(#"{"strengthApp":"another-app","updatedAt":"2027-01-15T08:00:00Z"}"#)
        #expect(read.app == nil)
        #expect(read.isChosen)
    }

    @Test("the app is sent by its wire value, and none as null")
    func body() throws {
        let hevy = try sent(.hevy)
        #expect(hevy["strengthApp"] as? String == "hevy")
        #expect(hevy.keys.sorted() == ["strengthApp"])

        let none = try sent(nil)
        #expect(none.keys.sorted() == ["strengthApp"])
        #expect(none["strengthApp"] is NSNull)
    }

    @Test("a context from a server before the field reads as before")
    func contextWithoutField() throws {
        let read = try context(nil)
        #expect(read.strengthAppWorkout == nil)
        #expect(read.strengthApp == nil)
        #expect(read.awaitsAnalysis)
    }

    @Test("a workout that did not come from the chosen app")
    func contextWithNull() throws {
        let read = try context("null")
        #expect(read.strengthAppWorkout == nil)
        #expect(read.strengthApp == nil)
    }

    @Test("a workout from the chosen app")
    func contextFromApp() throws {
        let read = try context(#"{"app":"hevy","workout_id":"example-workout-1","title":"Upper body"}"#)
        #expect(read.strengthAppWorkout == StrengthAppWorkout(app: "hevy", workoutId: "example-workout-1", title: "Upper body"))
        #expect(read.strengthApp == .hevy)
        #expect(read.awaitsAnalysis)
    }

    @Test("the app's own id and title may be missing")
    func contextWithoutIdOrTitle() throws {
        let read = try context(#"{"app":"hevy","workout_id":null,"title":null}"#)
        #expect(read.strengthApp == .hevy)
        #expect(read.strengthAppWorkout?.workoutId == nil)
        #expect(read.strengthAppWorkout?.title == nil)
    }

    @Test("an app this build doesn't know is no app here")
    func contextFromUnknownApp() throws {
        let read = try context(#"{"app":"another-app","workout_id":null,"title":null}"#)
        #expect(read.strengthAppWorkout?.app == "another-app")
        #expect(read.strengthApp == nil)
    }

    @Test("a field that cannot be read loses nothing else")
    func contextUnreadable() throws {
        let read = try context(#"{"app":42}"#)
        #expect(read.strengthAppWorkout == nil)
        #expect(read.workoutId == "cccccccc-cccc-4ccc-8ccc-ccccccccccc1")
        #expect(read.awaitsAnalysis)
    }
}
