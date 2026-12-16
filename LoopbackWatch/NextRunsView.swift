//
//  NextRunsView.swift
//  LoopbackWatch
//
//  The watch app's one screen: the next planned run with its day, its length,
//  the pair of shoes planned for it and its steps, and the runs after it
//  below. The next run can be started from here: the session opens in the
//  Workout app, which records the run as it does one started there.
//

import os
import SwiftUI
import WorkoutKit

/// The snapshot as the screen holds it.
@Observable
final class NextRuns {
    static let shared = NextRuns()

    private(set) var snapshot = NextRunStore.read()

    func reload() {
        snapshot = NextRunStore.read()
    }
}

struct NextRunsView: View {
    let runs: NextRuns
    @State private var now = Date()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.calendar) private var calendar

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, LB.Space.xs)
            }
            .navigationTitle(Text(verbatim: "Loopback"))
            .navigationBarTitleDisplayMode(.inline)
        }
        // "Tomorrow" turns into "Today" while the app is away, and the phone
        // may have sent a new snapshot.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            now = Date()
            runs.reload()
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in () }) {
                now = Date()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch NextRunContent(runs.snapshot, at: now, calendar: calendar) {
        case .run(let run, let then):
            VStack(alignment: .leading, spacing: LB.Space.md) {
                NextRunHero(run: run, now: now)
                ForEach(then) { later in
                    Rectangle()
                        .fill(LB.lineStrong)
                        .frame(height: 1)
                    LaterRunRow(run: later, now: now)
                }
            }
        case .nothingPlanned:
            NextRunsNote(text: "No runs planned")
        case .unknown:
            NextRunsNote(text: "Open Loopback on your iPhone to see your next run.")
        }
    }
}

// MARK: - The next run

private struct NextRunHero: View {
    let run: NextRunSnapshot.Run
    let now: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(verbatim: NextRunWording.when(of: run, now: now, calendar: calendar, locale: locale))
                    .font(.lbMono(.value))
                    .textCase(.uppercase)
                    .foregroundStyle(LB.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(run.title)
                    .font(.lbDisplay(.headline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                if let length = run.length {
                    Text(length)
                        .font(.lbMono(.value))
                        .foregroundStyle(LB.textBright)
                }
                if let shoe = run.shoe {
                    HStack(spacing: LB.Space.xs) {
                        Image(systemName: "shoe.fill")
                        Text(shoe)
                    }
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .lineLimit(1)
                }
            }
            RunStart(run: run, isToday: run.isToday(at: now, calendar: calendar))
                // A run that didn't open says so under its own button, and
                // not under the next day's.
                .id(run.id)
            if let steps = run.steps, !steps.isEmpty {
                SessionSteps(blocks: steps)
            }
        }
    }
}

// MARK: - Starting it

