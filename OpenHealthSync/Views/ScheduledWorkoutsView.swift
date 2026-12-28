//
//  ScheduledWorkoutsView.swift
//  OpenHealthSync
//
//  Displays scheduled workout plans and provides a button
//  to fetch new workouts from the training API queue.
//

import SwiftUI
import SwiftData
import WorkoutKit

struct TrainingTabView: View {
    var scheduleManager: WorkoutScheduleManager
    var workoutManager: WorkoutManager
    var missedWorkoutDetector: MissedWorkoutDetector
    @Environment(\.modelContext) private var modelContext
    @Environment(SetbackStore.self) private var setbackStore
    @Environment(WalkingStore.self) private var walking
    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue
    @Environment(TimeAwayStore.self) private var timeAway
    @Environment(RunCheckInStore.self) private var runCheckIns
    @Environment(SessionStore.self) private var session: SessionStore?
    @Environment(\.hasServer) private var hasServer
    @AppStorage(ServerCompatibility.putAwayNoteKey) private var serverNotePutAway = ""
    @Query private var feedbackEntries: [WorkoutFeedback]
    @State private var viewMode: ViewMode = .timeline
    @State private var selectedDate: Date?
    @State private var feedbackWorkout: MissedWorkoutInfo?
    @State private var doingToday: MissedWorkoutInfo?
    /// The run a link opened: a tap on the widget, or on the link of one of
    /// the app's Calendar events.
    @State private var linkedRun: LinkedRun?
    /// The workout a notification opened: the reminder to ask the coach
    /// about a run.
    @State private var linkedWorkout: LinkedWorkout?
    /// How many past workouts the Training tab lists before linking to
    /// the full history screen.
    private let pastWorkoutsLimit = 10
    @AppStorage("onboardingSeededGoal") private var onboardingSeededGoal = false
    @AppStorage("onboardingNudgeDismissed") private var onboardingNudgeDismissed = false

    enum ViewMode: String, CaseIterable {
        case timeline, list
    }

    /// Show the "tell your coach" nudge once onboarding seeded a goal but no
    /// plan is lined up yet, until the athlete dismisses it.
    private var showOnboardingNudge: Bool {
        onboardingSeededGoal && !onboardingNudgeDismissed && scheduleManager.activePlan == nil
    }

    private var startOfToday: Date {
        Calendar.current.startOfDay(for: Date())
    }

    /// Whether the list's hero section leads with the run plan card (or its
    /// loading placeholder) — the strength card only needs a gap above it then.
    private var hasRunPlanCard: Bool {
        scheduleManager.activePlan != nil || scheduleManager.isLoadingPlan
    }

    private var upcomingWorkouts: [ScheduledWorkoutPlan] {
        scheduleManager.upcomingWorkouts
    }

    private var missedWorkoutsInList: [ScheduledWorkoutPlan] {
        scheduleManager.scheduledWorkouts
            .filter { workout in
                guard !workout.complete else { return false }
                let scheduledDate = Calendar.current.date(from: workout.date) ?? .distantFuture
                return scheduledDate < startOfToday
            }
            .sorted {
                let date0 = Calendar.current.date(from: $0.date) ?? .distantPast
                let date1 = Calendar.current.date(from: $1.date) ?? .distantPast
                return date0 > date1
            }
    }

    /// Misses that still belong to the active plan get an inline section;
    /// everything older lives in the Trends tab's Missed Days segment.
    /// One skipped on the server has nothing left to choose, and only stays
    /// when the athlete skipped it here. An optional one that was left out
    /// was not missed.
    private var missedCurrentPlanWorkouts: [ScheduledWorkoutPlan] {
        let currentPlanIds = Set(scheduleManager.planWorkouts.map(\.id))
        let skipped = scheduleManager.skippedSessions
        let optional = scheduleManager.optionalSessions
        return missedWorkoutsInList.filter {
            currentPlanIds.contains($0.plan.id)
                && !optional.contains($0.plan.id)
                && (!skipped.contains($0.plan.id) || existingFeedback(for: $0)?.answer == .settled)
        }
    }

    private var completedWorkouts: [ScheduledWorkoutPlan] {
        scheduleManager.scheduledWorkouts
            .filter { $0.complete }
            .sorted {
                let date0 = Calendar.current.date(from: $0.date) ?? .distantPast
                let date1 = Calendar.current.date(from: $1.date) ?? .distantPast
                return date0 > date1
            }
    }

