//
//  Palettes.swift
//  OpenHealthSync
//
//  The colours of every theme, each in a dark and a light version, and what
//  the athlete chose of them. `Theme.swift` turns the chosen one into the
//  `LB` colours the screens use.
//
//  `PaletteTests` holds every palette to the same rules: how much text
//  stands out from each surface, and that the colours with a meaning (done,
//  upcoming, missed, hard, strength) can be told apart. A new theme is a new
//  case here and a set of icons (AppStore/render-icons.py).
//
//  This file is compiled into the app, the widget extension, the watch app
//  and the watch app's widget extension.
//

import Foundation

// MARK: - Palette

/// One theme in one mode, as 0xRRGGBB. What each is for is written at the
/// `LB` colour of the same name.
nonisolated struct LBPalette: Equatable, Sendable {
    let bg: UInt
    let surface: UInt
    let surfaceAlt: UInt
    let surfaceControl: UInt
    let surfaceSunken: UInt
    let surfaceTile: UInt
    let heroTop: UInt
    let heroBottom: UInt
    let trackEmpty: UInt
    let optionOff: UInt
    let textPrimary: UInt
    let textBright: UInt
    let textSecondary: UInt
    let textTertiary: UInt
    let textMuted: UInt
    let textFaint: UInt
    let accent: UInt
    let onAccent: UInt
    let line: UInt
    let green: UInt
    let blue: UInt
    let amber: UInt
    let red: UInt
    let violet: UInt
    let zone1: UInt
    let zone2: UInt
    let zone3: UInt
    let zone4: UInt
    let zone5: UInt
}

/// The app icon's colours: the mark on a gradient from top to bottom.
nonisolated struct LBIconColors: Equatable, Sendable {
    let top: UInt
    let bottom: UInt
    let mark: UInt
}

// MARK: - The choice

/// Whether the app is light or dark.
nonisolated enum LBMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
}

/// A theme and a mode, as the athlete chose them. It goes along in the Next
/// Run snapshot, which is how the widgets and the watch know it. The names
/// are kept as text, so that a theme only a newer build knows still reads,
/// as Loopback's own.
nonisolated struct LBLook: Codable, Equatable, Sendable {
    private var themeName: String
    private var modeName: String

    /// Dark, as the app was before it had a choice.
    static let standard = LBLook(theme: .loopback, mode: .dark)

    init(theme: LBTheme, mode: LBMode) {
        themeName = theme.rawValue
        modeName = mode.rawValue
    }

    init(themeName: String?, modeName: String?) {
        self.themeName = themeName ?? LBLook.standard.themeName
        self.modeName = modeName ?? LBLook.standard.modeName
    }

    var theme: LBTheme {
        get { LBTheme(rawValue: themeName) ?? .loopback }
        set { themeName = newValue.rawValue }
    }

    var mode: LBMode {
        get { LBMode(rawValue: modeName) ?? .dark }
        set { modeName = newValue.rawValue }
    }

    /// The mode a Home Screen widget is drawn in. In StandBy and in CarPlay iOS
    /// takes the widget's background away, and its text stands on the system's:
    /// the colours follow that one, or light mode's dark text would be on
    /// StandBy's black.
    func mode(onOwnBackground: Bool) -> LBMode {
        onOwnBackground ? mode : .system
    }

    private enum CodingKeys: String, CodingKey {
        case themeName = "theme"
        case modeName = "mode"
    }
}

// MARK: - Themes

