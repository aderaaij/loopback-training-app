//
//  RouteExplorerView.swift
//  OpenHealthSync
//
//  A run's route, full screen: the map over the pace and heart rate of the
//  run. A finger along the chart moves a dot along the route and says what
//  that moment was like.
//

import Charts
import SwiftUI

// MARK: - The way in, on the run's page

/// The map on the run's page. A tap opens it full screen for what is done on
/// foot; other workouts have no pace to colour a route by.
struct RouteExplorerLink: View {
    let workout: DetailedWorkout
    let route: [RoutePoint]
    let workoutManager: WorkoutManager
    @State private var isOpen = false

    var body: some View {
        if ["running", "walking", "hiking"].contains(workout.activityType) {
            Button { isOpen = true } label: {
                LBRouteMap(route: route)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.lbBody(.secondary, .semibold))
                            .foregroundStyle(LB.textBright)
                            .padding(LB.Space.sm)
                            .background(LB.surfaceControl, in: .rect(cornerRadius: LB.Radius.inner))
                            .padding(LB.Space.sm)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("The route on a map")
            .accessibilityHint(Text("Opens the route full screen, with the pace and heart rate along it.",
                                    comment: "Read aloud after the name of the map on a run's page."))
            .fullScreenCover(isPresented: $isOpen) {
                RouteExplorerView(workout: workout, workoutManager: workoutManager)
            }
        } else {
            LBRouteMap(route: route)
        }
    }
}

// MARK: - The page

struct RouteExplorerView: View {
    let workout: DetailedWorkout
    let workoutManager: WorkoutManager

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    @State private var run: ExplorableRun?
    /// The moment under the finger, on the workout's clock. It stays when the
    /// finger is lifted, so that the map can be looked at.
    @State private var time: TimeInterval?
    @State private var fits = 0

