//
//  NextRunTimeline.swift
//  LoopbackWidgets
//
//  When the Next Run widget is drawn, and from what: the snapshot in the App
//  Group folder (`NextRunStore`), read again at every midnight ahead.
//
//  The Apple Watch's complication runs on the same timeline: this file is
//  compiled into the watch app's widget extension too
//  (`LoopbackWatchWidgets`), where the folder is the one on the watch.
//

import Foundation
import WidgetKit
#if os(watchOS)
import RelevanceKit
#endif

nonisolated struct NextRunEntry: TimelineEntry {
    let date: Date
    let content: NextRunContent
    /// See `NextRunContent.relevance(at:calendar:)`.
    let score: Float
    /// The theme to draw it in.
    let look: LBLook

    init(date: Date, content: NextRunContent, look: LBLook?, calendar: Calendar) {
        self.date = date
        self.content = content
        self.look = look ?? .standard
        self.score = content.relevance(at: date, calendar: calendar)
    }

    /// What a Smart Stack on the iPhone goes by to bring the widget up on the
    /// day of a run. The Apple Watch doesn't look at it: it asks the provider
    /// (`NextRunProvider.relevance()`).
    var relevance: TimelineEntryRelevance? {
        TimelineEntryRelevance(score: score)
    }
}

nonisolated struct NextRunProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextRunEntry {
        let now = Date()
        return NextRunEntry(date: now, content: .example(at: now, calendar: .current), look: NextRunStore.read()?.look, calendar: .current)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NextRunEntry) -> Void) {
        let now = Date()
        let snapshot = NextRunStore.read()
        var content = NextRunContent(snapshot, at: now, calendar: .current)
        // In the widget gallery an example says more than "nothing planned".
        if context.isPreview {
            if case .next = content {} else { content = .example(at: now, calendar: .current) }
        }
        completion(NextRunEntry(date: now, content: content, look: snapshot?.look, calendar: .current))
    }

    /// One entry for now and one for each midnight ahead, so the day's name
    /// keeps up and a day that has passed makes way without the app running.
    /// The app asks for a new timeline whenever the schedule changes, so
    /// with nothing ahead there is nothing to come back for.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NextRunEntry>) -> Void) {
        let snapshot = NextRunStore.read()
        let calendar = Calendar.current
        let entries = NextRunContent.turningPoints(for: snapshot, from: Date(), calendar: calendar).map {
            NextRunEntry(
                date: $0, content: NextRunContent(snapshot, at: $0, calendar: calendar),
                look: snapshot?.look, calendar: calendar
            )
        }
        completion(Timeline(entries: entries, policy: entries.count > 1 ? .atEnd : .never))
    }

    #if os(watchOS)
    /// When the watch's Smart Stack is to bring the widget up. By the clock
    /// only: "after waking up" would need access to the athlete's sleep, and
    /// the watch app reads no Health data.
    func relevance() async -> WidgetRelevance<Void> {
        let times = NextRunContent.smartStackTimes(for: NextRunStore.read(), from: Date(), calendar: .current)
        return WidgetRelevance(times.map {
            WidgetRelevanceAttribute(context: .date(interval: $0.interval, kind: $0.isPlannedTime ? .scheduled : .default))
        })
    }
    #endif
}

nonisolated extension NextRunContent {
    /// A made-up run, for the widget gallery and for the moment before the
    /// first real one has been read.
    static func example(at now: Date, calendar: Calendar) -> NextRunContent {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let metric = Locale.current.measurementSystem == .metric
        return .next(
            .run(NextRunSnapshot.Run(
                id: UUID(),
                title: String(localized: "Long run"),
                date: calendar.gregorian.dateComponents([.year, .month, .day], from: tomorrow),
                length: metric ? "18 km" : "11 mi",
                figure: NextRunSnapshot.Figure(value: metric ? "18" : "11", unit: metric ? "km" : "mi")
            )),
            then: []
        )
    }
}
