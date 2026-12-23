import SwiftUI
import UIKit

// MARK: - Loopback Design System
//
// Quiet surfaces close together and one accent. Out of the box it is the
// warm black, cream and orange the app began with; the athlete can choose
// another theme, and light or dark (`Palettes.swift`).
//
// Three bundled faces: Space Grotesk for headings, Hanken Grotesk for text,
// JetBrains Mono for every number and date.
//
// Corners, spacing and type sizes are small closed sets (`LB.Radius`,
// `LB.Space`, the `LB…Size` enums). Pick by role; a number typed in at a call
// site is how fifteen radii and thirty-four font sizes got in last time.
//
// The widget extension, the watch app and the watch app's widget extension
// compile this file too. The watch takes the colours, the spacing and the
// type; the parts that need an iPhone's bars and the shared components are
// left out there.

enum LB {

    // The colours come from the theme the athlete chose (`Palettes.swift`) and
    // follow light and dark by themselves. Reading one in a view's body is
    // enough for the view to be drawn again when the theme changes; one kept
    // in a constant, a `cgColor` or a UIKit view stays what it was.
    private static var colors: LBColors { LBThemeStore.shared.colors }

    // MARK: Surfaces & background
    static var bg: Color { colors.bg }   // app background
    static var surface: Color { colors.surface }   // standard card
    static var surfaceAlt: Color { colors.surfaceAlt }   // sheet / inner card
    static var surfaceControl: Color { colors.surfaceControl }   // circular controls, segmented bg
    static var surfaceSunken: Color { colors.surfaceSunken }   // route / chart cards
    static var surfaceTile: Color { colors.surfaceTile }   // icon tiles, inactive pills
    static var heroTop: Color { colors.heroTop }   // plan hero gradient top
    static var heroBottom: Color { colors.heroBottom }   // plan hero gradient bottom
    static var trackEmpty: Color { colors.trackEmpty }   // empty segmented-progress track
    static var optionOff: Color { colors.optionOff }   // sheet option (unselected)

    // MARK: Text
    static var textPrimary: Color { colors.textPrimary }
    static var textBright: Color { colors.textBright }   // bright secondary
    static var textSecondary: Color { colors.textSecondary }
    static var textTertiary: Color { colors.textTertiary }
    static var textMuted: Color { colors.textMuted }
    static var textFaint: Color { colors.textFaint }

    // MARK: Accent
    static var accent: Color { colors.accent }
    static var onAccent: Color { colors.onAccent }   // text and icons on a fill of the accent

    // MARK: Semantic
    //
    // Text and icons on a solid fill of one of these are `LB.bg`: dark on the
    // bright colours of dark mode, light on the deep ones of light mode.
    static var green: Color { colors.green }   // done / good
    static var blue: Color { colors.blue }   // upcoming / synced
    static var amber: Color { colors.amber }   // missed / warning
    static var red: Color { colors.red }   // hard effort
    static var violet: Color { colors.violet }   // strength / Hevy sessions

    // MARK: Heart-rate zones
    static var zone1: Color { colors.zone1 }
    static var zone2: Color { colors.zone2 }
    static var zone3: Color { colors.zone3 }
    static var zone4: Color { colors.zone4 }
    static var zone5: Color { colors.zone5 }

    /// A zone's colour by its number, 1 to 5.
    static func zone(_ number: Int) -> Color {
        switch number {
        case ...1: zone1
        case 2: zone2
        case 3: zone3
        case 4: zone4
        default: zone5
        }
    }

    // MARK: Hairlines / borders (the text's hue at low alpha)
    static var line: Color { colors.line }
    static var lineSoft: Color { colors.lineSoft }
    static var lineStrong: Color { colors.lineStrong }

    /// Under a card that lies above the page.
    static var shadow: Color { colors.shadow }

    // MARK: Radii
    //
    // Four steps and nothing in between. Pick by role, not by number: a new
    // shape is a card, something inside a card, a chip or a bar. Full
    // capsules are left to the system's glass controls and to toggles.
    enum Radius {
        /// Cards, stat tiles, the plan hero.
        static let card: CGFloat = 12
        /// Anything that sits inside a card: rows, day cells, maps, pills,
        /// buttons, icon tiles.
        static let inner: CGFloat = 8
        /// Status chips.
        static let chip: CGFloat = 4
        /// Progress segments, chart bars, legend swatches.
        static let bar: CGFloat = 2
    }

