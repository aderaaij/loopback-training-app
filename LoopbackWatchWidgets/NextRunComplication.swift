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
//  The circle and the one line of text are the iPhone widget's too, and in
//  files of their own: `NextRunCircular.swift` and `NextRunInline.swift`.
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
                    .widgetLabel { circleLabel }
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

    /// A face that has room for words beside the circle gets the run's name
    /// there.
    private var circleLabel: Text {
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
        let ink = NextRunInk(mode)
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

    private func heading(_ text: Text, _ ink: NextRunInk) -> some View {
        text
            .font(.lbMono(.caption))
            .textCase(.uppercase)
            .foregroundStyle(ink.accent)
            .widgetAccentable()
            .minimumScaleFactor(0.8)
    }

    private func title(_ text: Text, _ ink: NextRunInk) -> some View {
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
                .foregroundStyle(NextRunInk(mode).accent)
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
