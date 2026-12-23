//
//  RunShareCard.swift
//  OpenHealthSync
//
//  The picture an athlete shares of a finished run: a fixed-size composition
//  in the colours of the chosen theme, light or dark as the app is, drawn off
//  screen (see `RunSharePicture`) and handed to the share sheet as an image.
//  It is never put on screen as a view, so it has its own measures instead of
//  the screen's, and is told whether it is dark.
//
//  Shapes and text, and no material, which does not draw off screen. The only
//  pictures on it are the athlete's to ask for: a photo of their own behind the
//  figures, or the map behind the route, which is fetched before the card
//  is drawn (see RunSharePhoto and RunShareMap).
//

import SwiftUI

// MARK: - Measures

/// The card's own type steps. It is a poster, looked at small in a feed or a
/// chat, so it runs larger than the screen scale in Theme.swift. The faces
/// are the app's three.
private enum CardType {
    /// The distance on a card with no drawing, where it is the picture.
    case giant
    /// The distance, where it leads the card.
    case hero
    case heroUnit
    /// The run's name.
    case title
    /// Time and pace.
    case figure
    /// The figures under the hairline.
    case minor
    case unit
    /// The capitals over a figure.
    case label
    case date
    case wordmark

    var font: Font {
        switch self {
        case .giant: .custom("SpaceGrotesk-Bold", fixedSize: 112)
        case .hero: .custom("SpaceGrotesk-Bold", fixedSize: 76)
        case .heroUnit: .custom("SpaceGrotesk-Medium", fixedSize: 24)
        case .title: .custom("SpaceGrotesk-Bold", fixedSize: 26)
        case .figure: .custom("SpaceGrotesk-SemiBold", fixedSize: 22)
        case .minor: .custom("SpaceGrotesk-Medium", fixedSize: 17)
        case .unit: .custom("HankenGrotesk-Medium", fixedSize: 12)
        case .label: .custom("HankenGrotesk-SemiBold", fixedSize: 10)
        case .date: .custom("JetBrainsMono-Medium", fixedSize: 11)
        case .wordmark: .custom("SpaceGrotesk-SemiBold", fixedSize: 14)
        }
    }
}

private enum CardSpace {
    /// The margin all round.
    static let edge: CGFloat = 28
    /// A story is shown under the app's own controls at the top and the
    /// bottom, so the tall shape keeps clear of both.
    static let storyTop: CGFloat = 84
    static let storyBottom: CGFloat = 76
    /// Around the drawing in the middle.
    static let drawing: CGFloat = 22
    /// Over and under a map, which fills the width and needs less air than
    /// a line does.
    static let map: CGFloat = 18
    /// The route's line, and the marks at its two ends.
    static let stroke: CGFloat = 3.5
    static let mark: CGFloat = 11
    /// The room for the route over a photo, where it is a small line above
    /// the figures and the photo keeps the middle of the card.
    static let routeOverPhoto = CGSize(width: 132, height: 96)
}

// MARK: - Measuring

/// Where a card says how large its map came out. The map is fetched at that
/// size before the card can be drawn with it, so a card with a map is laid
/// out once without one.
final class RunShareMapMeasure {
    var size: CGSize = .zero
}

// MARK: - Card

struct RunShareCard: View {
    let content: RunShareCardContent
    let format: RunShareFormat
    /// Light or dark, as the app was when the picture was asked for. Drawn off
    /// screen, the card has no surroundings to take it from.
    let isDark: Bool
    /// A photo of the athlete's to draw the card over, in place of its ground.
    var photo: UIImage?
    /// The map for a card that has one. Without it the map's place is empty.
    var map: RunShareMap?
    /// Set to learn how large the map's place is.
    var measure: RunShareMapMeasure?

    private var overPhoto: Bool { photo != nil }

    private var hasMap: Bool {
        if case .map = content.graphic { true } else { false }
    }

