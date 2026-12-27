//
//  ScheduledWorkoutDetailView.swift
//  OpenHealthSync
//
//  Displays detailed breakdown of a scheduled workout plan:
//  warmup, interval blocks (work/recovery steps with goals and alerts),
//  and cooldown.
//

import SwiftUI
import WorkoutKit
import HealthKit

struct ScheduledWorkoutDetailView: View {
    let scheduled: ScheduledWorkoutPlan

    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var changingPlans: MissedWorkoutInfo?
    @State private var doingToday: MissedWorkoutInfo?
    /// The session's fuelling plan; nil hides the card.
    @State private var sessionFuel: SessionFuel?
    @Environment(FuelStore.self) private var fuelStore
    /// The pair planned for the session; nil hides the card.
    @State private var plannedShoe: PlannedShoe?
    @Environment(ShoeStore.self) private var shoeStore
    /// The coach's note, for a session outside the main running plan.
    @State private var otherPlanNote: String?

    /// The session as the page was opened with. One that is or was a pacer
    /// follows the watch: the switch on this page changes what the page shows.
    private var workout: WorkoutPlan.Workout {
        guard let now = scheduleManager.scheduledWorkouts.first(where: { $0.plan.id == scheduled.plan.id })?.plan.workout,
              now.isPacer || scheduled.plan.workout.isPacer else { return scheduled.plan.workout }
        return now
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                titleHeader

                if let coachNote {
                    LBDetailSection(title: "From your coach") {
                        CoachNoteText(note: coachNote)
                    }
                }

                switch workout {
                case .custom(let custom):
                    customWorkoutSections(custom)
                case .goal(let goal):
                    goalWorkoutSection(goal)
                case .pacer(let pacer):
                    pacerWorkoutSection(pacer)
                case .swimBikeRun:
                    unavailableSection(text: "Swim-Bike-Run Workout")
                @unknown default:
                    unavailableSection(text: "Workout details unavailable")
                }

                if let plannedShoe {
                    SessionShoeSection(sessionId: scheduled.plan.id, initial: plannedShoe)
                }

                if let sessionFuel {
                    SessionFuelSection(sessionId: scheduled.plan.id, initial: sessionFuel)
                }

                if isUpcoming, let onWatch = scheduleManager.scheduledWorkouts.first(where: { $0.plan.id == scheduled.plan.id }),
                   let pacer = scheduleManager.racePacer(for: onWatch) {
                    RacePacerSection(session: onWatch, pacer: pacer)
                }

                // A pacer is for a race: there is no treadmill to choose.
                if isUpcoming, case .custom(let custom) = workout, custom.activity == .running {
                    TreadmillSection(sessionId: scheduled.plan.id, workout: custom)
                }

                if let scheduledDate, isUpcoming {
                    changePlansSection(scheduledDate: scheduledDate)
                }
            }
            .padding(LB.Space.lg)
        }
        .task {
            // For athletes who share Nutrition; nil too when the server
            // doesn't know this session or predates fuelling.
            if DataConsent.current.contains(.nutrition) {
                sessionFuel = await fuelStore.sessionFuel(sessionId: scheduled.plan.id)
            }
            // A pair is planned ahead of the run: once the session is done or
            // its day has passed, the run's own screen has the pair.
            if isUpcoming, isOnFoot {
                plannedShoe = await shoeStore.plannedShoe(sessionId: scheduled.plan.id)
            }
        }
        // Again once the plans are in: a link can open this screen first.
        .task(id: otherPlanId) {
            guard let otherPlanId else { return }
            otherPlanNote = CoachNote.note(
                forSession: scheduled.plan.id,
                in: await scheduleManager.workouts(forPlan: otherPlanId)
            )
        }
        .background(LB.bg)
        .navigationTitle(scheduled.plan.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $changingPlans, onDismiss: leaveIfChanged) { workout in
            MissedWorkoutFeedbackFlow(missedWorkouts: [workout])
        }
        .doItToday($doingToday, onMoved: leaveIfChanged)
    }

    // MARK: - Coach's Note

    private var coachNote: String? {
        CoachNote.note(forSession: scheduled.plan.id, in: scheduleManager.planWorkouts) ?? otherPlanNote
    }

    private var otherPlanId: UUID? {
        guard !scheduleManager.isLoadingPlan else { return nil }
        return CoachNote.otherPlan(
            forSession: scheduled.plan.id,
            entries: scheduleManager.calendarEntries,
            mainPlan: scheduleManager.activePlan?.id
        )
    }

    // MARK: - Change Plans

    private var scheduledDate: Date? {
        Calendar.current.date(from: scheduled.date)
    }

    /// Not done and not past its day. A missed run is checked in from the
    /// Training tab instead.
    private var isUpcoming: Bool {
        guard !scheduled.complete, let scheduledDate else { return false }
        return scheduledDate >= Calendar.current.startOfDay(for: Date())
    }

    private func changePlansSection(scheduledDate: Date) -> some View {
        let info = MissedWorkoutInfo(
            id: scheduled.plan.id,
            displayName: scheduled.plan.displayTitle,
            scheduledDate: scheduledDate
        )
        return VStack(spacing: LB.Space.sm) {
            if info.canDoToday {
                // Acts at once, so no chevron: nothing opens.
                planRow(
                    title: "Do it today",
                    subtitle: "Moves it to today, on your watch too",
                    icon: "figure.run",
                    opensSheet: false
                ) {
                    doingToday = info
                }
            }
            planRow(
                title: "Change plans",
                subtitle: "Move this run or skip it",
                icon: "calendar.badge.clock",
                opensSheet: true
            ) {
                changingPlans = info
            }
        }
        .padding(.top, LB.Space.xs)
    }

    private func planRow(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        icon: String,
        opensSheet: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: LB.Space.md) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .frame(width: 32)
                    .foregroundStyle(LB.accent)

                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    Text(title)
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text(subtitle)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }

                Spacer()

                if opensSheet {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13))
                        .foregroundStyle(LB.textMuted)
                }
            }
            .padding(LB.Space.lg)
            .background(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.optionOff)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).strokeBorder(LB.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    /// This screen shows the run as it was when opened. Once it has moved or
    /// been skipped that's stale, so head back to the refreshed schedule.
    private func leaveIfChanged() {
        let unchanged = scheduleManager.scheduledWorkouts.contains {
            $0.plan.id == scheduled.plan.id && $0.date == scheduled.date
        }
        if !unchanged {
            dismiss()
        }
    }

    // MARK: - Header

    private var titleHeader: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            HStack(alignment: .top, spacing: LB.Space.sm) {
                Text(scheduled.plan.displayTitle)
                    .font(.lbDisplay(.title, .bold))
                    .tracking(-0.6)
                    .foregroundStyle(LB.textPrimary)
                Spacer()
                if isOptional {
                    LBStatusChip(text: OptionalSession.label)
                } else {
                    LBStatusChip(
                        text: scheduled.complete ? "Completed" : "Upcoming",
                        color: scheduled.complete ? LB.green : LB.blue
                    )
                }
            }
            Text(metaLine)
                .textCase(.uppercase)
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
            // Which plan the run is part of. Always here, the current plan
            // included: the row that led here only names another plan.
            if let planName = scheduleManager.planName(forSession: scheduled.plan.id) {
                Text(planName)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
            if isOptional {
                Text(OptionalSession.note)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Planned as one the athlete may leave out, and not done yet: once it
    /// is done it is a run like any other.
    private var isOptional: Bool {
        !scheduled.complete && scheduleManager.isOptional(session: scheduled.plan.id)
    }

    /// Activity, date and total time. Shown in capitals, which the text
    /// view does, so each part is written here as it normally reads.
    private var metaLine: String {
        var parts = [activityName]
        if let formattedDate {
            parts.append(formattedDate)
        }
        if let time = totalTime {
            parts.append(String(
                localized: "\(time) total",
                comment: "The planned time of a whole workout, in its heading. The placeholder is a duration such as 45 min, with ≈ in front when it is an estimate and ≥ when it is a lower bound."
            ))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Durations

    /// The time of the whole workout in words. Nil when it can't be told.
    private var totalTime: String? {
        switch workout {
        case .custom(let custom):
            return SessionLength(custom).map(wording.length)
        case .goal(let goal):
            guard case .time(let value, let unit) = goal.goal else { return nil }
            return formatSeconds(Measurement(value: value, unit: unit).converted(to: .seconds).value)
        case .pacer(let pacer):
            return formatSeconds(pacer.time.converted(to: .seconds).value)
        default:
            return nil
        }
    }

    /// How often a set is run and how long one round of it takes: "6 × ≈ 6 min".
    private func blockTrailing(_ block: IntervalBlock) -> String? {
        let round = SessionLength(roundOf: block).map(wording.length)
        guard block.iterations > 1 else { return round }
        return round.map { "\(block.iterations) × \($0)" } ?? "\(block.iterations)×"
    }

    private func unavailableSection(text: LocalizedStringKey) -> some View {
        LBDetailSection(title: "Workout") {
            Text(text)
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
        }
    }

    // MARK: - Custom Workout

    /// The whole session as one list, top to bottom in the order it is run:
    /// warmup, each block, cooldown. A card per part held one row each.
    private func customWorkoutSections(_ custom: CustomWorkout) -> some View {
        let hasWarmup = custom.warmup != nil
        return LBDetailSection(title: String(
            localized: "Session",
            comment: "Section heading on a planned workout: its parts, in the order they are run."
        )) {
            VStack(alignment: .leading, spacing: 0) {
                if let warmup = custom.warmup {
                    phaseRow(name: "Warmup", goal: warmup.goal, alert: warmup.alert)
                }

                ForEach(Array(custom.blocks.enumerated()), id: \.offset) { index, block in
                    if hasWarmup || index > 0 {
                        Rectangle().fill(LB.line).frame(height: 1)
                    }
                    blockRows(block, number: index + 1, of: custom.blocks.count)
                }

                if let cooldown = custom.cooldown {
                    if hasWarmup || !custom.blocks.isEmpty {
                        Rectangle().fill(LB.line).frame(height: 1)
                    }
                    phaseRow(name: "Cooldown", goal: cooldown.goal, alert: cooldown.alert)
                }
            }
            // The first and last rows bring their own padding; the card
            // already has some.
            .padding(.vertical, -LB.Space.md)
        }
    }

    /// One block: a caption when it repeats or there are several, then its steps.
    @ViewBuilder
    private func blockRows(_ block: IntervalBlock, number: Int, of count: Int) -> some View {
        let trailing = blockTrailing(block)
        VStack(alignment: .leading, spacing: 0) {
            if count > 1 || trailing != nil {
                HStack {
                    Text(count > 1 ? "Block \(number)" : "Main set")
                        .textCase(.uppercase)
                    Spacer()
                    if let trailing {
                        Text(trailing)
                    }
                }
                .font(.lbMono(.caption))
                .tracking(0.4)
                .foregroundStyle(LB.textTertiary)
                .padding(.top, LB.Space.md)
            }
            ForEach(Array(block.steps.enumerated()), id: \.offset) { _, intervalStep in
                intervalStepRow(intervalStep)
            }
        }
    }

    /// Warmup or cooldown, drawn like a step so the list reads as one column.
    private func phaseRow(name: LocalizedStringKey, goal: WorkoutGoal, alert: (any WorkoutAlert)?) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            HStack {
                HStack(spacing: LB.Space.sm) {
                    Circle()
                        .fill(LB.textMuted)
                        .frame(width: 8, height: 8)
                    Text(name)
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                }
                Spacer()
                Text(formatGoal(goal))
                    .font(.lbMono(.value))
                    .foregroundStyle(LB.textBright)
            }

            if let alert {
                alertLabel(alert)
            }
        }
        .padding(.vertical, LB.Space.md)
    }

    // MARK: - Goal Workout

    private func goalWorkoutSection(_ goal: SingleGoalWorkout) -> some View {
        LBDetailSection(title: "Goal") {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                detailRow(label: String(localized: "Activity"), value: goal.activity.displayName)
                goalRow(goal.goal)
            }
        }
    }

    // MARK: - Pacer Workout

    private func pacerWorkoutSection(_ pacer: PacerWorkout) -> some View {
        LBDetailSection(title: String(
            localized: "Pacer",
            comment: "Section heading for a pacer workout: a distance to cover in a set time."
        )) {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                detailRow(label: String(localized: "Activity"), value: pacer.activity.displayName)
                detailRow(label: String(localized: "Distance"), value: formatMeasurement(pacer.distance))
                detailRow(
                    label: String(localized: "Time", comment: "Row label in a pacer workout: how long the distance should take."),
                    value: DurationText.stopwatch(pacer.time.converted(to: .seconds).value)
                )
                detailRow(label: String(localized: "Pace"), value: formatPace(distance: pacer.distance, time: pacer.time))
            }
        }
    }

    // MARK: - Interval Step Row

    private func intervalStepRow(_ intervalStep: IntervalStep) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            HStack {
                purposeLabel(intervalStep.purpose)
                Spacer()
                Text(formatGoal(intervalStep.step.goal))
                    .font(.lbMono(.value))
                    .foregroundStyle(LB.textBright)
            }

            if let alert = intervalStep.step.alert {
                alertLabel(alert)
            }
        }
        .padding(.vertical, LB.Space.md)
    }

    // MARK: - Labeled Rows

    private func goalRow(_ goal: WorkoutGoal) -> some View {
        detailRow(label: String(localized: "Goal"), value: formatGoal(goal))
    }

    private func detailRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
            Spacer()
            Text(value)
                .font(.lbMono(.value))
                .foregroundStyle(LB.textBright)
        }
    }

    // MARK: - Purpose Label

    private func purposeLabel(_ purpose: IntervalStep.Purpose) -> some View {
        HStack(spacing: LB.Space.sm) {
            Circle()
                .fill(purpose == .work ? LB.red : LB.blue)
                .frame(width: 8, height: 8)
            // "Recovery" has its own key: elsewhere the word names a heart
            // rate zone and a kind of health data.
            Text(purpose == .work
                 ? String(localized: "Work", comment: "A step in an interval workout: the hard part, as opposed to the recovery.")
                 : String(localized: "step.recovery", defaultValue: "Recovery",
                          comment: "A step in an interval workout: the easy part between two hard ones."))
                .font(.lbBody(.body, .semibold))
                .foregroundStyle(LB.textPrimary)
        }
    }

    // MARK: - Alert Label

    private func alertLabel(_ alert: any WorkoutAlert) -> some View {
        HStack(spacing: LB.Space.xs) {
            Image(systemName: alertIconName(alert))
                .font(.system(size: 11))
                .foregroundStyle(LB.amber)
            Text(formatAlert(alert))
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
        }
    }

    // MARK: - Formatting Helpers

    /// The words are `StepWording`'s, which the Next Run snapshot writes a
    /// session's steps with too, for the watch app.
    private var wording: StepWording {
        StepWording(units: units, isOnFoot: isOnFoot)
    }

    private func formatGoal(_ goal: WorkoutGoal) -> String {
        wording.goal(goal)
    }

    private func formatDuration(_ measurement: Measurement<UnitDuration>) -> String {
        wording.duration(measurement)
    }

    private func formatSeconds(_ seconds: TimeInterval) -> String {
        wording.seconds(seconds)
    }

    private func formatMeasurement<T: Dimension>(_ measurement: Measurement<T>) -> String {
        wording.measurement(measurement)
    }

    private func formatAlert(_ alert: any WorkoutAlert) -> String {
        wording.alert(alert)
    }

    private func alertIconName(_ alert: any WorkoutAlert) -> String {
        if alert is SpeedRangeAlert {
            return "speedometer"
        } else if alert is HeartRateRangeAlert || alert is HeartRateZoneAlert {
            return "heart.fill"
        } else if alert is CadenceRangeAlert {
            return "metronome.fill"
        } else if alert is PowerRangeAlert || alert is PowerZoneAlert {
            return "bolt.fill"
        }
        return "bell.fill"
    }

    private func formatPace(distance: Measurement<UnitLength>, time: Measurement<UnitDuration>) -> String {
        units.pace(duration: time.converted(to: .seconds).value,
                   meters: distance.converted(to: .meters).value)
    }

    // MARK: - Computed Properties

    /// Running, walking and hiking targets are paces; everything else is a speed.
    private var isOnFoot: Bool {
        let activity: HKWorkoutActivityType
        switch workout {
        case .custom(let custom): activity = custom.activity
        case .goal(let goal): activity = goal.activity
        case .pacer(let pacer): activity = pacer.activity
        default: return true
        }
        return StepWording.isOnFoot(activity)
    }

    private var activityName: String {
        switch workout {
        case .custom(let custom):
            return custom.activity.displayName
        case .goal(let goal):
            return goal.activity.displayName
        case .pacer(let pacer):
            return pacer.activity.displayName
        case .swimBikeRun:
            return String(localized: "Multisport", comment: "Name of an activity: a swim, bike and run workout.")
        @unknown default:
            return String(
                localized: "activity.unknown",
                defaultValue: "Unknown",
                comment: "Stands in for the activity of a workout of a kind this version of the app doesn't know."
            )
        }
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
        return date.formatted(date: .abbreviated, time: dc.hour != nil ? .shortened : .omitted)
    }
}

// MARK: - HKWorkoutActivityType Display Name

extension HKWorkoutActivityType {
    var displayName: String {
        switch self {
        case .running: return String(localized: "Running", comment: "Name of an activity.")
        case .cycling: return String(localized: "Cycling", comment: "Name of an activity.")
        case .walking: return String(localized: "Walking", comment: "Name of an activity.")
        case .hiking: return String(localized: "Hiking", comment: "Name of an activity.")
        case .swimming: return String(localized: "Swimming", comment: "Name of an activity.")
        case .functionalStrengthTraining:
            return String(localized: "Strength", comment: "Name of an activity: strength training.")
        case .yoga: return String(localized: "Yoga", comment: "Name of an activity.")
        case .coreTraining: return String(localized: "Core Training", comment: "Name of an activity.")
        case .highIntensityIntervalTraining:
            return String(localized: "HIIT", comment: "Name of an activity: high-intensity interval training.")
        case .rowing: return String(localized: "Rowing", comment: "Name of an activity.")
        case .crossTraining: return String(localized: "Cross Training", comment: "Name of an activity.")
        case .elliptical:
            return String(localized: "Elliptical", comment: "Name of an activity: a session on an elliptical trainer.")
        default: return String(localized: "Workout")
        }
    }
}
