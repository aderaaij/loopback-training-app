//
//  WithoutServerDebug.swift
//  OpenHealthSync
//
//  The way in, the page with the briefing for the coach, the page that takes
//  the plan that comes back and the card that hands a run to the coach, in
//  Debug builds only until the mode is finished. So the text here is
//  `verbatim`: it stays English and out of the string catalog.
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
                    PlanBriefingView()
                } label: {
                    Text(verbatim: "Ask for a Plan")
                }
                NavigationLink {
                    PlanImportView()
                } label: {
                    Text(verbatim: "Paste a Plan")
                }
            } header: {
                Text(verbatim: "Without a Server")
            } footer: {
                Text(verbatim: "Debug builds only. Take the briefing to your assistant, then paste the plan it writes.")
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
    @AppStorage(BriefingWeeks.storageKey) private var weekStartsOnMonday = true

    private static let title = "Ask Your Coach"

    private var text: String {
        let miles = units == .imperial
        let calendar = BriefingWeeks.calendar(mondayFirst: weekStartsOnMonday)
        return RunBriefing(
            summary: summary, detailed: detailed, heartRate: heartRate, intervals: intervals,
            context: context, workouts: workoutManager.allWorkouts, miles: miles, calendar: calendar
        ).text(
            miles: miles, calendar: calendar,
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

                    BriefingText(text: text, linesShown: 6)

                    CoachHandOver(text: text, canShare: true)
                }
            }
        }
    }
}

/// The weeks in a text for the coach are the ones the athlete sees in the
/// app's calendar: the day chosen under Settings → Training, which is not
/// always the day the phone's region starts a week on.
private enum BriefingWeeks {
    static let storageKey = "weekStartsOnMonday"

    static func calendar(mondayFirst: Bool) -> Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = mondayFirst ? 2 : 1
        return calendar
    }
}

/// A text for the coach, folded until the athlete wants to read it: what
/// goes out is theirs to see first.
private struct BriefingText: View {
    let text: String
    /// The lines shown before it is opened.
    let linesShown: Int

    @State private var showsAll = false

    var body: some View {
        Text(verbatim: text)
            .font(.lbMono(.caption))
            .foregroundStyle(LB.textPrimary)
            .lineLimit(showsAll ? nil : linesShown)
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
    }
}

// MARK: - A briefing for the coach

/// Under Settings → Advanced while the phone is its own server: what the
/// athlete takes to their assistant to get a plan (`PlanBriefing`). The plan
/// that comes back goes in by Paste a Plan.
struct PlanBriefingView: View {
    @Environment(WorkoutManager.self) private var workoutManager: WorkoutManager?
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @AppStorage(BriefingWeeks.storageKey) private var weekStartsOnMonday = true

    /// One for as long as the page is open: what is read is what is copied.
    @State private var id = PlanBriefing.newID()
    @State private var kept: PhoneStore.Contents?
    @State private var failure: String?

    private static let title = "For Your Coach"

    private var text: String? {
        guard let kept else { return nil }
        let miles = units == .imperial
        return PlanBriefing(
            id: id, today: Date(), workouts: workoutManager?.allWorkouts ?? [], kept: kept,
            since: WorkoutHistoryWindow.current.startDate()
        ).text(
            miles: miles, calendar: BriefingWeeks.calendar(mondayFirst: weekStartsOnMonday),
            language: RunBriefing.language(of: Locale(identifier: Locale.preferredLanguages.first ?? "en"))
        )
    }

    var body: some View {
        LBScrollPage {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                if let text {
                    LBDetailSection(title: Self.title, trailing: "\(text.count) characters") {
                        VStack(alignment: .leading, spacing: LB.Space.md) {
                            words("What you told Loopback and your running from Apple Health, with the format of the plan to send back. Paste it into a chat with your assistant and answer its questions. Then copy the plan it writes, and bring it here with Paste a Plan.")

                            BriefingText(text: text, linesShown: 12)

                            CoachHandOver(text: text, canShare: true)

                            Text(verbatim: "Nothing leaves this iPhone until you copy or share it. What you paste goes to the company behind your assistant, under its terms.")
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if let failure {
                    words(failure)
                } else {
                    ProgressView()
                        .tint(LB.accent)
                        .frame(maxWidth: .infinity)
                        .padding(LB.Space.xl)
                }
            }
            .padding(LB.Space.lg)
        }
        .background(LB.bg)
        .navigationTitle(Text(verbatim: "Ask for a Plan"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func words(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.lbBody(.body))
            .foregroundStyle(LB.textBright)
            .lineSpacing(LB.Space.xs)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        // The Training tab reads them as it opens; this page can come first.
        if let workoutManager, workoutManager.allWorkouts.isEmpty { workoutManager.fetchAllRecentWorkouts() }
        do {
            kept = try await WithoutServer.store.read()
        } catch {
            failure = error.localizedDescription
        }
    }
}
#endif
