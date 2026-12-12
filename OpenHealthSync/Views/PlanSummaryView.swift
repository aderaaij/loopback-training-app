//
//  PlanSummaryView.swift
//  OpenHealthSync
//
//  A finished plan looked back on: what was run in its weeks, the first week
//  against the best and the last, VO2 max and resting heart rate over its
//  days, its goals with what became of them, and the coach's review of it.
//  The server works the figures out (see PlanSummaryModels.swift); nothing
//  here adds anything up.
//
//  Every finished running plan opens on this screen, wrapped up, archived or
//  cut short alike. So it says what happened and leaves the judging to the
//  coach's review: a week below the first one is grey, not red.
//

import SwiftUI
import UIKit
import os

struct PlanSummaryView: View {
    let plan: TrainingPlan
    var scheduleManager: WorkoutScheduleManager

    private enum LoadState {
        case loading, loaded, failed
        /// There is no summary to show: the server has none to give (older
        /// than 0.1.44), or the plan was closed before its first day. The
        /// plan as it was written stands in.
        case planOnly
    }

    @State private var summary: PlanSummary?
    @State private var loadState: LoadState = .loading
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    var body: some View {
        Group {
            if loadState == .planOnly {
                // The plan as it was shown before there were summaries.
                PlanDetailView(plan: plan, scheduleManager: scheduleManager)
            } else {
                screen
            }
        }
        // Runs again when the branch above changes: `load` stops at once
        // where the plan screen has taken over.
        .task { await load() }
    }

    private var screen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                header

                if let summary {
                    figures(summary)
                } else if loadState == .failed {
                    failedCard
                } else {
                    loadingTile
                }

