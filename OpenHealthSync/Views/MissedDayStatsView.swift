//
//  MissedDayStatsView.swift
//  OpenHealthSync
//
//  Statistics and history for missed workout days: which weekdays
//  get missed most, the reasons given at check-in, and the full
//  check-in history. Older misses that no longer belong to the
//  current plan live here instead of the Training list, with those
//  only the server still has. Embedded as the "Missed Days" segment
//  of the Trends tab, which owns the navigation chrome.
//

import SwiftUI
import SwiftData

struct MissedDayStatsView: View {
    var detector: MissedWorkoutDetector
    @Query(sort: \WorkoutFeedback.scheduledDate, order: .reverse)
    private var allFeedback: [WorkoutFeedback]
    @Environment(MissedDayStore.self) private var store

    @AppStorage("weekStartsOnMonday") private var weekStartsOnMonday: Bool = true
    @State private var checkInWorkout: MissedWorkoutInfo?
    @Environment(\.dynamicTypeSize) private var textSize
    /// The columns' widths, which grow with the text in them.
    @ScaledMetric(relativeTo: .footnote) private var reasonWidth: CGFloat = 110
    @ScaledMetric(relativeTo: .caption2) private var dayWidth: CGFloat = 78

    // MARK: - Derived data

    /// Check-ins on runs that actually lapsed. Runs moved or skipped ahead of
    /// time were plan changes, not missed days.
    private var feedbackEntries: [MissedDay] {
        MissedDay.history(phone: allFeedback, server: store.checkIns, waiting: detector.missedWorkouts)
    }

    /// Check-ins where the user actually picked a reason.
    private var checkedIn: [MissedDay] {
        feedbackEntries.filter { !$0.dismissed }
    }

    private var dismissedCount: Int {
        feedbackEntries.count - checkedIn.count
    }

    /// Every known missed date: recorded feedback plus pending
    /// (not-yet-checked-in) misses from the detector. The detector
    /// already excludes workouts that have feedback, and the history what the
    /// server has on a pending one, so no overlap.
    private var allMissedDates: [Date] {
        feedbackEntries.map(\.scheduledDate) + detector.missedWorkouts.map(\.scheduledDate)
    }

    private var totalMissed: Int { allMissedDates.count }

    /// Counts indexed by `Calendar` weekday (1 = Sunday … 7 = Saturday).
    private var countsByWeekday: [Int: Int] {
        let calendar = Calendar.current
        return allMissedDates.reduce(into: [:]) { counts, date in
            counts[calendar.component(.weekday, from: date), default: 0] += 1
        }
    }

