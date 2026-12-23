//
//  RouteExplorerMap.swift
//  OpenHealthSync
//
//  The map of a run's full-screen route: it can be moved and zoomed, the
//  route is coloured by pace, and a dot stands where the chart is touched.
//  The tiles are Apple's, as on the run's page; the route stays on the phone.
//

import MapKit
import SwiftUI

/// An `MKMapView` for the same reason as on the run's page: SwiftUI's `Map`
/// won't be told to be light or dark.
struct RouteExplorerMap: UIViewRepresentable {
    let profile: RouteProfile
    /// The route cut by pace; empty draws it in the accent, as the page does.
    let pieces: [PacedPiece]
    /// Where the chart is touched.
    let place: RouteProfile.Place?
    /// Goes up when the whole route is asked for.
    let fits: Int
    let theme: LBTheme
    let isDark: Bool

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isPitchEnabled = false
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = config
        map.delegate = context.coordinator
        map.accessibilityLabel = String(localized: "The route on a map")
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        map.overrideUserInterfaceStyle = isDark ? .dark : .light

        // The route is drawn once, and again for other colours or other
        // steps. A drag along the chart only moves the dot.
        let drawing = Coordinator.Drawing(theme: theme, isDark: isDark, pieces: pieces)
        if coordinator.drawing != drawing {
            coordinator.drawing = drawing
            coordinator.draw(profile, on: map)
        }
        if coordinator.fits != fits {
            coordinator.fit(map, animated: coordinator.fits != nil)
            coordinator.fits = fits
        }
        coordinator.show(place, on: map)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        struct Drawing: Equatable {
            let theme: LBTheme
            let isDark: Bool
            let pieces: [PacedPiece]
        }

        var drawing: Drawing?
        var fits: Int?
        private var strokes: [ObjectIdentifier: Stroke] = [:]
        private var bounds = MKMapRect.null
        private let dot = RouteMark(kind: .moment)
        private var shown: RouteProfile.Place?

        private struct Stroke {
            let color: UIColor
            let width: CGFloat
            var dash: [NSNumber]?
            var cap = CGLineCap.round
        }

        private var palette: LBPalette {
            (drawing?.theme ?? .loopback).palette(dark: drawing?.isDark ?? true)
        }

        // MARK: The route

        func draw(_ profile: RouteProfile, on map: MKMapView) {
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)
            strokes = [:]
            guard let drawing else { return }

            let lines = profile.stretches.map { $0.map { coordinate($0.place) } }
            bounds = lines.joined().reduce(MKMapRect.null) {
                $0.union(MKMapRect(origin: MKMapPoint($1), size: MKMapSize(width: 0, height: 0)))
            }

            // Where the watch was paused or had no GPS: how one stretch
            // hangs on the next, and no pace.
            let links = zip(lines, lines.dropFirst()).map { [$0[$0.count - 1], $1[0]] }
            add(links, Stroke(color: color(palette.textTertiary), width: 2, dash: [2, 6]), to: map)

            // An edge in the page's colour under the route sets it off from
            // any map.
            let edge = Stroke(color: color(palette.bg), width: LB.PaceLine.width(level: PaceScale.count) + 3, cap: .butt)

            if drawing.pieces.isEmpty {
                add(lines, edge, to: map)
                add(lines, Stroke(color: color(palette.accent), width: LB.PaceLine.width(level: 3)), to: map)
            } else {
                let colors = drawing.theme.paceColors(dark: drawing.isDark)
                // As they were run: on a road taken twice, the way back lies
                // on top, with an edge of its own that covers the way out.
                for piece in drawing.pieces {
                    let line = [piece.places.map(coordinate)]
                    add(line, edge, to: map)
                    add(line,
                        Stroke(color: color(colors[piece.level - 1]), width: LB.PaceLine.width(level: piece.level)),
                        to: map)
                }
            }

