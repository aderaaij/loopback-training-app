//
//  ServerNoteBanner.swift
//  OpenHealthSync
//
//  The note about a server that is older than this build needs, at the top
//  of the Training tab. An update of the app installs itself on phones whose
//  servers were not updated, and what the app then misses fails quietly:
//  under Settings → Account alone, nobody would come across the reason.
//

import SwiftUI

struct ServerNoteBanner: View {
    let compatibility: ServerCompatibility

    @AppStorage(ServerCompatibility.putAwayNoteKey) private var putAway = ""

    /// Whether the Training tab has a note to show. The tab asks before it
    /// makes room for one.
    static func isShown(_ session: SessionStore?, putAway: String) -> Bool {
        session?.serverCompatibility.showsNote(putAway: putAway) ?? false
    }

    var body: some View {
        if let message = compatibility.message {
            HStack(alignment: .top, spacing: LB.Space.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.lbDisplay(.headline))
                    .foregroundStyle(LB.amber)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: LB.Space.sm) {
                    Text(message)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let link = compatibility.noteLink {
                        // Plain, with its own colour: in a list row a link
                        // takes the row's ink and the whole row as its
                        // target, the button beside it included.
                        Link(destination: link) {
                            Text("How to update the server", comment: "Link under the note that the server is older than the app needs. Opens the guide on the website.")
                                .font(.lbBody(.secondary, .semibold))
                                .foregroundStyle(LB.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)

                if !compatibility.isSevere {
                    Button {
                        withAnimation(LB.Motion.settle) {
                            putAway = compatibility.noteID ?? ""
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.lbBody(.secondary, .semibold))
                            .foregroundStyle(LB.textMuted)
                            .lbTapTarget(14)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss")
                }
            }
            .padding(LB.Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle(tint: LB.amber)
        }
    }
}
