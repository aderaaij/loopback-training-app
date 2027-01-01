//
//  WhatsNewViews.swift
//  OpenHealthSync
//
//  What a version brought (`WhatsNew`): the sheet that comes up once after
//  an update, the page under Settings → About that keeps it within reach,
//  and the rows both of them show.
//

import SwiftUI

// MARK: - The rows

/// The news of a version as rows: a symbol, a name and a sentence each.
struct WhatsNewList: View {
    let news: WhatsNew

    @Environment(\.hasServer) private var hasServer

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.xl) {
            ForEach(news.items(hasServer: hasServer)) { item in
                HStack(alignment: .top, spacing: LB.Space.md) {
                    PreferenceIcon(systemImage: item.symbol, tint: LB.accent)

                    VStack(alignment: .leading, spacing: LB.Space.xs) {
                        Text(item.title)
                            .font(.lbDisplay(.subheadline, .semibold))
                            .foregroundStyle(LB.textPrimary)
                        Text(item.text)
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textSecondary)
                    }
                    // A sentence takes the lines it needs.
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "VERSION 1.1" over the rows, so the news says which version it is of.
private struct WhatsNewVersionLine: View {
    let version: String

    var body: some View {
        Text("Version \(version)", comment: "Over the news of a version of the app, and under “What's New” in Settings. The placeholder is the version's number, such as 1.1.")
            .font(.lbMono(.caption))
            .textCase(.uppercase)
            .tracking(1)
            .foregroundStyle(LB.textMuted)
    }
}

// MARK: - The sheet after an update

/// What comes up by itself, once: the news and one button to go on.
struct WhatsNewSheet: View {
    let news: WhatsNew

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            LBScrollPage {
                VStack(alignment: .leading, spacing: LB.Space.xxl) {
                    VStack(alignment: .leading, spacing: LB.Space.sm) {
                        Text("What's New", comment: "Title of the news of a version of the app: what the update brought.")
                            .font(.lbDisplay(.title, .semibold))
                            .tracking(-0.4)
                            .foregroundStyle(LB.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        WhatsNewVersionLine(version: news.version)
                    }

                    WhatsNewList(news: news)
                }
                .lbScreenEdge()
                .padding(.top, LB.Space.xxl)
                .padding(.bottom, LB.Space.lg)
            }

            Button {
                dismiss()
            } label: {
                Text("Continue")
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, LB.Space.lg)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accent)
                    )
            }
            .buttonStyle(.plain)
            .lbScreenEdge()
            .padding(.bottom, LB.Space.lg)
        }
        .lbScreen()
    }
}

// MARK: - The page in Settings

/// The same news under Settings → About, for whoever wants to read it again.
struct WhatsNewPage: View {
    let news: WhatsNew

    var body: some View {
        LBScrollPage {
            VStack(alignment: .leading, spacing: LB.Space.xl) {
                WhatsNewVersionLine(version: news.version)
                WhatsNewList(news: news)
            }
            .lbScreenEdge()
            .padding(.vertical, LB.Space.lg)
        }
        .lbScreen()
        .navigationTitle(Text("What's New", comment: "Title of the news of a version of the app: what the update brought."))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The row that leads there, with the version the news is of.
struct WhatsNewRow: View {
    let news: WhatsNew

    var body: some View {
        NavigationLink {
            WhatsNewPage(news: news)
        } label: {
            PreferenceRow(
                systemImage: "sparkles",
                tint: LB.violet,
                title: "What's New",
                subtitle: String(localized: "Version \(news.version)", comment: "Over the news of a version of the app, and under “What's New” in Settings. The placeholder is the version's number, such as 1.1.")
            )
        }
    }
}

// MARK: - Once, after an update

/// Puts the news up on the first open after an update that has some.
///
/// It takes the screen only when nothing else wants it. A link or a
/// notification that opened the app, a question that is waiting, a plan to
/// close, a sheet of iOS's own: the news gives way to each and waits for
/// another launch, since it is the one thing here nobody asked for.
struct WhatsNewAfterUpdate: ViewModifier {
    /// Something else has the screen, or asked for it. The news doesn't come
    /// up then, and makes room when it is up already, as Settings does.
    let givesWay: Bool

    @State private var news: WhatsNew?
    /// Kept, because what asked may be answered and gone within the moment
    /// the news waits: a link to a run is.
    @State private var gaveWay = false
    @State private var isActive = true
    @Environment(\.scenePhase) private var scenePhase
    /// The question after signing in to another account, which is an alert
    /// at the root of the app.
    @AppStorage(SyncPositions.questionKey) private var asksAboutEarlierData = false

    func body(content: Content) -> some View {
        content
            .onChange(of: givesWay, initial: true) { _, gives in
                guard gives else { return }
                gaveWay = true
                news = nil
            }
            // Not active: an alert or a sheet of iOS's own is in front, as
            // when it asks for access to Health.
            .onChange(of: scenePhase, initial: true) { _, phase in
                isActive = phase == .active
            }
            .task {
                // Once the first screen has been seen for a moment. By then
                // whatever opened the app has said what it wants.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, !gaveWay, isActive, !asksAboutEarlierData else { return }
                news = WhatsNew.due()
            }
            .sheet(item: $news) { news in
                WhatsNewSheet(news: news)
                    // Told once it is seen: news that found no room on the
                    // screen is still news at the next launch.
                    .onAppear { WhatsNew.noteTold() }
            }
    }
}
