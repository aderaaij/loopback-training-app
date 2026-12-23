//
//  RecoveryTrendsView.swift
//  OpenHealthSync
//
//  The "Recovery" segment of the Trends tab: the last week of each daily
//  metric next to the athlete's own usual, and when they slept. The figures
//  come from the server (`RecoveryTrendsModels.swift`); TrendsView loads them,
//  because whether there is a segment at all depends on the answer.
//
//  It describes and does not judge: a value outside the usual range looks
//  like any other, and a late night is a bar further down. No warning colour,
//  no word for it.
//

import SwiftUI

struct RecoveryTrendsView: View {
    let trends: RecoveryTrends
    /// What the athlete shares now. Nothing of another domain is shown.
    let shared: DataDomains
    let onRetry: () async -> Void

    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    var body: some View {
        let recovery = trends.metrics(of: .recovery, sharing: shared)
        let activity = trends.metrics(of: .activity, sharing: shared)
        let chart = shared.contains(.recovery) ? trends.sleep.value.flatMap(SleepChart.init) : nil

        if recovery.isEmpty, activity.isEmpty, chart == nil {
            if trends.hasFailure {
                errorCard
            } else {
                emptyState
            }
        } else {
            LBScrollPage {
                VStack(alignment: .leading, spacing: LB.Space.xl) {
                    if !recovery.isEmpty || !activity.isEmpty {
                        metricsSection(recovery: recovery, activity: activity)
                    }
                    if let chart, let sleep = trends.sleep.value {
                        SleepTimesCard(chart: chart, data: sleep)
                    }
                    if trends.hasFailure {
                        partMissing
                    }
                }
                .padding(.horizontal, LB.Space.lg)
                .padding(.vertical, LB.Space.md)
            }
        }
    }

    // MARK: - The last week against the usual

    private typealias Row = (metric: RecoveryMetric, figures: MetricsUsual.Metric)

