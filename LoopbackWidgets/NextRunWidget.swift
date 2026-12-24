//
//  NextRunWidget.swift
//  LoopbackWidgets
//
//  The next planned run: its day, its name, how long it is and the pair of
//  shoes planned for it. A planned strength session shows among the runs, with
//  its day and its name. Small and medium on the Home Screen; three lines, a
//  circle and one line of text on the Lock Screen. A tap opens the run in the
//  app.
//
//  When it is drawn is in `NextRunTimeline.swift`, the circle in
//  `NextRunCircular.swift`, and the one line above the Lock Screen's clock in
//  `NextRunInline.swift`: the Apple Watch's complication uses all three.
//

import SwiftUI
import WidgetKit

struct NextRunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextRunStore.widgetKind, provider: NextRunProvider()) { entry in
            // The colours are read as the views are drawn, right after this.
            let _ = LBThemeStore.shared.use(entry.look)
            NextRunWidgetView(entry: entry)
        }
        .configurationDisplayName("Next Run")
        .description("Your next planned run: its day, how long it is and the shoes you planned for it. Planned strength sessions show too.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Views

struct NextRunWidgetView: View {
    let entry: NextRunEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                NextRunInline(entry: entry)
            case .accessoryRectangular:
                NextRunLockScreen(entry: entry)
            case .accessoryCircular:
                NextRunLockScreenCircle(entry: entry)
            case .systemMedium:
                NextRunMedium(entry: entry)
            default:
                NextRunSmall(entry: entry)
            }
        }
        .widgetURL(link)
        // The Lock Screen's lines are in the system's type, which has room to
        // grow. The circle is drawn to measure.
        .lbFixedTextSize(family == .systemSmall || family == .systemMedium || family == .accessoryCircular)
        .lbMode(mode)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [LB.heroTop, LB.heroBottom], startPoint: .top, endPoint: .bottom)
                .lbMode(mode)
        }
    }

    /// Light or dark as the app is; with the Home Screen when the athlete left
    /// it to the system. On the Lock Screen iOS picks the colours.
    private var mode: LBMode {
        switch family {
        case .systemSmall, .systemMedium: entry.look.mode(onOwnBackground: hasBackground)
        default: .dark
        }
    }

    /// The run's own screen; for a strength session, which has none, and
    /// with nothing planned, the app as it opens.
    private var link: URL? {
        guard case .next(.run(let run), _) = entry.content else { return nil }
        return SessionLink.url(forRun: run.id)
    }
}

// MARK: Small

private struct NextRunSmall: View {
    let entry: NextRunEntry
    @Environment(\.calendar) private var calendar

    var body: some View {
        switch entry.content {
        case .next(let session, _):
            let strength = entry.content.strengthOnTheDay(calendar: calendar)
            NextRunBlock(session: session, now: entry.date, titleLines: strength == nil ? 3 : 2, also: strength)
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
        case .next(let session, let then):
            HStack(alignment: .top, spacing: LB.Space.lg) {
                NextRunBlock(session: session, now: entry.date, titleLines: 2)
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

    private func summary(of session: UpcomingSession) -> String {
        NextRunWording.summary(of: session, now: entry.date, calendar: calendar, locale: locale)
    }
}

// MARK: The next session

/// The day above the run's name, its length and its shoes at the bottom. A
/// strength session has its kind there.
private struct NextRunBlock: View {
    let session: UpcomingSession
    let now: Date
    let titleLines: Int
    /// A strength session on the same day, for a last line.
    var also: UpcomingSession? = nil
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = NextRunInk(mode)
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(verbatim: NextRunWording.when(of: session, now: now, calendar: calendar, locale: locale))
                .font(.lbMono(.caption))
                .textCase(.uppercase)
                .foregroundStyle(ink.accent)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(session.title)
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(ink.primary)
                .lineLimit(titleLines)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            switch session {
            case .run(let run):
                if let length = run.length {
                    Text(length)
                        .font(.lbMono(.value))
                        .foregroundStyle(ink.bright)
                        .lineLimit(1)
                }
                if let shoe = run.shoe {
                    line(shoe, symbol: "shoe.fill", ink)
                }
            case .strength:
                line(session.detail ?? "", symbol: session.symbol, ink)
            }
            if let also {
                line(also.title, symbol: also.symbol, ink)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func line(_ text: String, symbol: String, _ ink: NextRunInk) -> some View {
        HStack(spacing: LB.Space.xs) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.lbBody(.caption))
        .foregroundStyle(ink.secondary)
        .lineLimit(1)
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
            case .next(let session, _):
                Text(session.title)
                    .font(.headline)
                    .widgetAccentable()
                Text(verbatim: NextRunWording.when(of: session, now: entry.date, calendar: calendar, locale: locale))
                let detail = [session.detail, session.run?.shoe].compactMap { $0 }.joined(separator: " · ")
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

/// The circle of the watch's complication, on the disc its round neighbours
/// here have, which keeps it readable on a busy photo. VoiceOver gets the
/// session in words: the circle has room for a few letters only.
private struct NextRunLockScreenCircle: View {
    let entry: NextRunEntry
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            NextRunCircular(entry: entry)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: Text {
        switch entry.content {
        case .next(let session, _):
            Text(verbatim: NextRunWording.spoken(session, now: entry.date, calendar: calendar, locale: locale))
        case .nothingPlanned:
            Text("No runs planned")
        case .unknown:
            Text("Open Loopback to see your next run.")
        }
    }
}
