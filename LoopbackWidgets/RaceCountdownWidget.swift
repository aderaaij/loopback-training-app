//
//  RaceCountdownWidget.swift
//  LoopbackWidgets
//
//  The days left until the race the plan builds to, read from the same
//  snapshot as the Next Run widget (`NextRunSnapshot.race`). Small and
//  medium on the Home Screen, and a circle, a rectangle and a line on the
//  Lock Screen. Beside the count the medium shows the races on the way or
//  the race's goal (its time, its pace and the plan's week), as chosen in
//  Edit Widget (`RaceCountdownConfiguration`). The count turns over at
//  every midnight without the app running.
//

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Edit Widget

/// What the medium widget shows beside the count. Edit Widget offers it on
/// the medium size only; the others have no room beside the count.
nonisolated struct RaceCountdownConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Race Countdown"
    static let description = IntentDescription("Choose the race to count down to, and what the medium widget shows beside the count.")

    /// The race to count down to. Empty, or "Next main race": the race the
    /// plan builds to.
    @Parameter(title: "Race")
    var race: RaceEntity?

    @Parameter(title: "Beside the count", default: .automatic)
    var beside: RaceCountdownBesideOption

    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemMedium) {
            Summary {
                \.$race
                \.$beside
            }
        } otherwise: {
            Summary { \.$race }
        }
    }

    init() {}
}

/// A race Edit Widget offers to count down to, or the next main race.
nonisolated struct RaceEntity: AppEntity {
    /// The id of the entry that stands for "the race the plan builds to".
    static let nextMainId = "next"

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Race")
    static let defaultQuery = RaceEntityQuery()

    let id: String
    let name: String
    let subtitle: String?

    var displayRepresentation: DisplayRepresentation {
        // A name as the coach wrote it, not a text to look up in the catalog.
        DisplayRepresentation(
            title: "\(name)",
            subtitle: subtitle.map { subtitle -> LocalizedStringResource in "\(subtitle)" }
        )
    }

    static var nextMain: RaceEntity {
        RaceEntity(
            id: nextMainId, name: String(localized: "Next main race"),
            subtitle: String(localized: "The race your plan builds to")
        )
    }

    init(id: String, name: String, subtitle: String?) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
    }

    init(_ race: NextRunSnapshot.Race) {
        self.init(
            id: race.choiceId, name: race.name,
            subtitle: RaceCountdownWording.date(of: race, calendar: .current, locale: .current)
        )
    }
}

nonisolated struct RaceEntityQuery: EntityQuery {
    /// What was stored, found again whether or not the race has gone by: the
    /// widget then goes back to the next main race by itself.
    func entities(for identifiers: [String]) async throws -> [RaceEntity] {
        let races = NextRunStore.read()?.races ?? []
        return identifiers.compactMap { id in
            if id == RaceEntity.nextMainId { return RaceEntity.nextMain }
            return races.first { $0.choiceId == id }.map(RaceEntity.init)
        }
    }

    func suggestedEntities() async throws -> [RaceEntity] {
        let now = Date()
        let ahead = (NextRunStore.read()?.races ?? []).filter {
            ($0.daysLeft(at: now, calendar: .current) ?? -1) >= 0
        }
        return [RaceEntity.nextMain] + ahead.map(RaceEntity.init)
    }

    /// What Edit Widget shows before the athlete has picked: the next main
    /// race, by its name there, in place of the bare word "Race".
    func defaultResult() async -> RaceEntity? {
        RaceEntity.nextMain
    }
}

nonisolated enum RaceCountdownBesideOption: String, AppEnum {
    case automatic
    case racesOnTheWay
    case raceGoal

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Beside the count")
    static let caseDisplayRepresentations: [RaceCountdownBesideOption: DisplayRepresentation] = [
        .automatic: DisplayRepresentation(
            title: "Automatic", subtitle: "The races on the way, or the race goal when there are none"
        ),
        .racesOnTheWay: "Races on the way",
        .raceGoal: DisplayRepresentation(title: "Race goal", subtitle: "Goal time, pace and the plan's week"),
    ]

    var choice: RaceCountdownChoice { RaceCountdownChoice(rawValue: rawValue) ?? .automatic }
}

// MARK: - Timeline

nonisolated struct RaceCountdownEntry: TimelineEntry {
    let date: Date
    let content: RaceCountdown
    /// What the medium widget shows beside the count.
    var beside: RaceCountdownBeside = .nothing
    /// The theme to draw it in.
    var look = LBLook.standard
}