    private func metricsSection(recovery: [Row], activity: [Row]) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            LBSectionHeader(title: "Last \(trends.usual.value?.recent.days ?? 7) days")
            // Without a single usual range it is said once, and not per row.
            let hasUsual = (recovery + activity).contains { $0.figures.usual.low != nil }
            if !recovery.isEmpty { metricsCard(recovery, notes: hasUsual) }
            if !activity.isEmpty { metricsCard(activity, notes: hasUsual) }
            Group {
                if hasUsual {
                    Text("The shaded band is your own usual range: where most of your days lay in the four weeks before the last seven days. Ordinary days fall outside it too. It is a description, not a health check.")
                } else {
                    Text("Not enough readings yet for your usual range")
                }
            }
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, LB.Space.xs)
        }
    }

    private func metricsCard(_ rows: [Row], notes: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.metric) { row in
                if row.metric != rows.first?.metric {
                    Rectangle().fill(LB.lineSoft).frame(height: 1)
                }
                UsualRow(metric: row.metric, figures: row.figures, units: units, showsNote: notes)
                    .padding(LB.Space.lg)
            }
        }
        .lbCard()
    }

    // MARK: - Nothing, or not all of it

    // Apple Health answers a refused permission as if there were no data, so
    // the text can't say which of the two it is.
    private var emptyState: some View {
        ContentUnavailableView {
            Label("No recovery data yet", systemImage: "moon.zzz")
        } description: {
            Text("No readings found. If you expected some, check Loopback under Apple Health → Sharing → Apps.",
                 comment: "“Sharing” and “Apps” are screens in Apple's Health app: use the names it shows in your language.")
        }
    }

    private var partMissing: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Text("Some of this couldn't be loaded. Check your connection to the training server and try again.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            retryButton
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    private var errorCard: some View {
        VStack(spacing: LB.Space.md) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28))
                .foregroundStyle(LB.textTertiary)
            Text("Couldn't load trends")
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text("Check your connection to the training server and try again.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .multilineTextAlignment(.center)
            retryButton
        }
        .padding(LB.Space.xl)
        .lbCard()
        .padding(.horizontal, LB.Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var retryButton: some View {
        Button {
            Task { await onRetry() }
        } label: {
            Text("Retry")
                .font(.lbBody(.body, .semibold))
                .foregroundStyle(LB.accent)
                .padding(.horizontal, LB.Space.xl)
                .padding(.vertical, LB.Space.sm)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .fill(LB.accentTint())
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - One metric

private struct UsualRow: View {
    let metric: RecoveryMetric
    let figures: MetricsUsual.Metric
    let units: DisplayUnits
    let showsNote: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            // Beside each other where both fit on the line: next to a long
            // unit in large text the name broke in the middle of the word.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                    title
                    Spacer(minLength: 0)
                    figure
                }
                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    title
                    figure
                }
            }
            if let track = UsualTrack(figures) {
                UsualBar(track: track)
            }
            if showsNote {
                Text(note)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(metric.title)
            .font(.lbBody(.body, .semibold))
            .foregroundStyle(LB.textPrimary)
    }

    private var figure: some View {
        HStack(alignment: .firstTextBaseline, spacing: LB.Space.xs) {
            Text(verbatim: figures.recent.mean.map { metric.number($0, units: units) } ?? "—")
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(LB.textPrimary)
            if figures.recent.mean != nil, let unit = metric.unit(units) {
                Text(verbatim: unit)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var note: String {
        guard let low = figures.usual.low, let high = figures.usual.high else {
            return String(localized: "Not enough readings yet for your usual range")
        }
        let range = metric.range(low, high, units: units)
        guard figures.recent.mean != nil else {
            return String(
                localized: "Usual \(range). Too few readings in the last week for an average.",
                comment: "Under a health measurement. The placeholder is a range with its unit, as in 52 – 54 bpm."
            )
        }
        return String(
            localized: "Usual \(range)",
            comment: "Under a health measurement: the athlete's own usual range. The placeholder is a range with its unit, as in 52 – 54 bpm."
        )
    }
}

/// The usual range as a band, and the last week's average as a marker. On a
/// run's page the marker is the run (`RunFormSection`).
struct UsualBar: View {
    let track: UsualTrack

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: LB.Radius.bar)
                    .fill(LB.trackEmpty)
                    .frame(height: LB.Space.sm)
                RoundedRectangle(cornerRadius: LB.Radius.bar)
                    .fill(LB.violet.opacity(0.45))
                    .frame(width: max(width * (track.high - track.low), LB.Space.xxs), height: LB.Space.sm)
                    .offset(x: width * track.low)
                if let recent = track.recent {
                    RoundedRectangle(cornerRadius: LB.Radius.bar)
                        .fill(LB.textPrimary)
                        .frame(width: LB.Space.xs, height: LB.Space.lg)
                        .offset(x: width * recent - LB.Space.xs / 2)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: LB.Space.lg)
        .accessibilityHidden(true)
    }
}

// MARK: - Sleep times

private struct SleepTimesCard: View {
    let chart: SleepChart
    let data: SleepNights

    /// The night whose figures are under the chart, by its date. The newest
    /// until another bar is tapped.
    @State private var picked: String?

    private static let chartHeight: CGFloat = 180
    private static let axisWidth: CGFloat = 36

    private var selected: SleepChart.Bar? {
        chart.bars.first { $0.id == picked } ?? chart.bars.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            LBSectionHeader(title: "Sleep times")
            if let asleep = usual(data.typical.fellAsleep), let awake = usual(data.typical.wokeUp) {
                LBTileRow {
                    usualTile(asleep, spread: data.typical.fellAsleepSpreadMinutes,
                              label: String(localized: "Usually asleep", comment: "Label under a time of day: when the athlete usually falls asleep."))
                    usualTile(awake, spread: data.typical.wokeUpSpreadMinutes,
                              label: String(localized: "Usually awake", comment: "Label under a time of day: when the athlete usually wakes up."))
                }
            }
            VStack(alignment: .leading, spacing: LB.Space.lg) {
                bars
                if let selected { details(selected) }
            }
            .padding(LB.Space.lg)
            .lbCard()
            Text(footnote)
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, LB.Space.xs)
        }
    }

    private func usual(_ clock: String?) -> String? {
        clock.flatMap(SleepChart.clockMinutes).map { SleepText.clock(minutes: $0) }
    }

    private func usualTile(_ time: String, spread: Int?, label: String) -> some View {
        VStack(spacing: 0) {
            LBTrendTile(value: time, label: label)
            if let spread {
                Text(verbatim: "± \(spread) \(UnitLabel.minutes)")
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
                    // Under its label, inside the tile's own padding.
                    .padding(.top, -LB.Space.md)
                    .padding(.bottom, LB.Space.lg)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The chart

    private var bars: some View {
        HStack(alignment: .top, spacing: LB.Space.sm) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                ForEach(chart.ticks, id: \.self) { tick in
                    Text(verbatim: SleepText.hour(minutes: tick))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .fixedSize()
                        // Centred on its line.
                        .frame(height: 0)
                        .offset(y: y(tick))
                }
            }
            .frame(width: Self.axisWidth, height: Self.chartHeight)

            GeometryReader { geo in
                let slot = geo.size.width / CGFloat(chart.days)
                ZStack(alignment: .topLeading) {
                    ForEach(chart.ticks, id: \.self) { tick in
                        Rectangle().fill(LB.lineSoft)
                            .frame(height: 1)
                            .offset(y: y(tick))
                    }
                    ForEach(chart.bars) { bar in
                        RoundedRectangle(cornerRadius: LB.Radius.bar)
                            .fill(LB.violet.opacity(bar.id == selected?.id ? 1 : 0.45))
                            .frame(width: max(slot * 0.66, 1), height: max(y(bar.end) - y(bar.start), 1))
                            .offset(x: slot * (CGFloat(bar.day) + 0.17), y: y(bar.start))
                    }
                    ForEach(chart.usual, id: \.self) { minutes in
                        Line()
                            .stroke(LB.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .frame(height: 1)
                            .offset(y: y(minutes))
                    }
                }
                .contentShape(Rectangle())
                // A tap and not a drag, which would hold up the page's scroll.
                .onTapGesture { location in
                    let day = Double(location.x / slot) - 0.5
                    picked = chart.bars.min { abs(Double($0.day) - day) < abs(Double($1.day) - day) }?.id
                }
            }
            .frame(height: Self.chartHeight)
        }
        .padding(.vertical, LB.Space.xs)
        .accessibilityElement()
        .accessibilityLabel(Text("Sleep times"))
        .accessibilityValue(Text(verbatim: selected.map { "\(day($0.night)), \(times($0))" } ?? ""))
        .accessibilityAdjustableAction { direction in
            guard let index = chart.bars.firstIndex(where: { $0.id == selected?.id }) else { return }
            let next = direction == .increment ? index + 1 : index - 1
            if chart.bars.indices.contains(next) { picked = chart.bars[next].id }
        }
    }

    private func y(_ minutes: Int) -> CGFloat {
        Self.chartHeight * CGFloat(minutes - chart.from) / CGFloat(max(chart.to - chart.from, 1))
    }

    // MARK: One night

    private func details(_ bar: SleepChart.Bar) -> some View {
        VStack(spacing: LB.Space.sm) {
            HStack {
                Text(day(bar.night))
                    .font(.lbBody(.body, .semibold))
                Spacer()
                Text(verbatim: times(bar))
                    .font(.lbMono(.value, .semibold))
            }
            .foregroundStyle(LB.textPrimary)
            fact(String(localized: "Asleep", comment: "Beside a length of time: how long the athlete slept that night."),
                 SleepText.length(bar.night.asleepSeconds))
            fact(String(localized: "Awake", comment: "Beside a length of time: how long the athlete lay awake during the night."),
                 SleepText.length(bar.night.awakeSeconds))
            fact(String(localized: "Awakenings", comment: "Beside a number: how many times the athlete woke up during the night."),
                 "\(bar.night.awakenings)")
            if bar.night.unrecordedSeconds >= 60 {
                fact(String(localized: "Not recorded", comment: "Beside a length of time: the part of the night the watch has no readings of."),
                     SleepText.length(bar.night.unrecordedSeconds))
            }
            if bar.night.otherSleepSeconds >= 60 {
                fact(String(localized: "Other sleep that day", comment: "Beside a length of time: naps and other sleep outside the night."),
                     SleepText.length(bar.night.otherSleepSeconds))
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
            Spacer()
            Text(verbatim: value)
                .font(.lbMono(.value))
                .foregroundStyle(LB.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func times(_ bar: SleepChart.Bar) -> String {
        "\(SleepText.clock(minutes: bar.start)) – \(SleepText.clock(minutes: bar.end))"
    }

    private func day(_ night: SleepNight) -> String {
        ScheduleDay.date(from: night.date)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? night.date
    }

    private var footnote: String {
        let zone = data.timezone
        let times = data.timezoneIsAthletes
            ? String(localized: "All times are in your home time zone (\(zone)), also for nights on a trip.",
                     comment: "The placeholder is the name of a time zone, as in Europe/Lisbon.")
            : String(localized: "All times are in this iPhone's time zone (\(zone)), also for nights on a trip.",
                     comment: "The placeholder is the name of a time zone, as in Europe/Lisbon.")
        guard data.typical.fellAsleep == nil else { return times }
        return String(localized: "Not enough nights yet for your usual times.") + " " + times
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
