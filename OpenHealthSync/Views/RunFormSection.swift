//
//  RunFormSection.swift
//  OpenHealthSync
//
//  On a finished run's page: its running form next to the athlete's own
//  usual at that pace. It looks as the recovery trends do, and like them it
//  has no colour and no word for good or bad.
//

import SwiftUI

struct RunFormSection: View {
    let form: RunForm
    let units: DisplayUnits
    @State var explains = false

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        LBDetailSection(title: String(
            localized: "Running form",
            comment: "Section title on a finished run: its cadence, ground contact time, vertical oscillation, stride length and power."
        )) {
            VStack(alignment: .leading, spacing: LB.Space.lg) {
                ForEach(form.rows) { row($0) }
            }

            VStack(alignment: .leading, spacing: LB.Space.sm) {
                note(form.basisNote(units: units))
                if form.isLimited {
                    note(HealthHistoryNotice.general(HealthHistoryLimits.Notice(from: form.since, isAll: false)))
                }
                if case .runs = form.basis {
                    note(String(
                        localized: "Form changes with pace, hills and ground. A run outside your usual is no better or worse than one inside it.",
                        comment: "Under the running form of a run. Neither a judgement nor advice."
                    ))
                }
            }

            explainButton
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.lbBody(.caption))
            .foregroundStyle(LB.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ row: RunForm.Row) -> some View {
        // In large type the figure goes under its name.
        let layout = textSize > .large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: LB.Space.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: LB.Space.sm))

        return VStack(alignment: .leading, spacing: LB.Space.xs) {
            layout {
                Text(row.metric.title)
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: LB.Space.xs) {
                    Text(verbatim: row.metric.number(row.value, units: units))
                        .font(.lbMono(.value, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text(verbatim: row.metric.unit(units))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                .fixedSize()
            }
            if let track = row.track(units: units) {
                UsualBar(track: track)
            }
            if let text = row.note(units: units) {
                rowNote(text)
            } else if case .runs = form.basis {
                rowNote(String(localized: "Too few of those runs have this figure for a usual range",
                               comment: "Under a figure of a run, where the other figures have a usual range from earlier runs."))
            }
            if explains {
                rowNote(row.metric.explanation)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func rowNote(_ text: String) -> some View {
        Text(text)
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var explainButton: some View {
        Button {
            explains.toggle()
        } label: {
            HStack(spacing: LB.Space.sm) {
                Text("What these figures are", comment: "Button under a run's running form: shows a sentence about each measurement.")
                    .font(.lbBody(.secondary, .semibold))
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: explains ? "chevron.up" : "chevron.down")
                    .font(.lbBody(.caption, .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(LB.accent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(explains
            ? Text("Expanded", comment: "Read aloud for a heading that opens and closes a text: the text is showing.")
            : Text("Collapsed", comment: "Read aloud for a heading that opens and closes a text: the text is hidden."))
    }
}
