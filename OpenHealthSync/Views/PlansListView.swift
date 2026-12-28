//
//  PlansListView.swift
//  OpenHealthSync
//
//  Browses every training plan grouped into Current, Upcoming, and Archived,
//  with a tappable detail view per plan. A finished running plan opens on
//  the summary of how it went (PlanSummaryView), which links on to the plan.
//

import SwiftUI
import WorkoutKit

struct PlansListView: View {
    var scheduleManager: WorkoutScheduleManager

    private func plans(_ lifecycle: PlanLifecycle) -> [TrainingPlan] {
        let matching = scheduleManager.allPlans.filter { $0.lifecycle == lifecycle }
        switch lifecycle {
        case .current, .upcoming:
            // Soonest first.
            return matching.sorted { startKey($0) < startKey($1) }
        case .completed, .archived:
            // Most recently ended first (fall back to start date when open-ended).
            return matching.sorted { endKey($0) > endKey($1) }
        }
    }

    /// Nothing to show, and not because there are no plans.
    private var couldNotLoad: Bool {
        scheduleManager.allPlans.isEmpty && scheduleManager.plansLoadFailed && !scheduleManager.isLoadingPlans
    }

    private func startKey(_ plan: TrainingPlan) -> Date {
        plan.start ?? Date.distantFuture
    }

    private func endKey(_ plan: TrainingPlan) -> Date {
        plan.end ?? plan.start ?? Date.distantPast
    }

    var body: some View {
        List {
            if couldNotLoad {
                LBSection {
                    Text("Couldn't load your plans. Check the connection to your server.")
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textSecondary)
                    Button("Try Again") {
                        Task { await scheduleManager.loadAllPlans() }
                    }
                }
            }
            section(for: .current)
            section(for: .upcoming)
            section(for: .completed)
            section(for: .archived)
        }
        .lbList()
        .navigationTitle("Plans")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    PaceCalculatorView()
                } label: {
                    Label("Pace calculator", systemImage: "stopwatch")
                }
            }
        }
        .task {
            // Every time the tab opens: the list on screen may be the one
            // kept from an earlier launch.
            await scheduleManager.loadAllPlans()
        }
        .refreshable {
            await scheduleManager.loadAllPlans()
        }
        .overlay {
            if scheduleManager.allPlans.isEmpty {
                if scheduleManager.isLoadingPlans {
                    ProgressView()
                } else if !couldNotLoad {
                    ContentUnavailableView(
                        "No Plans",
                        systemImage: "calendar.badge.clock",
                        description: Text("Training plans you create will appear here.")
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func section(for lifecycle: PlanLifecycle) -> some View {
        let group = plans(lifecycle)
        if !group.isEmpty {
            LBSection {
                ForEach(group) { plan in
                    NavigationLink {
                        if plan.hasSummary {
                            PlanSummaryView(plan: plan, scheduleManager: scheduleManager)
                        } else {
                            PlanDetailView(plan: plan, scheduleManager: scheduleManager)
                        }
                    } label: {
                        PlanRow(plan: plan)
                    }
                }
            } header: {
                LBSectionHeader(title: lifecycle.label)
            }
        }
    }
}

// MARK: - Row

struct PlanRow: View {
    let plan: TrainingPlan
    @Environment(\.dynamicTypeSize) private var textSize
    private var isLargeType: Bool { textSize >= .xxLarge }

    var body: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: PlanFormat.icon(for: plan.activityType))
                .font(.system(size: 18))
                .foregroundStyle(plan.isStrength ? LB.violet : LB.blue)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                )

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(plan.name)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                HStack(spacing: LB.Space.sm) {
                    if let dateRange = PlanFormat.dateRange(plan) {
                        Text(dateRange)
                    }
                    if plan.hasReview {
                        PlanReviewMark()
                    }
                }
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
                // Beside the name, larger type leaves the name no room.
                if isLargeType {
                    LBStatusChip(text: trailingDetail, color: chipColor)
                }
            }

            Spacer()

            if !isLargeType {
                LBStatusChip(text: trailingDetail, color: chipColor)
            }
        }
        .padding(.vertical, LB.Space.xxs)
    }

    private var trailingDetail: String {
        switch plan.lifecycle {
        case .current:
            if let week = plan.runningWeek() {
                return String(
                    localized: "Week \(week.number)/\(week.of)",
                    comment: "How far into a plan the athlete is: the current week, then how many weeks the plan has."
                )
            }
            return String(localized: "Current", comment: "Status chip on the training plan that is running now.")
        case .upcoming:
            if let start = plan.start {
                return String(
                    localized: "Starts \(PlanFormat.short.string(from: start))",
                    comment: "When a plan that hasn't begun will start. The placeholder is the date."
                )
            }
            return String(localized: "Upcoming", comment: "Status chip on a training plan or session that is still to come.")
        case .completed:
            if let progress = plan.progress, progress.runsTotal > 0 {
                return String(
                    localized: "\(progress.runsCompleted)/\(progress.runsTotal) done",
                    comment: "Status chip on a completed plan: runs done, then runs planned, as in 22/24 done."
                )
            }
            return String(
                localized: "plan.done",
                defaultValue: "Done",
                comment: "Status chip on a completed plan when there are no run counts to show."
            )
        case .archived:
            if let total = plan.totalWeeks {
                return String(
                    localized: "\(total) wk",
                    comment: "A plan's length in weeks, abbreviated, as in 12 wk. On the status chip of an archived plan, and on the card of a plan that is over or has not begun."
                )
            }
            return String(localized: "Archived", comment: "Status chip on a training plan that was retired.")
        }
    }

    private var chipColor: Color {
        switch plan.lifecycle {
        case .current: LB.accent
        case .upcoming: LB.blue
        case .completed: LB.green
        case .archived: LB.textMuted
        }
    }
}

