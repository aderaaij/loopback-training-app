//
//  WorkoutAnalysisViews.swift
//  OpenHealthSync
//
//  What the coach wrote about a workout, on the workout's own screen, and
//  the mark that says so in a list. The coach saves the text on the server
//  when the athlete talks the workout through with it; here it can be read,
//  copied and deleted.
//
//  The card itself is `CoachTextSection`, which a plan's review uses too
//  (PlanSummaryView.swift): the same text rules, fold, copy and delete.
//  While there is no text yet, `CoachAskSection` stands in its place with a
//  sentence that asks the coach for one.
//

import SwiftUI
import os

// MARK: - Card (workout screen)

/// "Analysis" card on a workout's detail screen. The parent shows it only
/// when the workout has one; `WorkoutAnalysisAsk` is what a recent run, or a
/// strength session from the athlete's strength app, shows until then.
struct WorkoutAnalysisSection: View {
    let analysis: WorkoutAnalysis
    /// Deletes the analysis on the server and takes this card away. Throws
    /// when the server could not be told, and the text then stays.
    let delete: () async throws -> Void

    var body: some View {
        CoachTextSection(analysis, wording: .analysis, delete: delete)
    }
}

/// In the Analysis card's place on a recent run, or a strength session from
/// the athlete's strength app, that has none: says the coach can write one
/// and gives the sentence that asks for it. `AnalysisAsk` decides when.
struct WorkoutAnalysisAsk: View {
    let started: Date
    /// The strength app the workout came from; nil for a run.
    var strengthApp: StrengthApp?

    var body: some View {
        CoachAskSection(
            title: CoachTextWording.analysis.title,
            lead: lead,
            sentence: AnalysisAsk.sentence(started: started, strengthApp: strengthApp)
        )
    }

    /// The coach reads a strength session's sets in the app itself, so the
    /// athlete is told that it has to be connected.
    private var lead: String {
        if let strengthApp {
            return String(
                localized: "With \(strengthApp.name) connected to your assistant, your coach can go through this strength session with you, set by set, and keep its analysis here. Ask in your own words, or start with this:",
                comment: "On a recent strength workout from the athlete's strength app that has no analysis from the coach yet. The placeholder is the app's name, such as Hevy; the assistant is the AI app the athlete talks to their coach in. A sentence to copy follows."
            )
        }
        return String(
            localized: "Your coach can go through this run with you and keep its analysis here. Ask in your own words, or start with this:",
            comment: "On a recent run that has no analysis from the coach yet. A sentence to copy follows."
        )
    }
}

// MARK: - Card (asking for a text)

/// In the place of a text the coach has not written yet: says the coach can
/// write one and gives a sentence that asks for it.
struct CoachAskSection: View {
    let title: String
    /// What the coach can do here, ending where the sentence begins.
    let lead: String
    /// The request, written as the athlete speaking to the coach.
    let sentence: String

    var body: some View {
        LBDetailSection(title: title) {
            CoachMessage(lead: lead, sentence: sentence)
        }
    }
}

/// A sentence for the coach, to copy. The app cannot ask the coach itself;
/// the athlete does, in whichever assistant and whichever chat they use. The
/// sentence is all that leaves the app.
///
/// Copy is the only button until the athlete picks their assistant app in
/// Settings; one that opens the app then joins it, copying the sentence
/// first, and says so under the buttons when nothing opened.
///
/// Sharing is offered only where asked for (`canShare`). An assistant's app
/// puts what is shared to it in a new chat. For a workout that is away from
/// the chat the athlete already has about their training; for going on with
/// a plan a new chat does as well, since the coach reads all it needs from
/// the server.
struct CoachMessage: View {
    let lead: String
    let sentence: String
    var canShare = false

