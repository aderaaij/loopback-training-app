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

                // What the version brought, then pages on the app's website,
                // opened in the browser, and the app's page on the App
                // Store. The privacy policy has to be within reach inside
                // the app.
                LBSection("About") {
                    if let news = WhatsNew.latest() {
                        WhatsNewRow(news: news)
                    }
                    SiteLinkRow(
                        url: SiteLinks.privacy,
                        systemImage: "hand.raised.fill",
                        tint: LB.blue,
                        title: "Privacy Policy",
                        subtitle: String(localized: "What the app reads & where it goes", comment: "Under “Privacy Policy” in Settings: what that page is about.")
                    )
                    SiteLinkRow(
                        url: SiteLinks.support,
                        systemImage: "questionmark.circle.fill",
                        tint: LB.green,
                        title: "Support",
                        subtitle: String(localized: "Help & reporting a problem", comment: "Under “Support” in Settings: what that page is about.")
                    )
                    SiteLinkRow.setupGuide
                    SiteLinkRow.rating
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

    /// "SELF-HOSTED TRAINING · v1.1". Only the words are for the translator:
    /// the capitals are made here and the version number is joined on.
    private var tagline: String {
        let words = String(
            localized: "Self-hosted training",
            comment: "Line under the app's name at the foot of Settings. Shown in capitals."
        )
        return Self.tagline(words: words.localizedUppercase, version: AppIdentity.version, hasServer: hasServer)
    }

    /// The version is the one the build carries. It stood written out here
    /// as "v1.0", and so versions 1.0.1 and 1.1 called themselves 1.0.
    nonisolated static func tagline(words: String, version: String, hasServer: Bool) -> String {
        // Without a server nothing is hosted.
        hasServer ? "\(words) · v\(version)" : "v\(version)"
    }
}