    var body: some View {
        NavigationStack {
            Group {
                if let run {
                    // Lying down there is no room for one under the other.
                    let layout = height == .compact
                        ? AnyLayout(HStackLayout(spacing: 0))
                        : AnyLayout(VStackLayout(spacing: 0))
                    layout {
                        map(run)
                        panel(run)
                    }
                } else {
                    ProgressView()
                        .tint(LB.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .lbScreen()
            .navigationTitle("Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Label {
                            Text("Close", comment: "Button that closes a sheet.")
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                    .tint(LB.textPrimary)
                }
            }
        }
        .task(id: units) {
            let profile: RouteProfile
            if let run { profile = run.profile } else { profile = await workoutManager.getRouteProfile(for: workout) }
            run = ExplorableRun(profile, units: units)
        }
    }

    private func map(_ run: ExplorableRun) -> some View {
        RouteExplorerMap(
            profile: run.profile, pieces: run.pieces,
            place: time.flatMap { run.profile.moment(at: $0).place },
            fits: fits, theme: LBThemeStore.shared.look.theme, isDark: colorScheme == .dark
        )
        .overlay(alignment: .topLeading) {
            LBCircleButton(systemName: "point.topleft.down.to.point.bottomright.curvepath") { fits += 1 }
                .accessibilityLabel(Text("Show the whole route", comment: "Button on a map that was moved or zoomed: back to all of the run's route."))
                .padding(LB.Space.md)
        }
    }

    @ViewBuilder
    private func panel(_ run: ExplorableRun) -> some View {
        let content = RouteExplorerPanel(run: run, units: units, time: $time)
            .padding(LB.Space.lg)
        if height == .compact {
            LBScrollPage { content }
        } else if textSize.isAccessibilitySize {
            // In the largest type the figures take more than half the screen.
            LBScrollPage { content }
                .containerRelativeFrame(.vertical) { length, _ in length * 0.6 }
        } else {
            content
        }
    }
}

/// A run with its steps of pace, in the athlete's unit.
struct ExplorableRun {
    let profile: RouteProfile
    /// Nil when there is too little on the map to tell a pace by.
    let scale: PaceScale?
    let axis: PaceAxis?
    let pieces: [PacedPiece]

    init(_ profile: RouteProfile, units: DisplayUnits) {
        self.profile = profile
        scale = PaceScale(profile, metersPerUnit: units.meters(fromDistanceValue: 1))
        axis = scale.map { PaceAxis(profile, scale: $0) }
        pieces = scale.map { PacedPiece.pieces(of: profile, scale: $0) } ?? []
    }
}

// MARK: - Under the map

private struct RouteExplorerPanel: View {
    let run: ExplorableRun
    let units: DisplayUnits
    @Binding var time: TimeInterval?

    @Environment(\.dynamicTypeSize) private var textSize

    private var hasHeartRate: Bool { !run.profile.heartRateTrace.isEmpty }
    private var moment: RouteProfile.Moment? { time.map(run.profile.moment(at:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.lg) {
            if let scale = run.scale {
                PaceLegend(scale: scale, units: units)
            } else {
                Text("There is too little GPS in this run to tell the pace along the route.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if run.scale != nil || hasHeartRate {
                readout
                RunCharts(run: run, units: units, time: $time)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("The run over time", comment: "Read aloud as the name of the chart of a run's pace and heart rate. What it shows is read after it."))
                    .accessibilityValue(Text(verbatim: spoken))
                    .accessibilityAdjustableAction { direction in
                        let step = run.profile.activeDuration / 20
                        let next = (time ?? 0) + (direction == .increment ? step : -step)
                        time = time == nil ? 0 : min(max(next, 0), run.profile.activeDuration)
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The moment in figures

    private var readout: some View {
        // The hint lies in the room of the figures, so nothing moves when
        // they come.
        let columns = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: LB.Space.md))
            : AnyLayout(HStackLayout(alignment: .top, spacing: LB.Space.md))
        return columns {
            figure(Text("Time"), DurationText.stopwatch(moment?.elapsed ?? 0), unit: nil)
            figure(Text("Distance"), moment?.distance.map(units.distanceNumber(meters:)), unit: units.distanceUnit)
            if run.scale != nil {
                figure(Text("Pace"), pace(moment?.speed), unit: units.paceUnit)
            }
            if hasHeartRate {
                figure(Text("Heart rate"), moment?.bpm.map { "\(Int($0.rounded()))" }, unit: UnitLabel.bpm)
            }
        }
        .opacity(moment == nil ? 0 : 1)
        .overlay(alignment: .leading) {
            if moment == nil {
                Text("Drag along the chart to follow the run on the map.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        }
        // The chart says it, and is what is moved along.
        .accessibilityHidden(true)
    }

    private func figure(_ label: Text, _ value: String?, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xxs) {
            label
                .font(.lbBody(.caption))
                .foregroundStyle(LB.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: LB.Space.xxs) {
                Text(verbatim: value ?? "--")
                    .font(.lbMono(.value, .semibold))
                    .foregroundStyle(LB.textPrimary)
                if let unit {
                    Text(verbatim: unit)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pace(_ speed: Double?) -> String? {
        guard let speed, speed >= PaceScale.standstill else { return nil }
        return units.paceNumber(secondsPerKm: 1000 / speed)
    }

    // MARK: In words

    /// The whole run until a moment is picked, then the moment.
    private var spoken: String {
        guard let moment else { return summary }
        var parts = [DurationText.exact(moment.elapsed)]
        if let distance = moment.distance {
            parts.append(units.distance(meters: distance))
        } else {
            parts.append(String(localized: "no GPS", comment: "Read aloud among the figures of one moment of a run: the watch did not know where it was."))
        }
        if let pace = pace(moment.speed) { parts.append("\(pace) \(units.paceUnit)") }
        if let bpm = moment.bpm { parts.append("\(Int(bpm.rounded())) \(UnitLabel.bpm)") }
        return parts.joined(separator: ", ")
    }

    private var summary: String {
        var parts: [String] = []
        if let scale = run.scale {
            let slow = units.paceNumber(secondsPerKm: scale.bounds[0] * 1000 / scale.metersPerUnit)
            let fast = units.paceNumber(secondsPerKm: scale.bounds[scale.bounds.count - 1] * 1000 / scale.metersPerUnit)
            parts.append(String(
                localized: "Pace mostly between \(slow) and \(fast) \(units.paceUnit).",
                comment: "Read aloud for the chart of a run. First the slower pace, then the faster one, then the unit, as in: Pace mostly between 6:10 and 5:20 /km."
            ))
        }
        let readings = run.profile.heartRateTrace.joined().map(\.value)
        if let low = readings.min(), let high = readings.max() {
            parts.append(String(
                localized: "Heart rate from \(Int(low.rounded())) to \(Int(high.rounded())) bpm.",
                comment: "Read aloud for the chart of a run: the lowest and the highest heart rate in beats per minute."
            ))
        }
        if !run.profile.pauses.isEmpty {
            parts.append(String(
                localized: "Pauses: \(run.profile.pauses.count).",
                comment: "Read aloud for the chart of a run: how many times it was paused, as in: Pauses: 2."
            ))
        }
        return parts.joined(separator: " ")
    }
}

// MARK: - What the colours mean

private struct PaceLegend: View {
    let scale: PaceScale
    let units: DisplayUnits
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = LBThemeStore.shared.look.theme.paceColors(dark: colorScheme == .dark)
        VStack(spacing: LB.Space.xs) {
            HStack(spacing: LB.Space.xxs) {
                ForEach(1...PaceScale.count, id: \.self) { level in
                    Capsule()
                        .fill(Color(hex: colors[level - 1]))
                        // As wide as the line on the map.
                        .frame(height: LB.PaceLine.width(level: level))
                }
            }
            // Each pace under the place where two colours meet.
            HStack(spacing: 0) {
                Text("Slower", comment: "At the slow end of a row of colours that stand for paces.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "\(number(scale.bounds[0])) – \(number(scale.bounds[scale.bounds.count - 1])) \(units.paceUnit)")
                    .font(.lbMono(.caption))
                    .layoutPriority(1)
                Text("Faster", comment: "At the fast end of a row of colours that stand for paces.")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.lbBody(.caption))
            .foregroundStyle(LB.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Colours of the route", comment: "Read aloud as the name of the legend of a map: what the route's colours stand for."))
        .accessibilityValue(Text(
            "Slower than \(number(scale.bounds[0])) to faster than \(number(scale.bounds[scale.bounds.count - 1])) \(units.paceUnit). The faster, the wider the line.",
            comment: "Read aloud for the legend of a map of a run. First the slower pace, then the faster one, then the unit, as in: Slower than 6:10 to faster than 5:20 /km."
        ))
    }

    /// A bound is in the athlete's unit already.
    private func number(_ pace: Double) -> String { DurationText.clock(pace) }
}

// MARK: - The chart

/// Pace over heart rate, along the same time. Two charts and not two lines in
/// one: a line of beats and one of minutes have no height in common.
private struct RunCharts: View {
    let run: ExplorableRun
    let units: DisplayUnits
    @Binding var time: TimeInterval?
    @Environment(\.colorScheme) private var colorScheme

    private var profile: RouteProfile { run.profile }
    private var domain: ClosedRange<TimeInterval> { 0...max(profile.activeDuration, 1) }

    /// Lifting the finger leaves the dot where it is.
    private var touched: Binding<TimeInterval?> {
        Binding(get: { time }, set: { if let new = $0 { time = min(max(new, 0), profile.activeDuration) } })
    }

    var body: some View {
        VStack(spacing: LB.Space.sm) {
            if let scale = run.scale, let axis = run.axis {
                paceChart(scale, axis)
            }
            if !profile.heartRateTrace.isEmpty {
                heartRateChart
            }
        }
        .lbCompactText()
    }

    private func paceChart(_ scale: PaceScale, _ axis: PaceAxis) -> some View {
        Chart {
            pauses
            ForEach(Array(profile.speedTrace.enumerated()), id: \.offset) { index, piece in
                ForEach(piece, id: \.elapsed) { reading in
                    LineMark(
                        x: .value("Time", reading.elapsed),
                        // Minus, so that faster is higher.
                        y: .value("Pace", -axis.pace(speed: reading.value, scale: scale)),
                        series: .value("Piece", index)
                    )
                }
            }
            .foregroundStyle(gradient(scale, axis))
            .alignsMarkStylesWithPlotArea()
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let time {
                cursor(time)
                if let speed = profile.moment(at: time).speed {
                    point(time, -axis.pace(speed: speed, scale: scale))
                }
            }
        }
        .chartYScale(domain: -axis.slowest ... -axis.fastest)
        .chartYAxis {
            AxisMarks(values: scale.bounds.map { -$0 }) { mark in
                AxisGridLine().foregroundStyle(LB.line)
                AxisValueLabel { label(mark.as(Double.self).map { DurationText.clock(-$0) }) }
            }
        }
        .modifier(TimeAxis(domain: domain, showsTimes: profile.heartRateTrace.isEmpty, selection: touched))
        .frame(height: 120)
    }

    private var heartRateChart: some View {
        let values = profile.heartRateTrace.joined().map(\.value)
        let low = (values.min() ?? 60) - 5, high = (values.max() ?? 180) + 5
        return Chart {
            pauses
            ForEach(Array(profile.heartRateTrace.enumerated()), id: \.offset) { index, piece in
                ForEach(piece, id: \.elapsed) { reading in
                    LineMark(
                        x: .value("Time", reading.elapsed), y: .value("Heart rate", reading.value),
                        series: .value("Piece", index)
                    )
                }
            }
            .foregroundStyle(LB.textBright)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let time {
                cursor(time)
                if let bpm = profile.moment(at: time).bpm { point(time, bpm) }
            }
        }
        .chartYScale(domain: low...high)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { mark in
                AxisGridLine().foregroundStyle(LB.line)
                AxisValueLabel { label(mark.as(Double.self).map { "\(Int($0))" }) }
            }
        }
        .modifier(TimeAxis(domain: domain, showsTimes: true, selection: touched))
        .frame(height: 90)
    }

    private var pauses: some ChartContent {
        ForEach(Array(profile.pauses.enumerated()), id: \.offset) { _, pause in
            RuleMark(x: .value("Time", pause))
                .foregroundStyle(LB.textMuted)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
    }

    private func cursor(_ time: TimeInterval) -> some ChartContent {
        RuleMark(x: .value("Time", time))
            .foregroundStyle(LB.textPrimary)
            .lineStyle(StrokeStyle(lineWidth: 1))
    }

    private func point(_ time: TimeInterval, _ value: Double) -> some ChartContent {
        PointMark(x: .value("Time", time), y: .value("Value", value))
            .foregroundStyle(LB.textPrimary)
            .symbolSize(50)
    }

    /// As wide as the widest, so that both charts begin and end together.
    private func label(_ text: String?) -> some View {
        ZStack(alignment: .leading) {
            Text(verbatim: "00:00").hidden()
            Text(verbatim: text ?? "")
        }
        .font(.lbMono(.caption))
        .foregroundStyle(LB.textTertiary)
    }

    /// Each step's colour over the heights that are that step, as on the map.
    private func gradient(_ scale: PaceScale, _ axis: PaceAxis) -> LinearGradient {
        let colors = LBThemeStore.shared.look.theme.paceColors(dark: colorScheme == .dark).map { Color(hex: $0) }
        let edges = [0] + scale.bounds.map(axis.height(of:)) + [1]
        let stops = colors.indices.flatMap { index in
            [Gradient.Stop(color: colors[index], location: edges[index]),
             Gradient.Stop(color: colors[index], location: edges[index + 1])]
        }
        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }
}

/// What the two charts have in common.
private struct TimeAxis: ViewModifier {
    let domain: ClosedRange<TimeInterval>
    let showsTimes: Bool
    @Binding var selection: TimeInterval?

    func body(content: Content) -> some View {
        content
            .chartXScale(domain: domain)
            .chartXAxis {
                AxisMarks(values: showsTimes ? HeartRateProfile.timeMarks(over: domain.upperBound) : []) { mark in
                    AxisValueLabel(anchor: mark.index == 0 ? .topLeading : .top) {
                        Text(verbatim: DurationText.stopwatch(mark.as(Double.self) ?? 0))
                            .font(.lbMono(.caption))
                            .foregroundStyle(LB.textTertiary)
                    }
                }
            }
            .chartLegend(.hidden)
            .chartXSelection(value: $selection)
    }
}