    /// Weekday indices from the day the athlete's week starts on, as in the
    /// calendar.
    private var orderedWeekdays: [Int] {
        let first = weekStartsOnMonday ? 2 : 1
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    /// "Mon": the short name, as the calendar has it for a day standing alone.
    private var mostMissedWeekday: String? {
        // The first of the week when two are level, not a different one each
        // time the screen is drawn.
        let counts = countsByWeekday
        guard let weekday = orderedWeekdays.max(by: { counts[$0, default: 0] < counts[$1, default: 0] }),
              counts[weekday, default: 0] > 0 else { return nil }
        return Calendar.current.shortStandaloneWeekdaySymbols[weekday - 1]
    }

    private var reasonCounts: [(reason: MissedWorkoutReason, count: Int)] {
        var counts: [MissedWorkoutReason: Int] = [:]
        for entry in checkedIn {
            guard let reason = entry.reason else { continue }
            counts[reason, default: 0] += 1
        }
        var result: [(reason: MissedWorkoutReason, count: Int)] = []
        for reason in MissedWorkoutReason.allCases {
            if let count = counts[reason], count > 0 {
                result.append((reason: reason, count: count))
            }
        }
        return result.sorted { $0.count > $1.count }
    }

    private var actionCounts: [(action: MissedWorkoutAction, count: Int)] {
        var counts: [MissedWorkoutAction: Int] = [:]
        for entry in checkedIn {
            guard let action = entry.action else { continue }
            counts[action, default: 0] += 1
        }
        var result: [(action: MissedWorkoutAction, count: Int)] = []
        for action in MissedWorkoutAction.allCases {
            if let count = counts[action], count > 0 {
                result.append((action: action, count: count))
            }
        }
        return result
    }

    var body: some View {
        Group {
            if totalMissed == 0 {
                switch store.loadState {
                case .loading:
                    ProgressView()
                        .tint(LB.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed:
                    // Nothing on the phone isn't the same as nothing missed.
                    TrendsErrorCard { await store.load() }
                case .loaded:
                    ContentUnavailableView(
                        "No Missed Days",
                        systemImage: "checkmark.seal",
                        description: Text("When a scheduled workout goes by without being completed, it shows up here.")
                    )
                }
            } else {
                ScrollView {
                    VStack(spacing: LB.Space.md) {
                        summaryTiles
                        weekdayCard
                        if !reasonCounts.isEmpty || dismissedCount > 0 {
                            reasonsCard
                        }
                        if !detector.missedWorkouts.isEmpty {
                            needsCheckInCard
                        }
                        if !feedbackEntries.isEmpty {
                            historyCard
                        }
                    }
                    .padding(.horizontal, LB.Space.lg)
                    .padding(.vertical, LB.Space.md)
                }
                .refreshable { await store.load() }
            }
        }
        .task { await store.load() }
        .sheet(item: $checkInWorkout) { workout in
            MissedWorkoutFeedbackFlow(
                missedWorkouts: [workout],
                detector: detector
            )
        }
    }

    // MARK: - Summary tiles

    private var summaryTiles: some View {
        LBTileRow {
            LBTrendTile(
                value: "\(totalMissed)",
                label: String(localized: "Missed", comment: "Caption under a number: how many planned workouts were missed.")
            )
            LBTrendTile(
                value: mostMissedWeekday ?? "—",
                label: String(localized: "Worst day", comment: "Caption under a weekday: the day of the week on which workouts are missed most.")
            )
            LBTrendTile(
                value: reasonCounts.first.map { $0.reason.emoji } ?? "—",
                label: reasonCounts.first.map { shortReason($0.reason) }
                    ?? String(localized: "Top reason", comment: "Caption of an empty tile: the reason given most often for missing a run, when none was given yet.")
            )
        }
    }

    /// The reason in a word or two, to fit under a tile: the label itself
    /// where that is short enough.
    private func shortReason(_ reason: MissedWorkoutReason) -> String {
        switch reason {
        case .tired:
            return String(localized: "Tired", comment: "A reason a run was missed, kept short: the caption of a tile.")
        case .soreness:
            return String(localized: "Sore", comment: "A reason a run was missed, kept short: the caption of a tile.")
        case .busy, .weather, .sick, .injured, .motivation, .other:
            return reason.label
        }
    }

    // MARK: - Weekday chart

    private var weekdayCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            LBSectionHeader(title: "By day of week")
            weekdayBars
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    private var weekdayBars: some View {
        let maxCount = countsByWeekday.values.max() ?? 0
        let maxBarHeight: CGFloat = 88

        return HStack(alignment: .bottom, spacing: LB.Space.sm) {
            ForEach(orderedWeekdays, id: \.self) { weekday in
                let count = countsByWeekday[weekday] ?? 0
                VStack(spacing: LB.Space.xs) {
                    Text(verbatim: count > 0 ? "\(count)" : " ")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textSecondary)
                    UnevenRoundedRectangle(topLeadingRadius: LB.Radius.bar, topTrailingRadius: LB.Radius.bar)
                        .fill(count > 0 ? LB.amber : LB.trackEmpty)
                        .frame(height: count > 0
                               ? max(6, maxBarHeight * CGFloat(count) / CGFloat(max(maxCount, 1)))
                               : 3)
                    Text(barLabel(forWeekday: weekday))
                        .textCase(.uppercase)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(Calendar.current.standaloneWeekdaySymbols[weekday - 1]), \(count)"))
            }
        }
    }

    /// "Mo", "Tu": the shortest name that still tells the days apart, from
    /// the calendar. Cutting a longer name down to two letters gives two days
    /// the same letters in some languages.
    private func barLabel(forWeekday weekday: Int) -> String {
        // 1 January 2023 was a Sunday, which is weekday 1. Noon, so that no
        // time zone or clock change moves it to the day beside it.
        let gregorian = Calendar(identifier: .gregorian)
        guard let day = gregorian.date(from: DateComponents(year: 2023, month: 1, day: weekday, hour: 12)) else {
            return Calendar.current.shortStandaloneWeekdaySymbols[weekday - 1]
        }
        return day.formatted(.dateTime.weekday(.short))
    }

    // MARK: - Reasons

    private var reasonsCard: some View {
        let maxReasonCount = reasonCounts.map(\.count).max() ?? 1

        return VStack(alignment: .leading, spacing: LB.Space.md) {
            LBSectionHeader(title: "Reasons given")

            ForEach(reasonCounts, id: \.reason) { entry in
                let bar = reasonBar(CGFloat(entry.count) / CGFloat(maxReasonCount))
                VStack(spacing: LB.Space.xs) {
                    HStack(spacing: LB.Space.sm) {
                        Text(entry.reason.emoji)
                            .font(.system(size: 15))
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        Text(entry.reason.label)
                            .font(.lbBody(.secondary, .medium))
                            .foregroundStyle(LB.textPrimary)
                            .frame(width: textSize.isAccessibilitySize ? nil : reasonWidth, alignment: .leading)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        // In the largest type the bar goes under the words.
                        if textSize.isAccessibilitySize { Spacer(minLength: 0) } else { bar }
                        Text(verbatim: "\(entry.count)")
                            .font(.lbMono(.value))
                            .foregroundStyle(LB.textSecondary)
                            .frame(minWidth: 24, alignment: .trailing)
                    }
                    .frame(minHeight: 22)
                    if textSize.isAccessibilitySize { bar }
                }
                .accessibilityElement(children: .combine)
            }

            if dismissedCount > 0 {
                Text("\(dismissedCount) dismissed without a reason")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
            }

            if !actionCounts.isEmpty {
                Rectangle().fill(LB.line).frame(height: 1)
                FlowLayout(spacing: LB.Space.sm) {
                    ForEach(actionCounts, id: \.action) { entry in
                        LBStatusChip(
                            text: countLabel(entry.count, for: entry.action),
                            color: chipColor(for: entry.action)
                        )
                    }
                }
            }
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    private func reasonBar(_ fraction: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LB.trackEmpty)
                Capsule()
                    .fill(LB.amber)
                    .frame(width: max(5, geo.size.width * fraction))
            }
        }
        .frame(height: 5)
    }

    /// "3 Rescheduled": how many missed runs ended a given way. A sentence
    /// of its own per ending, since the word may change with the number.
    private func countLabel(_ count: Int, for action: MissedWorkoutAction) -> String {
        switch action {
        case .move:
            return String(
                localized: "\(count) Rescheduled",
                comment: "On a small chip: how many missed runs were moved to another day."
            )
        case .adjust:
            return String(
                localized: "\(count) Adjusting plan",
                comment: "On a small chip: how many missed runs the plan is to be changed around."
            )
        case .skip:
            return String(
                localized: "\(count) Skipped",
                comment: "On a small chip: how many missed runs were let go."
            )
        }
    }

    private func chipColor(for action: MissedWorkoutAction) -> Color {
        switch action {
        case .move: return LB.blue
        case .adjust: return LB.amber
        case .skip: return LB.textSecondary
        }
    }

    // MARK: - Needs check-in

    private var needsCheckInCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            LBSectionHeader(title: "Needs check-in")

            ForEach(detector.missedWorkouts) { workout in
                Button {
                    checkInWorkout = workout
                } label: {
                    HStack(spacing: LB.Space.sm) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(LB.amber)
                        VStack(alignment: .leading, spacing: LB.Space.xs) {
                            Text(workout.displayName)
                                .font(.lbBody(.secondary, .medium))
                                .foregroundStyle(LB.textPrimary)
                            Text(dayText(workout.scheduledDate))
                                .font(.lbMono(.caption))
                                .foregroundStyle(LB.textTertiary)
                        }
                        Spacer()
                        Text("Check in")
                            .font(.lbBody(.secondary, .semibold))
                            .foregroundStyle(LB.amber)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LB.textMuted)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    // MARK: - History

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            LBSectionHeader(title: "History")

            // The day, the run and its chip are a line each in larger type.
            let stacked = textSize >= .xxLarge
            let line = stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: LB.Space.xs))
                : AnyLayout(HStackLayout(spacing: LB.Space.sm))

