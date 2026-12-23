//
//  RacePacerSection.swift
//  OpenHealthSync
//
//  On the page of a run planned for the day of a race: whether the watch
//  opens it as Apple's Pacer, for the race's distance and goal time.
//

import SwiftUI
import WorkoutKit

struct RacePacerSection: View {
    /// The session as the watch has it.
    let session: ScheduledWorkoutPlan
    let pacer: RacePacer

    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    /// What the athlete chose here, while the watch is being told.
    @State private var chosen: Bool?
    @State private var watchKeptIt = false

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Toggle(isOn: selection) {
                HStack(spacing: LB.Space.md) {
                    Image(systemName: "stopwatch")
                        .font(.system(size: 18))
                        .frame(width: 32)
                        .foregroundStyle(LB.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: LB.Space.xxs) {
                        Text("Pace me to my goal", comment: "Switch on the page of a run planned for the day of a race: the Apple Watch then opens the run as Apple's Pacer, for the race's distance and goal time.")
                            .font(.lbBody(.body, .semibold))
                            .foregroundStyle(LB.textPrimary)
                        if let name = pacer.race.name {
                            Text(verbatim: name)
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textSecondary)
                        }
                        Text(verbatim: figures)
                            .font(.lbMono(.caption))
                            .foregroundStyle(LB.textSecondary)
                    }
                }
            }
            .disabled(chosen != nil)

            note(Text("With this on, your watch opens the run as Apple's Pacer, which shows how far you are ahead of your goal or behind it. It takes the place of the session's steps and alerts; switch it off to have them back.", comment: "Under the switch Pace me to my goal, on the page of a run planned for the day of a race."))
            if scheduleManager.hasWarmup(session) {
                note(Text("The warm-up is left out too: do it before you start the run on your watch.", comment: "Under the switch Pace me to my goal, when the planned session has a warm-up."))
            }
            if isOn {
                note(Text("The pacer goes by the distance your watch measures, which usually comes out a little longer than the course. Stay slightly ahead of it to cross the finish line in time.", comment: "Under the switch Pace me to my goal, once it is on."))
            }
            if watchKeptIt {
                Text("Your watch didn't take the change, so nothing is different. Try again in a moment.", comment: "Under the switch Pace me to my goal, after changing it failed.")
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

    private func note(_ text: Text) -> some View {
        text
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// "21.1 km · 1:55:00 · 5:27 /km"
    private var figures: String {
        [
            IntentPhrasing.plannedDistance(meters: pacer.distance, units: units),
            DurationText.stopwatch(pacer.time),
            units.pace(duration: pacer.time, meters: pacer.distance),
        ].joined(separator: " · ")
    }

    private var isOn: Bool { chosen ?? session.plan.workout.isPacer }

    private var selection: Binding<Bool> {
        Binding(get: { isOn }, set: { choose($0) })
    }

    private func choose(_ paced: Bool) {
        guard chosen == nil, paced != isOn else { return }
        chosen = paced
        watchKeptIt = false
        Task {
            watchKeptIt = await !scheduleManager.setPacer(paced, forSession: session.plan.id)
            chosen = nil
        }
    }
}
