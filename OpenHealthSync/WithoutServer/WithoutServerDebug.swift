//
//  WithoutServerDebug.swift
//  OpenHealthSync
//
//  The way in, the page that takes a plan and the card that hands a run to
//  the coach, in Debug builds only until the mode is finished. So the text
//  here is `verbatim`: it stays English and out of the string catalog.
//

#if DEBUG
import SwiftUI

/// On the sign-in screen.
struct WithoutServerEntry: View {
    var session: SessionStore

    @State private var isWorking = false
    @State private var failure: String?

    var body: some View {
        LBSection {
            Button {
                Task { await begin() }
            } label: {
                Text(verbatim: isWorking ? "Starting…" : "Use Without a Server")
            }
            .disabled(isWorking)

            if let failure {
                Text(verbatim: failure)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        } header: {
            Text(verbatim: "Without a Server")
        } footer: {
            Text(verbatim: "Debug builds only. The plan is kept on this phone and nothing is sent anywhere. Paste a plan under Settings → Advanced.")
        }
    }

    private func begin() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.applyManualToken(serverURL: WithoutServer.address, token: WithoutServer.token)
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Under Settings → Advanced, while the phone is its own server.
struct PlanImportSection: View {
    @Environment(SessionStore.self) private var session: SessionStore?

    var body: some View {
        if let session, WithoutServer.isAddress(session.serverURL) {
            LBSection {
                NavigationLink {
                    PlanImportView()
                } label: {
                    Text(verbatim: "Paste a Plan")
                }
            } header: {
                Text(verbatim: "Without a Server")
            } footer: {
                Text(verbatim: "Debug builds only. Takes the plan your coach wrote from the clipboard.")
            }
        }
    }
}

struct PlanImportView: View {
    @Environment(WorkoutScheduleManager.self) private var scheduleManager: WorkoutScheduleManager?

    @State private var reading: PlanFile.Reading?
    @State private var characters = 0
    @State private var isImporting = false
    @State private var imported = false
    @State private var failure: String?
    @State private var copied = false

    var body: some View {
        Form {
            LBSection {
                PasteButton(payloadType: String.self) { texts in
                    read(texts.first ?? "")
                }
            } footer: {
                Text(verbatim: characters == 0
                    ? "Copy the plan your coach wrote, then paste it here. Nothing is kept until you import it."
                    : "\(characters) characters pasted.")
            }

            switch reading {
            case .plan(let file): accepted(file)
            case .refused(let problems): refused(problems)
            case nil: EmptyView()
            }
        }
        .lbList()
        .navigationTitle(Text(verbatim: "Paste a Plan"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func read(_ text: String) {
        characters = text.count
        imported = false
        copied = false
        failure = nil
        reading = PlanFile.read(text)
    }

    // MARK: - A plan the app can take

    @ViewBuilder
    private func accepted(_ file: PlanFile) -> some View {
        LBSection {
            row("Plan", file.plan.name)
            row("Runs from", file.plan.start)
            row("To", file.plan.end ?? "")
            row("Sessions", String(file.sessions.count))
        } header: {
            Text(verbatim: "Ready to Import")
        }

        LBSection {
            ForEach(file.sessions, id: \.id) { session in
                row(session.composition.displayName, session.date.formatted(date: .abbreviated, time: .shortened))
            }
        } header: {
            Text(verbatim: "Sessions")
        }

        if !file.remarks.isEmpty {
            LBSection {
                ForEach(file.remarks, id: \.self) { remark in
                    Text(verbatim: remark)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                }
            } header: {
                Text(verbatim: "Worth a Look")
            }
        }

        LBSection {
            Button {
                Task { await take(file) }
            } label: {
                Text(verbatim: isImporting ? "Importing…" : imported ? "Imported" : "Import This Plan")
            }
            .disabled(isImporting || imported)

            if let failure {
                Text(verbatim: failure)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        } footer: {
            Text(verbatim: imported
                ? "The sessions go on the watch now."
                : "Takes the place of the plan from before: its sessions still to come leave the watch.")
        }
    }

    private func take(_ file: PlanFile) async {
        isImporting = true
        defer { isImporting = false }
        do {
            try await WithoutServer.take(file)
            imported = true
            await scheduleManager?.refreshFromServer()
            await scheduleManager?.loadActivePlan()
            await scheduleManager?.loadAllPlans()
        } catch {
            failure = error.localizedDescription
        }
    }

    // MARK: - One it can't

    @ViewBuilder
    private func refused(_ problems: [PlanFile.Problem]) -> some View {
        LBSection {
            ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                Text(verbatim: problem.text)
            }
        } header: {
            Text(verbatim: "Not Imported")
        } footer: {
            Text(verbatim: "Nothing was kept.")
        }

        if problems.contains(where: \.isForCoach) {
            LBSection {
                Button {
                    UIPasteboard.general.string = PlanFile.reply(to: problems)
                    copied = true
                } label: {
                    Text(verbatim: copied ? "Copied" : "Copy for Your Coach")
                }
            } footer: {
                Text(verbatim: "Paste it into the same chat. Your coach sends the whole plan again.")
            }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(verbatim: name)
            Spacer()
            Text(verbatim: value)
                .foregroundStyle(LB.textSecondary)
        }
    }
}
// MARK: - A run for the coach

/// On a run's page while the phone is its own server, where the coach's
/// analysis is with one. No coach can look the run up here, so the athlete
/// takes it along as a text (`RunBriefing`), and the answer stays in that
/// chat.
struct RunBriefingCard: View {
    let summary: WorkoutSummary
    let detailed: DetailedWorkout?
    let heartRate: HeartRateProfile?
    let intervals: IntervalResults?
    let context: WorkoutContext?
    var workoutManager: WorkoutManager

    @Environment(SessionStore.self) private var session: SessionStore?
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var showsAll = false

    private static let title = "Ask Your Coach"
    /// The lines of the text shown before it is opened.
    private static let linesShown = 6

    private var text: String {
        let miles = units == .imperial
        return RunBriefing(
            summary: summary, detailed: detailed, heartRate: heartRate, intervals: intervals,
            context: context, workouts: workoutManager.allWorkouts, miles: miles
        ).text(
            miles: miles,
            // The athlete's own language, also when the app has no
            // translation for it.
            language: RunBriefing.language(of: Locale(identifier: Locale.preferredLanguages.first ?? "en"))
        )
    }

    var body: some View {
        if let session, WithoutServer.isAddress(session.serverURL), summary.activityType == "running" {
            let text = text
            LBDetailSection(title: Self.title) {
                VStack(alignment: .leading, spacing: LB.Space.md) {
                    Text(verbatim: "Without a server your coach can't look this run up, so the question takes it along: its figures, splits and planned session. Nothing leaves this iPhone until you copy or share it.")
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textBright)
                        .lineSpacing(LB.Space.xs)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(verbatim: text)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textPrimary)
                        .lineLimit(showsAll ? nil : Self.linesShown)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(LB.Space.md)
                        .lbCard(fill: LB.surfaceSunken, radius: LB.Radius.inner)
                        .textSelection(.enabled)

                    Button {
                        showsAll.toggle()
                    } label: {
                        Text(verbatim: showsAll ? "Show Less" : "Read It All")
                            .font(.lbBody(.secondary, .semibold))
                            .foregroundStyle(LB.accent)
                    }
                    .buttonStyle(.plain)

                    CoachHandOver(text: text, canShare: true)
                }
            }
        }
    }
}
#endif
