//
//  AppLook.swift
//  OpenHealthSync
//
//  The look the athlete chose in Settings → Appearance: a theme, light or
//  dark, and the app icon. It is kept on this phone. The colours themselves
//  are in `Palettes.swift`; the widgets and the watch learn the choice from
//  the Next Run snapshot (`NextRunWidgetWriter.refreshLook`).
//

import SwiftUI

enum AppLook {
    private static let themeKey = "appTheme"
    private static let modeKey = "appThemeMode"

    /// What was chosen, or the app's own look in dark.
    static func stored(in defaults: UserDefaults = .standard) -> LBLook {
        LBLook(themeName: defaults.string(forKey: themeKey), modeName: defaults.string(forKey: modeKey))
    }

    static func store(_ look: LBLook, in defaults: UserDefaults = .standard) {
        defaults.set(look.theme.rawValue, forKey: themeKey)
        defaults.set(look.mode.rawValue, forKey: modeKey)
    }

    static func choose(_ look: LBLook) {
        store(look)
        LBThemeStore.shared.use(look)
        LBAppearance.apply(to: windows.flatMap { bars(in: $0) })    }

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
    }

    private static func bars(in view: UIView) -> [UINavigationBar] {
        if let bar = view as? UINavigationBar { return [bar] }
        return view.subviews.flatMap { bars(in: $0) }
    }
}

/// Puts the chosen look on everything under it, and tells the widgets and
/// the watch when it changes.
struct ThemedRoot: ViewModifier {
    let onChange: () -> Void

    func body(content: Content) -> some View {
        let look = LBThemeStore.shared.look
        content
            .tint(LB.accent)
            .background(WindowMode(mode: look.mode))
            .onChange(of: look) { onChange() }
    }
}

/// Makes the window light or dark, and with it every sheet and alert in it,
/// and says how far its type follows the text size set in iOS. SwiftUI's own
/// limit, `dynamicTypeSize`, stops at a sheet.
/// `preferredColorScheme` fixes a sheet's mode when it opens, so the Settings
/// sheet stayed dark while the app behind it turned light.
private struct WindowMode: UIViewRepresentable {
    let mode: LBMode

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.style = UIUserInterfaceStyle(mode.colorScheme)
    }

    final class Probe: UIView {
        var style = UIUserInterfaceStyle.unspecified {
            didSet { window?.overrideUserInterfaceStyle = style }
        }

        /// The second of the five accessibility sizes, about twice the
        /// standard one. Beyond it a run's figures no longer fit beside each
        /// other on a phone.
        private static let largestText = UIContentSizeCategory.accessibilityLarge
        private var textSizeChanges: (any UITraitChangeRegistration)?

        // Before anything is drawn, so the first frame has it too.
        override func willMove(toWindow window: UIWindow?) {
            super.willMove(toWindow: window)
            window?.overrideUserInterfaceStyle = style
            guard let window, let scene = window.windowScene else { return }
            Self.limitText(in: window, to: scene)
            guard textSizeChanges == nil else { return }
            textSizeChanges = scene.registerForTraitChanges(
                [UITraitPreferredContentSizeCategory.self]
            ) { [weak window] (scene: UIWindowScene, _) in
                if let window { Self.limitText(in: window, to: scene) }
            }
        }

        private static func limitText(in window: UIWindow, to scene: UIWindowScene) {
            if scene.traitCollection.preferredContentSizeCategory > largestText {
                window.traitOverrides.preferredContentSizeCategory = largestText
            } else {
                window.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
            }
        }
    }
}

// MARK: - App icon

/// The icons to choose from: the one the app comes with, and one per theme,
/// which is light or dark with the Home Screen.
nonisolated enum AppIconChoice: Hashable, Identifiable, CaseIterable {
    case standard
    case theme(LBTheme)

    static let allCases: [AppIconChoice] = [.standard] + LBTheme.allCases.map(AppIconChoice.theme)

    /// The icon set's name in the asset catalog; nil for the app's own, as
    /// UIKit has it.
    var assetName: String? {
        switch self {
        case .standard: nil
        case .theme(let theme): "AppIcon-\(theme.rawValue)"
        }
    }

    var id: String { assetName ?? "AppIcon" }

    init(assetName: String?) {
        self = Self.allCases.first { $0.assetName == assetName } ?? .standard
    }

    var name: String {
        switch self {
        case .standard: String(localized: "Standard", comment: "Name of the app icon the app comes with, in the choice of app icons.")
        // The app's own theme has a light icon beside the standard one.
        case .theme(.loopback): String(localized: "Paper", comment: "Name of an app icon: orange on a paper white background.")
        case .theme(let theme): theme.name
        }
    }

    func colors(dark: Bool) -> LBIconColors {
        switch self {
        case .standard: LBTheme.loopback.darkIcon
        case .theme(let theme): dark ? theme.darkIcon : theme.lightIcon
        }
    }
}

nonisolated extension LBTheme {
    /// The app's own theme goes by the app's name, and Volt is a name.
    var name: String {
        switch self {
        case .loopback: "Loopback"
        case .wildRose: String(localized: "Wild Rose", comment: "Name of a colour theme: rose and raspberry.")
        case .sea: String(localized: "Sea", comment: "Name of a colour theme: aqua and navy blue.")
        case .dusk: String(localized: "Dusk", comment: "Name of a colour theme: violet, the colour of the sky after sunset.")
        case .volt: "Volt"
        case .ink: String(localized: "Ink", comment: "Name of a colour theme: black and white, with high contrast.")
        }
    }
}
