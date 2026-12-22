//
//  WorkoutDetailComponents.swift
//  OpenHealthSync
//
//  Loopback rich workout-detail building blocks: stat tile, effort gauge,
//  GPS route trace, heart-rate zone chart, and per-km splits.
//

import SwiftUI
import MapKit

// MARK: - Stat tile

/// One figure in a stat card. It draws no surface of its own: the caller
/// groups tiles in one card and splits them with hairlines.
struct LBStatTile: View {
    private let label: Text
    private let value: String
    private let unit: String?
    private let accent: Bool
    /// When true the card fills the available height (used to align a stat
    /// grid with a taller neighbour such as the effort gauge).
    private let stretch: Bool

    /// A literal label is a key in the string catalog, as with `Text`. The
    /// value and its unit are shown as they stand.
    init(label: LocalizedStringKey, value: String, unit: String? = nil,
         accent: Bool = false, stretch: Bool = false) {
        self.label = Text(label)
        self.value = value
        self.unit = unit
        self.accent = accent
        self.stretch = stretch
    }

    @_disfavoredOverload
    init(label: some StringProtocol, value: String, unit: String? = nil,
         accent: Bool = false, stretch: Bool = false) {
        self.label = Text(label)
        self.value = value
        self.unit = unit
        self.accent = accent
        self.stretch = stretch
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            label
                .textCase(.uppercase)
                .font(.lbBody(.caption))
                .tracking(0.2)
                .foregroundStyle(LB.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(value)
                    .font(.lbDisplay(.title, .semibold))
                    .foregroundStyle(accent ? LB.accent : LB.textPrimary)
                if let unit {
                    Text(verbatim: " \(unit)")
                        .font(.lbBody(.secondary, .medium))
                        .foregroundStyle(LB.textMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.45)
        }
        .frame(maxWidth: .infinity,
               maxHeight: stretch ? .infinity : nil,
               alignment: stretch ? .topLeading : .leading)
        .padding(LB.Space.lg)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Section wrapper (uppercase header + trailing mono note + card)

struct LBDetailSection<Content: View>: View {
    private let title: Text
    private let trailing: String?
    private let fill: Color
    private let content: Content

    /// A literal title is a key in the string catalog, as with `Text`. The
    /// trailing note is a value, shown as it stands.
    init(title: LocalizedStringKey, trailing: String? = nil, fill: Color = LB.surface,
         @ViewBuilder content: () -> Content) {
        self.title = Text(title)
        self.trailing = trailing
        self.fill = fill
        self.content = content()
    }

    @_disfavoredOverload
    init(title: some StringProtocol, trailing: String? = nil, fill: Color = LB.surface,
         @ViewBuilder content: () -> Content) {
        self.title = Text(title)
        self.trailing = trailing
        self.fill = fill
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            HStack {
                title
                    .textCase(.uppercase)
                    .font(.lbBody(.secondary, .bold))
                    .tracking(0.4)
                    .foregroundStyle(LB.textTertiary)
                    // So VoiceOver can step from card to card by heading,
                    // past a card with a long text in it.
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
            content
        }
        .padding(LB.Space.lg)
        .lbCard(fill: fill)
    }
}

// MARK: - Effort gauge

/// Average heart-rate zone summary shown under the effort score. Both texts
/// arrive in the reader's language and are shown as they stand.
struct LBEffortZone {
    let type: String     // "Aerobic" / "Anaerobic"
    let detail: String   // "Zone 2 · Easy"
    let color: Color
}

struct LBEffortGauge: View {
    /// RPE 1–10.
    let score: Double
    var estimated: Bool = false
    /// Average HR-zone summary, when heart-rate data is available.
    var zone: LBEffortZone? = nil
    /// As wide as it is offered, for a gauge with a row to itself.
    var wide: Bool = false
    @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 104

    private var fraction: CGFloat { CGFloat(min(max(score / 10, 0), 1)) }

    private var descriptor: (label: String, color: Color) {
        switch score {
        case ..<3.5:
            return (String(localized: "Easy", comment: "How hard a workout was: light. Also the name of heart-rate zone 2."), LB.green)
        case ..<5.5:
            return (String(localized: "Steady", comment: "How hard a workout was: comfortable but not light."), LB.green)
        case ..<7:
            // Its own key: "Moderate" elsewhere says how bad a setback is.
            return (String(localized: "effort.moderate", defaultValue: "Moderate", comment: "How hard a workout was: in the middle. Also the name of heart-rate zone 3."), LB.amber)
        case ..<8.5:
            return (String(localized: "Hard", comment: "How hard a workout was: demanding."), LB.zone4)
        default:
            return (String(localized: "Max", comment: "How hard a workout was: all out. Also the name of heart-rate zone 5."), LB.red)
        }
    }

    private var arcColor: Color { zone?.color ?? descriptor.color }

    private var scoreText: String {
        score == score.rounded() ? score.formatted(decimals: 0) : score.formatted(decimals: 1)
    }

    var body: some View {
        VStack(spacing: LB.Space.sm) {
            ZStack {
                Circle()
                    .stroke(LB.trackEmpty, lineWidth: 9)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(arcColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: LB.Space.xxs) {
                    Text(scoreText)
                        .font(.lbDisplay(.title, .bold))
                        .foregroundStyle(LB.textPrimary)
                    Text(estimated
                         ? String(localized: "EST · EFFORT", comment: "Caption under a workout's effort score, in capitals, when the watch estimated the score. EST is short for estimated.")
                         : String(localized: "EFFORT", comment: "Caption under a workout's effort score, in capitals, when the athlete rated it."))
                        .font(.lbBody(.caption))
                        .tracking(0.6)
                        .foregroundStyle(LB.textTertiary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        // The ring grows less than type does. The words are
                        // spoken, and under the ring in full size.
                        .dynamicTypeSize(...DynamicTypeSize.large)
                }
                .padding(.horizontal, LB.Space.md)
            }
            .frame(width: ringSize, height: ringSize)

            VStack(spacing: LB.Space.xxs) {
                if let zone {
                    Text(zone.type)
                        .font(.lbBody(.secondary, .semibold))
                        .foregroundStyle(zone.color)
                    Text(zone.detail)
                        .font(.lbBody(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(descriptor.label)
                        .font(.lbBody(.secondary, .semibold))
                        .foregroundStyle(descriptor.color)
                    Text(estimated
                         ? String(localized: "Estimated · RPE", comment: "Under a workout's effort score: the watch estimated it. RPE is rate of perceived exertion.")
                         : String(localized: "Rated · RPE", comment: "Under a workout's effort score: the athlete rated it themselves. RPE is rate of perceived exertion."))
                        .font(.lbBody(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
        }
        .frame(width: wide ? nil : ringSize + LB.Space.xl)
        .frame(maxWidth: wide ? .infinity : nil)
        .padding(LB.Space.lg)
        .lbCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Effort")
        .accessibilityValue(spokenValue)
    }

    /// "6 out of 10, estimated, Aerobic, Zone 3 · Moderate".
    private var spokenValue: String {
        var spoken = [String(localized: "\(scoreText) out of 10", comment: "Read aloud for a workout's effort score, as in: 6 out of 10.")]
        if estimated {
            spoken.append(String(localized: "estimated", comment: "Read aloud after a workout's effort score, as in: 6 out of 10, estimated. The watch estimated it; the athlete did not rate it."))
        }
        if let zone {
            spoken += [zone.type, zone.detail]
        } else {
            spoken.append(descriptor.label)
        }
        return spoken.joined(separator: ", ")
    }
}

// MARK: - Route map (MapKit)

struct LBRouteMap: View {
    let route: [RoutePoint]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RouteMapView(coords: route.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }, theme: LBThemeStore.shared.look.theme, isDark: colorScheme == .dark)
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).strokeBorder(LB.line, lineWidth: 1)
        )
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The route on a map")
        .accessibilityAddTraits(.isImage)
    }
}

/// Thin MKMapView wrapper: SwiftUI `Map` won't honour a colour-scheme override
/// for its tiles, so it is set on the map itself here, and the route drawn as
/// a polyline with start/end markers. MapKit draws those once and off the
/// screen's own traits, so their colours are settled here, and a change of
/// theme or of light and dark draws them anew.
private struct RouteMapView: UIViewRepresentable {
    let coords: [CLLocationCoordinate2D]
    let theme: LBTheme
    let isDark: Bool

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isUserInteractionEnabled = false
        map.showsCompass = false
        map.showsScale = false
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = config
        map.delegate = context.coordinator
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        map.overrideUserInterfaceStyle = isDark ? .dark : .light
        context.coordinator.palette = theme.palette(dark: isDark)
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
        guard coords.count > 1 else { return }

        let line = MKPolyline(coordinates: coords, count: coords.count)
        map.addOverlay(line)

        let start = RouteEndpoint(coordinate: coords.first!, isStart: true)
        let end = RouteEndpoint(coordinate: coords.last!, isStart: false)
        map.addAnnotations([start, end])

        map.setVisibleMapRect(
            line.boundingMapRect,
            edgePadding: UIEdgeInsets(top: 26, left: 26, bottom: 26, right: 26),
            animated: false
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var palette = LBTheme.loopback.dark

        private func color(_ hex: UInt) -> UIColor { UIColor(Color(hex: hex)) }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = color(palette.accent)
            r.lineWidth = 3.5
            r.lineCap = .round
            r.lineJoin = .round
            return r
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let endpoint = annotation as? RouteEndpoint else { return nil }
            let v = MKAnnotationView(annotation: annotation, reuseIdentifier: "lbEndpoint")
            let size: CGFloat = 12
            let dot = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            dot.backgroundColor = color(endpoint.isStart ? palette.green : palette.accent)
            dot.layer.cornerRadius = size / 2
            dot.layer.borderWidth = 2
            dot.layer.borderColor = color(palette.bg).cgColor
            dot.isUserInteractionEnabled = false
            v.frame = dot.frame
            v.addSubview(dot)
            return v
        }
    }
}

private final class RouteEndpoint: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let isStart: Bool
    init(coordinate: CLLocationCoordinate2D, isStart: Bool) {
        self.coordinate = coordinate
        self.isStart = isStart
    }
}

// MARK: - Heart rate and its zones

/// The heart rate over the workout, and under it how long was spent in each
/// zone. The line takes the colour of the zone it is in, the lines behind it
/// are where one zone becomes the next, and the rows run the way the chart
/// does: the hardest zone on top.
struct LBHeartRateZones: View {
    let profile: HeartRateProfile

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.lg) {
            if !profile.trace.isEmpty {
                LBHeartRateTrace(profile: profile)
            }
            Grid(alignment: .leading, horizontalSpacing: LB.Space.md, verticalSpacing: LB.Space.md) {
                ForEach((1...HeartRateZones.count).reversed(), id: \.self) { row($0) }
            }
            if case .estimated(let maximum) = profile.zones.basis {
                Text("Zones estimated from a maximum heart rate of \(maximum) bpm.",
                     comment: "Under the time in each heart-rate zone of a workout, when Apple Health has no zones for the athlete.")
                    .font(.lbBody(.caption))
                    .foregroundStyle(LB.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ zone: Int) -> some View {
        let share = profile.share(zone: zone)
        let time = profile.timeInZones[zone - 1]
        return GridRow {
            HStack(spacing: LB.Space.sm) {
                RoundedRectangle(cornerRadius: LB.Radius.bar)
                    .fill(LB.zone(zone))
                    .frame(width: LB.Space.xs)
                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    HStack(spacing: LB.Space.xs) {
                        Text(verbatim: "Z\(zone)").font(.lbMono(.value, .semibold))
                        Text(verbatim: HeartRateZones.name(zone: zone)).font(.lbBody(.secondary))
                    }
                    .foregroundStyle(LB.textPrimary)
                    Text(verbatim: "\(profile.zones.rangeText(zone: zone)) \(UnitLabel.bpm)")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                .lineLimit(1)
            }
            .fixedSize()

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: LB.Radius.bar).fill(LB.surfaceTile)
                    if share > 0 {
                        RoundedRectangle(cornerRadius: LB.Radius.bar)
                            .fill(LB.zone(zone))
                            .frame(width: max(geo.size.width * share, LB.Space.xxs))
                    }
                }
            }
            .frame(height: LB.Space.md)

            VStack(alignment: .trailing, spacing: LB.Space.xxs) {
                Text(verbatim: DurationText.stopwatch(time))
                    .font(.lbMono(.value, .semibold))
                    .foregroundStyle(time > 0 ? LB.textPrimary : LB.textTertiary)
                Text(verbatim: share.formatted(.percent.precision(.fractionLength(0))))
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            .fixedSize()
            .gridColumnAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LBHeartRateTrace: View {
    let profile: HeartRateProfile

    private static let height: CGFloat = 140

    private func y(_ bpm: Double) -> CGFloat {
        let range = profile.bpmRange
        return Self.height * (1 - (bpm - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    /// The bounds between zones that the chart reaches, clear of its edges.
    private var bounds: [Int] {
        profile.zones.lowerBounds.filter { (LB.Space.xs...(Self.height - LB.Space.xs)).contains(y(Double($0))) }
    }

    var body: some View {
        Grid(horizontalSpacing: LB.Space.sm, verticalSpacing: LB.Space.xs) {
            GridRow {
                GeometryReader { geo in
                    ForEach(bounds, id: \.self) { bound in
                        Rectangle()
                            .fill(LB.lineStrong)
                            .frame(width: geo.size.width, height: 1)
                            .position(x: geo.size.width / 2, y: y(Double(bound)))
                    }
                    zoneColours
                        .mask {
                            line(width: geo.size.width)
                                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        }
                }
                .frame(height: Self.height)

                ZStack(alignment: .topTrailing) {
                    // As wide as its widest label, which none of the placed ones can say.
                    Text(verbatim: "000").hidden()
                    ForEach(bounds, id: \.self) { bound in
                        Text(verbatim: "\(bound)")
                            .alignmentGuide(.top) { $0[VerticalAlignment.center] - y(Double(bound)) }
                    }
                }
                .frame(height: Self.height, alignment: .top)
            }
            GridRow {
                GeometryReader { geo in
                    ForEach(profile.timeMarks, id: \.self) { mark in
                        let x = geo.size.width * mark / profile.activeDuration
                        Text(verbatim: DurationText.stopwatch(mark))
                            .fixedSize()
                            .alignmentGuide(.leading) { size in
                                // Centred under its time, and inside the chart at either end.
                                -min(max(x - size.width / 2, 0), geo.size.width - size.width)
                            }
                            .frame(width: geo.size.width, alignment: .leading)
                    }
                }
                .frame(height: LB.Space.lg)
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .font(.lbMono(.caption))
        .foregroundStyle(LB.textTertiary)
        .lbCompactText()
        // The rows under it and the card's header say the same in words.
        .accessibilityHidden(true)
    }

    /// Each zone's colour over the heights that are that zone.
    private var zoneColours: some View {
        ZStack(alignment: .top) {
            ForEach(1...HeartRateZones.count, id: \.self) { zone in
                let lower = profile.zones.lowerBounds
                let top = zone == HeartRateZones.count ? 0 : clamped(y(Double(lower[zone - 1])))
                let bottom = zone == 1 ? Self.height : clamped(y(Double(lower[zone - 2])))
                LB.zone(zone)
                    .frame(height: max(bottom - top, 0))
                    .offset(y: top)
            }
        }
        .frame(height: Self.height, alignment: .top)
    }

    private func clamped(_ y: CGFloat) -> CGFloat { min(max(y, 0), Self.height) }

    private func line(width: CGFloat) -> Path {
        Path { path in
            for piece in profile.trace {
                path.addLines(piece.map {
                    CGPoint(x: width * $0.elapsed / profile.activeDuration, y: y($0.bpm))
                })
            }
        }
    }
}

// MARK: - Splits

struct LBSplitsList: View {
    let splits: [Split]
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    private var paces: [Double] { splits.map(\.pace).filter { $0 > 0 } }
    private var fastest: Double { paces.min() ?? 0 }
    private var slowest: Double { paces.max() ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(splits.enumerated()), id: \.offset) { i, split in
                row(i: i, split: split)
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var textSize
    /// The columns' widths, which grow with the figures in them.
    @ScaledMetric(relativeTo: .footnote) private var numberWidth: CGFloat = 30
    @ScaledMetric(relativeTo: .footnote) private var paceWidth: CGFloat = 46
    @ScaledMetric(relativeTo: .footnote) private var heartRateWidth: CGFloat = 58

    private func row(i: Int, split: Split) -> some View {
        let isFast = split.pace > 0 && split.pace == fastest
        let range = max(slowest - fastest, 1)
        let frac = slowest == fastest ? 1.0
            : 0.45 + (slowest - split.pace) / range * 0.55

        return HStack(spacing: LB.Space.md) {
            Text(kmLabel(i: i, split: split))
                .font(.lbMono(.value))
                .foregroundStyle(LB.textTertiary)
                .frame(width: numberWidth, alignment: .leading)

            Text(paceText(split.pace))
                .font(.lbMono(.value, .semibold))
                .foregroundStyle(isFast ? LB.accent : LB.textBright)
                .frame(width: paceWidth, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LB.surfaceTile)
                    Capsule()
                        .fill(isFast ? LB.accent : LB.accent.opacity(0.45))
                        .frame(width: geo.size.width * CGFloat(min(max(frac, 0), 1)))
                }
            }
            .frame(height: 8)
            // The largest sizes leave the bar a stub; the figures say it too.
            .opacity(textSize.isAccessibilitySize ? 0 : 1)

            if let hr = split.averageHeartRate, hr > 0 {
                HStack(spacing: 0) {
                    Text(verbatim: "\(Int(hr))").foregroundStyle(LB.textSecondary)
                    Text(verbatim: " \(UnitLabel.bpm)").foregroundStyle(LB.textMuted)
                }
                .font(.lbMono(.value))
                .frame(width: heartRateWidth, alignment: .trailing)
            } else {
                Spacer().frame(width: heartRateWidth)
            }
        }
        .lineLimit(1)
        .padding(.vertical, LB.Space.sm)
        .accessibilityElement(children: .combine)
    }

    private func kmLabel(i: Int, split: Split) -> String {
        // Partial final split → show its distance in km; otherwise the km marker.
        if split.distance > 0 && split.distance < 950 {
            return (split.distance / 1000).formatted(decimals: 1)
        }
        return "\(i + 1)"
    }

    private func paceText(_ secPerKm: Double) -> String {
        units.paceNumber(secondsPerKm: secPerKm)
    }
}
