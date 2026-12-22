//
//  IntervalResultsView.swift
//  OpenHealthSync
//
//  A finished run's session step by step: what was asked on the left, what
//  was run on the right. No step is called good or bad: the target stands
//  beside the pace, and pace over a short rep is rough.
//

import SwiftUI

struct LBIntervalResults: View {
    let results: IntervalResults
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(results.rows.enumerated()), id: \.offset) { index, row in
                // A line where the warmup, a block or the cooldown begins.
                if index > 0, results.rows[index - 1].part != row.part {
                    Rectangle().fill(LB.line).frame(height: 1)
                }
                line(row)
            }
        }
        // The first and last rows bring their own padding; the card already
        // has some.
        .padding(.vertical, -LB.Space.sm)
    }

    private func line(_ row: IntervalResults.Row) -> some View {
        let words = IntervalWording(row: row, units: units)
        // Two columns leave too little room for either at the largest sizes.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: LB.Space.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: LB.Space.md))
        return layout {
            VStack(alignment: .leading, spacing: LB.Space.xxs) {
                Text(verbatim: words.name)
                    .font(.lbBody(.body, row.role == .work ? .semibold : .regular))
                    .foregroundStyle(row.state == .notRun ? LB.textTertiary : LB.textPrimary)
                Text(verbatim: words.planned)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: stacked ? .leading : .trailing, spacing: LB.Space.xxs) {
                Text(verbatim: words.result)
                    .font(.lbMono(.value, row.role == .work ? .semibold : .medium))
                    .foregroundStyle(row.state == .notRun ? LB.textTertiary : LB.textBright)
                if let detail = words.detail {
                    Text(verbatim: detail)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                if row.state == .cutShort {
                    Text("Cut short", comment: "On a step of an interval workout that ended before its planned distance or time.")
                        .font(.lbBody(.caption))
                        .foregroundStyle(LB.textSecondary)
                }
            }
            .multilineTextAlignment(stacked ? .leading : .trailing)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, LB.Space.sm)
        .accessibilityElement(children: .combine)
    }
}