    // MARK: Spacing
    //
    // A 4pt grid. The screen edge and the inside of a card are both `lg`, so
    // text in a card lines up one step in from text on the background.
    enum Space {
        /// Hairline gaps inside a drawing, such as between chart segments.
        static let xxs: CGFloat = 2
        /// A label and its value; a title and its subtitle.
        static let xs: CGFloat = 4
        /// A header and its content; an icon and its label; pills in a row.
        static let sm: CGFloat = 8
        /// Sibling cards; rows inside a card.
        static let md: CGFloat = 12
        /// The screen edge and card padding.
        static let lg: CGFloat = 16
        /// Between sections.
        static let xl: CGFloat = 24
        /// Between regions of a page, and around centred text.
        static let xxl: CGFloat = 32
        /// The plan hero's inset, which leaves room for its corner ticks.
        static let heroInset: CGFloat = 20
    }

    /// Accent at a given mix-with-transparent alpha (mirrors color-mix in the design).
    static func accentTint(_ alpha: Double = 0.16) -> Color { accent.opacity(alpha) }

}

// MARK: - The theme in use

/// Holds the look the colours come from: the athlete's choice in the app, and
/// what the snapshot says in the widgets and on the watch.
@Observable
final class LBThemeStore {
    static let shared = LBThemeStore()

    private(set) var look = LBLook.standard
    private(set) var colors = LBColors(.loopback)

    /// Changes nothing, and draws nothing again, when it is the look already.
    func use(_ look: LBLook) {
        guard look != self.look else { return }
        if look.theme != self.look.theme { colors = LBColors(look.theme) }
        self.look = look
    }
}

/// A theme's palettes as colours, each of which is light or dark with the
/// view it is drawn in. The watch, which has no light mode, has the dark ones.
struct LBColors {
    let bg: Color
    let surface: Color
    let surfaceAlt: Color
    let surfaceControl: Color
    let surfaceSunken: Color
    let surfaceTile: Color
    let heroTop: Color
    let heroBottom: Color
    let trackEmpty: Color
    let optionOff: Color
    let textPrimary: Color
    let textBright: Color
    let textSecondary: Color
    let textTertiary: Color
    let textMuted: Color
    let textFaint: Color
    let accent: Color
    let onAccent: Color
    let green: Color
    let blue: Color
    let amber: Color
    let red: Color
    let violet: Color
    let zone1: Color
    let zone2: Color
    let zone3: Color
    let zone4: Color
    let zone5: Color
    let line: Color
    let lineSoft: Color
    let lineStrong: Color
    let shadow: Color

    init(_ theme: LBTheme) {
        func color(_ role: KeyPath<LBPalette, UInt>) -> Color {
            Self.color(theme, role)
        }
        bg = color(\.bg)
        surface = color(\.surface)
        surfaceAlt = color(\.surfaceAlt)
        surfaceControl = color(\.surfaceControl)
        surfaceSunken = color(\.surfaceSunken)
        surfaceTile = color(\.surfaceTile)
        heroTop = color(\.heroTop)
        heroBottom = color(\.heroBottom)
        trackEmpty = color(\.trackEmpty)
        optionOff = color(\.optionOff)
        textPrimary = color(\.textPrimary)
        textBright = color(\.textBright)
        textSecondary = color(\.textSecondary)
        textTertiary = color(\.textTertiary)
        textMuted = color(\.textMuted)
        textFaint = color(\.textFaint)
        accent = color(\.accent)
        onAccent = color(\.onAccent)
        green = color(\.green)
        blue = color(\.blue)
        amber = color(\.amber)
        red = color(\.red)
        violet = color(\.violet)
        zone1 = color(\.zone1)
        zone2 = color(\.zone2)
        zone3 = color(\.zone3)
        zone4 = color(\.zone4)
        zone5 = color(\.zone5)
        // A hairline that is dark on light needs more of it to be seen.
        line = Self.color(theme, \.line, alpha: (dark: 0.07, light: 0.12))
        lineSoft = Self.color(theme, \.line, alpha: (dark: 0.045, light: 0.08))
        lineStrong = Self.color(theme, \.line, alpha: (dark: 0.12, light: 0.20))
        #if os(watchOS)
        shadow = .black.opacity(0.45)
        #else
        shadow = Color(uiColor: UIColor { @Sendable traits in
            UIColor(white: 0, alpha: traits.userInterfaceStyle == .light ? 0.10 : 0.45)
        })
        #endif
    }

