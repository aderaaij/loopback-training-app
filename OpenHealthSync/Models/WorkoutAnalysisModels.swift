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
