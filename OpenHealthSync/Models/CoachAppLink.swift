//
//  CoachAppLink.swift
//  OpenHealthSync
//
//  The link of the assistant app the athlete asks their coach in
//  (Settings → Training → AI coach), as they typed it: `claude://`,
//  `chatgpt://` or whatever their assistant answers to. Empty until they
//  choose to fill it in, and then the cards that give a sentence to ask the
//  coach also offer a button that copies it and opens the link.
//
//  The app keeps no list of assistants and reads nothing from the link: it is
//  the athlete's own text, opened as it stands, and theirs to keep up to date.
//

import Foundation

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
}