    private static func color(
        _ theme: LBTheme, _ role: KeyPath<LBPalette, UInt>, alpha: (dark: Double, light: Double) = (1, 1)
    ) -> Color {
        #if os(watchOS)
        Color(hex: theme.dark[keyPath: role], alpha: alpha.dark)
        #else
        Color(uiColor: uiColor(theme, role, alpha: alpha))
        #endif
    }

    #if !os(watchOS)
    static func uiColor(
        _ theme: LBTheme, _ role: KeyPath<LBPalette, UInt>, alpha: (dark: Double, light: Double) = (1, 1)
    ) -> UIColor {
        let dark = UIColor(Color(hex: theme.dark[keyPath: role], alpha: alpha.dark))
        let light = UIColor(Color(hex: theme.light[keyPath: role], alpha: alpha.light))
        // Not on the main actor: UIKit may ask for the colour on any thread.
        return UIColor { @Sendable traits in traits.userInterfaceStyle == .light ? light : dark }
    }
    #endif
}

#if !os(watchOS)

extension LB {
    // MARK: Motion
    //
    // Two timings. Both are nil under Reduce Motion, and then a change is
    // simply there: `withAnimation` and `.animation` take nil for that, so a
    // view that uses these doesn't have to ask.
    enum Motion {
        /// A choice under the finger: a day, a chip, a reason.
        static var choice: Animation? { reduced ? nil : .easeInOut(duration: 0.15) }
        /// Something comes, goes, or makes room for another.
        static var settle: Animation? { reduced ? nil : .snappy(duration: 0.3) }

        private static var reduced: Bool { UIAccessibility.isReduceMotionEnabled }
    }

    // UIKit bridges
    static var uiCream: UIColor { LBColors.uiColor(LBThemeStore.shared.look.theme, \.textPrimary) }
    static var uiAccent: UIColor { LBColors.uiColor(LBThemeStore.shared.look.theme, \.accent) }
}

extension LBMode {
    /// Nil for the system's own.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension View {
    /// Draws the view light or dark as the athlete chose, or as its
    /// surroundings are when they left it to the system.
    @ViewBuilder
    func lbMode(_ mode: LBMode) -> some View {
        if let scheme = mode.colorScheme {
            environment(\.colorScheme, scheme)
        } else {
            self
        }
    }
}

#endif

#if !os(watchOS)

// MARK: - Global UIKit appearance (nav + tab bars)

enum LBAppearance {
    /// - Parameter bars: the navigation bars on screen. The appearance proxy is
    ///   for bars still to come, so on a change of theme these are told
    ///   themselves.
    static func apply(to bars: [UINavigationBar] = []) {
        LBFonts.register()

        // Navigation bars: titles in the text colour on the system treatment. At rest the
        // bar is transparent so the screen shows through; once
        // content scrolls underneath, the default material takes over. An
        // opaque appearance here causes a dark cross-fade flash on push and
        // the large title failing to redraw after popping an inline screen.
        // Titles are set in the display face, like every other heading.
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: LB.uiCream,
            .font: UIFont(name: "SpaceGrotesk-SemiBold", size: LBDisplaySize.subheadline.rawValue)
                ?? .systemFont(ofSize: 17, weight: .semibold)
        ]
        let largeTitleAttributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: LB.uiCream,
            .font: UIFont(name: "SpaceGrotesk-Bold", size: LBDisplaySize.largeTitle.rawValue)
                ?? .systemFont(ofSize: 34, weight: .bold)
        ]

        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        standard.titleTextAttributes = titleAttributes
        standard.largeTitleTextAttributes = largeTitleAttributes

        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.titleTextAttributes = titleAttributes
        edge.largeTitleTextAttributes = largeTitleAttributes

        for bar in [UINavigationBar.appearance()] + bars {
            bar.standardAppearance = standard
            bar.scrollEdgeAppearance = edge
            bar.tintColor = LB.uiAccent
        }

        // The tab bar keeps the system Liquid Glass treatment — an opaque
        // UITabBarAppearance here would flatten the floating bar. Selection
        // color comes from the app-level .tint(LB.accent).
    }
}

