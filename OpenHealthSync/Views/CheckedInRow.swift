//
//  CheckedInRow.swift
//  OpenHealthSync
//
//  A missed run that has its check-in: the reason and what became of the run,
//  beside the run itself. One with only a reason is a button to the check-in,
//  where it can still be moved or skipped.
//

import SwiftUI

struct CheckedInRow<Content: View>: View {
    let feedback: WorkoutFeedback
    let onDecide: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        if feedback.answer == .reasonOnly {
            Button(action: onDecide) {
                row(Text("Move or skip", comment: "On a missed run that has its reason: opens the choice to move the run to another day or skip it."))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            row(Text(feedback.action.label))
        }
    }

    private func row(_ status: Text) -> some View {
        HStack {
            content
            Spacer()
            VStack(alignment: .trailing, spacing: LB.Space.xxs) {
                Text(verbatim: "\(feedback.reason.emoji) \(feedback.reason.label)")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                status
                    .font(.lbBody(.secondary, .medium))
                    .foregroundStyle(LB.amber)
            }
        }
    }
}
