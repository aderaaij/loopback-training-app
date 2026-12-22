//
//  NextRunComplication.swift
//  LoopbackWatchWidgets
//
//  How the Next Run complication looks. Its mark is the week ahead: seven
//  days, today first, with the days that have a run lit. Around the circle
//  it is a ring, under the three lines a row. The nearer the next run, the
//  nearer its light is to the start. A planned strength session can be what
//  comes next in the words; the week ahead stays the runs'.
//

import SwiftUI
import WidgetKit

/// A tap opens the watch app, which lists the runs.
struct NextRunComplicationView: View {
    let entry: NextRunEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                NextRunInline(entry: entry)
            case .accessoryCircular:
                NextRunCircular(entry: entry)
            case .accessoryCorner:
                NextRunCorner(entry: entry)
            default:
                NextRunCard(entry: entry)
            }
        }
        // The Smart Stack draws this behind the widget. A watch face leaves
        // it out.
        .containerBackground(for: .widget) {
            LinearGradient(colors: [LB.heroTop, LB.heroBottom], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The complication's colours. Where it is drawn in its own (the Smart Stack
/// and the faces that allow it) they are the app's. A tinted face draws
/// every view in the face's colour and keeps only how opaque it is, so
/// there the steps are the system's.
private struct ComplicationInk {
    let primary: Color
    let secondary: Color
    let accent: Color

    init(_ mode: WidgetRenderingMode) {
        if mode == .fullColor {
            primary = LB.textPrimary
            secondary = LB.textSecondary
            accent = LB.accent
        } else {
            primary = .primary
            secondary = .secondary
            accent = .primary
        }
    }
}

private extension NextRunContent.DayAhead {
    /// How strongly a day is lit.
    var strength: Double {
        switch self {
        case .nextRun: 1
        case .run: 0.5
        case .rest: 0.2
        }
    }
}

// MARK: - Circle

/// The week ahead as a ring, and inside it three short lines: the day of
/// the next run, how long it is as a figure, and the figure's unit. A face
/// that has room for words beside the circle gets the run's name there.
private struct NextRunCircular: View {
    let entry: NextRunEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    /// The circle the lines inside are laid out for. On a watch that draws
    /// it larger or smaller they grow or shrink with it.
    private static let drawnFor: CGFloat = 44

    var body: some View {
        let ink = ComplicationInk(mode)
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                WeekRing(days: entry.content.weekAhead(at: entry.date, calendar: calendar), color: ink.accent)
                Group {
                    if case .next(let session, _) = entry.content {
                        lines(for: session, ink)
                    } else {
                        Image(systemName: "figure.run")
                            .font(.lbDisplay(.subheadline, .semibold))
                            .foregroundStyle(ink.accent)
                            .widgetAccentable()
                    }
                }
                .frame(width: Self.drawnFor, height: Self.drawnFor)
                .scaleEffect(side / Self.drawnFor)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .widgetLabel { label }
    }

    /// The lines are pulled together: a small line of capitals has more air
    /// above and below it than it needs here.
    private func lines(for session: UpcomingSession, _ ink: ComplicationInk) -> some View {
        VStack(spacing: -LB.Space.xs) {
            // "Today" where the circle is wide enough for the word, the
            // weekday where it isn't.
            ViewThatFits(in: .horizontal) {
                Text(verbatim: NextRunWording.shortDay(of: session, now: entry.date, calendar: calendar, locale: locale))
                Text(verbatim: NextRunWording.shortestDay(of: session, now: entry.date, calendar: calendar, locale: locale))
                    // "13 Dec", for a run more than a week off.
                    .minimumScaleFactor(0.6)
            }
            .font(.lbMono(.micro))
            .textCase(.uppercase)
            .foregroundStyle(ink.accent)
            .widgetAccentable()
            // A circle is narrower up there than across its middle.
            .padding(.horizontal, LB.Space.xs)

            if let figure = session.run?.figure {
                Text(figure.value)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(ink.primary)
                    .minimumScaleFactor(0.6)
                Text(figure.unit)
                    .font(.lbMono(.micro))
                    .textCase(.uppercase)
                    .foregroundStyle(ink.secondary)
                    .padding(.horizontal, LB.Space.xs)
            } else if let length = session.run?.length {
                // A snapshot from a build that wrote no figure has the
                // length as one piece of text.
                Text(length)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(ink.primary)
                    .minimumScaleFactor(0.5)
            } else {
                Image(systemName: session.symbol)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(ink.primary)
            }
        }
        .lineLimit(1)
        // Clear of the ring.
        .padding(.horizontal, LB.Space.sm)
    }

    private var label: Text {
        switch entry.content {
        case .next(let session, _):
            Text(session.title)
        case .nothingPlanned:
            Text("No runs planned")
        case .unknown:
            Text("Open Loopback")
        }
    }
}

/// Seven arcs, today first and clockwise from the top.
private struct WeekRing: View {
    let days: [NextRunContent.DayAhead]
    let color: Color

    /// The part of a day's arc left open towards its neighbours. The round
    /// ends of the arcs take up most of it.
    private static let gap = 0.34

    var body: some View {
        let slice = 1 / Double(max(days.count, 1))
        ZStack {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                Circle()
                    .trim(
                        from: (Double(index) + Self.gap / 2) * slice,
                        to: (Double(index) + 1 - Self.gap / 2) * slice
                    )
                    .stroke(
                        color.opacity(day.strength),
                        style: StrokeStyle(lineWidth: LB.Space.xs, lineCap: .round)
                    )
            }
        }
        .rotationEffect(.degrees(-90))
        // Half the line's width, which a stroke draws outside its circle.
        .padding(LB.Space.xxs)
        .widgetAccentable()
    }
}

// MARK: - Three lines

/// The day and time, the run's name, its length and shoes, and the week
/// ahead as a row underneath: the Smart Stack's card, and the larger slots
/// on a watch face.
private struct NextRunCard: View {
    let entry: NextRunEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = ComplicationInk(mode)
        VStack(alignment: .leading, spacing: LB.Space.xxs) {
            switch entry.content {
            case .next(let session, _):
                heading(Text(verbatim: NextRunWording.when(of: session, now: entry.date, calendar: calendar, locale: locale)), ink)
                title(Text(session.title), ink)
                let detail = [session.detail, session.run?.shoe].compactMap { $0 }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(ink.secondary)
                }
            case .nothingPlanned:
                heading(Text("Next Run"), ink)
                title(Text("No runs planned"), ink)
            case .unknown:
                heading(Text("Next Run"), ink)
                // The watch app has nothing of its own to look up: the next
                // run comes from the iPhone.
                title(Text("Open Loopback on your iPhone"), ink)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            WeekRow(days: entry.content.weekAhead(at: entry.date, calendar: calendar), color: ink.accent)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func heading(_ text: Text, _ ink: ComplicationInk) -> some View {
        text
            .font(.lbMono(.caption))
            .textCase(.uppercase)
            .foregroundStyle(ink.accent)
            .widgetAccentable()
            .minimumScaleFactor(0.8)
    }

    private func title(_ text: Text, _ ink: ComplicationInk) -> some View {
        text
            .font(.lbDisplay(.subheadline, .semibold))
            .foregroundStyle(ink.primary)
            .minimumScaleFactor(0.8)
    }
}

/// Seven short bars, today first.
private struct WeekRow: View {
    let days: [NextRunContent.DayAhead]
    let color: Color

    var body: some View {
        HStack(spacing: LB.Space.xs) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                Capsule()
                    .fill(color.opacity(day.strength))
                    .frame(height: LB.Space.xs)
            }
        }
        .widgetAccentable()
    }
}

// MARK: - Corner

/// The runner in the corner of a watch face (a dumbbell when strength comes
/// next), with the day and the run's length along the edge beside it.
private struct NextRunCorner: View {
    let entry: NextRunEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: symbol)
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(ComplicationInk(mode).accent)
                .widgetAccentable()
        }
        .widgetLabel { label }
    }

    private var symbol: String {
        guard case .next(let session, _) = entry.content else { return "figure.run" }
        return session.symbol
    }

    private var label: Text {
        switch entry.content {
        case .next(let session, _):
            Text(verbatim: NextRunWording.summary(of: session, now: entry.date, calendar: calendar, locale: locale))
        case .nothingPlanned:
            Text("No runs planned")
        case .unknown:
            Text("Open Loopback")
        }
    }
}