// MARK: - Screen / list helpers

/// Left to itself a form is an inset grouped list, whatever list style is set
/// around it, and the system cuts that one's outer corners round: through the
/// first letter of a header, and through the border of a card at the top. The
/// grouped style has square ones, and like a form it draws a button in the
/// accent, which the plain style does not.
private struct LBPlainForm: FormStyle {
    func makeBody(configuration: Configuration) -> some View {
        List { configuration.content }.listStyle(.grouped)
    }
}

extension View {
    /// For what is drawn to measure: a widget, a picture to share.
    func lbFixedTextSize(_ isFixed: Bool = true) -> some View {
        dynamicTypeSize(isFixed ? .large ... .large : .xSmall ... .accessibility5)
    }

    /// For figures packed in columns, as over the twelve bars of a chart: a
    /// little larger with the text size set in iOS, and no more. What they
    /// say is spoken, or stands somewhere larger.
    func lbCompactText() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// Makes a small mark, such as a cross that closes a card, as easy to
    /// tap as any button, and leaves the layout as if it were its own size.
    func lbTapTarget(_ side: CGFloat) -> some View {
        frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .padding((side - 44) / 2)
    }

    /// Makes a line of text that is a button easier to hit: the room above and
    /// below it counts too. Goes on the button's label.
    func lbLineTarget() -> some View {
        contentShape(.rect.inset(by: -LB.Space.md))
    }

    /// The screen background that ignores safe area.
    func lbScreen() -> some View {
        self.background(LB.bg.ignoresSafeArea())
    }

    /// Light around something to notice. It only shows in the dark: on a light
    /// page it is a smudge, so there it is left out.
    func lbGlow(_ color: Color, radius: CGFloat) -> some View {
        modifier(LBGlow(color: color, radius: radius))
    }

    /// The one left and right margin every screen uses.
    func lbScreenEdge() -> some View {
        self.padding(.horizontal, LB.Space.lg)
    }

    /// Lines a navigation stack's large title up with `lbScreenEdge()`. Apply
    /// it to the root view of a stack whose title is large.
    func lbNavigationBarMargins() -> some View {
        self.background(LBNavigationBarMargins())
    }

    /// A list on the screen background whose sections are `LBSection`
    /// cards. Plain style, because the grouped style brings its own section
    /// fill and corner radius; the screen edge comes from the content margin.
    /// A `Form` takes it as well and comes out the same.
    func lbList() -> some View {
        self
            .formStyle(LBPlainForm())
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, LB.Space.lg, for: .scrollContent)
            .contentMargins(.top, LB.Space.sm, for: .scrollContent)
            // Low, so header, footer and spacer rows can be short. Card rows
            // set their own minimum.
            .environment(\.defaultMinListRowHeight, 1)
            .background(LB.bg.ignoresSafeArea())
    }
}

private struct LBGlow: ViewModifier {
    let color: Color
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.shadow(color: color.opacity(colorScheme == .dark ? 0.55 : 0), radius: radius)
    }
}

// MARK: - Page that scrolls up and down

/// A scroll view for a screen that moves up and down, and only that.
///
/// The content is held to exactly the scroll view's width, and the page has
/// no sideways bounce. Left to itself, content can come out one rounding
/// error wider than the screen: a row of a title, a gap and a figure adds up
/// to a hair more than the row was given when the two texts' widths don't sum
/// cleanly. Nothing is visibly too wide, yet on iOS 27 such a page drifts
/// left and right under a finger that isn't moving straight down. The iOS 26
/// simulator shows the extra width when measured, and no drift.
struct LBScrollPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            content
                .containerRelativeFrame(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

// MARK: - Navigation bar margins

/// The navigation bar's own side margin is 20 on the larger phones, which
/// sets a large title one step in from the cards below it. The margin is not
/// something an appearance proxy can set, so this reaches the bar it sits in.
private struct LBNavigationBarMargins: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ controller: Probe, context: Context) {}

    final class Probe: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        private func apply() {
            guard let navigationController else { return }
            navigationController.viewRespectsSystemMinimumLayoutMargins = false
            let bar = navigationController.navigationBar
            bar.preservesSuperviewLayoutMargins = false
            bar.insetsLayoutMarginsFromSafeArea = false
            bar.directionalLayoutMargins = NSDirectionalEdgeInsets(
                top: 0, leading: LB.Space.lg, bottom: 0, trailing: LB.Space.lg
            )
        }
    }
}