    private var pastWorkouts: [WorkoutSummary] {
        workoutManager.allWorkouts.sorted { $0.startDate > $1.startDate }
    }

    /// Display-only strength sessions from the unified calendar: everything
    /// upcoming plus completed ones (which keep their ✓), so a finished
    /// session doesn't vanish from the list.
    private var strengthSessions: [CalendarEntry] {
        scheduleManager.calendarEntries
            .filter { $0.kind == .strength && ($0.completed || ($0.day ?? .distantPast) >= startOfToday) }
            .sorted { $0.date < $1.date }
    }

    var body: some View {
        // ZStack (not Group): modifiers on a Group attach to the active switch
        // branch, so toggling modes rebuilt the toolbar and its glass
        // containers flashed square. A ZStack keeps the toolbar's host stable.
        ZStack {
            switch viewMode {
            case .timeline:
                TrainingCalendarView(
                    scheduleManager: scheduleManager,
                    workoutManager: workoutManager,
                    missedWorkoutDetector: missedWorkoutDetector,
                    scheduledWorkouts: scheduleManager.scheduledWorkouts,
                    selectedDate: $selectedDate
                )
            case .list:
                List {
                    if scheduleManager.refreshFailed {
                        LBSection(bare: true, gap: LB.Space.md) {
                            RefreshFailedNote()
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    // The server is older than this build needs.
                    if let session, ServerNoteBanner.isShown(session, putAway: serverNotePutAway) {
                        LBSection(bare: true, gap: LB.Space.md) {
                            ServerNoteBanner(compatibility: session.serverCompatibility)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    if !missedWorkoutDetector.missedWorkouts.isEmpty {
                        LBSection(bare: true, gap: LB.Space.md) {
                            MissedWorkoutBanner(detector: missedWorkoutDetector)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                    }

                    // A run that didn't match its session, waiting for a why.
                    if !runCheckIns.pending.isEmpty {
                        LBSection(bare: true, gap: LB.Space.md) {
                            RunCheckInBanner()
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    // Open illness or injury: daily status and "I've recovered".
                    if SetbackBanner.isShown(setbackStore, walking, sharing: domainsRaw) {
                        LBSection(bare: true, gap: LB.Space.md) {
                            VStack(spacing: LB.Space.sm) { SetbackBanner() }
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    // Without a server: what the athlete needs from their coach,
                    // and the way to it.
                    if !hasServer {
                        LBSection(bare: true, gap: LB.Space.md) {
                            CoachCard()
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    // First-run nudge — onboarding seeded a goal but no plan yet.
                    // With a server the coach is told and builds the plan.
                    if showOnboardingNudge, hasServer {
                        LBSection(bare: true, gap: LB.Space.md) {
                            OnboardingNudgeCard {
                                withAnimation(LB.Motion.settle) { onboardingNudgeDismissed = true }
                            }
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }

                    // Plan wrap-up banner — the server marked a plan finishable.
                    if let finishable = scheduleManager.finishablePlan {
                        LBSection(bare: true, gap: LB.Space.md) {
                            PlanCompletionBanner(plan: finishable, scheduleManager: scheduleManager)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    // Both hero cards share one section, a sibling gap apart,
                    // as on the timeline.
                    if hasRunPlanCard || scheduleManager.activeStrengthPlan != nil {
                        LBSection(bare: true) {
                            if let plan = scheduleManager.activePlan {
                                PlanOverviewCard(
                                    plan: plan,
                                    planWorkouts: scheduleManager.planWorkouts,
                                    scheduledWorkouts: scheduleManager.scheduledWorkouts
                                )
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            } else if scheduleManager.isLoadingPlan {
                                PlanLoadingPlaceholder()
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }

                            if let strengthPlan = scheduleManager.activeStrengthPlan {
                                // Hidden-link overlay: a visible NavigationLink
                                // as row content would get the List's own
                                // chevron on top of the card's, diverging from
                                // the timeline.
                                ZStack {
                                    NavigationLink {
                                        PlanDetailView(plan: strengthPlan, scheduleManager: scheduleManager)
                                    } label: {
                                        EmptyView()
                                    }
                                    .opacity(0)
                                    StrengthCycleCardLabel(plan: strengthPlan)
                                }
                                .padding(.top, hasRunPlanCard ? LB.Space.md : 0)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        }
                    }

                    let runsOffWatch = scheduleManager.runsOffWatch
                    if !upcomingWorkouts.isEmpty || !runsOffWatch.isEmpty {
                        LBSection {
                            ForEach(upcomingWorkouts, id: \.self) { scheduled in
                                NavigationLink {
                                    ScheduledWorkoutDetailView(scheduled: scheduled)
                                } label: {
                                    ScheduledWorkoutRow(scheduled: scheduled)
                                }
                                .contextMenu {
                                    if info(for: scheduled).canDoToday {
                                        Button {
                                            doingToday = info(for: scheduled)
                                        } label: {
                                            Label("Do It Today", systemImage: "figure.run")
                                        }
                                    }
                                    Button {
                                        feedbackWorkout = info(for: scheduled)
                                    } label: {
                                        Label("Change Plans…", systemImage: "calendar.badge.clock")
                                    }
                                }
                            }
                            ForEach(runsOffWatch) { entry in
                                RunOffWatchRow(entry: entry, showsDate: true)
                            }
                        } header: {
                            LBSectionHeader(title: "Upcoming Workouts")
                        } footer: {
                            if !runsOffWatch.isEmpty {
                                RunOffWatchNote()
                            }
                        }
                    }

                    // A row and not an overlay, which lay over whatever else
                    // the list had to show.
                    if hasNoWorkouts {
                        LBSection(bare: true) {
                            ContentUnavailableView {
                                Label {
                                    Text("No Workouts")
                                        .font(.lbDisplay(.headline, .semibold))
                                        .foregroundStyle(LB.textPrimary)
                                } icon: {
                                    Image(systemName: "figure.run.circle")
                                        .foregroundStyle(LB.textMuted)
                                }
                            } description: {
                                Text("Pull down to fetch your plans, or complete a workout to see it here.")
                                    .font(.lbBody(.body))
                                    .foregroundStyle(LB.textSecondary)
                            }
                            .padding(.vertical, LB.Space.xl)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }

                    if TimeAwayCard.isShown(scheduleManager, timeAway) {
                        LBSection(bare: true) {
                            TimeAwayCard()
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }

                    // Only misses from the active plan stay inline; older ones
                    // are reachable through the Missed Days stats screen below.
                    if !missedCurrentPlanWorkouts.isEmpty {
                        LBSection {
                            ForEach(missedCurrentPlanWorkouts, id: \.self) { scheduled in
                                if let feedback = existingFeedback(for: scheduled) {
                                    CheckedInRow(feedback: feedback) {
                                        feedbackWorkout = info(for: scheduled)
                                    } content: {
                                        ScheduledWorkoutRow(scheduled: scheduled, isMissed: true)
                                    }
                                } else if let missedInfo = missedWorkoutDetector.missedInfo(for: scheduled.plan.id) {
                                    Button {
                                        feedbackWorkout = missedInfo
                                    } label: {
                                        ScheduledWorkoutRow(scheduled: scheduled, isMissed: true)
                                    }
                                } else {
                                    Button {
                                        feedbackWorkout = info(for: scheduled)
                                    } label: {
                                        ScheduledWorkoutRow(scheduled: scheduled, isMissed: true)
                                    }
                                }
                            }
                        } header: {
                            // Its own key: a heading for the missed runs as
                            // a group, where "Missed" elsewhere describes
                            // one session.
                            LBSectionHeader(title: String(
                                localized: "training.missed",
                                defaultValue: "Missed",
                                comment: "Section heading on the Training tab: the runs from the current plan that weren't done on their day, as a group."
                            ))
                        }
                    }

                    // Display-only Hevy sessions — never enqueued to the watch.
                    if !strengthSessions.isEmpty {
                        LBSection {
                            ForEach(strengthSessions) { entry in
                                StrengthSessionRow(entry: entry, showsDate: true)
                            }
                        } header: {
                            LBSectionHeader(title: "Strength Sessions")
                        }
                    }

                    if !completedWorkouts.isEmpty {
                        LBSection {
                            ForEach(completedWorkouts, id: \.self) { scheduled in
                                NavigationLink {
                                    ScheduledWorkoutDetailView(scheduled: scheduled)
                                } label: {
                                    ScheduledWorkoutRow(scheduled: scheduled)
                                }
                            }
                        } header: {
                            LBSectionHeader(title: "Completed Workouts")
                        }
                    }

                    if !pastWorkouts.isEmpty {
                        LBSection {
                            ForEach(pastWorkouts.prefix(pastWorkoutsLimit)) { summary in
                                NavigationLink {
                                    WorkoutDetailView(
                                        summary: summary,
                                        workoutManager: workoutManager
                                    )
                                } label: {
                                    WorkoutRow(
                                        summary: summary,
                                        status: workoutManager.extractionStatuses[summary.id]
                                    )
                                }
                            }
                            if pastWorkouts.count > pastWorkoutsLimit {
                                // The rest live on their own screen, by
                                // month and with filters: paging through
                                // years of history here never got anywhere.
                                NavigationLink {
                                    WorkoutHistoryView(workoutManager: workoutManager)
                                } label: {
                                    Text("All workouts (\(pastWorkouts.count))")
                                        .font(.lbBody(.secondary, .medium))
                                        .foregroundStyle(LB.accent)
                                }
                            }
                        } header: {
                            LBSectionHeader(title: "Past Workouts")
                        }
                    }
                }
                .lbList()
            }
        }
        .navigationTitle("Training")
        .refreshable {
            await scheduleManager.refreshFromServer(modelContext: modelContext)
            await setbackStore.load()
            await timeAway.load()
        }
        .toolbar {
            // Silent while healthy; a warning dot when the server is
            // unreachable or the session died. Details live in Settings.
            ToolbarItem(placement: .navigationBarLeading) {
                ServerStatusToolbarDot()
            }
            ToolbarItem(placement: .principal) {
                Picker("View Mode", selection: $viewMode) {
                    Image(systemName: "calendar")
                        .accessibilityLabel("Calendar")
                        .tag(ViewMode.timeline)
                    Image(systemName: "list.bullet")
                        .accessibilityLabel(Text("List", comment: "Read aloud for the button that shows the training as a list instead of a calendar."))
                        .tag(ViewMode.list)
                }
                .pickerStyle(.segmented)
                .frame(width: 120)
            }
        }
        .sheet(item: $feedbackWorkout) { workout in
            MissedWorkoutFeedbackFlow(
                missedWorkouts: [workout],
                detector: missedWorkoutDetector
            )
        }
        .doItToday($doingToday)
        .navigationDestination(item: $linkedRun) { run in
            ScheduledWorkoutDetailView(scheduled: run.scheduled)
        }
        .navigationDestination(item: $linkedWorkout) { linked in
            WorkoutDetailView(summary: linked.summary, workoutManager: workoutManager)
        }
        // Read from Health by id, so it needs no list loaded first, as on a
        // launch by the tap.
        .onChange(of: workoutManager.requestedWorkoutId, initial: true) { _, workoutId in
            guard let workoutId else { return }
            Task {
                let summary = await workoutManager.summary(ofWorkout: workoutId)
                // Cleared only now, once the tab bar has seen it too. A
                // newer tap that came in meanwhile wins.
                guard workoutManager.requestedWorkoutId == workoutId else { return }
                workoutManager.requestedWorkoutId = nil
                if let summary { linkedWorkout = LinkedWorkout(summary: summary) }
            }
        }
        // The link can arrive before the schedule has been read, when it is
        // what launched the app, so each of the three is a moment to look.
        .onChange(of: scheduleManager.requestedRunId, initial: true) { _, _ in openRequestedRun() }
        .onChange(of: scheduleManager.didLoadScheduledWorkouts) { _, _ in openRequestedRun() }
        .onChange(of: scheduleManager.scheduledWorkouts.map(\.plan.id)) { _, _ in openRequestedRun() }
        // Celebration sheet, covering both timeline and list modes. Presented
        // by a banner tap or the manager's post-sync auto-check; dismissing
        // without completing snoozes only the auto-present (the sheet handles
        // that in its onDisappear), the banner stays.
        .sheet(item: Binding(
            get: { scheduleManager.celebrationPlan },
            set: { scheduleManager.celebrationPlan = $0 }
        )) { plan in
            PlanCelebrationSheet(plan: plan, scheduleManager: scheduleManager)
        }
        .task {
            await scheduleManager.loadScheduledWorkouts()
            workoutManager.fetchAllRecentWorkouts()
            // A session counted by hand is only complete once its link is
            // known; checking before that reports it as missed.
            await scheduleManager.ensureSessionLinks()
            missedWorkoutDetector.refresh()
        }
    }

    /// Nothing planned and nothing recorded. A banner can still head the list.
    private var hasNoWorkouts: Bool {
        scheduleManager.scheduledWorkouts.isEmpty
            && workoutManager.allWorkouts.isEmpty
            && scheduleManager.runsOffWatch.isEmpty
            && strengthSessions.isEmpty
            && !hasRunPlanCard
            && scheduleManager.activeStrengthPlan == nil
            && !scheduleManager.isRefreshing
    }

    /// Opens the screen of the run a link asked for. A run the schedule
    /// doesn't hold (done and gone, or of another account) opens nothing:
    /// the app is then simply on Training.
    private func openRequestedRun() {
        guard let id = scheduleManager.requestedRunId else { return }
        if let scheduled = scheduleManager.scheduledWorkouts.first(where: { $0.plan.id == id }) {
            scheduleManager.requestedRunId = nil
            linkedRun = LinkedRun(scheduled: scheduled)
        } else if scheduleManager.didLoadScheduledWorkouts {
            scheduleManager.requestedRunId = nil
        }
    }

    private func existingFeedback(for scheduled: ScheduledWorkoutPlan) -> WorkoutFeedback? {
        guard let scheduledDate = Calendar.current.date(from: scheduled.date) else { return nil }
        return feedbackEntries.filter { !$0.dismissed }.latest(for: scheduled.plan.id, scheduledOn: scheduledDate)
    }

    private func info(for scheduled: ScheduledWorkoutPlan) -> MissedWorkoutInfo {
        MissedWorkoutInfo(
            id: scheduled.plan.id,
            displayName: scheduled.plan.displayTitle,
            scheduledDate: Calendar.current.date(from: scheduled.date) ?? Date()
        )
    }

}

// MARK: - A refresh that failed

/// At the top of Training after a pull to refresh that didn't get through,
/// until the server answers again.
struct RefreshFailedNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
            Image(systemName: "exclamationmark.icloud")
                .foregroundStyle(LB.amber)
                .accessibilityHidden(true)
            Text("Couldn't refresh from your server. What you see here may be out of date.",
                 comment: "At the top of the Training tab, after pulling down to refresh failed.")
                .foregroundStyle(LB.textSecondary)
        }
        .font(.lbBody(.secondary))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A run opened from a link

/// A planned run to push a screen for, told apart by its id.
private struct LinkedRun: Hashable {
    let scheduled: ScheduledWorkoutPlan

    static func == (lhs: LinkedRun, rhs: LinkedRun) -> Bool {
        lhs.scheduled.plan.id == rhs.scheduled.plan.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(scheduled.plan.id)
    }
}

/// A recorded workout to push a screen for, told apart by its id.
private struct LinkedWorkout: Hashable {
    let summary: WorkoutSummary

    static func == (lhs: LinkedWorkout, rhs: LinkedWorkout) -> Bool {
        lhs.summary.id == rhs.summary.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(summary.id)
    }
}

// MARK: - Row

struct ScheduledWorkoutRow: View {
    let scheduled: ScheduledWorkoutPlan
    var isMissed: Bool = false
    var isSkipped: Bool = false
    /// Under a heading that names the day, the row has the time and what the
    /// session consists of instead of the date.
    var isUnderItsDay: Bool = false
    /// Off for a session that has its run beside it.
    var showsPlan: Bool = true

    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    /// The run's plan, when it is not the one whose card heads the Training
    /// tab. The next block is queued before the current one ends, and its
    /// runs then sit under the old plan's card.
    private var otherPlanName: String? {
        scheduleManager.otherPlanName(forSession: scheduled.plan.id)
    }

    /// The coach planned it as one the athlete may leave out.
    private var isOptional: Bool {
        scheduleManager.isOptional(session: scheduled.plan.id)
    }

    var body: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: isMissed ? "exclamationmark.triangle.fill" : "applewatch")
                .font(.system(size: 20))
                .foregroundStyle(isMissed ? LB.amber : LB.blue)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                )
                .accessibilityLabel("Missed")
                .accessibilityHidden(!isMissed)

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(scheduled.plan.displayTitle)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                if let when {
                    Text(when)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if isUnderItsDay, showsPlan, let outline = wording.outline(
                    scheduled.plan.workout, alertEvery: DistanceAlert.currentInterval()?.meters
                ) {
                    Text(outline)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let otherPlanName {
                    Text(otherPlanName)
                        .font(.lbBody(.caption))
                        .foregroundStyle(LB.textTertiary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if scheduled.complete {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(LB.green)
                    .accessibilityLabel("Completed")
            } else if isSkipped {
                LBStatusChip(text: "Skipped", color: LB.textMuted)
            } else if isOptional {
                LBStatusChip(text: OptionalSession.label)
            }
        }
        .padding(.vertical, LB.Space.xxs)
    }

    private var wording: StepWording {
        let isOnFoot = switch scheduled.plan.workout {
        case .custom(let custom): StepWording.isOnFoot(custom.activity)
        default: true
        }
        return StepWording(units: units, isOnFoot: isOnFoot)
    }

    /// "26 Dec 2026 at 06:30", or under its day "06:30 · ≈ 57 min total".
    private var when: String? {
        guard isUnderItsDay else { return formattedDate }
        var parts: [String] = []
        if scheduled.date.hour != nil, let date = Calendar.current.date(from: scheduled.date) {
            parts.append(date.formatted(date: .omitted, time: .shortened))
        }
        if showsPlan, let time = wording.wholeLength(scheduled.plan.workout) {
            parts.append(String(
                localized: "\(time) total",
                comment: "The planned time of a whole workout, in its heading. The placeholder is a duration such as 45 min, with ≈ in front when it is an estimate and ≥ when it is a lower bound."
            ))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var formattedDate: String? {
        let dc = scheduled.date
        guard let year = dc.year, let month = dc.month, let day = dc.day else { return nil }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = dc.hour
        components.minute = dc.minute

        guard let date = Calendar.current.date(from: components) else { return nil }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = dc.hour != nil ? .short : .none
        return formatter.string(from: date)
    }
}

// MARK: - A run that isn't on the watch

/// A planned run the app may not put on the watch, as the server's agenda
/// has it. Nothing opens: the steps come from the watch's schedule.
struct RunOffWatchRow: View {
    let entry: CalendarEntry
    /// List contexts show the run's date; the day timeline doesn't need it.
    var showsDate: Bool = false

    var body: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: "applewatch.slash")
                .font(.system(size: 20))
                .foregroundStyle(LB.amber)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(entry.title)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                if showsDate, let day = entry.day {
                    Text(PlanFormat.medium.string(from: day))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                Text("Not on your watch", comment: "Under a planned run that the app isn't allowed to put on the Apple Watch.")
                    .font(.lbBody(.secondary, .medium))
                    .foregroundStyle(LB.amber)
            }
            Spacer(minLength: 0)
            if entry.isOptionalRun {
                LBStatusChip(text: OptionalSession.label)
            }
        }
        .padding(.vertical, LB.Space.xxs)
        .accessibilityElement(children: .combine)
    }
}

/// Why, and where to change it: iOS asks once, and has no link that opens
/// the place.
struct RunOffWatchNote: View {
    var body: some View {
        Text(
            "Loopback isn't allowed to plan workouts on your watch. To change that, open the Watch app on this iPhone, tap Workout and allow Loopback there.",
            comment: "With planned runs that can't go to the Apple Watch. The Watch app is Apple's, on the iPhone, and Workout is a page in it: use the names they have in your language."
        )
        .font(.lbBody(.secondary))
        .foregroundStyle(LB.textTertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Onboarding nudge

/// Shown on the training home after onboarding seeds a goal but before a plan
/// exists. Dismissible; never returns once dismissed.
private struct OnboardingNudgeCard: View {
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 18))
                .foregroundStyle(LB.accent)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.accentTint())
                )

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text("Ready when you are")
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                Text("Tell your coach you're ready and they'll build your plan.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LB.textTertiary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(LB.surfaceControl))
                    .lbTapTarget(30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(LB.Space.lg)
        .lbCard(border: LB.accent.opacity(0.3))
    }
}