// MARK: - Detail

struct PlanDetailView: View {
    let plan: TrainingPlan
    var scheduleManager: WorkoutScheduleManager

    @Environment(WorkoutManager.self) private var workoutManager

    @State private var workouts: [PlanWorkout] = []
    /// The recorded workouts that count for the plan's sessions, by their
    /// own id, as far as Health on this phone has them.
    @State private var recorded: [UUID: WorkoutSummary] = [:]
    @State private var isLoading = true
    @State private var planSchedule: PlanScheduleResponse?

    private var sortedWorkouts: [PlanWorkout] {
        workouts.sorted { ($0.scheduledDate ?? .distantFuture) < ($1.scheduledDate ?? .distantFuture) }
    }

    private func scheduledPlan(for workout: PlanWorkout) -> ScheduledWorkoutPlan? {
        scheduleManager.scheduledWorkouts.first { $0.plan.id == workout.id }
    }

    private func recordedWorkout(for workout: PlanWorkout) -> WorkoutSummary? {
        scheduleManager.linkedWorkoutId(forSession: workout.id).flatMap { recorded[$0] }
    }

    private var recordedIds: Set<UUID> {
        Set(workouts.compactMap { scheduleManager.linkedWorkoutId(forSession: $0.id) })
    }

    /// Footer for the cadence section: the cycle horizon, cueing when it's
    /// time to plan the next block.
    private var hasWeeklyCadence: Bool {
        !((planSchedule?.schedule ?? plan.metadata?.schedule)?.days.isEmpty ?? true)
    }

    private var horizonText: String? {
        guard let end = plan.end, let days = plan.daysRemaining else { return nil }
        let endString = PlanFormat.medium.string(from: end)
        if days < 0 {
            return String(
                localized: "Cycle ended \(endString) — time to plan the next one.",
                comment: "Under a strength cycle's schedule, once it is over. The placeholder is the date it ended."
            )
        } else if days == 0 {
            return String(localized: "Cycle ends today.")
        }
        return String(
            localized: "Cycle ends \(endString) · \(days) days left.",
            comment: "Under a strength cycle's schedule: the date it ends, then how many days are left."
        )
    }