#endif

// MARK: - Color from hex

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red:   Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue:  Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

// MARK: - Typography
//
// Real bundled fonts: Space Grotesk (display), Hanken Grotesk (body),
// JetBrains Mono (numerics). Font.custom falls back to the system font
// automatically if a face fails to register, so these are always safe.

enum LBFonts {
    private static var registered = false

    static func register() {
        guard !registered else { return }
        registered = true
        var urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        urls += Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

// The type scale: twelve sizes across three families. Pick by role; a raw
// point size no longer compiles, which is what keeps 13 from drifting to 14.

/// Space Grotesk sizes.
enum LBDisplaySize: CGFloat {
    /// The count on the Race Countdown widget, a number with room to itself.
    case display = 52
    /// Screen titles.
    case largeTitle = 34
    /// The heading of a detail screen.
    case title = 26
    /// Card headings, the plan name, day numbers.
    case headline = 20
    /// Row titles and small headings.
    case subheadline = 16
}

/// Hanken Grotesk sizes.
enum LBBodySize: CGFloat {
    /// Sentences, buttons, text fields.
    case body = 15
    /// Subtitles, footnotes, section labels.
    case secondary = 13
    /// Tile labels, chips, weekday names.
    case caption = 11
}

/// JetBrains Mono sizes.
enum LBMonoSize: CGFloat {
    /// The big number on a tile or in the plan hero.
    case metric = 24
    /// Values in rows and tables.
    case value = 13
    /// Dates, metadata lines, axis labels.
    case caption = 11
    /// The day and the unit inside the Next Run circle, which is drawn for a
    /// watch face and grows with its size on the Lock Screen: a line is three
    /// or four letters and nothing larger fits.
    case micro = 8
}

extension Font {
    /// On the iPhone every size follows the text size chosen in iOS, from the
    /// size in the scale at the standard setting; `ThemedRoot` says how far.
    /// On the watch and in the widgets the drawing is made to measure, so
    /// there it stays as it is.
    private static func lbCustom(_ face: String, size: CGFloat) -> Font {
        #if os(watchOS)
        .custom(face, fixedSize: size)
        #else
        .custom(face, size: size, relativeTo: lbTextStyle(for: size))
        #endif
    }

    /// The system style whose growth a size follows: large type needs less of
    /// it than small type. Everything up to body text follows one style. The
    /// system's own small styles hold on to a legible minimum, so they grow
    /// in leaps, and a caption would overtake the line it stands under.
    static func lbTextStyle(for size: CGFloat) -> TextStyle {
        switch size {
        case ..<16: .subheadline
        case ..<18: .callout
        case ..<22: .title3
        case ..<28: .title
        default: .largeTitle
        }
    }

    /// Display / headings — Space Grotesk. Pair with `.tracking(...)` for tight headers.
    static func lbDisplay(_ size: LBDisplaySize, _ weight: Font.Weight = .bold) -> Font {
        let face: String
        switch weight {
        case .black, .heavy, .bold: face = "SpaceGrotesk-Bold"
        case .semibold:             face = "SpaceGrotesk-SemiBold"
        case .medium:               face = "SpaceGrotesk-Medium"
        default:                    face = "SpaceGrotesk-Regular"
        }
        return .lbCustom(face, size: size.rawValue)
    }

    /// Numerics, dates, codes — JetBrains Mono.
    static func lbMono(_ size: LBMonoSize, _ weight: Font.Weight = .medium) -> Font {
        let face: String
        switch weight {
        case .semibold, .bold, .heavy, .black: face = "JetBrainsMono-SemiBold"
        case .medium:                          face = "JetBrainsMono-Medium"
        default:                               face = "JetBrainsMono-Regular"
        }
        return .lbCustom(face, size: size.rawValue)
    }

    /// Body / UI text — Hanken Grotesk.
    static func lbBody(_ size: LBBodySize, _ weight: Font.Weight = .regular) -> Font {
        let face: String
        switch weight {
        case .black, .heavy: face = "HankenGrotesk-ExtraBold"
        case .bold:          face = "HankenGrotesk-Bold"
        case .semibold:      face = "HankenGrotesk-SemiBold"
        case .medium:        face = "HankenGrotesk-Medium"
        default:             face = "HankenGrotesk-Regular"
        }
        return .lbCustom(face, size: size.rawValue)
    }

    /// Body text leaning over, for a stressed word inside a sentence. Hanken
    /// Grotesk is bundled without an italic and the system makes none up for
    /// a custom face, so the upright one is sheared.
    ///
    /// - Parameter textSize: The surrounding text size. A font made from a
    ///   descriptor does not follow it by itself.
    static func lbBodyOblique(_ size: LBBodySize, _ weight: Font.Weight = .regular, at textSize: DynamicTypeSize) -> Font {
        let face: String
        switch weight {
        case .black, .heavy, .bold, .semibold: face = "HankenGrotesk-SemiBold"
        default:                               face = "HankenGrotesk-Regular"
        }
        let shear = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        #if os(watchOS)
        let points = size.rawValue
        #else
        let points = UIFontMetrics(forTextStyle: .subheadline)
            .scaledValue(for: size.rawValue, compatibleWith: UITraitCollection(
                preferredContentSizeCategory: UIContentSizeCategory(textSize)))
        #endif
        let font = UIFont(descriptor: UIFontDescriptor(name: face, matrix: shear), size: points)
        return Font(font as CTFont)
    }
}

#if !os(watchOS)

// MARK: - Card surface

struct LBCard: ViewModifier {
    var fill: Color = LB.surface
    var radius: CGFloat = LB.Radius.card
    var border: Color = LB.line
    var borderWidth: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(border, lineWidth: borderWidth)
            )
    }
}

