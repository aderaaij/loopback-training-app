//
//  RaceCountdownWidget.swift
//  LoopbackWidgets
//
//  The days left until the race the plan builds to, read from the same
//  snapshot as the Next Run widget (`NextRunSnapshot.race`). Small and
//  medium on the Home Screen (the medium lists the races on the way beside
//  the count), and a circle, a rectangle and a line on the Lock Screen. The
//  count turns over at every midnight without the app running.
//

import SwiftUI
import WidgetKit

// MARK: - Timeline

nonisolated struct RaceCountdownEntry: TimelineEntry {
    let date: Date
    let content: RaceCountdown
    /// The races on the way, for the medium widget.
    var later: [RaceCountdownLater] = []
}

nonisolated struct RaceCountdownProvider: TimelineProvider {
    func placeholder(in context: Context) -> RaceCountdownEntry {
        let now = Date()
        return RaceCountdownEntry(date: now, content: .example(at: now, calendar: .current))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (RaceCountdownEntry) -> Void) {
        let now = Date()
        let snapshot = NextRunStore.read()
        var content = RaceCountdown(snapshot, at: now, calendar: .current)
        // In the widget gallery an example says more than "no race planned".
        if context.isPreview {
            switch content {
            case .ahead, .today: break
            default: content = .example(at: now, calendar: .current)
            }
        }
        completion(RaceCountdownEntry(
            date: now, content: content, later: RaceCountdown.later(in: snapshot, at: now, calendar: .current)
        ))
    }

    /// One entry for now and one for each midnight ahead, so the count keeps
    /// up without the app. With no race ahead there is nothing to come back
    /// for: the app asks for a new timeline when it writes a snapshot.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<RaceCountdownEntry>) -> Void) {
        let snapshot = NextRunStore.read()
        let calendar = Calendar.current
        let entries = RaceCountdown.turningPoints(for: snapshot, from: Date(), calendar: calendar).map {
            RaceCountdownEntry(
                date: $0,
                content: RaceCountdown(snapshot, at: $0, calendar: calendar),
                later: RaceCountdown.later(in: snapshot, at: $0, calendar: calendar)
            )
        }
        completion(Timeline(entries: entries, policy: entries.count > 1 ? .atEnd : .never))
    }
}

nonisolated extension RaceCountdown {
    /// A made-up race, for the widget gallery.
    static func example(at now: Date, calendar: Calendar) -> RaceCountdown {
        let days = 27
        let day = calendar.date(byAdding: .day, value: days, to: now) ?? now
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return .ahead(
            NextRunSnapshot.Race(
                name: String(localized: "Your race"),
                year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1
            ),
            days: days
        )
    }
}

// MARK: - Wording

nonisolated enum RaceCountdownWording {
    /// "Sun 27 Dec": the race's day, with the weekday.
    static func date(of race: NextRunSnapshot.Race, calendar: Calendar, locale: Locale) -> String {
        guard let date = race.startOfDay(in: calendar) else { return "" }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// "27 days", "1 day": the count as the catalog words it, with the
    /// number.
    static func days(_ days: Int) -> String {
        String(localized: "\(days) days")
    }
}

// MARK: - Widget

struct RaceCountdownWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextRunStore.raceWidgetKind, provider: RaceCountdownProvider()) { entry in
            RaceCountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("Race Countdown")
        .description("The days left until the race in your plan.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct RaceCountdownWidgetView: View {
    let entry: RaceCountdownEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                RaceCountdownInline(entry: entry)
            case .accessoryCircular:
                RaceCountdownCircle(entry: entry)
            case .accessoryRectangular:
                RaceCountdownLockScreen(entry: entry)
            case .systemMedium:
                RaceCountdownMedium(entry: entry)
            default:
                RaceCountdownSmall(entry: entry)
            }
        }
        // The app is dark only, and so is its widget, whatever the Home
        // Screen is set to.
        .environment(\.colorScheme, .dark)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [LB.heroTop, LB.heroBottom], startPoint: .top, endPoint: .bottom)
        }
    }
}

// MARK: Small

private struct RaceCountdownSmall: View {
    let entry: RaceCountdownEntry

    var body: some View {
        RaceCountdownBlock(content: entry.content)
    }
}

// MARK: Medium

