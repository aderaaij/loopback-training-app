//
//  CoachNoteTests.swift
//  OpenHealthSyncTests
//

import Foundation
import Testing
@testable import OpenHealthSync

@MainActor
struct CoachNoteTests {
    private let session = UUID()
    private let mainPlan = UUID()
    private let nextBlock = UUID()

    private func workout(_ id: UUID, _ description: String?) -> PlanWorkout {
        PlanWorkout(id: id, activityType: "running", title: "Easy Run", description: description,
                    status: "synced", planId: mainPlan, createdAt: nil, scheduledDate: nil)
    }

    private func entry(_ id: UUID?, plan: UUID?, kind: ScheduleKind = .run) -> CalendarEntry {
        CalendarEntry(date: "2027-01-12", kind: kind, title: "Easy Run", activityType: nil, status: nil,
                      planId: plan, planName: nil, routineId: nil, queueId: id, plannedShoeId: nil,
                      completed: false, conflict: false)
    }

    @Test func trimsTheNoteAndKeepsItsOwnLines() {
        #expect(CoachNote.shown("\n  Keep it easy.\n\nTalk all the way. \n") == "Keep it easy.\n\nTalk all the way.")
    }

    @Test(arguments: [nil, "", "  \n "])
    func nothingToReadIsNoNote(_ description: String?) {
        #expect(CoachNote.shown(description) == nil)
        #expect(CoachNote.note(forSession: session, in: [workout(session, description)]) == nil)
    }

    @Test func theNoteIsTheSessionsOwn() {
        let workouts = [workout(UUID(), "Another day"), workout(session, "Last long one before the taper.")]
        #expect(CoachNote.note(forSession: session, in: workouts) == "Last long one before the taper.")
        #expect(CoachNote.note(forSession: UUID(), in: workouts) == nil)
    }

    @Test func onlyAnotherPlanHasToBeRead() {
        let entries = [entry(nil, plan: mainPlan, kind: .strength), entry(session, plan: nextBlock)]
        #expect(CoachNote.otherPlan(forSession: session, entries: entries, mainPlan: mainPlan) == nextBlock)
        #expect(CoachNote.otherPlan(forSession: session, entries: entries, mainPlan: nextBlock) == nil)
        #expect(CoachNote.otherPlan(forSession: session, entries: [entry(session, plan: nil)], mainPlan: mainPlan) == nil)
        #expect(CoachNote.otherPlan(forSession: UUID(), entries: entries, mainPlan: mainPlan) == nil)
    }
}
