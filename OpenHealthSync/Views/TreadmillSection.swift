//
//  TreadmillSection.swift
//  OpenHealthSync
//
//  On a planned run's page: whether it goes on a treadmill. The Workout app
//  on the watch then starts it as an indoor run.
//

import HealthKit
import SwiftUI
import WorkoutKit
import os

struct TreadmillSection: View {
    let sessionId: UUID
    /// The session as the page was opened with.
    let workout: CustomWorkout

    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    /// What the athlete chose here, until the schedule says the same.
    @State private var chosen: Bool?
    @State private var isSaving = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Toggle(isOn: selection) {
                HStack(spacing: LB.Space.md) {
                    Image(systemName: "figure.run.treadmill")
                        .font(.system(size: 18))
                        .frame(width: 32)
                        .foregroundStyle(LB.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: LB.Space.xxs) {
                        Text("On a treadmill", comment: "Switch on a planned run's page: the athlete will do this run on a treadmill.")
                            .font(.lbBody(.body, .semibold))
                            .foregroundStyle(LB.textPrimary)
                        Text("Your watch starts it as an indoor run: no GPS, so distance and pace are estimates.")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .disabled(isSaving)

            if isOn, workout.hasTargetsOnlyOutdoors {
                Text("The watch has no cadence or power targets indoors, so this run goes without them.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem {
                Text(problem)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(LB.Space.lg)
        .background(
            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.optionOff)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).strokeBorder(LB.line, lineWidth: 1)
        )
    }

    private var isOn: Bool {
        chosen ?? scheduleManager.isOnTreadmill(sessionId) ?? (workout.location == .indoor)
    }

    private var selection: Binding<Bool> {
        Binding(get: { isOn }, set: { choose($0) })
    }

    private func choose(_ onTreadmill: Bool) {
        guard !isSaving, onTreadmill != isOn else { return }
        chosen = onTreadmill
        problem = nil
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                if try await !scheduleManager.setTreadmill(onTreadmill, forSession: sessionId) {
                    problem = String(localized: "Saved, but your watch still has the earlier version. Loopback tries again when it syncs with your server.")
                }
            } catch is SessionLocationUnclear {
                chosen = nil
                problem = String(localized: "Your server didn't answer, so Loopback can't tell whether this was saved. You'll see it here after the next sync.")
            } catch {
                AppLog.scheduling.error("Failed to change where session \(sessionId, privacy: .public) is run: \(String(describing: error), privacy: .public)")
                chosen = nil
                problem = MissedWorkoutFeedbackSheet.unsavedMessage
            }
        }
    }
}

extension CustomWorkout {
    /// Whether a step has a target the watch only knows outdoors.
    var hasTargetsOnlyOutdoors: Bool {
        let steps = [warmup, cooldown].compactMap(\.self) + blocks.flatMap(\.steps).map(\.step)
        return steps.compactMap(\.alert).contains {
            !CustomWorkout.supportsAlert($0, activity: activity, location: .indoor)
        }
    }
}