            ForEach(feedbackEntries) { entry in
                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    line {
                        Text(dayText(entry.scheduledDate))
                            .font(.lbMono(.caption))
                            .foregroundStyle(LB.textTertiary)
                            // The column was sized for "Mon Dec 7"; a
                            // language that writes the day longer shrinks
                            // into it rather than wrapping.
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: stacked ? nil : dayWidth, alignment: .leading)
                        Text(entry.workoutName)
                            .font(.lbBody(.secondary, .medium))
                            .foregroundStyle(LB.textPrimary)
                            .lineLimit(stacked ? nil : 1)
                        if !stacked { Spacer() }
                        if entry.dismissed {
                            LBStatusChip(
                                text: String(localized: "Dismissed", comment: "On a small chip: a missed run that was waved away without giving a reason."),
                                color: LB.textMuted
                            )
                        } else if let action = entry.action {
                            LBStatusChip(text: action.label, color: chipColor(for: action))
                        }
                    }
                    if !entry.dismissed {
                        HStack(spacing: LB.Space.xs) {
                            Text(verbatim: entry.reasonText)
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textSecondary)
                            if let note = entry.note, !note.isEmpty {
                                Text(verbatim: "— \(note)")
                                    .font(.lbBody(.secondary))
                                    .foregroundStyle(LB.textTertiary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.leading, stacked ? 0 : dayWidth + LB.Space.sm)
                    }
                }
                if entry.id != feedbackEntries.last?.id {
                    Rectangle().fill(LB.lineSoft).frame(height: 1)
                }
            }
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    /// "Mon, Dec 7", in the order and with the punctuation of the region.
    private func dayText(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