    /// The distance has the middle of the card to itself where nothing else
    /// is drawn there. Over a photo the middle is the photo's.
    private var distanceFillsMiddle: Bool {
        content.graphic == .none && !overPhoto
    }

    /// The distance stands alone, large, where there is room for it: in the
    /// tall shape, and where it has the middle of the card. A map is given
    /// that room instead.
    private var distanceLeads: Bool {
        (format == .story && !hasMap) || distanceFillsMiddle
    }

    /// The small print: the date, the capitals over a figure, a unit. Over
    /// a photo the card's dim grey is lost, so it is a step brighter there.
    private var quiet: Color {
        overPhoto ? LB.textBright : LB.textTertiary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            masthead
            title
                .padding(.top, LB.Space.sm)
            if overPhoto {
                routeOverPhoto
            } else {
                middle
            }
            figures
        }
        // A photo can be bright anywhere. The shade behind the words does
        // most of the work, and this keeps their edges.
        .shadow(color: (isDark ? Color.black : LB.bg).opacity(overPhoto ? 0.45 : 0), radius: 5)
        .padding(.horizontal, CardSpace.edge)
        .padding(.top, format == .story ? CardSpace.storyTop : CardSpace.edge)
        .padding(.bottom, format == .story ? CardSpace.storyBottom : CardSpace.edge)
        .frame(width: format.canvas.width, height: format.canvas.height, alignment: .topLeading)
        .background { backdrop }
        .environment(\.colorScheme, isDark ? .dark : .light)
        .lbFixedTextSize()
    }

    // MARK: Behind

    /// The card's ground, or the photo: filling the card, cut where it runs
    /// over, and shaded where the words are.
    @ViewBuilder
    private var backdrop: some View {
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: format.canvas.width, height: format.canvas.height)
                .clipped()
                .overlay(RunSharePhotoShade())
        } else {
            LB.bg
        }
    }

    // MARK: Top

    private var masthead: some View {
        HStack(alignment: .center, spacing: LB.Space.sm) {
            Text(verbatim: content.dateLine)
                .font(CardType.date.font)
                .tracking(1)
                .foregroundStyle(quiet)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: LB.Space.sm)
            HStack(spacing: LB.Space.xs + LB.Space.xxs) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(LB.accent)
                    .frame(height: 10)
                Text(verbatim: "Loopback")
                    .font(CardType.wordmark.font)
                    .tracking(-0.3)
                    .foregroundStyle(LB.textPrimary)
            }
            .fixedSize()
        }
    }

    private var title: some View {
        Text(verbatim: content.title)
            .font(CardType.title.font)
            .tracking(-0.6)
            .foregroundStyle(LB.textPrimary)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Middle

    @ViewBuilder
    private var middle: some View {
        switch content.graphic {
        case .route(let route):
            RunShareRouteDrawing(route: route)
                .padding(.vertical, CardSpace.drawing)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .map:
            RunShareMapPanel(map: map, measure: measure)
                .padding(.vertical, CardSpace.map)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .splits(let paces):
            RunShareSplitBars(paces: paces)
                .padding(.vertical, CardSpace.drawing)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .none:
            // No drawing: the distance is the picture, in the middle of the
            // card, between a pair of the corner ticks the plan card wears.
            leadingDistance(.giant)
                .padding(.vertical, LB.Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(LBCornerTicks(color: LB.textPrimary.opacity(0.22), inset: 0))
                .frame(maxHeight: .infinity)
                .padding(.vertical, LB.Space.lg)
        }
    }

    /// Over a photo the route is a small line above the figures, and the
    /// rest of the middle is left to the photo.
    private var routeOverPhoto: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            if case .route(let route) = content.graphic {
                RunShareRouteDrawing(route: route, overPhoto: true)
                    .frame(
                        width: CardSpace.routeOverPhoto.width,
                        height: format == .story ? CardSpace.routeOverPhoto.height : CardSpace.routeOverPhoto.height * 0.7
                    )
                    .padding(.bottom, LB.Space.lg)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    // MARK: Figures

    private func leadingDistance(_ type: CardType) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
            Text(verbatim: content.distance.value)
                .font(type.font)
                .tracking(type == .giant ? -5 : -3)
                .foregroundStyle(LB.textPrimary)
            if let unit = content.distance.unit {
                Text(verbatim: unit)
                    .font(CardType.heroUnit.font)
                    .foregroundStyle(quiet)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
    }

    private var figures: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            if distanceLeads, !distanceFillsMiddle {
                leadingDistance(.hero)
                    // The face's own line height leaves a gap under a
                    // number this large.
                    .padding(.vertical, -LB.Space.sm)
            }

            row(distanceLeads ? content.headline : [content.distance] + content.headline, type: .figure)

            if !content.secondary.isEmpty {
                Rectangle().fill(overPhoto ? LB.textPrimary.opacity(0.3) : LB.lineStrong).frame(height: 1)
                row(content.secondary, type: .minor)
            }
        }
    }

    /// Three columns, whatever the number of figures, so the row under the
    /// hairline lines up with the one above it.
    private func row(_ figures: [RunShareFigure], type: CardType) -> some View {
        HStack(alignment: .top, spacing: LB.Space.md) {
            ForEach(0..<3, id: \.self) { column in
                if column < figures.count {
                    cell(figures[column], type: type)
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                }
            }
        }
    }

    private func cell(_ figure: RunShareFigure, type: CardType) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(verbatim: figure.label)
                .textCase(.uppercase)
                .font(CardType.label.font)
                .tracking(0.8)
                .foregroundStyle(quiet)
            HStack(alignment: .firstTextBaseline, spacing: LB.Space.xs) {
                Text(verbatim: figure.value)
                    .font(type.font)
                    .foregroundStyle(valueColor(figure, type: type))
                if let unit = figure.unit {
                    Text(verbatim: unit)
                        .font(CardType.unit.font)
                        .foregroundStyle(quiet)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Pace takes the accent, as it does on the run's own screen.
    private func valueColor(_ figure: RunShareFigure, type: CardType) -> Color {
        if figure.kind == .pace { return LB.accent }
        return type == .minor && !overPhoto ? LB.textBright : LB.textPrimary
    }
}

// MARK: - Photo

/// The card's ground laid over a photo where the words are: down from the top
/// past the run's name, and from under the middle to the bottom. Between the
/// two the photo is left as it is. A light ground is laid on thicker: dark
/// words on a dark part of a photo are lost sooner than light ones on a
/// bright part.
private struct RunSharePhotoShade: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: LB.bg.opacity(isDark ? 0.78 : 0.88), location: 0),
                .init(color: LB.bg.opacity(isDark ? 0.45 : 0.74), location: isDark ? 0.16 : 0.22),
                .init(color: LB.bg.opacity(0), location: 0.34),
                .init(color: LB.bg.opacity(0), location: 0.40),
                .init(color: LB.bg.opacity(isDark ? 0.55 : 0.72), location: 0.58),
                .init(color: LB.bg.opacity(isDark ? 0.84 : 0.88), location: 0.78),
                .init(color: LB.bg.opacity(0.92), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var isDark: Bool { colorScheme == .dark }
}

// MARK: - Route

/// The route as a line: as large as fits, north up, with a ring where the
/// drawn line begins and a dot where it ends.
private struct RunShareRouteDrawing: View {
    let route: RunShareRoute
    /// Small, in the bottom left of its room, and with an edge so it
    /// holds on any photo.
    var overPhoto = false

    var body: some View {
        GeometryReader { geometry in
            // Room for the marks, which sit on the line's ends.
            let frame = CGRect(origin: .zero, size: geometry.size)
                .insetBy(dx: CardSpace.mark / 2, dy: CardSpace.mark / 2)
            RunShareRouteLine(
                points: route.points(in: frame, anchor: overPhoto ? CGPoint(x: 0, y: 1) : CGPoint(x: 0.5, y: 0.5)),
                edged: overPhoto
            )
        }
    }
}

/// The line itself, with a ring where it begins and a dot where it ends.
private struct RunShareRouteLine: View {
    let points: [CGPoint]
    /// Over a map or a photo the line gets an edge in the ground's colour, so
    /// it stands off what is behind it.
    var edged = false

    private func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    var body: some View {
        if let first = points.first, let last = points.last {
            ZStack {
                if edged {
                    Path { $0.addLines(points) }
                        .stroke(LB.bg.opacity(0.85), style: stroke(CardSpace.stroke + 3))
                }
                Path { $0.addLines(points) }
                    .stroke(LB.accent, style: stroke(CardSpace.stroke))
                Circle()
                    .fill(LB.bg)
                    .strokeBorder(LB.textPrimary, lineWidth: 2)
                    .frame(width: CardSpace.mark, height: CardSpace.mark)
                    .position(first)
                Circle()
                    .fill(LB.accent)
                    .stroke(LB.bg, lineWidth: 2)
                    .frame(width: CardSpace.mark, height: CardSpace.mark)
                    .position(last)
            }
        }
    }
}

// MARK: - Map

/// The route on a map: Apple's map of the area as a picture, the line drawn
/// over it. The map is left whole to its corners, where Apple's mark and
/// "Legal" are.
private struct RunShareMapPanel: View {
    let map: RunShareMap?
    let measure: RunShareMapMeasure?

    var body: some View {
        GeometryReader { geometry in
            let _ = measure?.size = geometry.size
            ZStack {
                LB.surfaceSunken
                if let map, map.size.width > 0, map.size.height > 0 {
                    // Apple's map is blue and green; most of that is taken
                    // out, so it sits with the card's own colours and
                    // leaves the colour to the route.
                    Image(uiImage: map.image)
                        .resizable()
                        .saturation(0.3)
                    // The map was fetched at this size, so this changes
                    // nothing unless the two came apart by a rounding.
                    let across = geometry.size.width / map.size.width
                    let down = geometry.size.height / map.size.height
                    RunShareRouteLine(
                        points: map.line.map { CGPoint(x: $0.x * across, y: $0.y * down) },
                        edged: true
                    )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous)
                    .strokeBorder(LB.lineStrong, lineWidth: 1)
            )
        }
    }
}

// MARK: - Splits

/// A bar for each kilometer: the faster, the taller, and the fastest in full
/// accent. What stands in the middle of the card when the route stays off it.
private struct RunShareSplitBars: View {
    let paces: [Double]

    private var fastest: Double { paces.min() ?? 0 }
    private var slowest: Double { paces.max() ?? 0 }

    /// The slowest kilometer still gets a bar worth looking at, and an even
    /// run looks even: as in `SplitTable`, the scale is never less than a
    /// tenth of the pace.
    private func height(of pace: Double) -> Double {
        let spread = max(slowest - fastest, fastest * 0.1)
        guard spread > 0 else { return 1 }
        return 1 - 0.6 * (pace - fastest) / spread
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            Text(verbatim: String(localized: "1 km splits"))
                .textCase(.uppercase)
                .font(CardType.label.font)
                .tracking(0.8)
                .foregroundStyle(LB.textTertiary)

            GeometryReader { geometry in
                let gap: CGFloat = paces.count > 30 ? 1 : paces.count > 14 ? LB.Space.xxs : LB.Space.xs
                let width = min(
                    (geometry.size.width - gap * CGFloat(paces.count - 1)) / CGFloat(paces.count),
                    LB.Space.xxl
                )
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(Array(paces.enumerated()), id: \.offset) { _, pace in
                        RoundedRectangle(cornerRadius: LB.Radius.bar, style: .continuous)
                            .fill(pace == fastest ? LB.accent : LB.accent.opacity(0.45))
                            .frame(width: max(width, 1), height: max(geometry.size.height * height(of: pace), 2))
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottomLeading)
            }
        }
    }
}
