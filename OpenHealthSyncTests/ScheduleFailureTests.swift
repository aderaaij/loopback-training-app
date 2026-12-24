//
//  ScheduleFailureTests.swift
//  OpenHealthSyncTests
//
//  What the schedule manager knows when something didn't go through: plans
//  that couldn't be read, and a moved run the watch didn't take
//  (Managers/WorkoutScheduleManager.swift).
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite struct ScheduleFailureTests {
    private static let calendar = Calendar(identifier: .gregorian)

    private static func session(_ id: UUID, day: Int) -> ScheduledWorkoutPlan {
        let workout = SingleGoalWorkout(activity: .running, location: .outdoor, goal: .distance(6, .kilometers))
        return ScheduledWorkoutPlan(
            WorkoutPlan(.goal(workout), id: id),
            date: DateComponents(year: 2026, month: 5, day: day, hour: 7, minute: 0)
        )
    }

    private static func date(_ day: Int, hour: Int = 18) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
    }

    @Test func aMovedRunCountsOnlyOnItsNewDay() {
        let moved = UUID()
        func isScheduled(_ schedule: [ScheduledWorkoutPlan]) -> Bool {
            WorkoutScheduleManager.isScheduled(moved, on: Self.date(8), in: schedule, calendar: Self.calendar)
        }
        #expect(isScheduled([Self.session(UUID(), day: 5), Self.session(moved, day: 8)]))
        // Still on the day it was to leave.
        #expect(!isScheduled([Self.session(moved, day: 5)]))
        // Gone from the watch, with another run on the new day.
        #expect(!isScheduled([Self.session(UUID(), day: 8)]))
        #expect(!isScheduled([]))
    }

    /// Nothing listens on the port, so the request fails at once.
    @Test func plansThatCouldNotBeReadAreNotNoPlans() async {
        let manager = WorkoutScheduleManager(apiClient: WorkoutAPIClient(baseURL: "http://127.0.0.1:9", apiKey: "made-up"))
        #expect(!manager.plansLoadFailed)
        await manager.loadAllPlans()
        #expect(manager.plansLoadFailed)
        #expect(!manager.isLoadingPlans)
    }

    @Test func aRefreshThatDidNotGetThroughIsSaid() async {
        let manager = WorkoutScheduleManager(apiClient: WorkoutAPIClient(baseURL: "http://127.0.0.1:9", apiKey: "made-up"))
        #expect(!manager.refreshFailed)
        await manager.refreshFromServer()
        #expect(manager.refreshFailed)
        #expect(!manager.isRefreshing)
        // Another account starts without it.
        manager.reset()
        #expect(!manager.refreshFailed)
    }
}
