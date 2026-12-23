//
//  NextRunCircular.swift
//  LoopbackWidgets
//
//  The Next Run widget as a circle: on the iPhone's Lock Screen, and on a
//  watch face. The week ahead is a ring of seven days, today first, with the
//  days that have a run lit; the next session is inside it.
//
//  This file is compiled into the watch app's widget extension too
//  (`LoopbackWatchWidgets`).
//

import SwiftUI
import WidgetKit

/// The week ahead as a ring, and inside it three short lines: the day of
/// the next run, how long it is as a figure, and the figure's unit.
struct NextRunCircular: View {
    let entry: NextRunEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    /// The circle the lines inside are laid out for: a watch's. On a watch
    /// that draws it larger or smaller, and on the iPhone, where it is about
    /// half as large again, they grow or shrink with it.
    private static let drawnFor: CGFloat = 44

    var body: some View {
        let ink = NextRunInk(mode)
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
    }

    /// The lines are pulled together: a small line of capitals has more air
    /// above and below it than it needs here.
    private func lines(for session: UpcomingSession, _ ink: NextRunInk) -> some View {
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
                    #if !os(watchOS)
                    // A symbol has no air of its own above it, so the lines'
                    // pull would put it against the day.
                    .padding(.top, LB.Space.xs)
                    #endif
            }
        }
        .lineLimit(1)
        // Clear of the ring.
        .padding(.horizontal, LB.Space.sm)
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

extension NextRunContent.DayAhead {
    /// How strongly a day is lit.
    var strength: Double {
        switch self {
        case .nextRun: 1
        case .run: 0.5
        case .rest: 0.2
        }
    }
}