            if let first = lines.first?.first, let last = lines.last?.last {
                let start = RouteMark(kind: .start), finish = RouteMark(kind: .finish)
                start.coordinate = first
                finish.coordinate = last
                map.addAnnotations([start, finish])
            }
        }

        private func add(_ lines: [[CLLocationCoordinate2D]], _ stroke: Stroke, to map: MKMapView) {
            guard !lines.isEmpty else { return }
            let overlay = MKMultiPolyline(lines.map { MKPolyline(coordinates: $0, count: $0.count) })
            strokes[ObjectIdentifier(overlay)] = stroke
            map.addOverlay(overlay)
        }

        func fit(_ map: MKMapView, animated: Bool) {
            guard !bounds.isNull else { return }
            let edge = LB.Space.xxl
            map.setVisibleMapRect(
                bounds, edgePadding: UIEdgeInsets(top: edge, left: edge, bottom: edge, right: edge), animated: animated
            )
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let lines = overlay as? MKMultiPolyline, let stroke = strokes[ObjectIdentifier(lines)] else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
            renderer.strokeColor = stroke.color
            renderer.lineWidth = stroke.width
            renderer.lineDashPattern = stroke.dash
            renderer.lineCap = stroke.cap
            renderer.lineJoin = .round
            return renderer
        }

        // MARK: The dot

        func show(_ place: RouteProfile.Place?, on map: MKMapView) {
            let hasMoved = place != shown
            shown = place
            guard let place else {
                map.removeAnnotation(dot)
                return
            }
            dot.coordinate = coordinate(place)
            if !map.annotations.contains(where: { $0 === dot }) { map.addAnnotation(dot) }
            // Zoomed in, the map comes along when the dot runs off it. It
            // stays where it was moved to while the dot stands still.
            let onScreen = map.convert(dot.coordinate, toPointTo: map)
            if hasMoved, !map.bounds.isEmpty, !map.bounds.insetBy(dx: LB.Space.xl, dy: LB.Space.xl).contains(onScreen) {
                map.setCenter(dot.coordinate, animated: false)
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let mark = annotation as? RouteMark else { return nil }
            let view = MKAnnotationView(annotation: mark, reuseIdentifier: nil)
            let isMoment = mark.kind == .moment
            let size: CGFloat = isMoment ? 22 : 20
            let circle = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            circle.layer.cornerRadius = size / 2
            circle.layer.borderWidth = isMoment ? 4 : 2
            circle.layer.borderColor = color(isMoment ? palette.textPrimary : palette.bg).cgColor
            circle.backgroundColor = color(isMoment ? palette.bg : palette.textPrimary)
            circle.isUserInteractionEnabled = false
            // A sign in each, so that start and finish are not told apart by
            // colour alone.
            if let symbol = mark.symbol {
                let image = UIImageView(image: UIImage(systemName: symbol))
                image.tintColor = color(palette.bg)
                image.contentMode = .scaleAspectFit
                image.frame = circle.bounds.insetBy(dx: 5, dy: 5)
                circle.addSubview(image)
            }
            view.frame = circle.frame
            view.addSubview(circle)
            view.zPriority = isMoment ? .max : .defaultUnselected
            view.displayPriority = .required
            view.isAccessibilityElement = !isMoment
            view.accessibilityLabel = mark.name
            return view
        }

        private func color(_ hex: UInt) -> UIColor { UIColor(Color(hex: hex)) }

        private func coordinate(_ place: RouteProfile.Place) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        }
    }
}

private final class RouteMark: NSObject, MKAnnotation {
    enum Kind { case start, finish, moment }

    @objc dynamic var coordinate = CLLocationCoordinate2D()
    let kind: Kind

    init(kind: Kind) { self.kind = kind }

    var symbol: String? {
        switch kind {
        case .start: "play.fill"
        case .finish: "flag.checkered"
        case .moment: nil
        }
    }

    var name: String? {
        switch kind {
        case .start: String(localized: "route.start", defaultValue: "Start", comment: "Read aloud for the mark on a map where a run began.")
        case .finish: String(localized: "route.finish", defaultValue: "Finish", comment: "Read aloud for the mark on a map where a run ended.")
        case .moment: nil
        }
    }
}

extension LB {
    /// The route on the map and its legend. Faster is wider as well as closer
    /// to the accent, so the colours are not needed to read it.
    enum PaceLine {
        static func width(level: Int) -> CGFloat { 2 + CGFloat(level) }
    }
}
