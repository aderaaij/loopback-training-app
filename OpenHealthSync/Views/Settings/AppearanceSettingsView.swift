//
//  AppearanceSettingsView.swift
//  OpenHealthSync
//
//  Light or dark, the colour theme and the app icon. A theme is shown as the
//  two halves of a small screen, its light one and its dark one. The choice
//  shows at once, on this page too.
//

import os
import SwiftUI

struct AppearanceSettingsView: View {
    @State private var icon = AppIconChoice(assetName: UIApplication.shared.alternateIconName)
    @State private var isChangingIcon = false

    private var look: LBLook { LBThemeStore.shared.look }

    private var mode: Binding<LBMode> {
        Binding(get: { look.mode }, set: { AppLook.choose(LBLook(theme: look.theme, mode: $0)) })
    }

    var body: some View {
        Form {
            LBSection("Light and dark") {
                Picker("Light and dark", selection: mode) {
                    Text("System", comment: "Choice of light or dark: whatever the phone is set to.").tag(LBMode.system)
                    Text("Light", comment: "Choice of light or dark: always light.").tag(LBMode.light)
                    Text("Dark", comment: "Choice of light or dark: always dark.").tag(LBMode.dark)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            LBSection(bare: true) {
                LazyVGrid(columns: columns(2), spacing: LB.Space.md) {
                    ForEach(LBTheme.allCases) { theme in
                        ThemeCard(theme: theme, isSelected: look.theme == theme) {
                            AppLook.choose(LBLook(theme: theme, mode: look.mode))
                        }
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("Theme")
            } footer: {
                Text("Your widgets and the Apple Watch app take the theme too. On the watch it is always dark.")
            }

            LBSection(bare: true) {
                LazyVGrid(columns: columns(3), spacing: LB.Space.md) {
                    ForEach(AppIconChoice.allCases) { choice in
                        IconCard(choice: choice, isSelected: icon == choice) { change(to: choice) }
                    }
                }
                .disabled(isChangingIcon)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("App icon")
            } footer: {
                Text("Every icon but the standard one is light or dark with your Home Screen.")
            }
        }
        .lbList()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: LB.Space.md), count: count)
    }

    /// iOS shows a message of its own once the icon has changed.
    private func change(to choice: AppIconChoice) {
        guard choice != icon, !isChangingIcon else { return }
        isChangingIcon = true
        Task {
            defer { isChangingIcon = false }
            do {
                try await UIApplication.shared.setAlternateIconName(choice.assetName)
                icon = choice
            } catch {
                AppLog.ui.error("The app icon didn't change: \(String(describing: error), privacy: .public)")
            }
        }
    }
}

// MARK: - Cards

private struct ThemeCard: View {
    let theme: LBTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                HStack(spacing: 0) {
                    ThemeSample(palette: theme.light)
                    ThemeSample(palette: theme.dark)
                }
                .clipShape(RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .strokeBorder(LB.line, lineWidth: 1)
                )
                ChoiceName(name: theme.name, isSelected: isSelected)
            }
            .padding(LB.Space.md)
            .lbChoiceCard(isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: theme.name))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Half a small screen in one of a theme's palettes: a title, a card with
/// the week's bar in it, and a button.
private struct ThemeSample: View {
    let palette: LBPalette

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            bar(palette.textPrimary, width: 34)
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                bar(palette.accent, width: 18)
                bar(palette.textTertiary, width: 28)
                HStack(spacing: LB.Space.xxs) {
                    ForEach(Array([palette.green, palette.green, palette.accent, palette.blue, palette.trackEmpty].enumerated()), id: \.offset) { _, color in
                        bar(color, width: nil)
                    }
                }
            }
            .padding(LB.Space.xs)
            .background(
                RoundedRectangle(cornerRadius: LB.Radius.chip, style: .continuous).fill(LinearGradient(
                    colors: [Color(hex: palette.heroTop), Color(hex: palette.heroBottom)], startPoint: .top, endPoint: .bottom
                ))
            )
            RoundedRectangle(cornerRadius: LB.Radius.chip, style: .continuous)
                .fill(Color(hex: palette.accent))
                .frame(height: LB.Space.lg)
                .overlay(bar(palette.onAccent, width: 20))
        }
        .padding(LB.Space.sm)
        .frame(maxWidth: .infinity)
        .background(Color(hex: palette.bg))
    }

    private func bar(_ color: UInt, width: CGFloat?) -> some View {
        RoundedRectangle(cornerRadius: LB.Radius.bar, style: .continuous)
            .fill(Color(hex: color))
            .frame(width: width, height: LB.Space.xs)
    }
}

private struct IconCard: View {
    let choice: AppIconChoice
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: LB.Space.sm) {
                HStack(spacing: LB.Space.xs) {
                    if choice != .standard { IconSample(colors: choice.colors(dark: false)) }
                    IconSample(colors: choice.colors(dark: true))
                }
                ChoiceName(name: choice.name, isSelected: isSelected)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, LB.Space.md)
            .padding(.horizontal, LB.Space.xs)
            .lbChoiceCard(isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: choice.name))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The icon as AppStore/render-icons.py draws it, small.
private struct IconSample: View {
    let colors: LBIconColors

    var body: some View {
        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
            .fill(LinearGradient(
                colors: [Color(hex: colors.top), Color(hex: colors.bottom)], startPoint: .top, endPoint: .bottom
            ))
            .frame(width: 40, height: 40)
            .overlay(
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color(hex: colors.mark))
                    .frame(width: 26)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .strokeBorder(LB.line, lineWidth: 1)
            )
    }
}

private struct ChoiceName: View {
    let name: String
    let isSelected: Bool

    var body: some View {
        Text(verbatim: name)
            .font(.lbBody(.secondary, .semibold))
            .foregroundStyle(isSelected ? LB.accent : LB.textBright)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

private extension View {
    /// A card that is one of several to choose from, with the accent around
    /// the chosen one.
    func lbChoiceCard(isSelected: Bool) -> some View {
        lbCard(border: isSelected ? LB.accent : LB.line, borderWidth: isSelected ? 2 : 1)
            .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack { AppearanceSettingsView() }
}
