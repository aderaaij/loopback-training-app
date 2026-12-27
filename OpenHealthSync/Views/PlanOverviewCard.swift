//
//  PlanOverviewCard.swift
//  OpenHealthSync
//
//  Created by Claude on 04/04/2026.
//  Reskinned to the Loopback "plan hero" design.
//

import SwiftUI
import WorkoutKit

struct PlanOverviewCard: View {
    let plan: TrainingPlan
    let planWorkouts: [PlanWorkout]
    let scheduledWorkouts: [ScheduledWorkoutPlan]

    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    /// Position in `metadata.phases`, not the phase itself: a plan repeats
    /// phase names ("Recovery" after each race), so a name can't say which
    /// one was tapped.
    @State private var selectedPhaseIndex: Int?

    /// The plan's sessions, each with what became of it, in the order they
    /// were planned for. A session is done when the server says so or the
    /// watch has ticked it off, whichever knows first.
    private var progress: PlanSessionProgress {
        let calendar = Calendar.current
        let onWatch = Dictionary(scheduledWorkouts.map { ($0.plan.id, $0) }, uniquingKeysWith: { first, _ in first })
        let lifecycle = plan.lifecycle
        return PlanSessionProgress(
            sessions: planWorkouts.map { workout in
                let scheduled = onWatch[workout.id]
                return PlanSessionProgress.Session(
                    day: workout.scheduledDate ?? scheduled.flatMap { calendar.date(from: $0.date) },
                    done: workout.status == "completed" || scheduled?.complete == true,
                    skipped: workout.status == "skipped",
                    optional: workout.isOptional
                )
            },
            planIsOver: lifecycle == .completed || lifecycle == .archived
        )
    }

    /// "Dec 8 — Jan 5", each end in the reader's own order ("8 dec"). Shown
    /// in capitals, which the text view does.
    private var dateRange: String? {
        guard let start = plan.start, let end = plan.end else { return nil }
        let first = start.formatted(.dateTime.month(.abbreviated).day())
        let last = end.formatted(.dateTime.month(.abbreviated).day())
        return "\(first) — \(last)"
    }

    var body: some View {
        let progress = progress
        return VStack(alignment: .leading, spacing: 0) {
            header(progress)
                .padding(.bottom, LB.Space.lg)

            if progress.total > 0 {
                segmentedProgress(progress.marks)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: Self.spoken(progress.marks)))
                    .padding(.bottom, LB.Space.lg)
            }

            currentPhaseRow

            if let phases = plan.metadata?.phases, !phases.isEmpty {
                phasePills(phases)
                    .padding(.top, LB.Space.md)
            }