nonisolated struct RaceCountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RaceCountdownEntry {
        let now = Date()
        return RaceCountdownEntry(
            date: now, content: .example(at: now, calendar: .current), beside: .example,
            look: NextRunStore.read()?.look ?? .standard
        )
    }

    func snapshot(for configuration: RaceCountdownConfiguration, in context: Context) async -> RaceCountdownEntry {
        let now = Date()
        let stored = NextRunStore.read()
        let snapshot = stored?.counting(on: configuration.race?.id, at: now, calendar: .current)
        let content = RaceCountdown(snapshot, at: now, calendar: .current)
        // In the widget gallery an example says more than "no race planned".
        if context.isPreview {
            switch content {
            case .ahead, .today: break
            default:
                return RaceCountdownEntry(
                    date: now, content: .example(at: now, calendar: .current), beside: .example,
                    look: snapshot?.look ?? .standard
                )
            }
        }
        return RaceCountdownEntry(
            date: now, content: content,
            beside: RaceCountdownBeside(configuration.beside.choice, snapshot: snapshot, at: now, calendar: .current),
            look: snapshot?.look ?? .standard
        )
    }

    /// One entry for now and one for each midnight ahead, so the count keeps
    /// up without the app. With no race ahead there is nothing to come back
    /// for: the app asks for a new timeline when it writes a snapshot.
    func timeline(for configuration: RaceCountdownConfiguration, in context: Context) async -> Timeline<RaceCountdownEntry> {
        let stored = NextRunStore.read()
        let calendar = Calendar.current
        let choice = configuration.beside.choice
        let picked = configuration.race?.id
        let start = Date()
        let focused = stored?.counting(on: picked, at: start, calendar: calendar)
        let entries = RaceCountdown.turningPoints(for: focused, from: start, calendar: calendar).map { moment in
            // The race picked may be over by then: the next main race follows.
            let snapshot = stored?.counting(on: picked, at: moment, calendar: calendar)
            return RaceCountdownEntry(
                date: moment,
                content: RaceCountdown(snapshot, at: moment, calendar: calendar),
                beside: RaceCountdownBeside(choice, snapshot: snapshot, at: moment, calendar: calendar),
                look: snapshot?.look ?? .standard
            )
        }
        return Timeline(entries: entries, policy: entries.count > 1 ? .atEnd : .never)
    }
}

nonisolated extension RaceCountdown {
    /// A made-up race, for the widget gallery.
    static func example(at now: Date, calendar: Calendar) -> RaceCountdown {
        let days = 27
        let day = calendar.date(byAdding: .day, value: days, to: now) ?? now
        let parts = calendar.gregorian.dateComponents([.year, .month, .day], from: day)
        return .ahead(
            NextRunSnapshot.Race(
                name: String(localized: "Your race"),
                year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1
            ),
            days: days
        )
    }
}

nonisolated extension RaceCountdownBeside {
    /// A made-up goal, for the widget gallery, in the units of the phone's
    /// region.
    static var example: RaceCountdownBeside {
        let metric = Locale.current.measurementSystem == .metric
        return .goal(RaceGoalCard(
            goal: "1:55:00", pace: metric ? "5:27 /km" : "8:46 /mi", week: String(localized: "Week \(6)/\(12)")
        ))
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

    /// "27 days", "Tomorrow" or "Race day": the time left, as the catalog
    /// words it. "Tomorrow" is the Next Run widget's word for the day after
    /// today.
    static func left(_ days: Int) -> String {
        switch days {
        case ..<1: String(localized: "Race day")
        case 1: DayWording.standalone(DayWording.tomorrow)
        default: String(localized: "\(days) days")
        }
    }
}

// MARK: - Widget

struct RaceCountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: NextRunStore.raceWidgetKind, intent: RaceCountdownConfiguration.self, provider: RaceCountdownProvider()
        ) { entry in
            let _ = LBThemeStore.shared.use(entry.look)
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
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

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
        // The Lock Screen's are in the system's type, which has room to grow.
        .lbFixedTextSize(family == .systemSmall || family == .systemMedium)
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
}

// MARK: Small

private struct RaceCountdownSmall: View {
    let entry: RaceCountdownEntry

    var body: some View {
        RaceCountdownBlock(content: entry.content)
    }
}

// MARK: Medium