nonisolated enum LBTheme: String, CaseIterable, Identifiable, Sendable {
    /// The app's own: warm black, or paper with brown-black ink, and orange.
    case loopback
    /// Dusty rose on plum black, raspberry on blush.
    case wildRose
    /// Aqua on navy, deep teal on pale water.
    case sea
    /// Orchid on plum indigo, and on lilac.
    case dusk
    /// Hi-vis lime on carbon. Lime is no colour for text on a light page, so there
    /// it fills the plan card and the accent is a dark olive.
    case volt
    /// Black and white, with more contrast than the others.
    case ink

    var id: String { rawValue }

    func palette(dark isDark: Bool) -> LBPalette { isDark ? dark : light }

    var dark: LBPalette {
        switch self {
        case .loopback: LBPalette(
            bg: 0x0C0A09, surface: 0x131009, surfaceAlt: 0x15110B, surfaceControl: 0x16130E, surfaceSunken: 0x0F0D08, surfaceTile: 0x211C15,
            heroTop: 0x1B1610, heroBottom: 0x130F09, trackEmpty: 0x2A2520, optionOff: 0x1A150F,
            textPrimary: 0xF2ECE0, textBright: 0xC9C1B4, textSecondary: 0x9A9286, textTertiary: 0x8A8276, textMuted: 0x5A5246, textFaint: 0x4A4036,
            accent: 0xFF6A3D, onAccent: 0x0C0A09, line: 0xF5EBDC,
            green: 0x5FB98A, blue: 0x6E91FF, amber: 0xE8A33D, red: 0xDC4A3B, violet: 0xA78BFA,
            zone1: 0x5E7C8E, zone2: 0x5FA88A, zone3: 0xD9A93E, zone4: 0xEE7B3C, zone5: 0xDC4A3B
        )
        case .wildRose: LBPalette(
            bg: 0x110A0C, surface: 0x180F12, surfaceAlt: 0x1B1115, surfaceControl: 0x1C1316, surfaceSunken: 0x140C0F, surfaceTile: 0x2A1B20,
            heroTop: 0x26151B, heroBottom: 0x180E12, trackEmpty: 0x34252A, optionOff: 0x211519,
            textPrimary: 0xF8EDEF, textBright: 0xD0C4C5, textSecondary: 0xA19395, textTertiary: 0x908385, textMuted: 0x625557, textFaint: 0x504445,
            accent: 0xF18FA0, onAccent: 0x1A080E, line: 0xF8E4E6,
            green: 0x6CC195, blue: 0x76A0FF, amber: 0xE9AC4F, red: 0xEA4A34, violet: 0xB58FF6,
            zone1: 0x6B7C93, zone2: 0x5FA88A, zone3: 0xD9A93E, zone4: 0xEA7A45, zone5: 0xD9443A
        )
        case .sea: LBPalette(
            bg: 0x040C14, surface: 0x09121A, surfaceAlt: 0x0A141C, surfaceControl: 0x0C161E, surfaceSunken: 0x060F17, surfaceTile: 0x151F27,
            heroTop: 0x101A22, heroBottom: 0x08121A, trackEmpty: 0x1F2932, optionOff: 0x0D171F,
            textPrimary: 0xE7EEF4, textBright: 0xBBC6CF, textSecondary: 0x8D9AA5, textTertiary: 0x7C8893, textMuted: 0x4E5A64, textFaint: 0x3B4650,
            accent: 0x3DDAF5, onAccent: 0x040C14, line: 0xE1EDF8,
            green: 0x69C27E, blue: 0x698DFD, amber: 0xE9AA47, red: 0xE54D45, violet: 0xC987F0,
            zone1: 0x677B9B, zone2: 0x62AB7D, zone3: 0xDDAC3F, zone4: 0xE97D39, zone5: 0xDE463F
        )
        case .dusk: LBPalette(
            bg: 0x0D071A, surface: 0x130D20, surfaceAlt: 0x150E22, surfaceControl: 0x171024, surfaceSunken: 0x110A1D, surfaceTile: 0x20192E,
            heroTop: 0x1B1429, heroBottom: 0x130C20, trackEmpty: 0x2A2339, optionOff: 0x181226,
            textPrimary: 0xEEEAF9, textBright: 0xC6C0D7, textSecondary: 0x9B93AE, textTertiary: 0x89819C, textMuted: 0x5A536C, textFaint: 0x474057,
            accent: 0xE69DE3, onAccent: 0x0D071A, line: 0xECE9F7,
            green: 0x5DC291, blue: 0x56BAEF, amber: 0xEAAF49, red: 0xE94740, violet: 0x9688FB,
            zone1: 0x627D9A, zone2: 0x59AC85, zone3: 0xDDAC3F, zone4: 0xE97D39, zone5: 0xDE463F
        )
        case .volt: LBPalette(
            bg: 0x090B08, surface: 0x0F120D, surfaceAlt: 0x12150F, surfaceControl: 0x151912, surfaceSunken: 0x0C0F0A, surfaceTile: 0x1F241A,
            heroTop: 0x1B2112, heroBottom: 0x10140C, trackEmpty: 0x2A3023, optionOff: 0x171B13,
            textPrimary: 0xF0F4E6, textBright: 0xC6CDB9, textSecondary: 0x989F8B, textTertiary: 0x878E7A, textMuted: 0x575D4D, textFaint: 0x474C3E,
            accent: 0xD4FF26, onAccent: 0x0B0E04, line: 0xEEF7DC,
            green: 0x3DC487, blue: 0x7596FF, amber: 0xFFA63D, red: 0xEE5548, violet: 0xB08CFF,
            zone1: 0x60808F, zone2: 0x45BA87, zone3: 0xE0C22E, zone4: 0xF58238, zone5: 0xE2473C
        )
        case .ink: LBPalette(
            bg: 0x000000, surface: 0x0E0E0E, surfaceAlt: 0x121212, surfaceControl: 0x1A1A1A, surfaceSunken: 0x080808, surfaceTile: 0x242424,
            heroTop: 0x1C1C1C, heroBottom: 0x0E0E0E, trackEmpty: 0x3A3A3A, optionOff: 0x161616,
            textPrimary: 0xFFFFFF, textBright: 0xE6E6E6, textSecondary: 0xC4C4C4, textTertiary: 0xABABAB, textMuted: 0x858585, textFaint: 0x666666,
            accent: 0xFFFFFF, onAccent: 0x000000, line: 0xFFFFFF,
            green: 0x4FD18B, blue: 0x7AA2FF, amber: 0xFFB938, red: 0xFF6257, violet: 0xB794FF,
            zone1: 0x7C93A3, zone2: 0x4FC48A, zone3: 0xF2C230, zone4: 0xFF8A3D, zone5: 0xFF4F45
        )
        }
    }

    var light: LBPalette {
        switch self {
        case .loopback: LBPalette(
            bg: 0xF9F3EA, surface: 0xFFFEFB, surfaceAlt: 0xFDF9F2, surfaceControl: 0xFFFBF4, surfaceSunken: 0xF9F2E8, surfaceTile: 0xF3E6D8,
            heroTop: 0xFFFEFB, heroBottom: 0xFFF1E4, trackEmpty: 0xE6DACA, optionOff: 0xFAF3EA,
            textPrimary: 0x281F17, textBright: 0x4F4237, textSecondary: 0x6C5C4F, textTertiary: 0x78685B, textMuted: 0x948375, textFaint: 0xBFAFA1,
            accent: 0xCA3D00, onAccent: 0xFFFFFF, line: 0x4A2E1A,
            green: 0x0F7D4C, blue: 0x3D61DA, amber: 0x9C6200, red: 0xAD0025, violet: 0x764AD3,
            zone1: 0x597D90, zone2: 0x399B6E, zone3: 0xBD8A00, zone4: 0xE56504, zone5: 0xC51C2B
        )
        case .wildRose: LBPalette(
            bg: 0xF9EDE9, surface: 0xFFFCFA, surfaceAlt: 0xFDF5F2, surfaceControl: 0xFFF9F7, surfaceSunken: 0xF9EDE9, surfaceTile: 0xF4DDD7,
            heroTop: 0xFFFBF9, heroBottom: 0xFCE6E2, trackEmpty: 0xEAD2CC, optionOff: 0xFAEEEA,
            textPrimary: 0x251617, textBright: 0x513B3C, textSecondary: 0x6F5454, textTertiary: 0x7B6060, textMuted: 0x967A7A, textFaint: 0xC2A5A5,
            accent: 0xB43458, onAccent: 0xFFFFFF, line: 0x5A1F30,
            green: 0x02784E, blue: 0x275ECC, amber: 0x906001, red: 0xA72800, violet: 0x753FC7,
            zone1: 0x5F7B93, zone2: 0x359B71, zone3: 0xBD8A00, zone4: 0xE36300, zone5: 0xC51E21
        )
        case .sea: LBPalette(
            bg: 0xE5F1F9, surface: 0xFAFDFF, surfaceAlt: 0xF5FAFD, surfaceControl: 0xEDF6FC, surfaceSunken: 0xF1F8FC, surfaceTile: 0xD8E9F4,
            heroTop: 0xEAF7FF, heroBottom: 0xFAFDFF, trackEmpty: 0xC9DCE9, optionOff: 0xE3EFF6,
            textPrimary: 0x182125, textBright: 0x313F48, textSecondary: 0x485B67, textTertiary: 0x566975, textMuted: 0x758996, textFaint: 0x99AEBB,
            accent: 0x02748A, onAccent: 0xFFFFFF, line: 0x0B2532,
            green: 0x1E793C, blue: 0x304CCC, amber: 0x975D05, red: 0xC32324, violet: 0x8D3CB6,
            zone1: 0x5E759B, zone2: 0x368E5B, zone3: 0xB98408, zone4: 0xD2600C, zone5: 0xC32324
        )
        case .dusk: LBPalette(
            bg: 0xF2ECF9, surface: 0xFDFCFF, surfaceAlt: 0xFAF8FC, surfaceControl: 0xF6F2FC, surfaceSunken: 0xF8F5FC, surfaceTile: 0xEAE2F4,
            heroTop: 0xF7F2FF, heroBottom: 0xFDFCFF, trackEmpty: 0xDDD5E9, optionOff: 0xEFEAF6,
            textPrimary: 0x211D26, textBright: 0x403A49, textSecondary: 0x5C5368, textTertiary: 0x6B6177, textMuted: 0x8B8198, textFaint: 0xB0A6BD,
            accent: 0x973589, onAccent: 0xFFFFFF, line: 0x261D31,
            green: 0x0D794B, blue: 0x016FA9, amber: 0x945E04, red: 0xC32517, violet: 0x5C46CE,
            zone1: 0x57789A, zone2: 0x248F65, zone3: 0xB98408, zone4: 0xD2600C, zone5: 0xC32324
        )
        case .volt: LBPalette(
            bg: 0xEEF1E4, surface: 0xFCFDF7, surfaceAlt: 0xF7F9EF, surfaceControl: 0xE6EAD9, surfaceSunken: 0xF5F8EA, surfaceTile: 0xE3E8D3,
            heroTop: 0xDDFF4A, heroBottom: 0xEDFF9C, trackEmpty: 0xC2CB9C, optionOff: 0xE8ECDC,
            textPrimary: 0x14180A, textBright: 0x2E3420, textSecondary: 0x4A5139, textTertiary: 0x535A42, textMuted: 0x727A5E, textFaint: 0x979E84,
            accent: 0x363F00, onAccent: 0xE2FF52, line: 0x1C2408,
            green: 0x006E48, blue: 0x2B4BD0, amber: 0x944A00, red: 0xB82219, violet: 0x6D3CC8,
            zone1: 0x5B7686, zone2: 0x148A60, zone3: 0xA98200, zone4: 0xCF5A0C, zone5: 0xB82219
        )
        case .ink: LBPalette(
            bg: 0xF2F2F2, surface: 0xFFFFFF, surfaceAlt: 0xFAFAFA, surfaceControl: 0xEAEAEA, surfaceSunken: 0xF8F8F8, surfaceTile: 0xE6E6E6,
            heroTop: 0xFFFFFF, heroBottom: 0xF4F4F4, trackEmpty: 0xCFCFCF, optionOff: 0xECECEC,
            textPrimary: 0x000000, textBright: 0x242424, textSecondary: 0x3D3D3D, textTertiary: 0x4D4D4D, textMuted: 0x6B6B6B, textFaint: 0x8C8C8C,
            accent: 0x000000, onAccent: 0xFFFFFF, line: 0x000000,
            green: 0x006B3C, blue: 0x1F45D1, amber: 0x855000, red: 0xBE1717, violet: 0x6B35CC,
            zone1: 0x5F7787, zone2: 0x16875A, zone3: 0xA87900, zone4: 0xD45500, zone5: 0xBE1717
        )
        }
    }

    var darkIcon: LBIconColors {
        switch self {
        case .loopback: LBIconColors(top: 0x261B17, bottom: 0x1A100B, mark: 0xF76233)
        case .wildRose: LBIconColors(top: 0x3A1A25, bottom: 0x1D0B12, mark: 0xF796A2)
        case .sea: LBIconColors(top: 0x043753, bottom: 0x031222, mark: 0x3DDAF5)
        case .dusk: LBIconColors(top: 0x261C4F, bottom: 0x5B205F, mark: 0xF5B4F2)
        case .volt: LBIconColors(top: 0x20261A, bottom: 0x0B0E08, mark: 0xD4FF26)
        case .ink: LBIconColors(top: 0x1A1A1A, bottom: 0x000000, mark: 0xFFFFFF)
        }
    }

    var lightIcon: LBIconColors {
        switch self {
        case .loopback: LBIconColors(top: 0xFFFFFF, bottom: 0xF5EBDE, mark: 0xE64F1E)
        case .wildRose: LBIconColors(top: 0xF9DDD8, bottom: 0xEDB9B4, mark: 0x8E2342)
        case .sea: LBIconColors(top: 0xF8FDFF, bottom: 0xBFE5F4, mark: 0x026E89)
        case .dusk: LBIconColors(top: 0xF1EBFE, bottom: 0xFACEEF, mark: 0x8C2C83)
        case .volt: LBIconColors(top: 0xE4FF5E, bottom: 0xC6F01A, mark: 0x14180A)
        case .ink: LBIconColors(top: 0xFFFFFF, bottom: 0xE9E9E9, mark: 0x000000)
        }
    }
}