/// The count on the left and, when the plan lists races on the way to it,
/// the next two on the right, as the Next Run widget lists the runs after
/// the next.
private struct RaceCountdownMedium: View {
    let entry: RaceCountdownEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = NextRunInk(mode)
        HStack(alignment: .top, spacing: LB.Space.lg) {
            RaceCountdownBlock(content: entry.content)
            if !entry.later.isEmpty {
                Rectangle()
                    .fill(ink.line)
                    .frame(width: 1)
                VStack(alignment: .leading, spacing: LB.Space.md) {
                    ForEach(entry.later) { later in
                        VStack(alignment: .leading, spacing: LB.Space.xxs) {
                            Text(verbatim: summary(of: later))
                                .font(.lbMono(.caption))
                                .textCase(.uppercase)
                                .foregroundStyle(ink.secondary)
                                .minimumScaleFactor(0.8)
                            Text(verbatim: later.race.name)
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
    }

    /// "Sun 7 Feb · 49 days".
    private func summary(of later: RaceCountdownLater) -> String {
        let date = RaceCountdownWording.date(of: later.race, calendar: calendar, locale: locale)
        return "\(date) · \(RaceCountdownWording.days(later.days))"
    }
}

// MARK: The count

/// The race's day above its name, the count at the bottom: the number
/// large and in the accent colour, its unit beside it.
private struct RaceCountdownBlock: View {
    let content: RaceCountdown
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = NextRunInk(mode)
        switch content {
        case .ahead(let race, let days):
            block(race, ink: ink) {
                Text(count(days, ink: ink))
                    .font(.lbMono(.value, .medium))
                    .foregroundStyle(ink.bright)
            }
        case .today(let race):
            block(race, ink: ink) {
                Text("Today!")
                    .font(.lbDisplay(.display, .semibold))
                    .foregroundStyle(ink.accent)
                    .minimumScaleFactor(0.5)
            }
        case .noRace:
            note("No race planned", ink: ink)
        case .unknown:
            note("Open Loopback to see your race.", ink: ink)
        }
    }

    /// "119 days" with the number in the display face, large and in the
    /// accent colour, and the rest small beside it. The wording is the
    /// catalog's, so "1 day" and each language's plurals come right.
    private func count(_ days: Int, ink: NextRunInk) -> AttributedString {
        var text = AttributedString(RaceCountdownWording.days(days))
        if let number = text.range(of: String(days)) {
            text[number].font = .lbDisplay(.display, .semibold)
            text[number].foregroundColor = ink.accent
        }
        return text
    }

    private func block<Count: View>(
        _ race: NextRunSnapshot.Race, ink: NextRunInk, @ViewBuilder count: () -> Count
    ) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(verbatim: RaceCountdownWording.date(of: race, calendar: calendar, locale: locale))
                .font(.lbMono(.caption))
                .textCase(.uppercase)
                .foregroundStyle(ink.accent)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(verbatim: race.name)
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(ink.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            count()
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func note(_ text: LocalizedStringKey, ink: NextRunInk) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Image(systemName: "flag.checkered")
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

/// The days as a number inside a circle, with a chequered flag over it. The
/// words are for VoiceOver: a circle has no room for them.
private struct RaceCountdownCircle: View {
    let entry: RaceCountdownEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "flag.checkered")
                    .font(.caption)
                    .widgetAccentable()
                switch entry.content {
                case .ahead(_, let days):
                    Text(verbatim: "\(days)")
                        .font(.title2.weight(.semibold))
                        .minimumScaleFactor(0.6)
                case .today:
                    Image(systemName: "checkmark")
                        .font(.title3.weight(.semibold))
                case .noRace, .unknown:
                    Text(verbatim: "–")
                        .font(.title2.weight(.semibold))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: Text {
        switch entry.content {
        case .ahead(let race, let days):
            Text(verbatim: "\(race.name), \(RaceCountdownWording.days(days))")
        case .today(let race):
            Text(verbatim: "\(race.name), \(String(localized: "Race day"))")
        case .noRace:
            Text("No race planned")
        case .unknown:
            Text("Open Loopback to see your race.")
        }
    }
}

/// Three lines beside the clock, in the system's own type like its
/// neighbours there.
private struct RaceCountdownLockScreen: View {
    let entry: RaceCountdownEntry
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch entry.content {
            case .ahead(let race, let days):
                Text(verbatim: race.name)
                    .font(.headline)
                    .widgetAccentable()
                Text("\(days) days")
                Text(verbatim: RaceCountdownWording.date(of: race, calendar: calendar, locale: locale))
                    .foregroundStyle(.secondary)
            case .today(let race):
                Text(verbatim: race.name)
                    .font(.headline)
                    .widgetAccentable()
                Text("Race day")
                Text(verbatim: RaceCountdownWording.date(of: race, calendar: calendar, locale: locale))
                    .foregroundStyle(.secondary)
            case .noRace:
                Text("Race Countdown")
                    .font(.headline)
                    .widgetAccentable()
                Text("No race planned")
            case .unknown:
                Text("Race Countdown")
                    .font(.headline)
                    .widgetAccentable()
                Text("Open Loopback to see your race.")
                    .lineLimit(2)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line above the clock. The system puts the date before it, so the line
/// is short.
private struct RaceCountdownInline: View {
    let entry: RaceCountdownEntry

    var body: some View {
        switch entry.content {
        case .ahead(let race, let days):
            Label {
                Text(verbatim: "\(race.name) · \(RaceCountdownWording.days(days))")
            } icon: {
                Image(systemName: "flag.checkered")
            }
        case .today(let race):
            Label {
                Text(verbatim: "\(race.name) · \(String(localized: "Race day"))")
            } icon: {
                Image(systemName: "flag.checkered")
            }
        case .noRace:
            Label("No race planned", systemImage: "flag.checkered")
        case .unknown:
            Label("Open Loopback", systemImage: "flag.checkered")
        }
    }
}