    var body: some View {
        List {
            LBSection(bare: true) {
                PlanOverviewCard(
                    plan: plan,
                    planWorkouts: workouts,
                    scheduledWorkouts: scheduleManager.scheduledWorkouts
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if let goals = plan.metadata?.goals, !goals.isEmpty {
                LBSection {
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, goal in
                        GoalRow(goal: goal, dueWeek: plan.metadata?.dueWeek(of: goal), race: plan.race(for: goal))
                    }
                } header: {
                    LBSectionHeader(title: "Goals")
                }
            }

            // A plan of individually dated sessions has no weekly cadence
            // to list; its sessions follow below.
            if let schedule = planSchedule?.schedule ?? plan.metadata?.schedule, !schedule.days.isEmpty {
                LBSection {
                    ForEach(schedule.orderedDays, id: \.weekday) { day in
                        CadenceRow(weekday: day.weekday, routine: day.routine)
                    }
                } header: {
                    LBSectionHeader(title: "Weekly Cadence")
                } footer: {
                    if let horizonText {
                        Text(horizonText)
                    }
                }
            }

            if let sessions = planSchedule?.sessions, !sessions.isEmpty {
                LBSection {
                    ForEach(sessions) { session in
                        ScheduleSessionRow(session: session)
                    }
                } header: {
                    LBSectionHeader(title: "Sessions (\(sessions.count))")
                } footer: {
                    // Normally under the weekly cadence, which this plan lacks.
                    if !hasWeeklyCadence, let horizonText {
                        Text(horizonText)
                    }
                }
            }

            if isLoading {
                LBSection {
                    HStack(spacing: LB.Space.md) {
                        ProgressView().controlSize(.small)
                        Text("Loading workouts…")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textSecondary)
                    }
                }
            } else if !sortedWorkouts.isEmpty {
                LBSection {
                    ForEach(sortedWorkouts) { workout in
                        // One that was done opens on what was recorded, as in
                        // the calendar. Of the others only those still in the
                        // WorkoutKit scheduler have a structured detail to
                        // open; the rest render plain (no disclosure chevron).
                        if let summary = recordedWorkout(for: workout) {
                            NavigationLink {
                                WorkoutDetailView(summary: summary, workoutManager: workoutManager)
                            } label: {
                                PlanWorkoutRow(workout: workout)
                            }
                        } else if let scheduled = scheduledPlan(for: workout) {
                            NavigationLink {
                                ScheduledWorkoutDetailView(scheduled: scheduled)
                            } label: {
                                PlanWorkoutRow(workout: workout)
                            }
                        } else {
                            PlanWorkoutRow(workout: workout)
                        }
                    }
                } header: {
                    LBSectionHeader(title: "Workouts (\(sortedWorkouts.count))")
                }
            }

            if let background = plan.metadata?.background, !background.isEmpty {
                LBSection {
                    Text(background)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                } header: {
                    LBSectionHeader(title: String(
                        localized: "Background",
                        comment: "Section heading in a plan: the coach's notes on where the athlete is coming from."
                    ))
                }
            }
        }
        .lbList()
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // The WorkoutKit scheduler backs the per-workout links; make sure
            // it's loaded even when Plans is the first tab visited.
            if scheduleManager.scheduledWorkouts.isEmpty {
                await scheduleManager.loadScheduledWorkouts()
            }

            // Reuse already-loaded workouts when viewing the active plan.
            if plan.id == scheduleManager.activePlan?.id, !scheduleManager.planWorkouts.isEmpty {
                workouts = scheduleManager.planWorkouts
                isLoading = false
            } else {
                workouts = await scheduleManager.workouts(forPlan: plan.id)
                isLoading = false
            }

            // Expand the cadence to dated sessions (with conflict warnings)
            // for plans that carry one.
            if plan.isStrength || plan.metadata?.schedule != nil {
                planSchedule = await scheduleManager.schedule(forPlan: plan.id)
            }
        }
        .task(id: recordedIds) {
            await scheduleManager.ensureSessionLinks()
            let found = await workoutManager.summaries(ofWorkouts: recordedIds)
            guard !Task.isCancelled else { return }
            recorded = found
        }
    }
}

// MARK: - Detail Rows

private struct GoalRow: View {
    let goal: PlanGoal
    /// The week the goal is due by, counted from 1 (`TrainingPlanMetadata.dueWeek`).
    let dueWeek: Int?
    /// The race this goal is, for its day and its goal time.
    let race: PlanRace?
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let line = race.map { RaceGoalLine($0, title: text, calendar: calendar, locale: locale) }
        HStack(spacing: LB.Space.sm) {
            Image(systemName: "target")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.blue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(text)
                    .font(.lbBody(.secondary, .medium))
                    .foregroundStyle(LB.textPrimary)
                if let below = line?.text {
                    Text(verbatim: below)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: line?.spoken ?? text))
            Spacer()
        }
    }

    private var text: String {
        if let description = goal.description, !description.isEmpty {
            return description
        }
        var parts = [PlanGoalText.title(type: goal.type, target: goal.target, unit: goal.unit, description: nil)]
        if let dueWeek {
            parts.append(String(
                localized: "by week \(dueWeek)",
                comment: "Last part of a goal's line, after a dot: the plan week by which the goal is to be met."
            ))
        }
        return parts.joined(separator: " · ")
    }
}

private struct CadenceRow: View {
    let weekday: String
    let routine: RoutineRef