            if let index = selectedPhaseIndex,
               let phases = plan.metadata?.phases, phases.indices.contains(index) {
                phaseDetail(phases[index])
            }
        }
        .padding(LB.Space.heroInset)
        .background(
            RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [LB.heroTop, LB.heroBottom],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(LBCornerTicks())
                .clipShape(RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous)
                .strokeBorder(LB.textPrimary.opacity(0.09), lineWidth: 1)
        )
        // A session that gets done: its segment fills and the count goes up.
        .animation(LB.Motion.settle, value: progress.marks)
        // As one shape: else every pill and label in the card casts its own.
        .compositingGroup()
        .shadow(color: LB.shadow, radius: 17, x: 0, y: 16)
    }

    // MARK: - Header

    private func header(_ progress: PlanSessionProgress) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(plan.name)
                    .font(.lbDisplay(.headline, .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(LB.textPrimary)
                if let dateRange {
                    Text(dateRange)
                        .textCase(.uppercase)
                        .font(.lbMono(.caption))
                        .tracking(-0.3)
                        .foregroundStyle(LB.textTertiary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: LB.Space.xs) {
                // Strength cycles have no queue workouts — a "0/0" reads broken.
                if progress.total > 0 {
                    HStack(spacing: 0) {
                        Text(verbatim: "\(progress.done)").foregroundStyle(LB.accent)
                            .contentTransition(.numericText(value: Double(progress.done)))
                        Text(verbatim: "/\(progress.total)").foregroundStyle(LB.textMuted)
                    }
                    .font(.lbMono(.metric, .semibold))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(progress.done) of \(progress.total)")
                }
                // A plan that is over or has not begun is not in any week: it
                // shows how long it is.
                Group {
                    if let week = plan.runningWeek() {
                        Text(
                            "Week \(week.number)/\(week.of)",
                            comment: "How far into a plan the athlete is: the current week, then how many weeks the plan has."
                        )
                    } else if let total = plan.totalWeeks {
                        Text(
                            "\(total) wk",
                            comment: "A plan's length in weeks, abbreviated, as in 12 wk. On the status chip of an archived plan, and on the card of a plan that is over or has not begun."
                        )
                    }
                }
                .textCase(.uppercase)
                .font(.lbMono(.caption))
                .tracking(0.5)
                .foregroundStyle(LB.textTertiary)
            }
        }
    }

    // MARK: - Segmented vital progress

    /// One segment per session, in the order they were planned for, each in
    /// the colour of what became of it: done, skipped, missed, up next or
    /// still to come. Laid out inside the width on offer: as a plain row,
    /// the gaps alone gave the bar a minimum width, and a plan with enough
    /// runs made the card, and with it the whole Training screen, wider
    /// than the display. Past that point the bar is drawn in one piece.
    private func segmentedProgress(_ marks: [PlanSessionMark]) -> some View {
        GeometryReader { geo in
            let spacing: CGFloat = 4
            let count = max(marks.count, 1)
            let segmentWidth = (geo.size.width - spacing * CGFloat(count - 1)) / CGFloat(count)

            if segmentWidth >= 3 {
                HStack(spacing: spacing) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                        RoundedRectangle(cornerRadius: LB.Radius.bar, style: .continuous)
                            .fill(Self.color(for: mark))
                            .frame(width: segmentWidth)
                            .lbGlow(mark == .next ? LB.accent : .clear, radius: 5)
                    }
                }
            } else {
                // Too many to tell apart: neighbours of one kind run together,
                // and the one up next keeps a width that can be seen.
                let slice = geo.size.width / CGFloat(count)
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(Array(Self.runs(of: marks).enumerated()), id: \.offset) { _, run in
                            Rectangle()
                                .fill(Self.color(for: run.mark == .next ? .upcoming : run.mark))
                                .frame(width: slice * CGFloat(run.count))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: LB.Radius.bar, style: .continuous))

                    if let next = marks.firstIndex(of: .next) {
                        let marker = max(slice, 6)
                        RoundedRectangle(cornerRadius: LB.Radius.bar, style: .continuous)
                            .fill(LB.accent)
                            .frame(width: marker)
                            .offset(x: min(slice * CGFloat(next), geo.size.width - marker))
                            .lbGlow(LB.accent, radius: 5)
                    }
                }
            }
        }
        .frame(height: 8)
    }

    private static func color(for mark: PlanSessionMark) -> Color {
        switch mark {
        case .done: LB.green
        case .skipped: LB.textMuted
        case .missed: LB.amber
        case .next: LB.accent
        case .upcoming: LB.trackEmpty
        }
    }

    /// What the bar says in colour: "7 done, 1 skipped, 10 to go".
    private static func spoken(_ marks: [PlanSessionMark]) -> String {
        let count = { (kinds: Set<PlanSessionMark>) in marks.count { kinds.contains($0) } }
        let done = count([.done]), skipped = count([.skipped]), missed = count([.missed])
        let ahead = count([.next, .upcoming])
        var spoken: [String] = []
        if done > 0 {
            spoken.append(String(localized: "\(done) sessions done", comment: "Read aloud for the bar of a plan's sessions."))
        }
        if skipped > 0 {
            spoken.append(String(localized: "\(skipped) sessions skipped", comment: "Read aloud for the bar of a plan's sessions."))
        }
        if missed > 0 {
            spoken.append(String(localized: "\(missed) sessions missed", comment: "Read aloud for the bar of a plan's sessions."))
        }
        if ahead > 0 {
            spoken.append(String(localized: "\(ahead) sessions to go", comment: "Read aloud for the bar of a plan's sessions: those still to come."))
        }
        return spoken.joined(separator: ", ")
    }

    /// Neighbouring marks of one kind, counted.
    private static func runs(of marks: [PlanSessionMark]) -> [(mark: PlanSessionMark, count: Int)] {
        var runs: [(mark: PlanSessionMark, count: Int)] = []
        for mark in marks {
            if let last = runs.last, last.mark == mark {
                runs[runs.count - 1].count += 1
            } else {
                runs.append((mark, 1))
            }
        }
        return runs
    }

    // MARK: - Current phase row

    @ViewBuilder
    private var currentPhaseRow: some View {
        // Only a running plan is in one of its phases.
        if plan.lifecycle == .current, let phase = plan.currentPhase {
            HStack(spacing: LB.Space.sm) {
                Image(systemName: "figure.run")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(LB.accent)
                Text("Current phase")
                    .font(.lbBody(.secondary))
                    .tracking(0.3)
                    .foregroundStyle(LB.textTertiary)
                Text(verbatim: "· \(phase.name)")
                    .font(.lbBody(.secondary, .semibold))
                    .foregroundStyle(LB.textPrimary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Phase Pills

    @ViewBuilder
    private func phasePills(_ phases: [PlanPhase]) -> some View {
        // Only a running plan is in one of its phases.
        let currentWeek = plan.lifecycle == .current ? plan.currentWeek ?? -1 : -1

        FlowLayout(spacing: LB.Space.sm) {
            ForEach(Array(phases.enumerated()), id: \.offset) { index, phase in
                let isCurrent = phase.weeks.contains(currentWeek)
                let isSelected = selectedPhaseIndex == index
                let highlight = isCurrent || isSelected

                Button {
                    withAnimation(LB.Motion.settle) {
                        selectedPhaseIndex = isSelected ? nil : index
                    }
                } label: {
                    Text(phase.name)
                        .font(.lbBody(.secondary, highlight ? .semibold : .medium))
                        .foregroundStyle(highlight ? LB.accent : LB.textTertiary)
                        .padding(.horizontal, LB.Space.md)
                        .padding(.vertical, LB.Space.sm)
                        .background(
                            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                                .fill(highlight ? LB.accentTint() : LB.surfaceTile)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                                .strokeBorder(highlight ? LB.accent.opacity(0.4) : .clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: - Phase Detail

    @ViewBuilder
    private func phaseDetail(_ phase: PlanPhase) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Rectangle().fill(LB.line).frame(height: 1).padding(.vertical, LB.Space.xs)

            HStack {
                Text(phase.name)
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.textPrimary)
                Spacer()
                if phase.weeks.count == 1 {
                    Text("Week \(phase.weeks[0] + 1)", comment: "The one week of the plan a phase covers, by number.")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                } else if let first = phase.weeks.first, let last = phase.weeks.last {
                    Text("Weeks \(first + 1)–\(last + 1)", comment: "The weeks of the plan a phase covers: the first and the last, by number.")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }

            if let volume = phase.volumeTargetKm {
                HStack(spacing: LB.Space.xs) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LB.accent)
                    Text(
                        "Target: \(Int(units.distanceValue(km: volume).rounded())) \(units.distanceUnit)/week",
                        comment: "A phase's weekly distance target: the number, then the unit (km or mi)."
                    )
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                }
            }

            if let notes = phase.notes {
                Text(notes)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }

            let phaseWorkouts = workoutsInPhase(phase)
            if !phaseWorkouts.isEmpty {
                VStack(spacing: LB.Space.xs) {
                    ForEach(phaseWorkouts) { workout in
                        HStack(spacing: LB.Space.sm) {
                            Image(systemName: PlanWorkoutStatus.icon(for: workout.status))
                                .font(.system(size: 12))
                                .foregroundStyle(workout.status == "completed" ? LB.green : LB.textMuted)
                                .accessibilityLabel(workout.status == "skipped" ? "Skipped" : "Completed")
                                .accessibilityHidden(!["completed", "skipped"].contains(workout.status))
                            Text(workout.title)
                                .font(.lbBody(.secondary))
                                .foregroundStyle(workout.status == "completed" ? LB.textPrimary : LB.textSecondary)
                            Spacer()
                        }
                    }
                }
                .padding(.top, LB.Space.xxs)
            }
        }
        .padding(.top, LB.Space.sm)
    }

    /// Find plan workouts that fall within a phase's week range.
    private func workoutsInPhase(_ phase: PlanPhase) -> [PlanWorkout] {
        guard let startDate = plan.start else { return [] }
        let calendar = Calendar.current

        return planWorkouts.filter { workout in
            let date = workout.scheduledDate
                ?? scheduledWorkouts.first { $0.plan.id == workout.id }
                    .flatMap { calendar.date(from: $0.date) }
            guard let date else { return false }
            let days = calendar.dateComponents([.day], from: startDate, to: date).day ?? 0
            let week = max(0, days / 7)
            return phase.weeks.contains(week)
        }
    }
}

// MARK: - Loading Placeholder

struct PlanLoadingPlaceholder: View {
    var body: some View {
        HStack(spacing: LB.Space.md) {
            ProgressView()
                .controlSize(.small)
                .tint(LB.accent)
            Text("Loading training plan…")
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(LB.Space.lg)
        .lbCard()
    }
}
