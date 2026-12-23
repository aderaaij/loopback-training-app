//
//  KeptPlans.swift
//  OpenHealthSync
//
//  Asks WorkoutKit for the plan it keeps with a workout, and stops waiting
//  when no answer comes.
//
//  `HKWorkout.workoutPlan` hands the question to a process of WorkoutKit's,
//  which looks the workout up in Health. Health holds back the reads of a
//  process it takes for suspended, and after the athlete was first asked for
//  access to the Workout app it took that process for one until the app was
//  started again (iOS 27.3 simulator, December 2026). The question then never
//  returns, also not when its task is cancelled.
//

import Foundation
import HealthKit
import WorkoutKit
import os

@MainActor
final class KeptPlans {
    static let shared = KeptPlans()

    enum Answer<Plan> {
        case plan(Plan)
        /// Run without a plan, or WorkoutKit can't read the one it has.
        case noPlan
        /// Nothing was heard in time, which says nothing about the workout.
        case noAnswer

        var plan: Plan? {
            if case .plan(let plan) = self { plan } else { nil }
        }
    }

    /// An answer takes milliseconds.
    private let patience: Double
    /// How long nothing is asked after a question went unanswered. The next
    /// ones would wait as long, and there can be a year of workouts to send.
    private let pause: TimeInterval
    private var quietUntil: Date?

    init(patience: Double = 5, pause: TimeInterval = 60) {
        self.patience = patience
        self.pause = pause
    }

    func plan(of workout: HKWorkout) async -> Answer<WorkoutPlan> {
        await answer(to: {
            do {
                return try await workout.workoutPlan
            } catch {
                // A workout run without a plan throws (WorkoutKit.ImportError 3
                // on iOS 27) rather than answering nil, so this is the usual case.
                AppLog.sync.debug("No plan to read on workout \(workout.uuid, privacy: .public): \(String(describing: error), privacy: .public)")
                return nil
            }
        })
    }

    func answer<Plan>(to question: @escaping () async -> Plan?) async -> Answer<Plan> {
        if let quietUntil, Date() < quietUntil { return .noAnswer }

        var answer = Answer<Plan>.noAnswer
        var isAnswered = false
        await waitAtMost(patience, for: Task {
            answer = await question().map { .plan($0) } ?? .noPlan
            isAnswered = true
            // Also one that came too late: there are answers again.
            quietUntil = nil
        })
        // A caller that was cancelled didn't wait.
        if !isAnswered, !Task.isCancelled {
            quietUntil = Date().addingTimeInterval(pause)
            AppLog.sync.error("WorkoutKit gave no answer about a workout's plan")
        }
        return answer
    }
}
