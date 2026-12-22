//
//  DataReceivedView.swift
//  OpenHealthSync
//
//  Settings → Sync → Data received: per kind of data the athlete shares, the
//  latest day the server has, on how many of the last 30 days there was any,
//  and since when (`DataCoverageModels.swift`).
//
//  It states days and calls nothing missing: no colour, no warning. What
//  never arrived is one line, because most of it was never tracked.
//

import SwiftUI

struct DataReceivedView: View {
    let load: () async throws -> DataCoverage?

    /// Nil when the page opens without an answer; it then asks for itself.
    @State private var coverage: DataCoverage?
    @State private var failed: Bool

    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue

    init(coverage: DataCoverage?, failed: Bool = false, load: @escaping () async throws -> DataCoverage?) {
        self.load = load
        _coverage = State(initialValue: coverage)
        _failed = State(initialValue: failed)
    }

    private var shared: DataDomains { DataDomains(rawValue: domainsRaw).union(.required) }

    var body: some View {
        Form {
            if let coverage {
                sections(coverage)
            } else if failed {
                LBSection {
                    Text("Couldn't load this. Check the connection to your server.")
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textSecondary)
                    Button("Try Again") {
                        Task { await reload() }
                    }
                }
            } else {
                LBSection {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .lbList()
        .navigationTitle("Data received")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
    }

    private func reload() async {
        do {
            if let fresh = try await load() { coverage = fresh }
            failed = false
        } catch {
            guard !Task.isCancelled else { return }
            // What is on screen stays; it was true a moment ago.
            failed = coverage == nil
        }
    }

    @ViewBuilder
    private func sections(_ coverage: DataCoverage) -> some View {
        let received = coverage.received(sharing: shared)
        let never = coverage.neverReceived(sharing: shared)

        if received.isEmpty {
            LBSection {
                Text("Nothing has arrived yet. Workouts and health data are sent when you open the app and in the background.")
                    .font(.lbBody(.body))
                    .foregroundStyle(LB.textSecondary)
            }
        } else {
            LBSection {
                ForEach(received) { row($0, in: coverage) }
            } header: {
                HStack {
                    Text("Data", comment: "Heading over a list of kinds of data: sleep, steps, weight and so on.")
                    Spacer()
                    Text("Latest day", comment: "Heading over a column of dates: the newest day there is data of.")
                }
            } footer: {
                Text("The days your server has data of, for what you share.")
            }

            if !never.isEmpty {
                LBSection {
                    Text(verbatim: never.map(\.title).joined(separator: " · "))
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textSecondary)
                } header: {
                    Text("Not received so far", comment: "Heading over a list of kinds of data of which the server has none.")
                } footer: {
                    Text("That is as it should be for anything you don't track.")
                }
            }
        }

        LBSection {
            Button("Open Apple Health") { openHealthApp() }
        } footer: {
            Text("iOS doesn't tell an app when it isn't allowed to read something. If something you do track has stopped, check Loopback under Apple Health → Sharing → Apps.",
                 comment: "“Sharing” and “Apps” are screens in Apple's Health app: use the names it shows in your language.")
        }
    }

    private func row(_ entry: DataCoverage.Received, in coverage: DataCoverage) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                Text(entry.kind.title)
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.textPrimary)
                Spacer(minLength: 0)
                Text(coverage.dayText(entry.lastDay))
                    .font(.lbMono(.value))
                    .foregroundStyle(LB.textPrimary)
            }
            HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                Text("\(entry.recentDays) of the last \(coverage.windowDays) days",
                     comment: "Under a kind of data: on how many of the last 30 days there was any. Both placeholders are numbers of days, the second always 30.")
                Spacer(minLength: 0)
                Text("Since \(coverage.dateText(entry.firstDay))")
            }
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textTertiary)
        }
        .accessibilityElement(children: .combine)
    }

    private func openHealthApp() {
        // iOS has no deep link into one app's health permissions, so this
        // lands on the Health app and the text below says where to go.
        guard let url = URL(string: "x-apple-health://") else { return }
        UIApplication.shared.open(url)
    }
}
