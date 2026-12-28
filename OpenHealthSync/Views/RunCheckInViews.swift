//
//  RunCheckInViews.swift
//  OpenHealthSync
//
//  Where the athlete says why a run didn't match its planned session: the
//  sheet that asks, the banner on the Training tab that leads to it, and
//  the card on the workout's own screen, which shows the answer and lets
//  it be changed.
//

import SwiftUI

// MARK: - Sheet

struct RunCheckInSheet: View {
    let checkIn: RunCheckIn

    @Environment(RunCheckInStore.self) private var store
    @Environment(SetbackStore.self) private var setbackStore
    @Environment(\.hasServer) private var hasServer
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    @State private var selected: PlanDeviationReason?
    @State private var note: String

    init(checkIn: RunCheckIn) {
        self.checkIn = checkIn
        _selected = State(initialValue: checkIn.reason.flatMap(PlanDeviationReason.init(rawValue:)))
        _note = State(initialValue: checkIn.note ?? "")
    }

    private var deviation: PlanDeviation { checkIn.deviation }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LB.Space.xl) {
                    header

                    VStack(alignment: .leading, spacing: LB.Space.sm) {
                        LBSectionHeader(title: deviation.question)

                        FlowLayout(spacing: LB.Space.sm) {
                            ForEach(PlanDeviationReason.options(for: deviation.kind)) { reason in
                                RunCheckInChip(reason: reason, isSelected: selected == reason) {
                                    selected = reason
                                }
                            }
                        }
                    }

                    if let selected {
                        TextField(selected.notePrompt, text: $note, axis: .vertical)
                            .font(.lbBody(.body))
                            .foregroundStyle(LB.textPrimary)
                            .lineLimit(2...4)
                            .padding(LB.Space.md)
                            .background(
                                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.optionOff)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                                    .strokeBorder(LB.line, lineWidth: 1)
                            )

                        // The log of illness and injury is a server's.
                        if hasServer, let kind = selected.setbackKind {
                            Text(setbackExplanation(for: kind))
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textTertiary)
                        }

                        Button(action: save) {
                            Text("Save")
                                .font(.lbBody(.body, .semibold))
                                .foregroundStyle(LB.onAccent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, LB.Space.md)
                                .background(
                                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.accent)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Text(checkIn.isRun
                         ? "Your coach reads this with the run, so the next plan change starts from what happened."
                         : "Your coach reads this with the workout, so the next plan change starts from what happened.")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }
                .padding(LB.Space.lg)
            }
            .background(LB.bg)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Check in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                }
                // The button under the note is behind the keyboard while
                // the note is being typed; this one never is.
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(selected == nil)
                }
            }
        }
        .presentationBackground(LB.bg)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: deviation.systemImage)
                .font(.system(size: 30))
                .foregroundStyle(LB.accent)

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(deviation.headline)
                    .font(.lbDisplay(.headline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                Text(verbatim: "\(checkIn.sessionName) · \(checkIn.workoutEnd.formatted(.dateTime.day().month(.abbreviated)))")
                    .textCase(.uppercase)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
                Text(deviation.summary(units: units))
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        }
    }

    private func setbackExplanation(for kind: SetbackKind) -> String {
        let day = min(SetbackDay(checkIn.workoutEnd), .today)
        let alreadyLogged = setbackStore.setback(kind: kind, covering: day) != nil
            || setbackStore.active.contains(where: { $0.kind == kind })
        return kind.checkInExplanation(alreadyLogged: alreadyLogged)
    }

    private func save() {
        guard let selected else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteToSend = trimmed.isEmpty ? nil : trimmed
        // Leave first: the banner that presented this goes once it is answered.
        dismiss()
        Haptics.done()
        store.answer(workoutId: checkIn.workoutId, reason: selected, note: noteToSend)

        // Pain or illness opens (or extends) the setback itself, so it is on
        // record beyond this one run.
        if let kind = selected.setbackKind {
            let setbacks = setbackStore
            let day = checkIn.workoutEnd
            Task { await setbacks.noteSetback(kind: kind, on: day, note: noteToSend) }
        }
    }
}