                planLink
            }
            .padding(.horizontal, LB.Space.lg)
            .padding(.vertical, LB.Space.md)
        }
        .lbScreen()
        // The plan's name is the heading of the page itself, where a long one
        // can wrap; the bar says what kind of page this is.
        .navigationTitle(String(
            localized: "Summary",
            comment: "Title of the screen that looks back on a finished plan: its figures, goals and the coach's review."
        ))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
    }

    // MARK: - Loading

    /// Opens with what the screen showed last time, then asks the server.
    /// A finished plan's figures rarely change, but its review arrives
    /// later, and a run synced late moves a week.
    private func load() async {
        // The plan screen loads for itself, and asking again from under it
        // could only swap it out and back.
        guard loadState != .planOnly else { return }
        if summary == nil {
            loadState = .loading
            if let kept = await scheduleManager.cachedSummary(forPlan: plan.id), kept.hasDays {
                summary = kept
                loadState = .loaded
            }
        }
        do {
            if let fresh = try await scheduleManager.summary(forPlan: plan.id), fresh.hasDays {
                summary = fresh
                loadState = .loaded
            } else {
                summary = nil
                loadState = .planOnly
            }
        } catch {
            // Leaving the screen stops the request. That is not a failure
            // to show on the way back: the load starts over then.
            guard !Task.isCancelled else { return }
            AppLog.sync.error("Failed to load the summary of plan \(plan.id, privacy: .public): \(String(describing: error), privacy: .public)")
            if summary == nil {
                loadState = .failed
            }
        }
    }

    private func deleteReview() async throws {
        try await scheduleManager.deleteReview(forPlan: plan.id)
        // Gone from the server, so gone from the page, whether or not the
        // reload gets through. The coach's verdicts on the goals go with it.
        summary = summary?.withoutReview()
        await load()
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(plan.name)
                .font(.lbDisplay(.title, .bold))
                .tracking(-0.6)
                .foregroundStyle(LB.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let datesLine {
                Text(datesLine)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            if let daysNote {
                Text(daysNote)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, LB.Space.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The days counted and how many weeks they made: "7 Sep – 18 Oct 2026 ·
    /// 6 wk". The plan's own dates until the summary is in.
    private var datesLine: String? {
        guard let first = summary?.firstDay ?? plan.start else { return nil }
        var parts: [String] = []
        if let last = summary?.lastDay ?? plan.end, last > first {
            parts.append((first..<last).formatted(.interval.day().month(.abbreviated).year()))
        } else {
            parts.append(first.formatted(.dateTime.day().month(.abbreviated).year()))
        }
        if let weeks = summary?.weeks.count, weeks > 0 {
            parts.append(String(
                localized: "\(weeks) wk",
                comment: "Status chip on an archived plan: its length in weeks, abbreviated, as in 12 wk."
            ))
        }
        return parts.joined(separator: " · ")
    }

    /// Said only when the days counted are not the plan's own dates.
    private var daysNote: String? {
        guard let summary else { return nil }
        if summary.inProgress {
            return String(
                localized: "Counted up to today: the plan's end date is still ahead.",
                comment: "Under the dates of a plan's summary, when the server says the plan is still running: its figures run up to today."
            )
        }
        if summary.endedEarly(plannedEnd: plan.endDate), let end = plan.end {
            return String(
                localized: "Stopped early: it was planned to run until \(PlanFormat.medium.string(from: end)).",
                comment: "Under the dates of a plan's summary, when the plan was ended before the date it was written to end on. The placeholder is that date."
            )
        }
        return nil
    }

    // MARK: - Content

    @ViewBuilder
    private func figures(_ summary: PlanSummary) -> some View {
        if summary.isEmpty {
            emptyNote
        } else {
            totalsTiles(summary.totals)
        }

        if let sessions = summary.sessions, sessions.runsTotal > 0 {
            sessionTiles(sessions, extra: summary.totals.extraWorkouts)
        }

        // Under the totals and over the detail, like the analysis of a run:
        // what it came to, then what it meant, then where that shows.
        if let review = summary.shownReview {
            CoachTextSection(review, wording: .planReview, delete: deleteReview)
        } else {
            PlanReviewAsk(planName: plan.name)
        }

        if !summary.goals.isEmpty {
            LBDetailSection(title: "Goals") {
                VStack(alignment: .leading, spacing: LB.Space.md) {
                    ForEach(Array(summary.goals.enumerated()), id: \.element.id) { index, goal in
                        if index > 0 {
                            Rectangle().fill(LB.line).frame(height: 1)
                        }
                        PlanSummaryGoalRow(goal: goal)
                    }
                }
            }
        }

        if !summary.isEmpty {
            LBDetailSection(
                title: String(localized: "Week by week", comment: "Heading on a finished plan's screen, over a bar chart: the distance run in each week of the plan."),
                trailing: units.distanceUnit
            ) {
                PlanWeekBars(weeks: summary.weeks, best: summary.weeklyDistance?.best.week, units: units)
            }

            progressCard(summary)
        }

        if !summary.setbacks.isEmpty {
            setbacksCard(summary.setbacks)
        }

        if let completion = summary.shownCompletion {
            wrapUpCard(completion)
        }
    }

    private var emptyNote: some View {
        Text("No runs were recorded in the days of this plan.", comment: "On a finished plan's screen, in place of its figures, when the athlete did not run at all while the plan lasted.")
            .font(.lbBody(.body))
            .foregroundStyle(LB.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LB.Space.lg)
            .lbCard()
    }

    // MARK: - Tiles

    private func totalsTiles(_ totals: PlanSummary.Totals) -> some View {
        LBTileRow {
            LBTrendTile(value: wholeDistance(units.distanceValue(meters: totals.distance)), label: units.distanceUnit)
            LBTrendTile(
                value: "\(totals.workouts)",
                label: String(localized: "Runs", comment: "Label under a number, a noun: how many runs were done in a year or in a plan.")
            )
            LBTrendTile(
                value: DurationText.wholeHours(totals.duration),
                label: String(localized: "Time", comment: "A length of time, not a time of day: time spent running, or the time a distance takes.")
            )
        }
    }

    /// The plan's own sessions: how many were done of those planned, how
    /// many skipped, and the runs done besides.
    private func sessionTiles(_ sessions: PlanProgress, extra: Int) -> some View {
        LBTileRow {
            LBTrendTile(
                value: "\(sessions.runsCompleted)/\(sessions.runsTotal)",
                label: String(localized: "Sessions", comment: "Label under a number: the sessions done in a plan.")
            )
            if sessions.runsSkipped > 0 {
                LBTrendTile(
                    value: "\(sessions.runsSkipped)",
                    label: String(localized: "plan.skipped", defaultValue: "Skipped",
                                  comment: "Label under a number: how many of a plan's sessions were skipped.")
                )
            }
            if extra > 0 {
                LBTrendTile(
                    value: "\(extra)",
                    label: String(localized: "plan.extra", defaultValue: "Extra",
                                  comment: "Label under a number: runs done while a plan lasted that were not one of its sessions.")
                )
            }
        }
    }

    /// A total: no decimals once it is three figures, as on Trends.
    private func wholeDistance(_ value: Double) -> String {
        value >= 100 ? value.formatted(decimals: 0) : value.formatted(decimals: 1)
    }

    // MARK: - Progress

    @ViewBuilder
    private func progressCard(_ summary: PlanSummary) -> some View {
        let rows = PlanProgressRow.rows(for: summary, units: units)
        if !rows.isEmpty {
            LBDetailSection(
                title: String(localized: "planSummary.progress", defaultValue: "Progress",
                              comment: "Heading on a finished plan's screen, over a small table: each figure at the start of the plan, at its best and at the end.")
            ) {
                VStack(alignment: .leading, spacing: LB.Space.md) {
                    PlanProgressTable(rows: rows)
                    Text(progressNotes(summary).joined(separator: " "))
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// What the three columns hold, one sentence per kind of figure shown.
    private func progressNotes(_ summary: PlanSummary) -> [String] {
        var notes: [String] = []
        if summary.weeklyDistance != nil || summary.longestRun != nil {
            notes.append(String(
                localized: "Start is the first week with a run in it, End the last full week.",
                comment: "Footnote under the Progress table of a finished plan. Start and End are the names of its first and last column: use the same words as for those headings."
            ))
        }
        if summary.vo2Max != nil {
            notes.append(String(
                localized: "VO2 max is the first, the highest and the last reading in the plan.",
                comment: "Footnote under the Progress table of a finished plan, for its VO2 max row."
            ))
        }
        if summary.restingHeartRate != nil {
            notes.append(String(
                localized: "Resting heart rate is the average of the first seven days and of the last seven.",
                comment: "Footnote under the Progress table of a finished plan, for its resting heart rate row."
            ))
        }
        return notes
    }

    // MARK: - Setbacks

    private func setbacksCard(_ setbacks: [PlanSummary.SetbackInPlan]) -> some View {
        LBDetailSection(
            title: String(localized: "planSummary.setbacks", defaultValue: "Setbacks",
                          comment: "Heading on a finished plan's screen: the illnesses and injuries that fell inside the plan.")
        ) {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                ForEach(Array(setbacks.enumerated()), id: \.offset) { _, setback in
                    HStack(spacing: LB.Space.md) {
                        Image(systemName: setback.kind == SetbackKind.injury.rawValue ? "bandage" : "cross.case")
                            .font(.system(size: 17))
                            .foregroundStyle(LB.amber)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: LB.Space.xs) {
                            Text(SetbackKind(rawValue: setback.kind)?.label ?? setback.kind.capitalized)
                                .font(.lbBody(.body, .medium))
                                .foregroundStyle(LB.textPrimary)
                            if let dates = dates(of: setback) {
                                Text(dates)
                                    .font(.lbMono(.caption))
                                    .foregroundStyle(LB.textTertiary)
                            }
                        }
                        Spacer(minLength: LB.Space.sm)
                        Text("\(setback.days) d", comment: "A number of days, abbreviated, as in 5 d: how many days of a plan an illness or injury took.")
                            .font(.lbMono(.value, .semibold))
                            .foregroundStyle(LB.textBright)
                            .accessibilityLabel(Text(
                                "\(setback.days) days",
                                comment: "How long an illness or injury lasted, or has lasted so far, first and last day both counted."
                            ))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func dates(of setback: PlanSummary.SetbackInPlan) -> String? {
        guard let start = ScheduleDay.date(from: setback.startDate) else { return nil }
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        guard let endDate = setback.endDate, let end = ScheduleDay.date(from: endDate) else {
            return String(
                localized: "planSummary.setbackFrom",
                defaultValue: "From \(start.formatted(day))",
                comment: "The dates of an illness or injury inside a finished plan that had not ended yet. The placeholder is the day it began, such as '3 Oct'."
            )
        }
        return end > start
            ? (start..<end).formatted(.interval.day().month(.abbreviated))
            : start.formatted(day)
    }

    // MARK: - Wrap-up

    /// What the athlete said when closing the plan: their stars and words.
    private func wrapUpCard(_ completion: PlanSummary.Completion) -> some View {
        LBDetailSection(
            title: String(localized: "Your wrap-up", comment: "Heading on a finished plan's screen: the rating and the words the athlete gave when they closed the plan."),
            trailing: completion.day.map { $0.formatted(.dateTime.day().month(.abbreviated).year()) }
        ) {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                if let stars = completion.stars {
                    HStack(spacing: LB.Space.xs) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= stars ? "star.fill" : "star")
                                .font(.system(size: 15))
                                .foregroundStyle(star <= stars ? LB.accent : LB.textMuted)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Rated \(stars) out of 5", comment: "Read aloud for a row of stars: the rating the athlete gave a plan, from 1 to 5."))
                }
                if let words = completion.words {
                    Text(words)
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textBright)
                        .lineSpacing(LB.Space.xs)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - The plan itself

    private var planLink: some View {
        NavigationLink {
            PlanDetailView(plan: plan, scheduleManager: scheduleManager)
        } label: {
            HStack(spacing: LB.Space.md) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 17))
                    .foregroundStyle(LB.blue)
                    .frame(width: 22)
                Text("The plan and its sessions", comment: "Link at the foot of a finished plan's summary: opens the plan as it was written, with its goals, phases and sessions.")
                    .font(.lbBody(.body, .medium))
                    .foregroundStyle(LB.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LB.textTertiary)
            }
            .padding(LB.Space.lg)
            .lbCard()
        }
        .buttonStyle(.plain)
    }

    // MARK: - Loading and failure

    private var loadingTile: some View {
        HStack(spacing: LB.Space.sm) {
            ProgressView().tint(LB.accent)
            Text("Adding up the plan…", comment: "Shown with a spinner while a finished plan's summary loads.")
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
            Spacer()
        }
        .padding(LB.Space.lg)
        .lbCard()
    }

    private var failedCard: some View {
        VStack(spacing: LB.Space.md) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28))
                .foregroundStyle(LB.textTertiary)
            Text("Couldn't load the summary", comment: "Shown when a finished plan's summary could not be fetched from the server.")
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text("Check your connection to the training server and try again.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                loadState = .loading
                Task { await load() }
            } label: {
                Text("Retry")
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.accent)
                    .padding(.horizontal, LB.Space.xl)
                    .padding(.vertical, LB.Space.sm)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accentTint())
                    )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(LB.Space.xl)
        .lbCard()
    }
}

// MARK: - Asking for a review

/// In the review's place while there is none: says the coach can write one
/// and gives a sentence to send it. The app cannot ask the coach itself;
/// the athlete does, in whichever assistant they use.
private struct PlanReviewAsk: View {
    let planName: String

    @State private var copied = false

    private var sentence: String {
        String(
            localized: "Look back on my plan “\(planName)” with me and save your review of it.",
            comment: "A sentence the athlete copies and sends to their AI coach, to ask for a review of a finished training plan. The placeholder is the plan's name. Written as the athlete speaking to the coach."
        )
    }

    var body: some View {
        LBDetailSection(title: CoachTextWording.planReview.title) {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                Text("Your coach can look back on this plan with you and keep its review here. Ask in your own words, or start with this:", comment: "On a finished plan that has no review from the coach yet. A sentence to copy follows.")
                    .font(.lbBody(.body))
                    .foregroundStyle(LB.textBright)
                    .lineSpacing(LB.Space.xs)
                    .fixedSize(horizontal: false, vertical: true)

                Text(sentence)
                    .font(.lbBody(.body, .medium))
                    .foregroundStyle(LB.textPrimary)
                    .lineSpacing(LB.Space.xs)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(LB.Space.md)
                    .lbCard(fill: LB.surfaceSunken, radius: LB.Radius.inner)
                    .textSelection(.enabled)

                Button(action: copy) {
                    HStack(spacing: LB.Space.sm) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        if copied {
                            Text("Copied", comment: "On a button, for a moment after it copied a text to the clipboard.")
                        } else {
                            Text("Copy")
                        }
                    }
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.accent)
                    .padding(.horizontal, LB.Space.lg)
                    .padding(.vertical, LB.Space.sm)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accentTint())
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func copy() {
        UIPasteboard.general.string = sentence
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

// MARK: - A goal and what became of it

private struct PlanSummaryGoalRow: View {
    let goal: PlanSummary.Goal

    var body: some View {
        HStack(alignment: .top, spacing: LB.Space.md) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(color)
                .frame(width: 22)
                // The chip says the same in words.
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(PlanGoalText.title(type: goal.type, target: goal.target, unit: goal.unit, description: goal.description))
                    .font(.lbBody(.body, .medium))
                    .foregroundStyle(LB.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let result {
                    Text(result)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                if let note = goal.note {
                    Text(note)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: LB.Space.sm)

            if let chip {
                LBStatusChip(text: chip, color: color)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What the workouts say, for a goal they can answer.
    private var result: String? {
        guard let measured = goal.measured else { return nil }
        let figure = [measured.actual.formatted(upTo: 1), goal.unit].compactMap { $0 }.joined(separator: " ")
        if measured.met {
            return String(
                localized: "\(figure) in week \(measured.week)",
                comment: "Under a goal of a finished plan that was reached. First the figure reached, such as '26 km' or '4', then the number of the plan week it was first reached in."
            )
        }
        return String(
            localized: "Best: \(figure) in week \(measured.week)",
            comment: "Under a goal of a finished plan that was not reached. First the best figure, such as '22 km' or '3', then the number of the plan week it was in."
        )
    }

    private var icon: String {
        switch goal.state {
        case .met: "checkmark.circle.fill"
        case .partly: "circle.lefthalf.filled"
        case .missed: "circle"
        case .open: "target"
        }
    }

    /// Not reached is grey: this screen also shows plans that were cut
    /// short, and says so without a red mark.
    private var color: Color {
        switch goal.state {
        case .met: LB.green
        case .partly: LB.amber
        case .missed: LB.textSecondary
        case .open: LB.blue
        }
    }

    private var chip: String? {
        switch goal.state {
        case .met:
            String(localized: "goal.met", defaultValue: "Met", comment: "Status chip on a goal of a finished plan: it was reached.")
        case .partly:
            String(localized: "goal.partly", defaultValue: "Partly", comment: "Status chip on a goal of a finished plan: it was reached in part.")
        case .missed:
            String(localized: "goal.missed", defaultValue: "Not met", comment: "Status chip on a goal of a finished plan: it was not reached.")
        case .open:
            nil
        }
    }
}

// MARK: - Weekly bars

/// One bar per week of the plan, the best week in full colour. Past
/// fourteen weeks the figures over the bars no longer fit and go.
private struct PlanWeekBars: View {
    let weeks: [PlanSummary.Week]
    let best: Int?
    let units: DisplayUnits

    private static let barHeight: CGFloat = 96

    var body: some View {
        let values = weeks.map { units.distanceValue(meters: $0.distance) }
        let top = max(values.max() ?? 0, 1)
        let crowded = weeks.count > 14
        let labelEvery = weeks.count > 28 ? 4 : (crowded ? 2 : 1)

        HStack(alignment: .bottom, spacing: crowded ? LB.Space.xxs : LB.Space.xs) {
            ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                let value = values[index]
                VStack(spacing: LB.Space.xs) {
                    if !crowded {
                        Text(verbatim: value > 0 ? "\(Int(value.rounded()))" : " ")
                            .font(.lbMono(.caption))
                            .foregroundStyle(week.week == best ? LB.textPrimary : LB.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    UnevenRoundedRectangle(topLeadingRadius: LB.Radius.bar, topTrailingRadius: LB.Radius.bar)
                        .fill(fill(week, value: value))
                        .frame(height: value > 0 ? max(6, Self.barHeight * CGFloat(value) / CGFloat(top)) : 3)
                    Text(verbatim: (week.week - 1) % labelEvery == 0 ? "\(week.week)" : " ")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(
                    "Week \(week.week): \(units.distance(meters: week.distance))",
                    comment: "Read aloud for one bar of a chart on a finished plan's screen: the number of the plan week, then the distance run in it, such as '26.00 km'."
                ))
            }
        }
    }

    private func fill(_ week: PlanSummary.Week, value: Double) -> Color {
        guard value > 0 else { return LB.trackEmpty }
        return week.week == best ? LB.accent : LB.accent.opacity(0.45)
    }
}

// MARK: - Progress table

/// One figure at the start of the plan, at its best and at the end, in the
/// numbers the table shows.
struct PlanProgressRow: Identifiable {
    enum Direction: Equatable {
        case better, worse, same
    }

    let id: String
    let label: String
    let unit: String?
    let start: Double
    /// Nil where "best" has no meaning the reader would agree on.
    let best: Double?
    let end: Double
    let decimals: Int
    /// Resting heart rate: a drop is the gain.
    let lowerIsBetter: Bool
    /// False when the figure rests on too few readings to call a change a
    /// gain. The change is still shown, in grey.
    let firm: Bool

    /// The change from the start to `value`, between the two figures as
    /// they are written: 24.04 to 25.96 shows as 24.0 and 26.0, and the
    /// change beside them has to be 2.0 and not 1.9.
    func change(to value: Double) -> Double {
        let scale = pow(10, Double(decimals))
        return ((value * scale).rounded() - (start * scale).rounded()) / scale
    }

    /// A figure as it is written: rounded half up, the way `change` rounds
    /// it, so 52.5 is 53 here and in the change counted from it.
    private func written(_ value: Double) -> Double {
        let scale = pow(10, Double(decimals))
        return (value * scale).rounded() / scale
    }

    func direction(to value: Double) -> Direction {
        let change = change(to: value)
        guard firm, change != 0 else { return .same }
        return (change < 0) == lowerIsBetter ? .better : .worse
    }

    func text(_ value: Double, locale: Locale = .current) -> String {
        written(value).formatted(
            .number.precision(.fractionLength(decimals)).grouping(.never).locale(locale)
        )
    }

    /// "+2.0", "−5.0", and "0.0" for no change.
    func changeText(to value: Double, locale: Locale = .current) -> String {
        change(to: value).formatted(
            .number
                .precision(.fractionLength(decimals))
                .sign(strategy: .always(includingZero: false))
                .grouping(.never)
                .locale(locale)
        )
    }

    /// The rows a summary has figures for, distances in the athlete's unit.
    static func rows(for summary: PlanSummary, units: DisplayUnits) -> [PlanProgressRow] {
        var rows: [PlanProgressRow] = []
        if let change = summary.weeklyDistance {
            rows.append(PlanProgressRow(
                id: "weekly-distance",
                label: String(localized: "planSummary.weeklyDistance", defaultValue: "Weekly distance",
                              comment: "Row in the Progress table of a finished plan: the distance run in a week."),
                unit: units.distanceUnit,
                start: units.distanceValue(meters: change.first.value),
                best: units.distanceValue(meters: change.best.value),
                end: units.distanceValue(meters: change.last.value),
                decimals: 1, lowerIsBetter: false, firm: true
            ))
        }
        if let change = summary.longestRun {
            rows.append(PlanProgressRow(
                id: "longest-run",
                label: String(localized: "planSummary.longestRun", defaultValue: "Longest run",
                              comment: "Row in the Progress table of a finished plan: the longest single run of a week."),
                unit: units.distanceUnit,
                start: units.distanceValue(meters: change.first.value),
                best: units.distanceValue(meters: change.best.value),
                end: units.distanceValue(meters: change.last.value),
                decimals: 1, lowerIsBetter: false, firm: true
            ))
        }
        if let readings = summary.vo2Max {
            rows.append(PlanProgressRow(
                id: "vo2-max",
                label: String(localized: "VO2 max"),
                unit: nil,
                start: readings.first.value,
                best: readings.highest.value,
                end: readings.last.value,
                // One reading moves with heat and hills. Two are not a trend.
                decimals: 1, lowerIsBetter: false, firm: readings.readings >= 3
            ))
        }
        if let resting = summary.restingHeartRate {
            rows.append(PlanProgressRow(
                id: "resting-heart-rate",
                label: String(localized: "Resting heart rate", comment: "Row in the Progress table of a finished plan: the heart rate at rest, in beats per minute."),
                unit: UnitLabel.bpm,
                start: resting.first.value,
                best: nil,
                end: resting.last.value,
                decimals: 0, lowerIsBetter: true, firm: true
            ))
        }
        return rows
    }
}

private struct PlanProgressTable: View {
    let rows: [PlanProgressRow]

    private var startHead: String {
        String(localized: "planSummary.start", defaultValue: "Start", comment: "Column heading in the Progress table of a finished plan: a figure as it was when the plan began.")
    }

    private var bestHead: String {
        String(localized: "planSummary.best", defaultValue: "Best", comment: "Column heading in the Progress table of a finished plan: a figure at its best during the plan.")
    }

    private var endHead: String {
        String(localized: "planSummary.end", defaultValue: "End", comment: "Column heading in the Progress table of a finished plan: a figure as it was when the plan ended.")
    }

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: LB.Space.lg, verticalSpacing: LB.Space.md) {
            GridRow {
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                    .accessibilityHidden(true)
                head(startHead)
                head(bestHead)
                head(endHead)
            }

            ForEach(rows) { row in
                Rectangle()
                    .fill(LB.line)
                    .frame(height: 1)
                    .gridCellUnsizedAxes(.horizontal)

                GridRow(alignment: .top) {
                    VStack(alignment: .leading, spacing: LB.Space.xxs) {
                        Text(row.label)
                            .font(.lbBody(.secondary, .medium))
                            .foregroundStyle(LB.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let unit = row.unit {
                            Text(unit)
                                .font(.lbMono(.caption))
                                .foregroundStyle(LB.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .gridColumnAlignment(.leading)

                    cell(row, row.start, head: startHead, compared: false)
                    if let best = row.best {
                        cell(row, best, head: bestHead, compared: true)
                    } else {
                        Text(verbatim: "–")
                            .font(.lbMono(.value))
                            .foregroundStyle(LB.textFaint)
                            .accessibilityHidden(true)
                    }
                    cell(row, row.end, head: endHead, compared: true)
                }
            }
        }
    }

    private func head(_ title: String) -> some View {
        Text(title)
            .textCase(.uppercase)
            .font(.lbBody(.caption, .semibold))
            .tracking(0.4)
            .foregroundStyle(LB.textTertiary)
            .lineLimit(1)
            // Each figure is read out with its column's name.
            .accessibilityHidden(true)
    }

    /// A figure with, under it, how far it is from the start.
    private func cell(_ row: PlanProgressRow, _ value: Double, head: String, compared: Bool) -> some View {
        let change = compared ? row.changeText(to: value) : nil
        return VStack(alignment: .trailing, spacing: LB.Space.xxs) {
            Text(row.text(value))
                .font(.lbMono(.value, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text(verbatim: change ?? " ")
                .font(.lbMono(.caption))
                .foregroundStyle(row.direction(to: value) == .better ? LB.green : LB.textTertiary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [head, row.text(value), change].compactMap { $0 }.joined(separator: ", ")))
    }
}
