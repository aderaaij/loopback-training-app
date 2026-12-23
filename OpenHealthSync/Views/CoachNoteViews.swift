//
//  CoachNoteViews.swift
//  OpenHealthSync
//
//  The coach's note on a planned session: whole on the session's own screen,
//  and folded away with the plan on the page of the run that counted for it.
//

import SwiftUI

/// The note as the coach wrote it: not words to translate, and never cut
/// short.
struct CoachNoteText: View {
    let note: String

    var body: some View {
        Text(verbatim: note)
            .font(.lbBody(.body))
            .foregroundStyle(LB.textBright)
            .lineSpacing(LB.Space.xs)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}

/// One line that opens to the note. On a finished run the figures come
/// first; what the session was for is there to look back at.
struct CoachNoteDisclosure: View {
    let note: String
    @State var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: LB.Space.sm) {
                    Text("From your coach")
                        .font(.lbBody(.secondary, .semibold))
                        .foregroundStyle(LB.accent)
                    Spacer()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.lbBody(.caption, .semibold))
                        .foregroundStyle(LB.accent)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen
                ? Text("Expanded", comment: "Read aloud for a heading that opens and closes a text: the text is showing.")
                : Text("Collapsed", comment: "Read aloud for a heading that opens and closes a text: the text is hidden."))

            if isOpen {
                CoachNoteText(note: note)
            }
        }
    }
}