private struct RunCheckInChip: View {
    let reason: PlanDeviationReason
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: LB.Space.sm) {
                Text(reason.emoji)
                    .font(.lbBody(.body))
                Text(reason.label)
                    .font(.lbBody(.body, .semibold))
            }
            .padding(.horizontal, LB.Space.lg)
            .padding(.vertical, LB.Space.md)
            .background(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .fill(isSelected ? LB.accentTint() : LB.optionOff)
            )
            .foregroundStyle(isSelected ? LB.accent : LB.textBright)
            .overlay {
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .strokeBorder(isSelected ? LB.accent.opacity(0.45) : LB.line, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Banner (Training tab)

/// The newest run that is waiting for an answer. Shows nothing when there
/// is none, so it can sit in a layout unconditionally.
struct RunCheckInBanner: View {
    @Environment(RunCheckInStore.self) private var store
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var answering: RunCheckIn?

    var body: some View {
        // The sheet hangs off a view that stays, not off the card: the card
        // goes the moment the run is answered.
        VStack(spacing: 0) {
            if let checkIn = store.pending.first {
                card(for: checkIn)
            }
        }
        .sheet(item: $answering) { checkIn in
            RunCheckInSheet(checkIn: checkIn)
        }
    }

    private func card(for checkIn: RunCheckIn) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            HStack(alignment: .top, spacing: LB.Space.md) {
                Image(systemName: checkIn.deviation.systemImage)
                    .foregroundStyle(LB.accent)
                    .font(.system(size: 22))

                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    Text(checkIn.deviation.headline(for: checkIn.sessionName))
                        .font(.lbDisplay(.subheadline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text(checkIn.deviation.summary(units: units))
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }

                Spacer()

                Button {
                    withAnimation(LB.Motion.settle) { store.dismiss(workoutId: checkIn.workoutId) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LB.textMuted)
                        .lbTapTarget(14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Not now")
            }

            Button {
                answering = checkIn
            } label: {
                Text("Tell your coach why")
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, LB.Space.md)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.accent)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(LB.Space.lg)
        .cardStyle(tint: LB.accent)
    }
}

// MARK: - Card (workout screen)

/// How this workout differed from its session and what was said about it.
/// Shows nothing for a workout that matched.
struct RunCheckInSection: View {
    let workoutId: UUID

    @Environment(RunCheckInStore.self) private var store
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var answering: RunCheckIn?

    var body: some View {
        VStack(spacing: 0) {
            if let checkIn = store.entry(for: workoutId) {
                LBDetailSection(
                    title: String(localized: "Against the plan", comment: "Heading on a workout's screen: how the run compared with its planned session.")
                ) {
                    VStack(alignment: .leading, spacing: LB.Space.sm) {
                        Text(checkIn.deviation.headline)
                            .font(.lbBody(.body, .semibold))
                            .foregroundStyle(LB.textPrimary)

                        Text(checkIn.deviation.summary(units: units))
                            .font(.lbMono(.caption))
                            .foregroundStyle(LB.textTertiary)

                        if let answer = checkIn.answerLine {
                            Text(answer)
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textSecondary)
                        }

                        Rectangle().fill(LB.line).frame(height: 1)

                        HStack {
                            Text(status(of: checkIn))
                                .font(.lbMono(.caption))
                                .foregroundStyle(LB.textTertiary)
                            Spacer()
                            Button {
                                answering = checkIn
                            } label: {
                                (checkIn.isAnswered
                                 ? Text("Change", comment: "Button beside the reason given for a run that differed from its plan: opens the reasons again to pick another.")
                                 : Text("Say why"))
                                    .font(.lbBody(.secondary, .semibold))
                                    .foregroundStyle(LB.accent)
                                    .lbLineTarget()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .sheet(item: $answering) { checkIn in
            RunCheckInSheet(checkIn: checkIn)
        }
    }

    private func status(of checkIn: RunCheckIn) -> String {
        if !checkIn.isAnswered { return String(localized: "Your coach sees this, not why") }
        return checkIn.answerSent
            ? String(localized: "Your coach sees this")
            : String(localized: "Waiting to reach your server")
    }
}
