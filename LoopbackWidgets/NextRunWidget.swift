//
//  NextRunWidget.swift
//  LoopbackWidgets
//
//  The next planned run: its day, its name, how long it is and the pair of
//  shoes planned for it. Small and medium on the Home Screen, and two sizes
//  on the Lock Screen. A tap opens the run in the app.
//

import SwiftUI
import WidgetKit

struct NextRunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextRunStore.widgetKind, provider: NextRunProvider()) { entry in
            NextRunWidgetView(entry: entry)
        }
        .configurationDisplayName("Next Run")
        .description("Your next planned run: its day, how long it is and the shoes you planned for it.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Timeline

nonisolated struct NextRunEntry: TimelineEntry {
    let date: Date
    let content: NextRunContent
}

nonisolated struct NextRunProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextRunEntry {
        let now = Date()
        return NextRunEntry(date: now, content: .example(at: now, calendar: .current))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NextRunEntry) -> Void) {
        let now = Date()
        var content = NextRunContent(NextRunStore.read(), at: now, calendar: .current)
        // In the widget gallery an example says more than "nothing planned".
        if context.isPreview {
            if case .run = content {} else { content = .example(at: now, calendar: .current) }
        }
        completion(NextRunEntry(date: now, content: content))
    }

    /// One entry for now and one for each midnight ahead, so the day's name
    /// keeps up and a day that has passed makes way without the app running.
    /// The app asks for a new timeline whenever the schedule changes, so
    /// with nothing ahead there is nothing to come back for.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NextRunEntry>) -> Void) {
        let snapshot = NextRunStore.read()
        let calendar = Calendar.current
        let entries = NextRunContent.turningPoints(for: snapshot, from: Date(), calendar: calendar).map {
            NextRunEntry(date: $0, content: NextRunContent(snapshot, at: $0, calendar: calendar))
        }
        completion(Timeline(entries: entries, policy: entries.count > 1 ? .atEnd : .never))
    }
}

nonisolated extension NextRunContent {
    /// A made-up run, for the widget gallery and for the moment before the
    /// first real one has been read.
    static func example(at now: Date, calendar: Calendar) -> NextRunContent {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let metric = Locale.current.measurementSystem == .metric
        return .run(
            NextRunSnapshot.Run(
                id: UUID(),
                title: String(localized: "Long run"),
                date: calendar.dateComponents([.year, .month, .day], from: tomorrow),
                length: metric ? "18 km" : "11 mi"
            ),
            then: []
        )
    }
}

// MARK: - Views

struct NextRunWidgetView: View {
    let entry: NextRunEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                NextRunInline(entry: entry)
            case .accessoryRectangular:
                NextRunLockScreen(entry: entry)
            case .systemMedium:
                NextRunMedium(entry: entry)
            default:
                NextRunSmall(entry: entry)
            }
        }
        .widgetURL(link)
        // The app is dark only, and so is its widget, whatever the Home
        // Screen is set to.
        .environment(\.colorScheme, .dark)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [LB.heroTop, LB.heroBottom], startPoint: .top, endPoint: .bottom)
        }
    }

    /// The run's own screen; without a run, the app as it opens.
    private var link: URL? {
        guard case .run(let run, _) = entry.content else { return nil }
        return SessionLink.url(forRun: run.id)
    }
}

/// The widget's colours. In full colour they are the app's. Tinted, clear
/// and on the Lock Screen iOS draws every view in one colour and keeps only
/// how opaque it is, so there the steps are the system's own.
private struct NextRunInk {
    let primary: Color
    let bright: Color
    let secondary: Color
    let accent: Color
    let line: Color

    init(_ mode: WidgetRenderingMode) {
        if mode == .fullColor {
            primary = LB.textPrimary
            bright = LB.textBright
            secondary = LB.textSecondary
            accent = LB.accent
            line = LB.lineStrong
        } else {
            primary = .primary
            bright = .primary
            secondary = .secondary
            accent = .primary
            line = .secondary
        }
    }
}

// MARK: Small

private struct NextRunSmall: View {
    let entry: NextRunEntry

