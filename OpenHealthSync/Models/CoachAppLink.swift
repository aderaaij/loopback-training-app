//
//  CoachAppLink.swift
//  OpenHealthSync
//
//  The assistant app the athlete asks their coach in (Settings → Training →
//  AI coach). They pick it by name, or give the link of one that isn't
//  listed. What is kept is the link alone, as it was when it had to be typed:
//  a link typed then still opens, and shows as the app it belongs to. Empty
//  until they choose, and then the cards that give a sentence to ask the
//  coach also offer a button that copies it and opens the app.
//

import Foundation

/// The assistants offered by name. Only ones known to work with a Loopback
/// Server and to open from their link; any other goes under its own link.
nonisolated enum CoachApp: String, CaseIterable, Identifiable, Sendable {
    case claude
    case chatGPT

    var id: String { rawValue }

    /// The app's own name, the same in every language.
    var name: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        }
    }

    var link: String {
        switch self {
        case .claude: "claude://"
        case .chatGPT: "chatgpt://"
        }
    }
}

/// What Settings shows as chosen.
nonisolated enum CoachAppChoice: Hashable, Sendable {
    case none
    case app(CoachApp)
    /// An app that isn't listed, by the link the athlete typed.
    case other
}

nonisolated enum CoachAppLink {
    static let storageKey = "coachAppLink"

    /// The link to open for what was typed, or nil for nothing usable: an
    /// empty field, or text that is not an address with a scheme. Spaces
    /// around it are the keyboard's, not the link's.
    static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains("://") else { return nil }
        guard let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty else { return nil }
        return url
    }

    /// The listed app a link opens, if it is just that app's link.
    static func app(for text: String) -> CoachApp? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return CoachApp.allCases.first { $0.link == trimmed }
    }

    static func choice(for text: String) -> CoachAppChoice {
        if let app = app(for: text) { return .app(app) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .none : .other
    }

    /// Said when the message was copied and nothing answered to the link: a
    /// button that does nothing looks broken.
    static func notOpened(for text: String) -> String {
        if let app = app(for: text) {
            return String(
                localized: "\(app.name) didn't open, but the message is copied. Check that the app is installed.",
                comment: "After the athlete asked to open their assistant app and it did not open: under the button, or said by Siri. The placeholder is the app's name, such as Claude."
            )
        }
        return String(
            localized: "Nothing opened for that link, but the sentence is copied. Check the link under Settings → Training.",
            comment: "After the athlete asked to open their assistant app and no app answered to the link they typed in Settings: under the button, or said by Siri."
        )
    }

    /// What the action that copies the message says when it is done: where to
    /// paste it, or that the chosen app did not open.
    static func copiedMessage(for text: String, opened: Bool) -> String {
        if url(from: text) != nil, !opened { return notOpened(for: text) }
        if opened, let app = app(for: text) {
            return String(
                localized: "The message is copied. Paste it in \(app.name).",
                comment: "Siri, after copying the message for the AI coach and opening the assistant app. The placeholder is the app's name, such as Claude."
            )
        }
        return String(
            localized: "The message is copied. Paste it in a chat with your coach.",
            comment: "Siri, after copying the message for the AI coach, when no assistant app is chosen or the app's name isn't known."
        )
    }
}
