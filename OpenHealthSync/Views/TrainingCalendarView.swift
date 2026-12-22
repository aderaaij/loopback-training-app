import SwiftUI
import SwiftData
import WorkoutKit
import HealthKit

struct TrainingCalendarView: View {
    var scheduleManager: WorkoutScheduleManager
    var workoutManager: WorkoutManager
    var missedWorkoutDetector: MissedWorkoutDetector
    let scheduledWorkouts: [ScheduledWorkoutPlan]
    @Binding var selectedDate: Date?

    @State private var resolvedSelectedDate: Date = Date()

    @AppStorage("weekStartsOnMonday") private var weekStartsOnMonday: Bool = true
    @Environment(SetbackStore.self) private var setbackStore
    @Environment(RunCheckInStore.self) private var runCheckIns

    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = weekStartsOnMonday ? 2 : 1
        return cal
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {

                // Missed workout banner
                if !missedWorkoutDetector.missedWorkouts.isEmpty {
                    MissedWorkoutBanner(detector: missedWorkoutDetector)
                        .lbScreenEdge()
                        .padding(.bottom, LB.Space.md)
                }

                // A run that didn't match its session, waiting for a why.
                if !runCheckIns.pending.isEmpty {
                    RunCheckInBanner()
                        .lbScreenEdge()
                        .padding(.bottom, LB.Space.md)
                }

                // Open illness or injury: daily status and "I've recovered".
                if !setbackStore.onTrainingTab.isEmpty {
                    VStack(spacing: LB.Space.sm) { SetbackBanner() }
                        .padding(.horizontal, LB.Space.lg)
                        .padding(.bottom, LB.Space.md)
                }

                // Plan wrap-up banner — the server marked a plan finishable.
                if let finishable = scheduleManager.finishablePlan {
                    PlanCompletionBanner(plan: finishable, scheduleManager: scheduleManager)
                        .padding(.horizontal, LB.Space.lg)
                        .padding(.bottom, LB.Space.md)
                }

                // Plan overview
                Group {
                    if let plan = scheduleManager.activePlan {
                        PlanOverviewCard(
                            plan: plan,
                            planWorkouts: scheduleManager.planWorkouts,
                            scheduledWorkouts: scheduledWorkouts
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    } else if scheduleManager.isLoadingPlan {
                        PlanLoadingPlaceholder()
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: scheduleManager.activePlan != nil)
                .lbScreenEdge()
                .padding(.bottom, LB.Space.md)

                // Active strength cycle (display-only Hevy cadence)
                if let strengthPlan = scheduleManager.activeStrengthPlan {
                    StrengthCycleCard(plan: strengthPlan, scheduleManager: scheduleManager)
                        .lbScreenEdge()
                        .padding(.bottom, LB.Space.md)
                }

                // Week strip. The cards above each end a sibling gap short of
                // it; this makes up the rest of a section gap.
                WeekStripView(
                    timelineItems: timelineItemsByDay,
                    selectedDate: $resolvedSelectedDate
                )
                .padding(.top, LB.Space.md)

                // Selected day's workouts
                DayDetailSection(
                    date: resolvedSelectedDate,
                    items: selectedDayItems,
                    workoutManager: workoutManager,
                    missedWorkoutDetector: missedWorkoutDetector
                )
                .padding(.top, LB.Space.md)
            }
            .padding(.bottom, LB.Space.lg)
            // The page is exactly as wide as the screen, whatever a child
            // asks for, and has nowhere to go sideways. Only the week strip
            // scrolls that way, inside its own frame.
            .containerRelativeFrame(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .contentMargins(.top, 0)
        .background(LB.bg)
        .onAppear {
            resolvedSelectedDate = selectedDate ?? Date()
            workoutManager.fetchAllRecentWorkouts()
        }
        .onChange(of: resolvedSelectedDate) { _, newValue in
            selectedDate = newValue
        }
    }

    // MARK: - Merged Data

    private var timelineItemsByDay: [DateComponents: [TrainingTimelineItem]] {
        var dict: [DateComponents: [TrainingTimelineItem]] = [:]

        // Collect completed plan IDs so we can deduplicate past workouts
        let completedPlanIds = Set(
            scheduledWorkouts
                .filter { $0.complete }
                .map { $0.plan.id }
        )

        for plan in scheduledWorkouts {
            let item = TrainingTimelineItem.scheduledPlan(plan)
            dict[item.dayComponents, default: []].append(item)
        }

        // Strength sessions from the unified schedule calendar (display-only).
        // Runs from the feed are skipped: they already appear via the
        // WorkoutKit schedule above.
        var completedStrengthDays: Set<DateComponents> = []
        for entry in scheduleManager.calendarEntries where entry.kind == .strength {
            let item = TrainingTimelineItem.strengthSession(entry)
            dict[item.dayComponents, default: []].append(item)
            if entry.completed {
                completedStrengthDays.insert(item.dayComponents)
            }
        }

        for summary in workoutManager.allWorkouts {
            // Skip past workouts that match a completed scheduled plan —
            // the plan row already shows the completion status
            if matchesCompletedPlan(summary, completedPlanIds: completedPlanIds) {
                continue
            }
            // Likewise skip strength workouts on days whose scheduled session
            // is completed — the session row carries the ✓ and links to it.
            if summary.activityType == "traditionalStrength",
               completedStrengthDays.contains(
                   calendar.dateComponents([.year, .month, .day], from: summary.startDate)
               ) {
                continue
            }
            let item = TrainingTimelineItem.pastWorkout(summary)
            dict[item.dayComponents, default: []].append(item)
        }

        for key in dict.keys {
            dict[key]?.sort { $0.date < $1.date }
        }

        return dict
    }

    /// Check if a past workout corresponds to a completed scheduled plan.
    private func matchesCompletedPlan(_ summary: WorkoutSummary, completedPlanIds: Set<UUID>) -> Bool {
        guard !completedPlanIds.isEmpty else { return false }

        // Match by time proximity: if a past workout starts within ±1 hour
        // of a completed plan's scheduled date, it's the same workout
        let oneHour: TimeInterval = 3600
        for plan in scheduledWorkouts where plan.complete {
            guard let scheduledDate = calendar.date(from: plan.date) else { continue }
            if let linked = scheduleManager.linkedWorkoutId(forSession: plan.plan.id) {
                // The server knows which workout counts for this session, so
                // no guessing. One done on another day keeps its own row
                // there; the session's row points at it.
                if linked == summary.id, calendar.isDate(summary.startDate, inSameDayAs: scheduledDate) {
                    return true
                }
                continue
            }
            let timeDiff = abs(summary.startDate.timeIntervalSince(scheduledDate))
            if timeDiff <= oneHour {
                return true
            }
        }
        return false
    }

    private var selectedDayItems: [TrainingTimelineItem] {
        let dc = calendar.dateComponents([.year, .month, .day], from: resolvedSelectedDate)
        return timelineItemsByDay[dc] ?? []
    }
}

// MARK: - Day Detail Section

private struct DayDetailSection: View {
    let date: Date
    let items: [TrainingTimelineItem]
    var workoutManager: WorkoutManager
    var missedWorkoutDetector: MissedWorkoutDetector

    @Environment(\.modelContext) private var modelContext
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var feedbackWorkout: MissedWorkoutInfo?
    @State private var doingToday: MissedWorkoutInfo?

    var body: some View {
        VStack(spacing: 0) {
            // A heading and one card per workout, straight on the background.
            // Wrapping them in a card of their own put a border inside a border.
            VStack(alignment: .leading, spacing: LB.Space.md) {
                Text(date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)

                if items.isEmpty {
                    VStack(spacing: LB.Space.sm) {
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(LB.textMuted)
                        Text("Rest & recover")
                            .font(.lbDisplay(.subheadline, .semibold))
                            .foregroundStyle(LB.textSecondary)
                        Text("No scheduled workout. An easy walk is optional — let HRV climb back.")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textMuted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 240)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, LB.Space.xl)
                } else {
                    ForEach(items) { item in
                        timelineItemRow(item)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lbScreenEdge()
        }
        .sheet(item: $feedbackWorkout) { workout in
            MissedWorkoutFeedbackFlow(
                missedWorkouts: [workout],
                detector: missedWorkoutDetector
            )
        }
        .doItToday($doingToday)
    }

    private var startOfToday: Date {
        Calendar.current.startOfDay(for: Date())
    }

    private func isPastDue(_ plan: ScheduledWorkoutPlan) -> Bool {
        guard !plan.complete else { return false }
        let scheduledDate = Calendar.current.date(from: plan.date) ?? .distantFuture
        return scheduledDate < startOfToday
    }

    private func existingFeedback(for plan: ScheduledWorkoutPlan) -> WorkoutFeedback? {
        let descriptor = FetchDescriptor<WorkoutFeedback>()
        guard let allFeedback = try? modelContext.fetch(descriptor),
              let scheduledDate = Calendar.current.date(from: plan.date) else { return nil }
        return allFeedback.first { $0.covers(workoutId: plan.plan.id, scheduledOn: scheduledDate) && !$0.dismissed }
    }

    private func info(for plan: ScheduledWorkoutPlan) -> MissedWorkoutInfo {
        MissedWorkoutInfo(
            id: plan.plan.id,
            displayName: workoutDisplayName(for: plan),
            scheduledDate: Calendar.current.date(from: plan.date) ?? Date()
        )
    }

    /// Find the HealthKit strength workout that completed a scheduled
    /// strength session (same local day, matching the server's auto-match).
    private func matchedStrengthWorkout(for entry: CalendarEntry) -> WorkoutSummary? {
        guard let day = entry.day else { return nil }
        return workoutManager.allWorkouts
            .filter {
                $0.activityType == "traditionalStrength"
                    && Calendar.current.isDate($0.startDate, inSameDayAs: day)
            }
            .min(by: { $0.startDate < $1.startDate })
    }

    /// Find the matching HKWorkout summary for a completed plan workout.
    private func matchedWorkout(for plan: ScheduledWorkoutPlan) -> WorkoutSummary? {
        guard plan.complete else { return nil }
        // The server's link is exact, and the only way to find a workout
        // done on another day.
        if let linked = scheduleManager.linkedWorkoutId(forSession: plan.plan.id) {
            return workoutManager.allWorkouts.first { $0.id == linked }
        }
        guard let scheduledDate = Calendar.current.date(from: plan.date) else { return nil }
        let oneHour: TimeInterval = 3600

        return workoutManager.allWorkouts
            .filter { abs($0.startDate.timeIntervalSince(scheduledDate)) <= oneHour }
            .min(by: { abs($0.startDate.timeIntervalSince(scheduledDate)) < abs($1.startDate.timeIntervalSince(scheduledDate)) })
    }

    @ViewBuilder
    private func timelineItemRow(_ item: TrainingTimelineItem) -> some View {
        switch item {
        case .scheduledPlan(let plan):
            if isPastDue(plan) {
                if let feedback = existingFeedback(for: plan) {
                    // Already checked in — show reason and action
                    HStack {
                        VStack(alignment: .leading, spacing: LB.Space.xs) {
                            ScheduledWorkoutRow(scheduled: plan, isMissed: true)
                            workoutStructureHint(plan)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: LB.Space.xxs) {
                            Text(verbatim: "\(feedback.reason.emoji) \(feedback.reason.label)")
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textSecondary)
                            Text(feedback.action.label)
                                .font(.lbBody(.secondary, .medium))
                                .foregroundStyle(LB.amber)
                        }
                    }
                    .padding(LB.Space.lg)
                    .cardStyle(tint: LB.amber)
                } else {
                    // No feedback yet — tap opens feedback sheet
                    let missedInfo = missedWorkoutDetector.missedInfo(for: plan.plan.id) ?? info(for: plan)
                    Button {
                        feedbackWorkout = missedInfo
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: LB.Space.xs) {
                                ScheduledWorkoutRow(scheduled: plan, isMissed: true)
                                workoutStructureHint(plan)
                            }
                            Spacer()
                            Text("Check in", comment: "On a missed run: opens the questions about why it was missed.")
                                .font(.lbBody(.secondary, .medium))
                                .foregroundStyle(LB.amber)
                        }
                        .padding(LB.Space.lg)
                        .cardStyle(tint: LB.amber)
                    }
                    .buttonStyle(.plain)
                }
            } else if plan.complete {
                // Completed scheduled workout — show actual metrics if available
                let matched = matchedWorkout(for: plan)
                NavigationLink {
                    if let summary = matched {
                        WorkoutDetailView(
                            summary: summary,
                            workoutManager: workoutManager
                        )
                    } else {
                        ScheduledWorkoutDetailView(scheduled: plan)
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: LB.Space.xs) {
                            ScheduledWorkoutRow(scheduled: plan)
                            if let summary = matched {
                                completedWorkoutMetrics(summary)
                                doneOnAnotherDayHint(summary, plan: plan)
                            } else {
                                workoutStructureHint(plan)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textTertiary)
                    }
                    .padding(LB.Space.lg)
                    .cardStyle(tint: LB.green)
                }
                .buttonStyle(.plain)
            } else {
                // Upcoming scheduled workout — navigate to detail
                NavigationLink {
                    ScheduledWorkoutDetailView(scheduled: plan)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: LB.Space.xs) {
                            ScheduledWorkoutRow(scheduled: plan)
                            workoutStructureHint(plan)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textTertiary)
                    }
                    .padding(LB.Space.lg)
                    .cardStyle()
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if info(for: plan).canDoToday {
                        Button {
                            doingToday = info(for: plan)
                        } label: {
                            Label("Do It Today", systemImage: "figure.run")
                        }
                    }
                    Button {
                        feedbackWorkout = info(for: plan)
                    } label: {
                        Label("Change Plans…", systemImage: "calendar.badge.clock")
                    }
                }
            }
        case .strengthSession(let entry):
            // Display-only Hevy session. When completed, link through to the
            // matching HealthKit strength workout (hidden from the raw list).
            if entry.completed, let matched = matchedStrengthWorkout(for: entry) {
                NavigationLink {
                    WorkoutDetailView(
                        summary: matched,
                        workoutManager: workoutManager
                    )
                } label: {
                    HStack {
                        StrengthSessionRow(entry: entry)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textTertiary)
                    }
                    .padding(LB.Space.lg)
                    .cardStyle(tint: LB.green)
                }
                .buttonStyle(.plain)
            } else {
                StrengthSessionRow(entry: entry)
                    .padding(LB.Space.lg)
                    .cardStyle(tint: entry.completed ? LB.green : nil)
            }
        case .pastWorkout(let summary):
            NavigationLink {
                WorkoutDetailView(
                    summary: summary,
                    workoutManager: workoutManager
                )
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: LB.Space.xs) {
                        WorkoutRow(
                            summary: summary,
                            status: workoutManager.extractionStatuses[summary.id]
                        )
                        pastWorkoutMetrics(summary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }
                .padding(LB.Space.lg)
                .cardStyle()
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Workout Display Name

    private func workoutDisplayName(for scheduled: ScheduledWorkoutPlan) -> String {
        switch scheduled.plan.workout {
        case .custom(let custom):
            return custom.displayName ?? String(localized: "Custom Workout")
        case .goal(let goal):
            return String(
                localized: "Goal: \(goal.activity.displayName)",
                comment: "Name of a workout with a single goal and no name of its own. The placeholder is the activity, such as Running."
            )
        case .pacer(let pacer):
            return String(
                localized: "Pacer: \(pacer.activity.displayName)",
                comment: "Name of a pacer workout (a distance in a set time) with no name of its own. The placeholder is the activity, such as Running."
            )
        case .swimBikeRun:
            return String(localized: "Swim-Bike-Run")
        @unknown default:
            return String(localized: "Workout")
        }
    }

    // MARK: - Scheduled Workout Hint

    @ViewBuilder
    private func workoutStructureHint(_ plan: ScheduledWorkoutPlan) -> some View {
        if case .custom(let custom) = plan.plan.workout {
            let parts = buildStructureParts(custom)
            if !parts.isEmpty {
                HStack(spacing: LB.Space.xs) {
                    Image(systemName: "list.bullet")
                        .font(.lbBody(.caption))
                        .foregroundStyle(LB.textTertiary)
                    Text(parts.joined(separator: " · "))
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }
                .padding(.leading, 40)
            }
        }
    }

    private func buildStructureParts(_ custom: CustomWorkout) -> [String] {
        var parts: [String] = []
        if custom.warmup != nil { parts.append(String(localized: "Warmup")) }
        for block in custom.blocks {
            let stepCount = block.steps.count
            if block.iterations > 1 {
                parts.append(String(
                    localized: "\(block.iterations)x \(stepCount) steps",
                    comment: "A repeated block in a workout's outline: how many times it repeats, then how many steps it has, as in 4x 2 steps."
                ))
            } else {
                parts.append(String(
                    localized: "\(stepCount) steps",
                    comment: "A block in a workout's outline: how many steps it has."
                ))
            }
        }
        if custom.cooldown != nil { parts.append(String(localized: "Cooldown")) }
        return parts
    }

    // MARK: - Completed Plan Metrics

    @ViewBuilder
    private func completedWorkoutMetrics(_ summary: WorkoutSummary) -> some View {
        HStack(spacing: LB.Space.md) {
            if let distance = summary.distance, distance > 0 {
                Label(formatDistance(distance), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }

            Label(formatDuration(summary.duration), systemImage: "timer")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)

            if let distance = summary.distance, distance > 0 {
                Label(formatPace(duration: summary.duration, distance: distance), systemImage: "speedometer")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        }
        .padding(.leading, 40)
    }

    /// "Done Wed 18 Nov" under a session whose workout was linked from
    /// another day.
    @ViewBuilder
    private func doneOnAnotherDayHint(_ summary: WorkoutSummary, plan: ScheduledWorkoutPlan) -> some View {
        if let scheduledDate = Calendar.current.date(from: plan.date),
           !Calendar.current.isDate(summary.startDate, inSameDayAs: scheduledDate) {
            Text(
                "Done \(summary.startDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))",
                comment: "Under a run that was done on another day than planned. The placeholder is that day, such as Wed 18 Nov."
            )
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textTertiary)
            .padding(.leading, 40)
        }
    }

    private func formatDistance(_ meters: Double) -> String {
        // Sub-kilometer distances read better in meters, but only to someone
        // who thinks in meters.
        if units == .metric && meters < 1000 {
            return "\(Int(meters)) m"
        }
        return units.distance(meters: meters)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        DurationText.compact(seconds)
    }

    // MARK: - Past Workout Metrics

    @ViewBuilder
    private func pastWorkoutMetrics(_ summary: WorkoutSummary) -> some View {
        if let distance = summary.distance, distance > 0 {
            HStack(spacing: LB.Space.xs) {
                Image(systemName: "speedometer")
                    .font(.lbBody(.caption))
                    .foregroundStyle(LB.textTertiary)
                Text("Pace: \(formatPace(duration: summary.duration, distance: distance))")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
            }
            .padding(.leading, 40)
        }
    }

    private func formatPace(duration: TimeInterval, distance: Double) -> String {
        units.pace(duration: duration, meters: distance)
    }
}
