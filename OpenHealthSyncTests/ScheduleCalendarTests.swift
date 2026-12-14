//
//  ScheduleCalendarTests.swift
//  OpenHealthSyncTests
//
//  The schedule calendar (Models/ScheduleCalendarModels.swift): reading
//  what the server sends, and finding the plan a run on the watch belongs
//  to. The next block is queued before the current one is over, so the
//  Training tab lists runs of two plans under one plan's card.
//

import Foundation
import Testing
@testable import OpenHealthSync

private let currentPlan = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let nextPlan = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!

private let lastRunOfCurrent = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")!
private let firstRunOfNext = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2")!
private let runInNoPlan = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3")!

/// `GET /api/schedule/calendar` as the server answers it around the day one
/// plan ends and the next begins: a run of each, a run in no plan, a
/// strength session, and a run as a server sent it before entries carried
/// `queueId`.
private let calendarJSON = """
{"from":"2027-03-06","to":"2027-03-15","entries":[
 {"date":"2027-03-06","kind":"run","title":"Long Run","activityType":"running","status":"completed",
  "planId":"11111111-1111-4111-8111-111111111111","planName":"Base Block","routineId":null,
  "queueId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","workoutId":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1","completed":true,"conflict":false},
 {"date":"2027-03-09","kind":"run","title":"Easy Run","activityType":"running","status":"synced",
  "planId":"22222222-2222-4222-8222-222222222222","planName":"Speed Block","routineId":null,
  "queueId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","workoutId":null,"completed":false,"conflict":false},
 {"date":"2027-03-10","kind":"run","title":"Shake-out","activityType":"running","status":"synced",
  "planId":null,"planName":null,"routineId":null,
  "queueId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3","workoutId":null,"completed":false,"conflict":false},
 {"date":"2027-03-11","kind":"run","title":"Intervals","activityType":"running","status":"synced",
  "planId":"22222222-2222-4222-8222-222222222222","planName":null,"routineId":null,"completed":false,"conflict":false},
 {"date":"2027-03-15","kind":"strength","title":"Legs","activityType":"traditionalStrength","status":null,
  "planId":"33333333-3333-4333-8333-333333333333","planName":"Gym Basics","routineId":"routine-1",
  "queueId":null,"workoutId":null,"completed":false,"conflict":false}
]}
"""

private func entries() throws -> [CalendarEntry] {
    try JSONDecoder().decode(CalendarResponse.self, from: Data(calendarJSON.utf8)).entries
}

@Suite("Schedule calendar")
struct ScheduleCalendarTests {
    @Test("Every entry is read, with or without a queue id")
    func decodes() throws {
        let entries = try entries()
        #expect(entries.count == 5)
        #expect(entries[0].queueId == lastRunOfCurrent)
        // The entry from before the field existed is kept, without one.
        #expect(entries[3].title == "Intervals")
        #expect(entries[3].queueId == nil)
        #expect(entries[4].queueId == nil)
    }

    @Test("A run is named after its plan")
    func namesThePlan() throws {
        let entries = try entries()
        #expect(entries.planName(forRun: lastRunOfCurrent) == "Base Block")
        #expect(entries.planName(forRun: firstRunOfNext) == "Speed Block")
    }

    @Test("A run of the current plan is left unnamed beside that plan's card")
    func leavesTheCurrentPlanOut() throws {
        let entries = try entries()
        #expect(entries.planName(forRun: lastRunOfCurrent, unless: currentPlan) == nil)
        #expect(entries.planName(forRun: firstRunOfNext, unless: currentPlan) == "Speed Block")
        // Once the next plan is the current one, it is the other way round.
        #expect(entries.planName(forRun: lastRunOfCurrent, unless: nextPlan) == "Base Block")
        #expect(entries.planName(forRun: firstRunOfNext, unless: nextPlan) == nil)
    }

    @Test("No name for a run in no plan, or one the calendar doesn't hold")
    func noName() throws {
        let entries = try entries()
        #expect(entries.planName(forRun: runInNoPlan) == nil)
        #expect(entries.planName(forRun: UUID()) == nil)
        #expect([CalendarEntry]().planName(forRun: firstRunOfNext) == nil)
    }
}