extension View {
    /// Standard Loopback surface card.
    func lbCard(fill: Color = LB.surface,
                radius: CGFloat = LB.Radius.card,
                border: Color = LB.line,
                borderWidth: CGFloat = 1) -> some View {
        modifier(LBCard(fill: fill, radius: radius, border: border, borderWidth: borderWidth))
    }
}

// MARK: - Section header (uppercase, tracked, tertiary)

// The components below that take a label take it twice over, as `Text` does:
// a string literal is a key in the string catalog and gets translated, and a
// `String` is shown as it stands. So `LBSectionHeader(title: "Goals")` is
// translatable with nothing more to do, and a model's label, a date or a name
// from the server passes through untouched.

struct LBSectionHeader: View {
    private let title: Text

    init(title: LocalizedStringKey) { self.title = Text(title) }

    @_disfavoredOverload
    init(title: some StringProtocol) { self.title = Text(title) }

    var body: some View {
        title
            .textCase(.uppercase)
            .font(.lbBody(.secondary, .bold))
            .tracking(0.6)
            .foregroundStyle(LB.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Tile row (stats that share one card)

/// Two or three numbers that belong together, in one card split by hairlines.
/// A card each made them compete with the cards around them.
struct LBTileRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) {
            Group(subviews: content) { tiles in
                ForEach(tiles.indices, id: \.self) { index in
                    if index > 0 {
                        Rectangle().fill(LB.line).frame(width: 1)
                    }
                    tiles[index]
                }
            }
        }
        // Without this the hairlines stretch to whatever height is on offer.
        .fixedSize(horizontal: false, vertical: true)
        .lbCard()
    }
}

// MARK: - Trend tile (big mono number over a tracked caption)

/// One number in an `LBTileRow` on the Trends screens — year mileage, average
/// intake, logging coverage. Sized to sit three-across on the narrowest
/// supported iPhone, which is why both labels scale down rather than wrap.
///
/// Distinct from `LBStatTile`, the left-aligned display-font tile the workout
/// detail screen uses; this is the centered mono variant.
struct LBTrendTile: View {
    private let value: String
    private let label: Text
    private let valueColor: Color