/// Where the run is started: a button that opens the session in the Workout
/// app, with its steps and alerts, where the athlete starts it and the watch
/// records it. On the day of the run it is the screen's main button, Start.
/// On a day before it is a quieter one that says where it leads, for a run
/// done ahead of its day. A run the phone handed over without the session
/// itself has the line that says where runs start.
private struct RunStart: View {
    let run: NextRunSnapshot.Run
    let isToday: Bool
    @State private var isOpening = false
    @State private var didNotOpen = false

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "dev.ardenlab.loopback.watchkitapp", category: "start"
    )

    var body: some View {
        if let workout = run.workout {
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                if isToday {
                    Button {
                        Task { await open(workout) }
                    } label: {
                        Label {
                            Text(String(
                                localized: "watch.start",
                                defaultValue: "Start",
                                comment: "Button in the Apple Watch app under today's run: opens the run in the Workout app, ready to start."
                            ))
                        } icon: {
                            Image(systemName: "play.fill")
                        }
                        .font(.lbBody(.body, .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isOpening)
                } else {
                    Button {
                        Task { await open(workout) }
                    } label: {
                        Text(
                            "Open in Workout",
                            comment: "Button in the Apple Watch app under the next run, on a day before the run's own: opens the run in the Workout app. Workout is Apple's app that records workouts on the watch. Short: it is one line on a watch."
                        )
                        .font(.lbBody(.body, .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isOpening)
                }

                if didNotOpen {
                    Text(
                        "The run didn't open. Start it from the Workout app.",
                        comment: "On the Apple Watch app, under the button that opens a run in the Workout app, after the run failed to open. Workout is Apple's app that records workouts on the watch."
                    )
                    .font(.lbBody(.caption))
                    .foregroundStyle(LB.amber)
                } else if isToday {
                    Text(
                        "Opens in the Workout app",
                        comment: "On the Apple Watch app, small, under the Start button of today's run: where the run goes when the button is tapped. Workout is Apple's app that records workouts on the watch."
                    )
                    .font(.lbBody(.caption))
                    .foregroundStyle(LB.textTertiary)
                }
            }
        } else {
            Text(
                "Runs start in the Workout app.",
                comment: "On the Apple Watch app, under the next run when it can't be opened from Loopback: where a run is started instead. Workout is Apple's app that records workouts on the watch."
            )
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textTertiary)
        }
    }

    private func open(_ workout: Data) async {
        guard !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        do {
            // The session as the phone scheduled it, under the same id, so
            // the run counts for it.
            try await WorkoutPlan(from: workout).openInWorkoutApp()
            didNotOpen = false
            Self.log.info("Opened a run in the Workout app")
        } catch {
            didNotOpen = true
            Self.log.error("A run didn't open in the Workout app: \(String(describing: error), privacy: .public)")
        }
    }
}

// MARK: - Its steps

/// The session's parts in the order they are run. A set that is run more
/// than once has its count above it and a line beside it.
private struct SessionSteps: View {
    let blocks: [NextRunSnapshot.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                if block.times > 1 {
                    VStack(alignment: .leading, spacing: LB.Space.xs) {
                        Text(verbatim: "\(block.times)×")
                            .font(.lbMono(.caption))
                            .foregroundStyle(LB.textSecondary)
                        rows(of: block)
                            .padding(.leading, LB.Space.sm)
                            .overlay(alignment: .leading) {
                                Rectangle()
                                    .fill(LB.lineStrong)
                                    .frame(width: 1)
                            }
                    }
                } else {
                    rows(of: block)
                }
            }
        }
    }

    private func rows(of block: NextRunSnapshot.Block) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            ForEach(Array(block.steps.enumerated()), id: \.offset) { _, step in
                StepRow(step: step)
            }
        }
    }
}

private struct StepRow: View {
    let step: NextRunSnapshot.Step

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.xxs) {
            HStack(spacing: LB.Space.xs) {
                Circle()
                    .fill(color)
                    .frame(width: LB.Space.sm - LB.Space.xxs, height: LB.Space.sm - LB.Space.xxs)
                name
                    .font(.lbBody(.secondary, .semibold))
                    .foregroundStyle(LB.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: LB.Space.xs)
                Text(step.goal)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textBright)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if let target = step.target {
                Text(target)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// The words the phone's session screen has for the same four.
    private var name: Text {
        switch step.kind {
        case .warmup:
            Text("Warmup")
        case .work:
            Text(String(localized: "Work", comment: "A step in an interval workout: the hard part, as opposed to the recovery."))
        case .recovery:
            Text(String(localized: "step.recovery", defaultValue: "Recovery",
                        comment: "A step in an interval workout: the easy part between two hard ones."))
        case .cooldown:
            Text("Cooldown")
        }
    }

    /// The phone's colours for them too.
    private var color: Color {
        switch step.kind {
        case .work: LB.red
        case .recovery: LB.blue
        case .warmup, .cooldown: LB.textMuted
        }
    }
}

// MARK: - A run after it

private struct LaterRunRow: View {
    let run: NextRunSnapshot.Run
    let now: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.xxs) {
            Text(verbatim: summary)
                .font(.lbMono(.caption))
                .textCase(.uppercase)
                .foregroundStyle(LB.textSecondary)
                .lineLimit(1)
            Text(run.title)
                .font(.lbBody(.body, .medium))
                .foregroundStyle(LB.textBright)
                .lineLimit(2)
        }
    }

    private var summary: String {
        NextRunWording.summary(of: run, now: now, calendar: calendar, locale: locale)
    }
}

// MARK: - Nothing to show

private struct NextRunsNote: View {
    let text: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            Image(systemName: "figure.run")
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(LB.accent)
            Text(text)
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
        }
    }
}