    var body: some View {
        HStack(spacing: LB.Space.sm) {
            Text(PlanSchedule.weekdaySymbol(for: weekday) ?? String(weekday.prefix(3)))
                .textCase(.uppercase)
                .font(.lbMono(.caption, .semibold))
                .foregroundStyle(LB.textTertiary)
                .frame(width: 40, alignment: .leading)
            Image(systemName: "dumbbell.fill")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.violet)
            Text(routine.title)
                .font(.lbBody(.secondary, .medium))
                .foregroundStyle(LB.textPrimary)
            Spacer()
        }
    }
}

private struct ScheduleSessionRow: View {
    let session: ScheduleSession

    private var isPast: Bool {
        guard let day = session.day else { return false }
        return day < Calendar.current.startOfDay(for: Date())
    }

    var body: some View {
        HStack(spacing: LB.Space.sm) {
            Image(systemName: "dumbbell.fill")
                .font(.lbBody(.secondary))
                .foregroundStyle(isPast ? LB.textFaint : LB.violet)
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(session.title)
                    .font(.lbBody(.secondary, .medium))
                    .foregroundStyle(isPast ? LB.textTertiary : LB.textPrimary)
                if let day = session.day {
                    Text(PlanFormat.medium.string(from: day))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                if session.conflict {
                    let overlaps = session.conflictsWith?.formatted(.list(type: .and))
                    Label(
                        overlaps.map {
                            String(
                                localized: "Overlaps \($0)",
                                comment: "Warning on a strength session. The placeholder names the run or runs planned for the same day."
                            )
                        } ?? String(localized: "Overlaps a scheduled run"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.lbBody(.caption))
                    .foregroundStyle(LB.amber)
                }
            }
            Spacer()
        }
        .padding(.vertical, LB.Space.xxs)
    }
}

private struct PlanWorkoutRow: View {
    let workout: PlanWorkout

    private var isCompleted: Bool { workout.status == "completed" }
    private var isSkipped: Bool { workout.status == "skipped" }

    var body: some View {
        HStack(spacing: LB.Space.sm) {
            Image(systemName: PlanWorkoutStatus.icon(for: workout.status))
                .foregroundStyle(isCompleted ? LB.green : LB.textFaint)
                .accessibilityLabel("Completed")
                // The other marks say nothing the row doesn't say in words.
                .accessibilityHidden(!isCompleted)
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(workout.title)
                    .font(.lbBody(.secondary, .medium))
                    .foregroundStyle(isCompleted ? LB.textPrimary : LB.textSecondary)
                if let date = workout.scheduledDate {
                    Text(PlanFormat.medium.string(from: date))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
            Spacer()
            // An empty circle alone read as "still to come".
            if isSkipped {
                LBStatusChip(text: "Skipped", color: LB.textMuted)
            } else if workout.isOptional, !isCompleted {
                LBStatusChip(text: OptionalSession.label)
            }
        }
        .padding(.vertical, LB.Space.xxs)
    }
}

/// The mark in front of a planned session in a list: done, skipped, or
/// neither yet.
enum PlanWorkoutStatus {
    static func icon(for status: String) -> String {
        switch status {
        case "completed": "checkmark.circle.fill"
        case "skipped": "slash.circle"
        default: "circle"
        }
    }
}

// MARK: - Review mark

/// On a plan in the list: the coach wrote a review of it. Takes its size
/// and colour from the line of text it sits in.
struct PlanReviewMark: View {
    var body: some View {
        Image(systemName: "text.bubble")
            .accessibilityLabel(Text("Has a review from your coach", comment: "Read aloud for a small mark on a training plan in a list."))
    }
}

// MARK: - Formatting Helpers

enum PlanFormat {
    /// Day and short month in the reader's own order: "Dec 8", "8 dec".
    static let short: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return f
    }()

    static let medium: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()

    static func dateRange(_ plan: TrainingPlan) -> String? {
        if let start = plan.start, let end = plan.end {
            return "\(short.string(from: start)) – \(short.string(from: end))"
        }
        if let start = plan.start {
            return String(
                localized: "From \(short.string(from: start))",
                comment: "The dates of a plan with no end date. The placeholder is the date it starts."
            )
        }
        return nil
    }

    static func icon(for activityType: String) -> String {
        switch activityType.lowercased() {
        case "running", "run": return "figure.run"
        case "cycling", "bike", "biking": return "figure.outdoor.cycle"
        case "swimming", "swim": return "figure.pool.swim"
        case "walking", "walk": return "figure.walk"
        case "hiking", "hike": return "figure.hiking"
        case "strength", "gym", "lifting": return "dumbbell.fill"
        default: return "figure.run.circle"
        }
    }
}
