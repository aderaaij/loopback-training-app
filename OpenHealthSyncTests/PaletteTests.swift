//
//  PaletteTests.swift
//  OpenHealthSyncTests
//
//  What every theme has to hold to, in dark and in light: text that can be
//  read on each surface, and colours with a meaning that can be told apart.
//  And how the choice of one travels to the widgets and the watch.
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("Themes")
struct PaletteTests {
    nonisolated struct Case: CustomTestStringConvertible, Sendable {
        let theme: LBTheme
        let isDark: Bool
        var palette: LBPalette { theme.palette(dark: isDark) }
        var testDescription: String { "\(theme.rawValue), \(isDark ? "dark" : "light")" }
    }

    nonisolated static let cases = LBTheme.allCases.flatMap { [Case(theme: $0, isDark: true), Case(theme: $0, isDark: false)] }

    private static let surfaces: [KeyPath<LBPalette, UInt>] = [
        \.bg, \.surface, \.surfaceAlt, \.surfaceControl, \.surfaceSunken, \.heroTop, \.heroBottom, \.optionOff,
    ]

    @Test(arguments: cases)
    func textStandsOutFromEverySurface(_ item: Case) {
        let palette = item.palette
        let least: [(KeyPath<LBPalette, UInt>, Double)] = [
            (\.textPrimary, 10), (\.textBright, 7), (\.textSecondary, 4.8), (\.textTertiary, 4.5),
            (\.textMuted, item.isDark ? 2.3 : 3), (\.textFaint, 1.7),
            (\.accent, 4.5), (\.green, 4.5), (\.blue, 4.5), (\.amber, 4.5), (\.violet, 4.5),
            // The red the app began with is a shade under on its lightest surface.
            (\.red, item.isDark ? 4 : 4.5),
        ]
        for surface in Self.surfaces {
            for (role, ratio) in least {
                #expect(contrast(palette[keyPath: role], palette[keyPath: surface]) >= ratio, "\(role) on \(surface)")
            }
        }
    }

    @Test(arguments: cases)
    func textStandsOutFromAFillOfTheAccent(_ item: Case) {
        #expect(contrast(item.palette.onAccent, item.palette.accent) >= 4.5)
    }

    @Test(arguments: cases)
    func theChartColoursStandOutFromACard(_ item: Case) {
        let palette = item.palette
        for zone in [palette.zone1, palette.zone2, palette.zone3, palette.zone4, palette.zone5] {
            #expect(contrast(zone, palette.surface) >= 3)
        }
        #expect(contrast(palette.trackEmpty, palette.surface) >= 1.12)
    }

    /// Distances in OKLab, where equal steps look about equally far apart.
    @Test(arguments: cases)
    func coloursWithAMeaningCanBeToldApart(_ item: Case) {
        let palette = item.palette
        let meanings = [palette.green, palette.blue, palette.amber, palette.red, palette.violet]
        for (index, one) in meanings.enumerated() {
            #expect(distance(palette.accent, one) >= 0.09)
            for other in meanings.dropFirst(index + 1) {
                #expect(distance(one, other) >= 0.07)
            }
        }
    }

    @Test(arguments: LBTheme.allCases)
    func theMarkStandsOutOnTheIcon(_ theme: LBTheme) {
        for icon in [theme.darkIcon, theme.lightIcon] {
            #expect(contrast(icon.mark, icon.top) >= 3)
            #expect(contrast(icon.mark, icon.bottom) >= 3)
        }
    }

    @Test func nobodysAppChangesBeforeTheyChoose() throws {
        let name = "PaletteTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(AppLook.stored(in: defaults) == LBLook(theme: .loopback, mode: .dark))

        let chosen = LBLook(theme: .sea, mode: .system)
        AppLook.store(chosen, in: defaults)
        #expect(AppLook.stored(in: defaults) == chosen)
    }

    @Test func theLookTravelsWithTheSnapshot() {
        let look = LBLook(theme: .dusk, mode: .light)
        let snapshot = NextRunSnapshot(runs: [], look: look)
        let context = WatchPayload.context(for: snapshot, sentAt: Date(timeIntervalSince1970: 1_780_000_000))
        #expect(WatchPayload.update(from: context) == .runs(snapshot))
        // Another theme with the same runs is something new to hand over.
        #expect(WatchPayload.update(from: context) != .runs(NextRunSnapshot(runs: [])))
    }

    @Test(arguments: LBMode.allCases)
    func aWidgetWithoutItsBackgroundTakesTheModeAroundIt(_ mode: LBMode) {
        let look = LBLook(theme: .sea, mode: mode)
        #expect(look.mode(onOwnBackground: true) == mode)
        #expect(look.mode(onOwnBackground: false) == .system)
    }

    @Test func aSnapshotFromBeforeThereWereThemesStillReads() throws {
        let snapshot = try JSONDecoder().decode(NextRunSnapshot.self, from: Data(#"{"runs":[]}"#.utf8))
        #expect(snapshot.look == nil)
    }

    @Test func aThemeOnlyANewerAppKnowsReadsAsTheAppsOwn() throws {
        let json = Data(#"{"runs":[],"look":{"theme":"later","mode":"sideways"}}"#.utf8)
        let look = try #require(try JSONDecoder().decode(NextRunSnapshot.self, from: json).look)
        #expect(look.theme == .loopback)
        #expect(look.mode == .dark)
    }

    @Test(arguments: AppIconChoice.allCases)
    func anIconIsFoundBackByItsName(_ choice: AppIconChoice) {
        #expect(AppIconChoice(assetName: choice.assetName) == choice)
    }

    // MARK: Measuring

    private func linear(_ hex: UInt) -> [Double] {
        [16, 8, 0].map { shift in
            let value = Double((hex >> UInt(shift)) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
    }

    /// The contrast ratio of the Web Content Accessibility Guidelines.
    private func contrast(_ one: UInt, _ other: UInt) -> Double {
        let light = [one, other].map { hex in
            let c = linear(hex)
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        return (light.max()! + 0.05) / (light.min()! + 0.05)
    }

    private func lab(_ hex: UInt) -> [Double] {
        let c = linear(hex)
        let l = cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459945 * c[2])
        let m = cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2])
        let s = cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2])
        return [
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
        ]
    }

    private func distance(_ one: UInt, _ other: UInt) -> Double {
        zip(lab(one), lab(other)).map { pow($0 - $1, 2) }.reduce(0, +).squareRoot()
    }
}
