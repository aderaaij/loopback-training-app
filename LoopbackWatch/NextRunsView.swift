//
//  NextRunsView.swift
//  LoopbackWatch
//
//  The watch app's one screen: the next planned run with its day, its length
//  and the pair of shoes planned for it, and the runs after it below.
//

import SwiftUI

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

    /// "Sun · 18 km": the day, and how long the run is.
    private var summary: String {
        let day = NextRunWording.shortDay(of: run, now: now, calendar: calendar, locale: locale)
        return [day, run.length].compactMap { $0 }.joined(separator: " · ")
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
