//
//  StrengthScheduleViews.swift
//  OpenHealthSync
//
//  Display-only UI for strength sessions and the active strength cycle.
//  Strength entries name a Hevy routine per day; they are never enqueued
//  to WorkoutKit / the watch.
//

import SwiftUI

// MARK: - Strength Session Row

/// A single strength session on the agenda: routine title, plan name,
/// completion ✓ and a subtle run-overlap warning.
struct StrengthSessionRow: View {
    let entry: CalendarEntry
    /// List contexts show the session's date; the day timeline doesn't need it.
    var showsDate: Bool = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()

    private var subtitle: String {
        var parts: [String] = []
        if showsDate, let day = entry.day {
            parts.append(Self.dateFormatter.string(from: day))
        }
        if let planName = entry.planName {
            parts.append(planName)
        }
        return parts.isEmpty
            ? String(localized: "Strength", comment: "Name of an activity: strength training.")
            : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 17))
                .foregroundStyle(LB.violet)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                )

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(entry.title)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                HStack(spacing: LB.Space.sm) {
                    Text(subtitle)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                    if entry.conflict {
                        HStack(spacing: LB.Space.xs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9, weight: .semibold))
                            Text("Run day", comment: "Warning on a strength session that falls on the same day as a run.")
                                .font(.lbBody(.caption, .medium))
                        }
                        .foregroundStyle(LB.amber)
                    }
                }
            }

            Spacer()

            if entry.completed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(LB.green)
                    .accessibilityLabel("Completed")
            }
        }
        .padding(.vertical, LB.Space.xxs)
    }
}

// MARK: - Strength Cycle Card

/// Compact card for the active strength cycle: name, weekly cadence and the
/// cycle horizon ("N days left" / "plan the next one" cue).
struct StrengthCycleCard: View {
    let plan: TrainingPlan
    var scheduleManager: WorkoutScheduleManager

    var body: some View {
        NavigationLink {
            PlanDetailView(plan: plan, scheduleManager: scheduleManager)
        } label: {
            StrengthCycleCardLabel(plan: plan)
        }
        .buttonStyle(.plain)
    }
}

/// The card's visual content, separate from navigation so List rows can pair
/// it with a hidden NavigationLink — a visible link as row content would get
/// the List's own chevron and link styling on top of the card's.
struct StrengthCycleCardLabel: View {
    let plan: TrainingPlan
    @Environment(\.dynamicTypeSize) private var textSize

    private var isLargeType: Bool { textSize >= .xxLarge }

    /// The week's sessions, or what the plan says of itself.
    private var detail: String? {
        [plan.metadata?.schedule?.summary, plan.description].compactMap { $0 }.first { !$0.isEmpty }
    }

    var body: some View {
        // The name has the width to itself, and the chip stands beside the
        // line that can do with less. Larger type puts them all below one
        // another.
        let secondLine = isLargeType
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: LB.Space.xs))
            : AnyLayout(HStackLayout(spacing: LB.Space.sm))

        HStack(spacing: LB.Space.md) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 18))
                .foregroundStyle(LB.violet)
                .frame(width: 42, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                )

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(plan.name)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                secondLine {
                    if let detail {
                        Text(detail)
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textTertiary)
                            .lineLimit(isLargeType ? nil : 1)
                            .frame(maxWidth: isLargeType ? nil : .infinity, alignment: .leading)
                    }
                    horizonChip.layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(LB.textMuted)
        }
        .padding(LB.Space.lg)
        .lbCard()
    }

    /// The cycle-horizon cue: how long until the cycle ends, or the nudge to
    /// go back to Claude and build the next one.
    @ViewBuilder
    private var horizonChip: some View {
        if let days = plan.daysRemaining {
            if days < 0 {
                LBStatusChip(text: "Plan next cycle", color: LB.accent)
            } else if days == 0 {
                LBStatusChip(text: "Ends today", color: LB.amber)
            } else if days <= 7 {
                LBStatusChip(text: "\(days) days left", color: LB.amber)
            } else {
                LBStatusChip(text: "\(days) days left", color: LB.textSecondary)
            }
        }
    }
}
