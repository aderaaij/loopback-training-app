//
//  AdvancedSettingsView.swift
//  OpenHealthSync
//
//  Destructive maintenance actions plus debug-only tooling.
//

import SwiftUI
#if DEBUG
import PulseUI
#endif

struct AdvancedSettingsView: View {
    let onRemoveAllWorkouts: () async -> Void

    @State private var showRemoveAllConfirmation = false

    #if DEBUG
    @State private var seeder = DebugWorkoutSeeder()
    @State private var markSeededAsSynced = true
    @State private var showDeleteSeededConfirmation = false
    #endif

    var body: some View {
        Form {
            LBSection("Danger Zone") {
                Button("Remove All Scheduled Workouts", role: .destructive) {
                    showRemoveAllConfirmation = true
                }
                .confirmationDialog(
                    "Remove all scheduled workouts from Apple Watch?",
                    isPresented: $showRemoveAllConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Remove All", role: .destructive) {
                        Task { await onRemoveAllWorkouts() }
                    }
                } message: {
                    // The server's schedule is the source of truth: the next
                    // sync restores anything still due.
                    Text("Your plan's upcoming runs are scheduled again on the next sync. To drop runs for good, change the plan.")
                }
            }

            #if DEBUG
            networkLogSection
            whatsNewSection
            // Sample workouts are for a simulator's empty Health. On a phone
            // they would land among the athlete's own, where every app that
            // reads Health finds them, the app from the App Store included.
            #if targetEnvironment(simulator)
            developerSection
            #endif
            #endif
        }
        .lbList()
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
    }

    #if DEBUG
    // Everything from here down is in debug builds only, so its text is
    // `verbatim`: it stays English and out of the string catalog.

    // MARK: - Network Log (debug builds only)

    private var networkLogSection: some View {
        LBSection {
            NavigationLink {
                ConsoleView(mode: .network)
                    .closeButtonHidden()
            } label: {
                Text(verbatim: "Network Log")
            }
        } header: {
            Text(verbatim: "Network")
        } footer: {
            Text(verbatim: "Debug builds only. Every Training API request is recorded on-device by Pulse, with the Authorization header redacted.")
        }
    }

    // MARK: - What's New (debug builds only)

    private var whatsNewSection: some View {
        LBSection {
            Button {
                WhatsNew.tellAgain()
            } label: {
                Text(verbatim: "Show What's New at Next Launch")
            }
        } header: {
            Text(verbatim: "What's New")
        } footer: {
            Text(verbatim: "Debug builds only. The sheet an update brings comes up once more, the next time the app is started.")
        }
    }

    // MARK: - Developer (debug builds only)

    private var developerSection: some View {
        LBSection {
            Toggle(isOn: $markSeededAsSynced) {
                Text(verbatim: "Mark seeded runs as synced")
            }
            .tint(LB.green)

            Button {
                Task { await seeder.seed(markAsSynced: markSeededAsSynced) }
            } label: {
                if seeder.isWorking {
                    HStack(spacing: LB.Space.sm) {
                        ProgressView().controlSize(.small).tint(LB.accent)
                        Text(verbatim: "Working…")
                    }
                } else {
                    Text(verbatim: "Seed Sample Workouts")
                }
            }
            .disabled(seeder.isWorking)

            Button(role: .destructive) {
                showDeleteSeededConfirmation = true
            } label: {
                Text(verbatim: "Delete Seeded Data")
            }
            .disabled(seeder.isWorking)
            .confirmationDialog(
                Text(verbatim: "Delete every workout and sample this app wrote to HealthKit?"),
                isPresented: $showDeleteSeededConfirmation,
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    Task { await seeder.deleteSeeded() }
                } label: {
                    Text(verbatim: "Delete")
                }
            }

            if let message = seeder.statusMessage {
                Text(message)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        } header: {
            Text(verbatim: "Developer")
        } footer: {
            Text(verbatim: "Debug builds only. Seeds ~6 months of fake runs and strength sessions into HealthKit. Leave \"mark as synced\" on unless this device is signed into a test account — otherwise background sync uploads the fake workouts to your server.")
        }
    }
    #endif
}
