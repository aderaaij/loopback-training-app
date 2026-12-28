//
//  SettingsSheet.swift
//  OpenHealthSync
//
//  Settings hub, presented as a sheet from the Training tab's gear button.
//  Hub-and-spoke: each row pushes a focused subpage.
//

import SwiftUI

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hasServer) private var hasServer

    var session: SessionStore
    let healthMetricsSyncer: HealthMetricsSyncer
    let onReconnect: (_ baseURL: String, _ apiKey: String) async throws -> Void
    let onSignOut: () -> Void
    let onRemoveAllWorkouts: () async -> Void

    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue

    private var sharesNutrition: Bool {
        DataDomains(rawValue: domainsRaw).contains(.nutrition)
    }

    var body: some View {
        NavigationStack {
            Form {
                LBSection("Preferences") {
                    // The account and what is sent are a server's. Without
                    // one the mode has a page of its own in their place.
                    if hasServer {
                        NavigationLink {
                            AccountSettingsView(
                                session: session,
                                onReconnect: onReconnect,
                                onSignOut: onSignOut
                            )
                        } label: {
                            PreferenceRow(
                                systemImage: "person.crop.circle",
                                tint: LB.accent,
                                title: "Account",
                                subtitle: session.accountLabel
                            )
                        }

                        NavigationLink {
                            SyncSettingsView(session: session, healthMetricsSyncer: healthMetricsSyncer)
                        } label: {
                            PreferenceRow(
                                systemImage: "arrow.triangle.2.circlepath",
                                tint: LB.blue,
                                title: "Sync",
                                subtitle: String(localized: "Health metrics & fallback server")
                            )
                        }
                    } else {
                        WithoutServerSettingsRow(onSignOut: onSignOut)
                    }

                    NavigationLink {
                        TrainingSettingsView()
                    } label: {
                        PreferenceRow(
                            systemImage: "figure.run",
                            tint: LB.green,
                            title: "Training",
                            subtitle: String(localized: "Run time & week start")
                        )
                    }

                    // Shoes, fuelling and the illness log are kept by a server.
                    if hasServer {
                        NavigationLink {
                            ShoesView(serverVersion: session.serverVersion)
                        } label: {
                            PreferenceRow(
                                systemImage: "shoe.2.fill",
                                tint: LB.amber,
                                title: "Shoes",
                                subtitle: String(localized: "Mileage & default pair")
                            )
                        }
                    }

                    // Fuelling is read by the coach under Nutrition, so it
                    // is offered to those who share that.
                    if hasServer, sharesNutrition {
                        NavigationLink {
                            FuelProductsView(serverVersion: session.serverVersion)
                        } label: {
                            PreferenceRow(
                                systemImage: "waterbottle.fill",
                                tint: LB.green,
                                title: "Fuelling",
                                subtitle: String(localized: "Drinks & gels for your runs")
                            )
                        }
                    }

                    if hasServer {
                        NavigationLink {
                            SetbacksView(serverVersion: session.serverVersion)
                        } label: {
                            PreferenceRow(
                                systemImage: "cross.case.fill",
                                tint: LB.red,
                                title: "Illness & Injury",
                                subtitle: String(localized: "Log it and track your recovery")
                            )
                        }
                    }

                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        PreferenceRow(
                            systemImage: "paintpalette.fill",
                            tint: LB.accent,
                            title: "Appearance",
                            subtitle: String(localized: "Theme, light or dark & app icon")
                        )
                    }

                    NavigationLink {
                        AdvancedSettingsView(onRemoveAllWorkouts: onRemoveAllWorkouts)
                    } label: {
                        PreferenceRow(
                            systemImage: "slider.horizontal.3",
                            tint: LB.violet,
                            title: "Advanced",
                            subtitle: String(localized: "Danger zone & developer extras")
                        )
                    }
                }

                // Pages on the app's website, opened in the browser. The
                // privacy policy has to be within reach inside the app.
                LBSection("About") {
                    siteLink(
                        SiteLinks.privacy,
                        systemImage: "hand.raised.fill",
                        tint: LB.blue,
                        title: "Privacy Policy",
                        subtitle: String(localized: "What the app reads & where it goes", comment: "Under “Privacy Policy” in Settings: what that page is about.")
                    )
                    siteLink(
                        SiteLinks.support,
                        systemImage: "questionmark.circle.fill",
                        tint: LB.green,
                        title: "Support",
                        subtitle: String(localized: "Help & reporting a problem", comment: "Under “Support” in Settings: what that page is about.")
                    )
                }

                LBSection(bare: true) {
                    brandFooter
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            .lbList()
            .lbNavigationBarMargins()
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Label {
                            Text("Close", comment: "Button that closes a sheet.")
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                    .tint(LB.textPrimary)
                }
            }
        }
    }

    // MARK: - Links to the website

    /// A row that leaves the app for a page of its website, with an arrow
    /// where the rows above have their chevron.
    private func siteLink(
        _ url: URL, systemImage: String, tint: Color, title: LocalizedStringKey, subtitle: String
    ) -> some View {
        Link(destination: url) {
            HStack(spacing: LB.Space.md) {
                PreferenceRow(systemImage: systemImage, tint: tint, title: title, subtitle: subtitle)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.lbBody(.secondary, .semibold))
                    .foregroundStyle(LB.textMuted)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(.isLink)
    }

    // MARK: - Brand Footer

    private var brandFooter: some View {
        VStack(spacing: LB.Space.md) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .foregroundStyle(LB.accent)
                .frame(width: 96)
            Text(verbatim: "Loopback")
                .font(.lbDisplay(.headline, .semibold))
                .tracking(-0.4)
                .foregroundStyle(LB.textPrimary)
            Text(tagline)
                .font(.lbMono(.caption))
                .tracking(1)
                .foregroundStyle(LB.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.xxl)
    }

    /// "SELF-HOSTED TRAINING · v1.0". Only the words are for the translator:
    /// the capitals are made here and the version number is joined on.
    private var tagline: String {
        let words = String(
            localized: "Self-hosted training",
            comment: "Line under the app's name at the foot of Settings. Shown in capitals."
        )
        // Without a server nothing is hosted.
        return hasServer ? "\(words.localizedUppercase) · v1.0" : "v1.0"
    }
}
