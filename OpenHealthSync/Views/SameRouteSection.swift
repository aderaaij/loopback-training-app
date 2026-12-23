//
//  SameRouteSection.swift
//  OpenHealthSync
//
//  On a finished run's page: the earlier times the same route was run, with
//  this run among them. Figures only; what they mean is the athlete's to say.
//

import HealthKit
import SwiftUI

struct SameRouteSection: View {
    let runs: SameRouteRuns
    let units: DisplayUnits
    var workoutManager: WorkoutManager

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let shown = runs.shown
        LBDetailSection(
            title: String(localized: "Same route", comment: "Section title on a finished run: the earlier times the athlete ran this route."),
            trailing: String(localized: "\(runs.earlier.count) earlier runs", comment: "Beside the title “Same route”: how many times the athlete ran this route before.")
        ) {
            VStack(spacing: 0) {
                ForEach(shown) { run in
                    if run.id == runs.this.id {
                        row(run, isFastest: run.id == shown.first?.id)
                            .background(
                                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                            )
                            .accessibilityElement(children: .combine)
                    } else {
                        NavigationLink {
                            WorkoutDetailView(summary: summary(run), workoutManager: workoutManager)
                        } label: {
                            row(run, isFastest: run.id == shown.first?.id)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            // So that the dates line up with the title, and the fill behind
            // this run reaches past them.
            .padding(.horizontal, -LB.Space.sm)

            Text(caption)
                .font(.lbBody(.caption))
                .foregroundStyle(LB.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String {
        let since = runs.since.formatted(.dateTime.month(.wide).year())
        return runs.leavesSomeOut
            ? String(localized: "Runs since \(since), fastest first: this one, the five before it and your fastest.",
                     comment: "Under a list of runs on the same route, when there are more than are listed. The placeholder is a month and a year.")
            : String(localized: "Runs since \(since), fastest first.",
                     comment: "Under a list of runs on the same route. The placeholder is a month and a year.")
    }

    private func row(_ run: SameRouteRuns.Run, isFastest: Bool) -> some View {
        let isThis = run.id == runs.this.id
        // In large type the figures go under the date.
        let stacked = textSize > .large
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: LB.Space.xs))
            : AnyLayout(HStackLayout(alignment: .top, spacing: LB.Space.md))

        return HStack(spacing: LB.Space.sm) {
            layout {
                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    Text(run.start.formatted(.dateTime.day().month(.abbreviated).year()))
                        .font(.lbBody(.secondary, isThis ? .semibold : .regular))
                        .foregroundStyle(LB.textPrimary)
                    if isThis || isFastest {
                        Text(marks(isThis: isThis, isFastest: isFastest))
                            .font(.lbBody(.caption, .semibold))
                            .foregroundStyle(isFastest ? LB.accent : LB.textSecondary)
                    }
                }
                if !stacked { Spacer(minLength: 0) }
                VStack(alignment: stacked ? .leading : .trailing, spacing: LB.Space.xxs) {
                    Text(verbatim: DurationText.stopwatch(run.duration))
                        .font(.lbMono(.value, .semibold))
                        .foregroundStyle(isFastest ? LB.accent : LB.textPrimary)
                    Text(verbatim: figures(run))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
            if stacked { Spacer(minLength: 0) }
            Image(systemName: "chevron.right")
                .font(.lbBody(.caption))
                .foregroundStyle(LB.textMuted)
                // This run has nowhere to go; its figures stay in line.
                .opacity(isThis ? 0 : 1)
                .accessibilityHidden(true)
        }
        .padding(LB.Space.sm)
    }

    private func marks(isThis: Bool, isFastest: Bool) -> String {
        var marks: [String] = []
        if isThis {
            marks.append(String(localized: "This run", comment: "Marks the run whose page this is, in a list of runs on the same route."))
        }
        if isFastest {
            marks.append(String(localized: "Fastest", comment: "Marks the fastest run in a list of runs on the same route."))
        }
        return marks.joined(separator: " · ")
    }

    private func figures(_ run: SameRouteRuns.Run) -> String {
        let pace = units.pace(duration: run.duration, meters: run.distance)
        guard let heartRate = run.heartRate else { return pace }
        return "\(pace) · \(heartRate) \(UnitLabel.bpm)"
    }

    private func summary(_ run: SameRouteRuns.Run) -> WorkoutSummary {
        WorkoutSummary(
            id: run.id,
            activityType: WorkoutManager.activityTypeName(.running),
            activityName: WorkoutManager.activityDisplayName(.running),
            startDate: run.start, duration: run.duration, distance: run.distance
        )
    }
}
