//
//  WorkoutAnalysisModels.swift
//  OpenHealthSync
//
//  What the coach wrote about one workout. The assistant saves it on the
//  server when the athlete talks a run through with it; the app reads it
//  inside the workout's context and can remove it, never write it.
//
//  Snake case with timestamps as strings, like the rest of the context (see
//  WorkoutContextModels.swift), and `nonisolated` for the same reason.
//

import Foundation

// MARK: - Wire

/// A text the coach wrote to the athlete and saved on the server: on a
/// workout (its analysis) or on a plan (its review). Both come with an
/// optional headline and the two times the server stamps.
nonisolated protocol CoachText: Sendable {
    /// A few words over the text. The coach may leave it out.
    var headline: String? { get }
    /// Plain text or light Markdown; `AnalysisText` says what is understood.
    var summary: String { get }
    var createdAt: String? { get }
    var updatedAt: String? { get }
}

nonisolated struct WorkoutAnalysis: Decodable, Sendable, Equatable, CoachText {
    /// A few words over the text. The coach may leave it out.
    let headline: String?
    /// Plain text or light Markdown; `AnalysisText` says what is understood.
    let summary: String
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case headline, summary
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - Asking for one

/// When a workout's screen offers a sentence that asks the coach for an
/// analysis, and the sentence. The app cannot ask the coach itself; the
/// athlete does, in whichever assistant they use.
nonisolated enum AnalysisAsk {
    /// How long after a run the offer stays on its screen. An analysis is
    /// for a run still fresh in mind; the screen of last year's run should
    /// not ask for one each time it is opened.
    static let window: TimeInterval = 14 * 24 * 60 * 60

    /// Runs, since the coach is a running coach, and workouts from the
    /// strength app the athlete chose (`strengthApp`, from the workout's
    /// context), whose sets the coach can read in that app. Either only when
    /// the server holds the workout, keeps analyses and has none for it
    /// (`WorkoutContext.awaitsAnalysis`).
    static func isOffered(
        activityType: String,
        strengthApp: StrengthApp? = nil,
        started: Date,
        awaitsAnalysis: Bool,
        now: Date = .now
    ) -> Bool {
        awaitsAnalysis
            && (activityType == "running" || strengthApp != nil)
            && now.timeIntervalSince(started) < window
    }

    /// Names the workout by its day and start time, which is how the athlete
    /// would say it and enough for the coach to find it among their workouts.
    /// A workout from the athlete's strength app is asked about as a strength
    /// session, in that app, where its sets are.
    static func sentence(started: Date, strengthApp: StrengthApp? = nil) -> String {
        let day = started.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let time = started.formatted(date: .omitted, time: .shortened)
        if let strengthApp {
            return String(
                localized: "Look up my strength session of \(day) at \(time) in \(strengthApp.name), go through it with me and save your analysis of it.",
                comment: "A sentence the athlete copies and sends to their AI coach, to ask for an analysis of one strength workout whose sets, reps and weights are in a strength app the assistant can read. The first placeholder is the session's day (\"Tuesday 15 December\"), the second its start time (\"18:30\"), the third the app's name (\"Hevy\"). Written as the athlete speaking to the coach."
            )
        }
        return String(
            localized: "Go through my run of \(day) at \(time) with me and save your analysis of it.",
            comment: "A sentence the athlete copies and sends to their AI coach, to ask for an analysis of one run. The first placeholder is the run's day (\"Sunday 13 December\"), the second its start time (\"07:42\"). Written as the athlete speaking to the coach."
        )
    }
}

nonisolated extension CoachText {
    /// The headline, when it has anything in it.
    var shownHeadline: String? {
        guard let line = headline?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else { return nil }
        return line
    }

    /// Nothing to read: no text and no headline.
    var isBlank: Bool {
        shownHeadline == nil && summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// When the coach wrote it.
    var written: Date? { parseServerDate(createdAt) }

    /// When the coach last changed it, if that was after writing it. Saving
    /// stamps both times a moment apart, which is not a change.
    var changed: Date? {
        guard let updated = parseServerDate(updatedAt) else { return nil }
        guard let written else { return updated }
        return updated.timeIntervalSince(written) > 60 ? updated : nil
    }
}

// MARK: - Text

/// The coach's text as the screen draws it: paragraphs and bullet lists,
/// with bold and italic marked inside them.
///
/// The server promises plain text or a small part of Markdown: paragraphs
/// separated by blank lines, `**bold**`, `*italic*` and lines starting with
/// `- `. A line break inside a paragraph is kept as written. Anything else
/// stays readable as text; in particular a link keeps its words and loses
/// its address, so nothing the coach wrote can be tapped.
nonisolated struct AnalysisText: Sendable, Equatable {
    enum Block: Sendable, Equatable {
        case paragraph(AttributedString)
        case bullets([AttributedString])
    }

    let blocks: [Block]

    init(_ source: String) {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var items: [String] = []

        func endParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(Self.inline(paragraph.joined(separator: "\n"))))
            paragraph = []
        }
        func endList() {
            guard !items.isEmpty else { return }
            blocks.append(.bullets(items.map(Self.inline)))
            items = []
        }

        for rawLine in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                endParagraph()
                endList()
            } else if let item = Self.bulletItem(line) {
                endParagraph()
                items.append(item)
            } else if !items.isEmpty, rawLine.first?.isWhitespace == true {
                // An indented line under a bullet goes on with that bullet.
                items[items.count - 1] += " " + line
            } else if let heading = Self.heading(line) {
                // Not something the coach is meant to write. Shown as a line
                // in bold, which is what was meant by it.
                endParagraph()
                endList()
                var text = Self.inline(heading)
                text.inlinePresentationIntent = .stronglyEmphasized
                blocks.append(.paragraph(text))
            } else {
                endList()
                paragraph.append(line)
            }
        }
        endParagraph()
        endList()
        self.blocks = blocks
    }

    /// The text without its marks, bullets as "• ": for the clipboard.
    var plain: String {
        blocks.map { block in
            switch block {
            case .paragraph(let text):
                String(text.characters)
            case .bullets(let items):
                items.map { "• " + String($0.characters) }.joined(separator: "\n")
            }
        }
        .joined(separator: "\n\n")
    }

    /// The text of a bullet line, or nil when the line is not one.
    private static func bulletItem(_ line: String) -> String? {
        for marker in ["- ", "* ", "+ ", "• "] where line.hasPrefix(marker) {
            let item = line.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
            return item.isEmpty ? nil : item
        }
        return nil
    }

    /// The text of a Markdown heading line ("## Pacing"), or nil.
    private static func heading(_ line: String) -> String? {
        let marks = line.prefix(while: { $0 == "#" })
        guard (1...6).contains(marks.count) else { return nil }
        let rest = line.dropFirst(marks.count)
        guard rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// Bold and italic inside one paragraph or bullet. Text the parser can't
    /// make sense of is shown as it came.
    private static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard var parsed = try? AttributedString(markdown: text, options: options) else {
            return AttributedString(text)
        }
        parsed.link = nil
        parsed.imageURL = nil
        return parsed
    }
}