    init(value: String, label: LocalizedStringKey, valueColor: Color = LB.textPrimary) {
        self.value = value
        self.label = Text(label)
        self.valueColor = valueColor
    }

    @_disfavoredOverload
    init(value: String, label: some StringProtocol, valueColor: Color = LB.textPrimary) {
        self.value = value
        self.label = Text(label)
        self.valueColor = valueColor
    }

    var body: some View {
        VStack(spacing: LB.Space.xs) {
            Text(value)
                .font(.lbMono(.metric, .semibold))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            label
                .textCase(.uppercase)
                .font(.lbBody(.caption, .semibold))
                .tracking(0.5)
                .foregroundStyle(LB.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.lg)
        .padding(.horizontal, LB.Space.sm)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Status chip (DONE / SYNCED / PENDING / SKIPPED …)

struct LBStatusChip: View {
    private let text: Text
    private let color: Color

    init(text: LocalizedStringKey, color: Color = LB.textSecondary) {
        self.text = Text(text)
        self.color = color
    }

    @_disfavoredOverload
    init(text: some StringProtocol, color: Color = LB.textSecondary) {
        self.text = Text(text)
        self.color = color
    }

    var body: some View {
        text
            .textCase(.uppercase)
            .font(.lbBody(.caption, .semibold))
            .tracking(0.4)
            // One line, and the text beside it makes room: broken in two, a
            // chip breaks in the middle of its word.
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .padding(.horizontal, LB.Space.sm)
            .padding(.vertical, LB.Space.xs)
            .background(
                RoundedRectangle(cornerRadius: LB.Radius.chip, style: .continuous)
                    .fill(color.opacity(0.14))
            )
            .layoutPriority(1)
    }
}

// MARK: - Circular icon button (top controls, back buttons)

struct LBCircleButton: View {
    let systemName: String
    var size: CGFloat = 42
    var iconColor: Color = LB.textBright
    var spinning: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.46, weight: .regular))
                .foregroundStyle(iconColor)
                .frame(width: size, height: size)
                .background(Circle().fill(LB.surfaceControl))
                .overlay(Circle().strokeBorder(LB.line, lineWidth: 1))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(spinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                           value: spinning)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Corner ticks (technical framing on the plan hero)

struct LBCornerTicks: View {
    var color: Color = LB.textPrimary.opacity(0.22)
    var inset: CGFloat = 11
    var length: CGFloat = 9
    var lineWidth: CGFloat = 1.5

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Path { p in
                // top-left
                p.move(to: CGPoint(x: inset, y: inset + length)); p.addLine(to: CGPoint(x: inset, y: inset)); p.addLine(to: CGPoint(x: inset + length, y: inset))
                // top-right
                p.move(to: CGPoint(x: w - inset - length, y: inset)); p.addLine(to: CGPoint(x: w - inset, y: inset)); p.addLine(to: CGPoint(x: w - inset, y: inset + length))
                // bottom-left
                p.move(to: CGPoint(x: inset, y: h - inset - length)); p.addLine(to: CGPoint(x: inset, y: h - inset)); p.addLine(to: CGPoint(x: inset + length, y: h - inset))
                // bottom-right
                p.move(to: CGPoint(x: w - inset - length, y: h - inset)); p.addLine(to: CGPoint(x: w - inset, y: h - inset)); p.addLine(to: CGPoint(x: w - inset, y: h - inset - length))
            }
            .stroke(color, lineWidth: lineWidth)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Pill toggle for view-mode switching (calendar / list)

struct LBSegmentToggle<T: Hashable>: View {
    @Binding var selection: T
    let options: [(value: T, systemImage: String)]

    var body: some View {
        HStack(spacing: LB.Space.xs) {
            ForEach(options, id: \.value) { opt in
                let on = selection == opt.value
                Image(systemName: opt.systemImage)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(on ? LB.accent : LB.textTertiary)
                    .frame(width: 54, height: 34)
                    .background(Capsule().fill(on ? LB.accentTint() : .clear))
                    .contentShape(Rectangle())
                    .onTapGesture { selection = opt.value }
            }
        }
        .padding(LB.Space.xs)
        .background(Capsule().fill(LB.surfaceControl))
        .overlay(Capsule().strokeBorder(LB.line, lineWidth: 1))
    }
}

#endif
