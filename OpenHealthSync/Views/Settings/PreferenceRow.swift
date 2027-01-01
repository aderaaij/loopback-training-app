//
//  PreferenceRow.swift
//  OpenHealthSync
//
//  Settings hub row: tinted icon tile + title + optional subtitle.
//

import SwiftUI

struct PreferenceRow: View {
    private let systemImage: String
    private let tint: Color
    private let title: Text
    private let subtitle: String?

    /// A literal title is a key in the string catalog, as with `Text`. The
    /// subtitle is a value (an account name, a count), shown as it stands.
    init(systemImage: String, tint: Color, title: LocalizedStringKey, subtitle: String? = nil) {
        self.systemImage = systemImage
        self.tint = tint
        self.title = Text(title)
        self.subtitle = subtitle
    }

    @_disfavoredOverload
    init(systemImage: String, tint: Color, title: some StringProtocol, subtitle: String? = nil) {
        self.systemImage = systemImage
        self.tint = tint
        self.title = Text(title)
        self.subtitle = subtitle
    }

    var body: some View {
        HStack(spacing: LB.Space.md) {
            PreferenceIcon(systemImage: systemImage, tint: tint)

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                title
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                if let subtitle {
                    // Two lines at most: a translation that is longer than
                    // the English wraps, where one line cut it in the middle.
                    Text(subtitle)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, LB.Space.xxs)
    }
}

/// The tile with a symbol that a row of Settings starts with. The news of a
/// version (`WhatsNewList`) starts its rows with the same one.
struct PreferenceIcon: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
            .fill(tint.opacity(0.16))
            .frame(width: 36, height: 36)
            .overlay(
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            )
            .accessibilityHidden(true)
    }
}

#Preview {
    List {
        PreferenceRow(systemImage: "person.crop.circle", tint: LB.accent, title: "Account", subtitle: "arden@example.com")
        PreferenceRow(systemImage: "arrow.triangle.2.circlepath", tint: LB.blue, title: "Sync")
    }
    .lbList()
    .preferredColorScheme(.dark)
}