/// The count on the left and, on the right, the next two races on the way
/// (as the Next Run widget lists the runs after the next) or the race's goal,
/// as chosen in Edit Widget.
private struct RaceCountdownMedium: View {
    let entry: RaceCountdownEntry
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let ink = NextRunInk(mode)
        HStack(alignment: .top, spacing: LB.Space.lg) {
            RaceCountdownBlock(content: entry.content)
            switch entry.beside {
            case .nothing:
                EmptyView()
            case .racesOnTheWay(let later):
                divider(ink)
                VStack(alignment: .leading, spacing: LB.Space.md) {
                    ForEach(later) { later in
                        VStack(alignment: .leading, spacing: LB.Space.xxs) {
                            Text(verbatim: summary(of: later))
                                .font(.lbMono(.caption))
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
            case .goal(let card):
                divider(ink)
                VStack(alignment: .leading, spacing: LB.Space.sm) {
                    if let goal = card.goal { row("Goal", goal, ink: ink) }
                    if let pace = card.pace { row("Pace", pace, ink: ink) }
                    if let week = card.week { row("Plan", week, ink: ink) }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func divider(_ ink: NextRunInk) -> some View {
        Rectangle()
            .fill(ink.line)
            .frame(width: 1)
    }

    /// "Goal" small above "1:55:00".
    private func row(_ label: LocalizedStringKey, _ value: String, ink: NextRunInk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.lbMono(.caption))
                .foregroundStyle(ink.secondary)
            Text(verbatim: value)
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(ink.bright)
                .widgetAccentable()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// "Sun 7 Feb · 49 days".
    private func summary(of later: RaceCountdownLater) -> String {
        let date = RaceCountdownWording.date(of: later.race, calendar: calendar, locale: locale)
        return "\(date) · \(RaceCountdownWording.left(later.days))"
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
        case .ahead(let race, let days) where days > 1:
            block(race, ink: ink) {
                Text(count(days, ink: ink))
                    .font(.lbMono(.value, .medium))
                    .foregroundStyle(ink.bright)
            }
        case .ahead(let race, let days):
            block(race, ink: ink) { word(RaceCountdownWording.left(days), ink: ink) }
        case .today(let race):
            block(race, ink: ink) { word(RaceCountdownWording.left(0), ink: ink) }
        case .noRace:
            note("No race planned", ink: ink)
        case .unknown:
            note("Open Loopback to see your race.", ink: ink)
        }
    }

    /// "119 days" with the number in the display face, large and in the
    /// accent colour, and the rest small beside it. The wording is the
    /// catalog's, so each language's plurals come right.
    private func count(_ days: Int, ink: NextRunInk) -> AttributedString {
        var text = AttributedString(RaceCountdownWording.left(days))
        if let number = text.range(of: String(days)) {
            text[number].font = .lbDisplay(.display, .semibold)
            text[number].foregroundColor = ink.accent
        }
        return text
    }

    /// "Tomorrow" or "Race day" where the count stands, in the display face
    /// and the accent colour, a size down from the number. Two lines where
    /// one is too narrow, as for "Día de la carrera" in a small widget.
    private func word(_ text: String, ink: NextRunInk) -> some View {
        Text(verbatim: text)
            .font(.lbDisplay(.largeTitle, .semibold))
            .foregroundStyle(ink.accent)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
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

/// The days as a number inside a circle, with a chequered flag over it, and
/// "Race day" on the day itself. The rest of the words are for VoiceOver: a
/// circle has no room for them.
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
                    Text(verbatim: RaceCountdownWording.left(0))
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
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
            Text(verbatim: "\(race.name), \(RaceCountdownWording.left(days))")
        case .today(let race):
            Text(verbatim: "\(race.name), \(RaceCountdownWording.left(0))")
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
                heading(Text(verbatim: race.name))
                line(Text(verbatim: RaceCountdownWording.left(days)))
                line(Text(verbatim: RaceCountdownWording.date(of: race, calendar: calendar, locale: locale)))
                    .foregroundStyle(.secondary)
            case .today(let race):
                heading(Text(verbatim: race.name))
                line(Text(verbatim: RaceCountdownWording.left(0)))
                line(Text(verbatim: RaceCountdownWording.date(of: race, calendar: calendar, locale: locale)))
                    .foregroundStyle(.secondary)
            case .noRace:
                heading(Text("Race Countdown"))
                line(Text("No race planned"))
            case .unknown:
                heading(Text("Race Countdown"))
                // Two lines, and no line limit from the stack around it to
                // cut it after the first.
                Text("Open Loopback to see your race.")
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ text: Text) -> some View {
        text
            .font(.headline)
            .widgetAccentable()
            .lineLimit(1)
    }

    private func line(_ text: Text) -> some View {
        text.lineLimit(1)
    }
}

/// One line above the clock. The system puts the date before it and cuts
/// what doesn't fit at the end, so the count comes first and the name after.
private struct RaceCountdownInline: View {
    let entry: RaceCountdownEntry

    var body: some View {
        switch entry.content {
        case .ahead(let race, let days):
            Label {
                Text(verbatim: "\(RaceCountdownWording.left(days)) · \(race.name)")
            } icon: {
                Image(systemName: "flag.checkered")
            }
        case .today(let race):
            Label {
                Text(verbatim: "\(RaceCountdownWording.left(0)) · \(race.name)")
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
