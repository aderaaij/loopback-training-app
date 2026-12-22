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
                }
            }
            .frame(width: 104, height: 104)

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
        .frame(width: 128)
        .padding(LB.Space.lg)
        .lbCard()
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

// MARK: - Heart-rate zone chart

struct LBHeartRateChart: View {
    let series: [TimeSeries]
    @Environment(\.colorScheme) private var colorScheme

    private struct Zone { let name: String; let lo: Double; let hi: Double; let color: Color }
    private let zones: [Zone] = [
        Zone(name: "Z1", lo: 0.50, hi: 0.60, color: LB.zone1),
        Zone(name: "Z2", lo: 0.60, hi: 0.70, color: LB.zone2),
        Zone(name: "Z3", lo: 0.70, hi: 0.80, color: LB.zone3),
        Zone(name: "Z4", lo: 0.80, hi: 0.90, color: LB.zone4),
        Zone(name: "Z5", lo: 0.90, hi: 1.05, color: LB.zone5),
    ]

    private var values: [Double] { series.map(\.value).filter { $0 > 0 } }
    private var yMax: Double { max((values.max() ?? 0) + 5, 1) }
    private var yMin: Double { max((values.min() ?? 0) - 5, 0) }
    private var maxHR: Double { max(values.max() ?? 0, 185) }
    private var span: Double { max(yMax - yMin, 1) }

    private func mapY(_ v: Double, _ h: CGFloat) -> CGFloat { h * (1 - CGFloat((v - yMin) / span)) }
    private func clampY(_ y: CGFloat, _ h: CGFloat) -> CGFloat { min(max(y, 0), h) }

    private func points(_ size: CGSize) -> [CGPoint] {
        let w = size.width, count = values.count
        guard count > 0 else { return [] }
        return values.enumerated().map { i, v in
            let x = count == 1 ? w / 2 : w * CGFloat(i) / CGFloat(count - 1)
            return CGPoint(x: x, y: mapY(v, size.height))
        }
    }

    var body: some View {
        VStack(spacing: LB.Space.md) {
            GeometryReader { geo in
                let pts = points(geo.size)
                ZStack(alignment: .topLeading) {
                    ForEach(zones, id: \.name) { z in
                        zoneLayer(z, in: geo.size)
                    }
                    if pts.count > 1 {
                        areaPath(pts, height: geo.size.height)
                            // Over the zones' bands, which it muddies on a light card.
                            .fill(LB.accent.opacity(colorScheme == .dark ? 0.12 : 0.05))
                        linePath(pts)
                            .stroke(LB.accent,
                                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .frame(height: 132)

            HStack(spacing: LB.Space.lg) {
                ForEach(zones, id: \.name) { z in
                    HStack(spacing: LB.Space.xs) {
                        RoundedRectangle(cornerRadius: LB.Radius.bar).fill(z.color).frame(width: 9, height: 9)
                        Text(z.name).font(.lbMono(.caption)).foregroundStyle(LB.textSecondary)
                    }
                }
            }
        }
    }

    /// One zone's faded band with a crisp boundary line at its upper edge.
    @ViewBuilder
    private func zoneLayer(_ z: Zone, in size: CGSize) -> some View {
        let top = clampY(mapY(z.hi * maxHR, size.height), size.height)
        let bot = clampY(mapY(z.lo * maxHR, size.height), size.height)
        Rectangle()
            .fill(z.color.opacity(0.16))
            .frame(width: size.width, height: max(0, bot - top))
            .position(x: size.width / 2, y: (top + bot) / 2)
        Rectangle()
            .fill(z.color.opacity(0.28))
            .frame(width: size.width, height: 1)
            .position(x: size.width / 2, y: top)
    }

    private func linePath(_ pts: [CGPoint]) -> Path {
        var p = Path(); p.addLines(pts); return p
    }

    private func areaPath(_ pts: [CGPoint], height: CGFloat) -> Path {
        var p = Path()
        guard let first = pts.first, let last = pts.last else { return p }
        p.move(to: CGPoint(x: first.x, y: height))
        p.addLines(pts)
        p.addLine(to: CGPoint(x: last.x, y: height))
        p.closeSubpath()
        return p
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

    private func row(i: Int, split: Split) -> some View {
        let isFast = split.pace > 0 && split.pace == fastest
        let range = max(slowest - fastest, 1)
        let frac = slowest == fastest ? 1.0
            : 0.45 + (slowest - split.pace) / range * 0.55

        return HStack(spacing: LB.Space.md) {
            Text(kmLabel(i: i, split: split))
                .font(.lbMono(.value))
                .foregroundStyle(LB.textTertiary)
                .frame(width: 30, alignment: .leading)

            Text(paceText(split.pace))
                .font(.lbMono(.value, .semibold))
                .foregroundStyle(isFast ? LB.accent : LB.textBright)
                .frame(width: 46, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LB.surfaceTile)
                    Capsule()
                        .fill(isFast ? LB.accent : LB.accent.opacity(0.45))
                        .frame(width: geo.size.width * CGFloat(min(max(frac, 0), 1)))
                }
            }
            .frame(height: 8)

            if let hr = split.averageHeartRate, hr > 0 {
                HStack(spacing: 0) {
                    Text(verbatim: "\(Int(hr))").foregroundStyle(LB.textSecondary)
                    Text(verbatim: " \(UnitLabel.bpm)").foregroundStyle(LB.textMuted)
                }
                .font(.lbMono(.value))
                .frame(width: 58, alignment: .trailing)
            } else {
                Spacer().frame(width: 58)
            }
        }
        .padding(.vertical, LB.Space.sm)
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
