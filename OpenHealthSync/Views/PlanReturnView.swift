//
//  PlanReturnView.swift
//  OpenHealthSync
//
//  How to go on with the plan after an illness or injury: the choices with
//  what each does (Models/PlanReturn.swift), and once one is made, the
//  message that asks the coach for the rest. Follows "I've recovered", and
//  opens from a finished setback's own screen while nothing was chosen.
//

import SwiftUI

struct PlanReturnView: View {
    let setback: Setback
    let options: PlanReturnOptions
    /// Leaves the sheet it is in. Without one, Done goes back a screen.
    var done: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(SetbackStore.self) private var store
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @State private var selected: PlanReturnOption?
    @State private var made: PlanReturnOption?
    @State private var isSaving = false
    @State private var failed = false

    private var current: PlanReturnOption? { selected ?? options.initial }

    var body: some View {
        Form {
            if let made {
                result(made)
            } else {
                choices
            }
        }
        .lbList()
        .navigationTitle(Text("Your plan", comment: "Title of the screen where the athlete chooses how their training plan goes on after an illness or injury."))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(made != nil || isSaving)
        .interactiveDismissDisabled(isSaving)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if made != nil {
                    Button("Done") {
                        if let done { done() } else { dismiss() }
                    }
                } else {
                    Button("Confirm", action: confirm)
                        .disabled(isSaving || current == nil)
                }
            }
        }
    }

    // MARK: Choosing

    @ViewBuilder
    private var choices: some View {
        LBSection {
            ForEach(options.choices) { option in
                row(option)
            }
        } header: {
            if let name = options.planName {
                Text(verbatim: name)
            }
        } footer: {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                Text("Your plan's weeks kept counting while you were out. How do you want to go on?")
                if let race = options.race {
                    Text(
                        "Your race on \(PlanReturnAsk.day(race.day)) can't move, so nothing changes yet. Your coach can fit the plan to the race with you.",
                        comment: "Under the ways to go on with a training plan after an illness or injury, when the plan has a race ahead. The placeholder is the day of the race."
                    )
                } else {
                    Text("When the plan moves, the runs on your watch move with it. You can't undo that here.")
                }
            }
        }

        if failed {
            LBSection {
                Text("Couldn't save. Check the connection to your server and try again.")
                    .foregroundStyle(LB.red)
            }
        }
    }

    private func row(_ option: PlanReturnOption) -> some View {
        let isSelected = option == current
        return Button {
            selected = option
        } label: {
            HStack(alignment: .top, spacing: LB.Space.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? LB.accent : LB.textMuted)
                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    Text(option.choice?.title ?? "")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    ForEach(details(option), id: \.self) { line in
                        Text(line)
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func details(_ option: PlanReturnOption) -> [String] {
        guard let week = option.fromWeek else {
            return [String(localized: "The weeks you missed are skipped.", comment: "Under 'Keep the original dates': what that means for the training plan.")]
        }
        guard option.weeksMoved > 0, let resumes = option.resumeDay else {
            return [String(localized: "From week \(week) of your plan.", comment: "Under a way to go on with the training plan after an illness or injury. The placeholder is a week of the plan.")]
        }
        var lines = [String(
            localized: "Week \(week) starts again on \(short(resumes)).",
            comment: "Under a way to go on with the training plan after an illness or injury. The first placeholder is a week of the plan, the second a day, as 'Mon 4 Jan'."
        )]
        if option.easyWeeks > 0 {
            lines.append(String(
                localized: "Easy weeks before that: \(option.easyWeeks)",
                comment: "Under a way to go on with the training plan after an illness or injury: how many weeks of easy running come first. The placeholder is 1 or 2."
            ))
        }
        if let end = option.endDay {
            lines.append(String(
                localized: "Your plan then ends on \(short(end)).",
                comment: "Under a way to go on with the training plan after an illness or injury. The placeholder is a day, as 'Sun 14 Mar'."
            ))
        }
        return lines
    }

    private func short(_ day: SetbackDay) -> String {
        day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    // MARK: Chosen

    private func result(_ option: PlanReturnOption) -> some View {
        LBSection {
            CoachMessage(
                lead: option.weeksMoved > 0
                    ? String(localized: "Your plan has moved. The days before it goes on are still empty: your coach can fill them with easy runs. Send this to ask for them:", comment: "After the training plan was moved on because of an illness or injury. A message to copy follows.")
                    : String(localized: "Send this to your coach to go through what comes next together:", comment: "After choosing how to go on with the training plan after an illness or injury, when the plan itself did not move. A message to copy follows."),
                sentence: PlanReturnAsk.sentence(for: option, race: options.race),
                canShare: true
            )
        }
    }

    private func confirm() {
        guard let option = current, let choice = option.choice else { return }
        isSaving = true
        failed = false
        Task {
            do {
                try await store.choosePlanReturn(choice, after: setback)
                made = option
                Haptics.done()
                isSaving = false
                if option.weeksMoved > 0 {
                    // The server queued the new dates; put them on the watch.
                    await scheduleManager.refreshFromServer()
                    await scheduleManager.loadActivePlan()
                }
            } catch {
                failed = true
                isSaving = false
            }
        }
    }
}