    @State private var copied = false
    /// Nothing answered to the link: said under the buttons, since a button
    /// that does nothing looks broken.
    @State private var linkDidNotOpen = false
    @AppStorage(CoachAppLink.storageKey) private var coachAppLink = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            Text(lead)
                .font(.lbBody(.body))
                .foregroundStyle(LB.textBright)
                .lineSpacing(LB.Space.xs)
                .fixedSize(horizontal: false, vertical: true)

            Text(sentence)
                .font(.lbBody(.body, .medium))
                .foregroundStyle(LB.textPrimary)
                .lineSpacing(LB.Space.xs)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(LB.Space.md)
                .lbCard(fill: LB.surfaceSunken, radius: LB.Radius.inner)
                .textSelection(.enabled)

            // Three buttons don't fit beside each other in every language or
            // text size.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: LB.Space.sm) { buttons }
                VStack(alignment: .leading, spacing: LB.Space.sm) { buttons }
            }

            if linkDidNotOpen {
                notOpened
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: coachAppLink) { linkDidNotOpen = false }
    }

    @ViewBuilder
    private var buttons: some View {
        if let link = CoachAppLink.url(from: coachAppLink) {
            Button {
                copy()
                linkDidNotOpen = false
                openURL(link) { opened in
                    linkDidNotOpen = !opened
                }
            } label: {
                actionLabel(systemImage: "arrow.up.forward.app") {
                    if let app = CoachAppLink.app(for: coachAppLink) {
                        Text("Open \(app.name)", comment: "Button: copies the sentence above and opens the assistant app the athlete chose in Settings. The placeholder is the app's name, such as Claude.")
                    } else {
                        Text("Open coach", comment: "Button: copies the sentence above and opens the assistant app the athlete chose in Settings.")
                    }
                }
            }
            .buttonStyle(.plain)
        }

        Button(action: copy) {
            actionLabel(systemImage: copied ? "checkmark" : "doc.on.doc") {
                if copied {
                    Text("Copied", comment: "On a button, for a moment after it copied a text to the clipboard.")
                } else {
                    Text("Copy")
                }
            }
        }
        .buttonStyle(.plain)

        if canShare {
            ShareLink(item: sentence) {
                actionLabel(systemImage: "square.and.arrow.up") { Text("Share") }
            }
            .buttonStyle(.plain)
        }
    }

    private var notOpened: Text {
        if let app = CoachAppLink.app(for: coachAppLink) {
            Text(
                "\(app.name) didn't open, but the message is copied. Check that the app is installed.",
                comment: "Under the button that opens the athlete's assistant app, when it did not open. The placeholder is the app's name, such as Claude."
            )
        } else {
            Text(
                "Nothing opened for that link, but the sentence is copied. Check the link under Settings → Training.",
                comment: "Under the Open coach button, when no app answered to the link the athlete typed in Settings."
            )
        }
    }

    private func actionLabel(systemImage: String, @ViewBuilder text: () -> some View) -> some View {
        HStack(spacing: LB.Space.sm) {
            Image(systemName: systemImage)
            text()
                .lineLimit(1)
        }
        .font(.lbBody(.body, .semibold))
        .foregroundStyle(LB.accent)
        .padding(.horizontal, LB.Space.lg)
        .padding(.vertical, LB.Space.sm)
        .background(
            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                .fill(LB.accentTint())
        )
    }

    private func copy() {
        UIPasteboard.general.string = sentence
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

// MARK: - Card (any text from the coach)

/// The words that differ between the coach's texts: the card's heading and
/// what is said around deleting one. Whole sentences per kind, so each can
/// be translated as one.
struct CoachTextWording {
    let title: String
    let deleteQuestion: String
    let deleteConsequence: String
    let deleteFailed: String

    static var analysis: CoachTextWording {
        CoachTextWording(
            title: String(localized: "Analysis", comment: "Heading on a workout's screen: what the coach wrote about this workout after talking it through with the athlete."),
            deleteQuestion: String(localized: "Delete this analysis?"),
            deleteConsequence: String(localized: "The analysis is deleted from your server. This can't be undone."),
            deleteFailed: String(localized: "Couldn't delete the analysis. Check the connection to your server and try again.")
        )
    }

    static var planReview: CoachTextWording {
        CoachTextWording(
            title: String(localized: "Coach's review", comment: "Heading on a finished plan's screen: what the coach wrote about the whole plan after looking back on it with the athlete."),
            deleteQuestion: String(localized: "Delete this review?", comment: "Question before deleting the coach's review of a training plan."),
            deleteConsequence: String(localized: "The review is deleted from your server. This can't be undone.", comment: "Under the question before deleting the coach's review of a training plan."),
            deleteFailed: String(localized: "Couldn't delete the review. Check the connection to your server and try again.", comment: "Shown when the coach's review of a training plan could not be deleted.")
        )
    }
}

/// A text the coach saved, as a card: headline, the text folded when long,
/// who wrote it and when, and a menu to copy or delete it.
struct CoachTextSection: View {
    private let headline: String?
    private let written: Date?
    private let changed: Date?
    private let wording: CoachTextWording
    /// Deletes the text on the server and takes this card away. Throws when
    /// the server could not be told, and the text then stays.
    private let delete: () async throws -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverOn
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var isExpanded = false
    @State private var confirmingDelete = false
    @State private var isDeleting = false
    @State private var deleteFailed = false

    private let text: AnalysisText

    /// How much of a long text shows before "Show more": about ten lines.
    private static let foldedHeight: CGFloat = 230
    /// A text is folded only when that hides this much of it, about four
    /// lines. Less is not worth a button.
    private static let foldSlack: CGFloat = 92

    init(_ source: some CoachText, wording: CoachTextWording, delete: @escaping () async throws -> Void) {
        self.headline = source.shownHeadline
        self.written = source.written
        self.changed = source.changed
        self.wording = wording
        self.delete = delete
        self.text = AnalysisText(source.summary)
    }

    var body: some View {
        LBDetailSection(title: wording.title) {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                if let headline {
                    Text(headline)
                        .font(.lbDisplay(.subheadline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                if !text.blocks.isEmpty {
                    foldingText
                }

                Rectangle().fill(LB.line).frame(height: 1)

                HStack(spacing: LB.Space.sm) {
                    Text(attribution)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                    Spacer()
                    if isDeleting {
                        ProgressView().controlSize(.small).tint(LB.accent)
                    } else {
                        menu
                    }
                }

                if deleteFailed {
                    Text(wording.deleteFailed)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.red)
                }
            }
        }
        .confirmationDialog(
            wording.deleteQuestion,
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: deleteText)
        } message: {
            Text(wording.deleteConsequence)
        }
    }

    // MARK: Text

    /// A long text shows its start and a "Show more". Read aloud it is
    /// never folded: VoiceOver would read on into the hidden part anyway.
    @ViewBuilder
    private var foldingText: some View {
        if isExpanded || voiceOverOn {
            blocks
        } else {
            HeightOffer(height: Self.foldedHeight + Self.foldSlack) {
                ViewThatFits(in: .vertical) {
                    blocks

                    VStack(alignment: .leading, spacing: LB.Space.sm) {
                        blocks
                            .frame(height: Self.foldedHeight, alignment: .top)
                            .clipped()
                            .mask {
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0),
                                        .init(color: .black, location: 0.7),
                                        .init(color: .clear, location: 1),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            }
                        Button {
                            isExpanded = true
                        } label: {
                            Text("Show more", comment: "Button under the start of a long text: shows the rest of it.")
                                .font(.lbBody(.secondary, .semibold))
                                .foregroundStyle(LB.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var blocks: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            ForEach(Array(text.blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let paragraph):
                    line(paragraph)
                case .bullets(let items):
                    VStack(alignment: .leading, spacing: LB.Space.sm) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            // The mark hangs: a second line starts under
                            // the first one's text, not under the mark.
                            HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                                Text(verbatim: "•")
                                    .foregroundStyle(LB.textTertiary)
                                line(item)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .font(.lbBody(.body))
        .foregroundStyle(LB.textBright)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    /// Never cut short with an ellipsis: the fold clips whole lines away.
    private func line(_ text: AttributedString) -> some View {
        Text(Self.styled(text, at: textSize))
            .lineSpacing(LB.Space.xs)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Bold and italic in the app's own face. Left to the system they come
    /// out in a face and weight of its choosing.
    private static func styled(_ source: AttributedString, at textSize: DynamicTypeSize) -> AttributedString {
        var styled = AttributedString()
        for run in source.runs {
            var piece = AttributedString(source[run.range])
            var intent = run.inlinePresentationIntent ?? []
            let strong = intent.contains(.stronglyEmphasized)
            let emphasized = intent.contains(.emphasized)
            if strong || emphasized {
                intent.subtract([.stronglyEmphasized, .emphasized])
                piece.inlinePresentationIntent = intent.isEmpty ? nil : intent
                let weight: Font.Weight = strong ? .semibold : .regular
                piece.font = emphasized ? .lbBodyOblique(.body, weight, at: textSize) : .lbBody(.body, weight)
                if strong { piece.foregroundColor = LB.textPrimary }
            }
            styled.append(piece)
        }
        return styled
    }

    // MARK: Who and when

    private var attribution: String {
        if let changed {
            return String(
                localized: "From your coach · updated \(Self.when(changed))",
                comment: "Under a text the coach wrote about a workout or a plan, when the coach changed it after writing it. The placeholder says when: 'yesterday', '2 days ago' or a day such as '8 Dec'."
            )
        }
        if let written {
            return String(
                localized: "From your coach · \(Self.when(written))",
                comment: "Under a text the coach wrote about a workout or a plan. The placeholder says when it was written: 'yesterday', '2 days ago' or a day such as '8 Dec'."
            )
        }
        return String(localized: "From your coach", comment: "Under a text the coach wrote about a workout or a plan, when it is not known when it was written.")
    }

    /// "2 days ago" within a week, after that the day, with its year once
    /// that is not this year.
    private static func when(_ date: Date) -> String {
        let now = Date()
        let date = min(date, now)
        if now.timeIntervalSince(date) < 7 * 24 * 60 * 60 {
            return date.formatted(.relative(presentation: .named))
        }
        let thisYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(
            thisYear
                ? .dateTime.day().month(.abbreviated)
                : .dateTime.day().month(.abbreviated).year()
        )
    }

    // MARK: Copy and delete

    private var menu: some View {
        Menu {
            Button {
                UIPasteboard.general.string = copyText
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                Label("Delete…", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LB.textTertiary)
                // The mark is small; the place to tap needn't be.
                .frame(width: 44, height: 28, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("More", comment: "Read aloud for a button with three dots: opens a short menu of things to do with the text beside it."))
    }

    /// The headline and the text as they read on screen, without the marks
    /// the coach typed for bold and italic.
    private var copyText: String {
        [headline, text.plain]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private func deleteText() {
        isDeleting = true
        deleteFailed = false
        Task {
            do {
                try await delete()
            } catch {
                AppLog.sync.error("Failed to delete a text from the coach: \(String(describing: error), privacy: .public)")
                deleteFailed = true
            }
            isDeleting = false
        }
    }
}

/// Offers its one child a height to fit into, and is as tall as the child
/// then turns out. A scroll view offers no height at all, and `ViewThatFits`
/// needs one to choose by.
private struct HeightOffer: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        return child.sizeThatFits(ProposedViewSize(width: proposal.width, height: height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: height)
        )
    }
}

// MARK: - Mark (lists)

/// On a workout in a list: the coach wrote an analysis of it. Takes its size
/// and colour from the line of text it sits in.
struct WorkoutAnalysisMark: View {
    var body: some View {
        Image(systemName: "text.bubble")
            .accessibilityLabel(Text("Has an analysis from your coach", comment: "Read aloud for a small mark on a workout in a list."))
    }
}
