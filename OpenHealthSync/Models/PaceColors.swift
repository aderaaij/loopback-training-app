//
//  PaceColors.swift
//  OpenHealthSync
//
//  The colours of a route by pace, made from the theme's own: from a cool one
//  for slow to the accent for fast. Not the heart-rate zones' colours, which
//  stand for something else on the same page.
//

import Foundation

nonisolated extension LBTheme {
    /// The slow end: the colour of the theme that is furthest from its accent
    /// to the eye, also to one that doesn't tell red from green.
    private func slowest(_ palette: LBPalette) -> UInt {
        switch self {
        case .sea: palette.violet
        case .loopback, .wildRose, .dusk, .volt, .ink: palette.blue
        }
    }

    /// One colour for each step of a `PaceScale`, slow first.
    func paceColors(dark isDark: Bool) -> [UInt] {
        let palette = palette(dark: isDark)
        let slow = OKLab(slowest(palette)), fast = OKLab(palette.accent)
        return (0..<PaceScale.count).map {
            slow.mixed(with: fast, by: Double($0) / Double(PaceScale.count - 1)).hex
        }
    }
}

/// A colour by how it looks: equal steps here look equally far apart, and
/// halfway between two colours is no darker than either.
nonisolated struct OKLab: Sendable {
    let l, a, b: Double

    private init(l: Double, a: Double, b: Double) {
        (self.l, self.a, self.b) = (l, a, b)
    }

    init(_ hex: UInt) {
        func linear(_ shift: UInt) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let red = linear(16), green = linear(8), blue = linear(0)
        let long = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let medium = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let short = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        l = 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short
        a = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
        b = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
    }

    var hex: UInt {
        let long = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let medium = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let short = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        func channel(_ linear: Double) -> UInt {
            let value = linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055
            return UInt((min(max(value, 0), 1) * 255).rounded())
        }
        return channel(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short) << 16
            | channel(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short) << 8
            | channel(-0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short)
    }

    func mixed(with other: OKLab, by share: Double) -> OKLab {
        OKLab(l: l + (other.l - l) * share, a: a + (other.a - a) * share, b: b + (other.b - b) * share)
    }

    /// About 0.02 is the least the eye tells apart.
    func distance(to other: OKLab) -> Double {
        ((l - other.l) * (l - other.l) + (a - other.a) * (a - other.a) + (b - other.b) * (b - other.b)).squareRoot()
    }
}