    var body: some View {
        switch entry.content {
        case .run(let run, _):
            NextRunBlock(run: run, now: entry.date, titleLines: 3)
        case .nothingPlanned:
            NextRunNote(text: "No runs planned")
        case .unknown:
            NextRunNote(text: "Open Loopback to see your next run.")
        }
    }
}

// MARK: Medium

private struct NextRunMedium: View {
    let entry: NextRunEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = NextRunInk(mode)
        switch entry.content {
        case .run(let run, let then):
            HStack(alignment: .top, spacing: LB.Space.lg) {
                NextRunBlock(run: run, now: entry.date, titleLines: 2)
                if !then.isEmpty {
                    Rectangle()
                        .fill(ink.line)
                        .frame(width: 1)
                    VStack(alignment: .leading, spacing: LB.Space.md) {
                        ForEach(then.prefix(2)) { later in
                            VStack(alignment: .leading, spacing: LB.Space.xxs) {
                                Text(verbatim: summary(of: later))
                                    .font(.lbMono(.caption))
                                    .textCase(.uppercase)
                                    .foregroundStyle(ink.secondary)
                                Text(later.title)
                                    .font(.lbBody(.secondary, .medium))
                                    .foregroundStyle(ink.bright)
                            }
                            .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .nothingPlanned:
            NextRunNote(text: "No runs planned")
        case .unknown:
            NextRunNote(text: "Open Loopback to see your next run.")
        }
    }

    /// "Sun · 18 km": the day of a later run, and how long it is.
    private func summary(of run: NextRunSnapshot.Run) -> String {
        let day = NextRunWording.shortDay(of: run, now: entry.date, calendar: calendar, locale: locale)
        return [day, run.length].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: The next run

/// The day above the run's name, its length and its shoes at the bottom.
private struct NextRunBlock: View {
    let run: NextRunSnapshot.Run
    let now: Date
    let titleLines: Int
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = NextRunInk(mode)
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(verbatim: NextRunWording.when(of: run, now: now, calendar: calendar, locale: locale))
                .font(.lbMono(.caption))
                .textCase(.uppercase)
                .foregroundStyle(ink.accent)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(run.title)
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(ink.primary)
                .lineLimit(titleLines)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let length = run.length {
                Text(length)
                    .font(.lbMono(.value))
                    .foregroundStyle(ink.bright)
                    .lineLimit(1)
            }
            if let shoe = run.shoe {
                HStack(spacing: LB.Space.xs) {
                    Image(systemName: "shoe.fill")
                    Text(shoe)
                }
                .font(.lbBody(.caption))
                .foregroundStyle(ink.secondary)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Nothing to show

private struct NextRunNote: View {
    let text: LocalizedStringKey
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let ink = NextRunInk(mode)
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Image(systemName: "figure.run")
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(ink.accent)
                .widgetAccentable()
            Spacer(minLength: 0)
            Text(text)
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(ink.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Lock Screen

/// Three lines beside the clock, in the system's own type like its
/// neighbours there.
private struct NextRunLockScreen: View {
    let entry: NextRunEntry
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch entry.content {
            case .run(let run, _):
                Text(run.title)
                    .font(.headline)
                    .widgetAccentable()
                Text(verbatim: NextRunWording.when(of: run, now: entry.date, calendar: calendar, locale: locale))
                let detail = [run.length, run.shoe].compactMap { $0 }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .foregroundStyle(.secondary)
                }
            case .nothingPlanned:
                Text("Next Run")
                    .font(.headline)
                    .widgetAccentable()
                Text("No runs planned")
            case .unknown:
                Text("Next Run")
                    .font(.headline)
                    .widgetAccentable()
                Text("Open Loopback to see your next run.")
                    .lineLimit(2)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line above the clock.
private struct NextRunInline: View {
    let entry: NextRunEntry
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        switch entry.content {
        case .run(let run, _):
            // iOS puts the date before it, so the line is short: the day in
            // its short form leaves the run's name the room.
            let day = NextRunWording.shortDay(of: run, now: entry.date, calendar: calendar, locale: locale)
            Label {
                Text(verbatim: "\(day) · \(run.title)")
            } icon: {
                Image(systemName: "figure.run")
            }
        case .nothingPlanned:
            Label("No runs planned", systemImage: "figure.run")
        case .unknown:
            Label("Open Loopback", systemImage: "figure.run")
        }
    }
}
