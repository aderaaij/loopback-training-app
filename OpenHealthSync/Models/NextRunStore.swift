//
//  NextRunStore.swift
//  OpenHealthSync
//
//  Where the Next Run widget's snapshot is kept: one small file in the App
//  Group folder, which the app and its widget extension share and nothing
//  else can open. The app writes it, the widget reads it.
//
//  The watch app keeps a copy of its own in the same way, in the App Group
//  folder on the watch: the phone hands it the snapshot (`WatchLink`), and
//  that is the only place it goes. The complication on the watch face reads
//  that copy.
//
//  This file is compiled into the app, the widget extension, the watch app
//  and the watch app's widget extension.
//

import Foundation

nonisolated enum NextRunStore {
    /// The App Group the app, the watch app and their widget extensions
    /// carry in their entitlements.
    static let appGroup = "group.dev.ardenlab.loopback"
    /// The widget's kind, which is what the app names when it asks iOS to
    /// draw the widget again, and the watch app when it asks the same of
    /// watchOS for the complication.
    static let widgetKind = "NextRun"
    /// The Race Countdown widget's kind. It draws from the same snapshot, so
    /// the app asks iOS to draw it again whenever it writes one.
    static let raceWidgetKind = "RaceCountdown"

    /// Nil where the App Group isn't to be had: a build without the
    /// entitlement, which then simply has a widget with nothing to show.
    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("next-runs.json")
    }

    static func read() -> NextRunSnapshot? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(NextRunSnapshot.self, from: data)
    }

    /// Readable from the first unlock after a restart on, so the Lock Screen
    /// widget can show it while the phone is locked.
    static func write(_ snapshot: NextRunSnapshot) {
        guard let fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - Link to a session

/// The link that opens one planned run in the app. It is the link the app's
/// events in the iOS Calendar already carry (`CalendarSync`), so a tap on
/// the widget and a tap on such an event's link land on the same screen.
nonisolated enum SessionLink {
    static let scheme = "loopbacktraining"
    static let runKeyPrefix = "run-"

    static func url(forRun id: UUID) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "item", value: runKeyPrefix + id.uuidString)]
        return components.url
    }

    /// The run a link names; nil for any other link, a strength session's
    /// included: those have no screen of their own.
    static func runId(from url: URL) -> UUID? {
        guard url.scheme == scheme, url.host == "open",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let item = components.queryItems?.first(where: { $0.name == "item" })?.value,
              item.hasPrefix(runKeyPrefix) else { return nil }
        return UUID(uuidString: String(item.dropFirst(runKeyPrefix.count)))
    }
}
