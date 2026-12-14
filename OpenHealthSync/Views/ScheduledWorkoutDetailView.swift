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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                titleHeader

                switch scheduled.plan.workout {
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
        .background(LB.bg)
        .navigationTitle(workoutName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $changingPlans, onDismiss: leaveIfChanged) { workout in
            MissedWorkoutFeedbackFlow(missedWorkouts: [workout])
        }
        .doItToday($doingToday, onMoved: leaveIfChanged)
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
            displayName: workoutName,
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
                Text(workoutName)
                    .font(.lbDisplay(.title, .bold))
                    .tracking(-0.6)
                    .foregroundStyle(LB.textPrimary)
                Spacer()
                LBStatusChip(
                    text: scheduled.complete ? "Completed" : "Upcoming",
                    color: scheduled.complete ? LB.green : LB.blue
                )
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Activity, date and total time. Shown in capitals, which the text
    /// view does, so each part is written here as it normally reads.
    private var metaLine: String {
        var parts = [activityName]
        if let formattedDate {
            parts.append(formattedDate)
        }
        if let total = totalDuration {
            let time = "\(total.partial ? "≥ " : "")\(formatSeconds(total.seconds))"
            parts.append(String(
                localized: "\(time) total",
                comment: "The planned time of a whole workout, in its heading. The placeholder is a duration such as 45 min, with ≥ in front when it is a lower bound."
            ))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Durations

    /// Seconds for a time-based goal; nil for open/distance/energy goals,
    /// whose duration we can't know up front.
    private func seconds(from goal: WorkoutGoal) -> TimeInterval? {
        if case .time(let value, let unit) = goal {
            return Measurement(value: value, unit: unit).converted(to: .seconds).value
        }
        return nil
    }

    /// Summed time of every step across all iterations. `partial` is true when
    /// any step has a non-time goal, so the total is a lower bound.
    private func blockDuration(_ block: IntervalBlock) -> (seconds: TimeInterval, partial: Bool) {
        var total: TimeInterval = 0
        var partial = false
        for step in block.steps {
            if let s = seconds(from: step.step.goal) {
                total += s
            } else {
                partial = true
            }
        }
        return (total * Double(block.iterations), partial)
    }

    private var totalDuration: (seconds: TimeInterval, partial: Bool)? {
        switch scheduled.plan.workout {
        case .custom(let custom):
            var total: TimeInterval = 0
            var partial = false
            if let warmup = custom.warmup {
                if let s = seconds(from: warmup.goal) { total += s } else { partial = true }
            }
            for block in custom.blocks {
                let d = blockDuration(block)
                total += d.seconds
                partial = partial || d.partial
            }
            if let cooldown = custom.cooldown {
                if let s = seconds(from: cooldown.goal) { total += s } else { partial = true }
            }
            return total > 0 ? (total, partial) : nil
        case .goal(let goal):
            return seconds(from: goal.goal).map { ($0, false) }
        case .pacer(let pacer):
            return (pacer.time.converted(to: .seconds).value, false)
        default:
            return nil
        }
    }

    private func blockTrailing(_ block: IntervalBlock) -> String? {
        let d = blockDuration(block)
        var parts: [String] = []
        if block.iterations > 1 {
            parts.append("\(block.iterations)×")
        }
        if d.seconds > 0 {
            parts.append("\(d.partial ? "≥ " : "")\(formatSeconds(d.seconds))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
                    value: formatDuration(pacer.time)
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

    private func formatGoal(_ goal: WorkoutGoal) -> String {
        switch goal {
        case .open:
            return String(
                localized: "goal.open",
                defaultValue: "Open",
                comment: "A workout step with no set distance or time: it lasts until the athlete moves on."
            )
        case .distance(let value, let unit):
            let measurement = Measurement(value: value, unit: unit)
            return formatMeasurement(measurement)
        case .time(let value, let unit):
            return formatDuration(Measurement(value: value, unit: unit))
        case .energy(let value, let unit):
            let measurement = Measurement(value: value, unit: unit)
            return formatMeasurement(measurement)
        case .poolSwimDistanceWithTime(let distance, let time):
            return String(
                localized: "\(formatMeasurement(distance)) in \(formatDuration(time))",
                comment: "A pool swim goal: the first placeholder is a distance, the second the time to swim it in."
            )
        @unknown default:
            return String(localized: "Unknown", comment: "A workout goal of a kind this version of the app doesn't know.")
        }
    }

    /// Durations arrive from WorkoutKit in seconds; render them in the largest
    /// sensible units ("20 min", "1 hr, 15 min") instead of "1,200 sec".
    private func formatDuration(_ measurement: Measurement<UnitDuration>) -> String {
        let seconds = measurement.converted(to: .seconds).value
        return formatSeconds(seconds).isEmpty ? formatMeasurement(measurement) : formatSeconds(seconds)
    }

    private func formatSeconds(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .short
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: seconds) ?? ""
    }

    private func formatMeasurement<T: Dimension>(_ measurement: Measurement<T>) -> String {
        // Distances authored in km or miles follow the unit preference;
        // everything else is shown as written.
        if let length = measurement as? Measurement<UnitLength> {
            let preferred = units.preferred(length)
            if preferred.unit != length.unit { return formatMeasurement(preferred) }
        }
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .providedUnit
        // The formatter keeps its own locale, the reader's, so the decimal
        // mark follows the region like every other figure in the app
        // ("0,62 mi" beside "3,96 mi" on a Dutch phone).
        // Distances get two decimals, like completed runs: at one, a mile
        // figure is too coarse (1200 m would read 0.7 mi, not 0.75).
        formatter.numberFormatter.maximumFractionDigits = measurement is Measurement<UnitLength> ? 2 : 1
        return formatter.string(from: measurement)
    }

    private func formatAlert(_ alert: any WorkoutAlert) -> String {
        if let speedAlert = alert as? SpeedRangeAlert {
            // The watch stores the target as a speed, and m/s means nothing
            // to anyone. On foot it reads as a pace; otherwise as km/h or mph.
            let lower = speedAlert.target.lowerBound.converted(to: .metersPerSecond).value
            let upper = speedAlert.target.upperBound.converted(to: .metersPerSecond).value
            return isOnFoot
                ? String(localized: "Pace: \(units.paceRange(metersPerSecond: lower, upper))")
                : String(localized: "Speed: \(units.speedRange(metersPerSecond: lower, upper))")
        } else if let hrAlert = alert as? HeartRateRangeAlert {
            let lower = hrAlert.target.lowerBound
            let upper = hrAlert.target.upperBound
            return String(
                localized: "HR: \(formatMeasurement(lower)) – \(formatMeasurement(upper))",
                comment: "A heart rate target on a workout step. HR is short for heart rate; the placeholders are the lowest and highest rate."
            )
        } else if let hrZone = alert as? HeartRateZoneAlert {
            return String(
                localized: "HR Zone \(hrZone.zone)",
                comment: "A heart rate zone target on a workout step. HR is short for heart rate; the placeholder is the zone's number."
            )
        } else if let cadenceAlert = alert as? CadenceRangeAlert {
            let lower = cadenceAlert.target.lowerBound
            let upper = cadenceAlert.target.upperBound
            return String(
                localized: "Cadence: \(formatMeasurement(lower)) – \(formatMeasurement(upper))",
                comment: "A cadence target on a workout step: the placeholders are the lowest and highest steps per minute."
            )
        } else if let powerAlert = alert as? PowerRangeAlert {
            let lower = powerAlert.target.lowerBound
            let upper = powerAlert.target.upperBound
            return String(
                localized: "Power: \(formatMeasurement(lower)) – \(formatMeasurement(upper))",
                comment: "A power target on a workout step: the placeholders are the lowest and highest power, in watts."
            )
        } else if let powerZone = alert as? PowerZoneAlert {
            return String(
                localized: "Power Zone \(powerZone.zone)",
                comment: "A power zone target on a workout step; the placeholder is the zone's number."
            )
        }
        return String(localized: "Alert active", comment: "A workout step has a target of a kind the app can't describe.")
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
        switch scheduled.plan.workout {
        case .custom(let custom): activity = custom.activity
        case .goal(let goal): activity = goal.activity
        case .pacer(let pacer): activity = pacer.activity
        default: return true
        }
        return [.running, .walking, .hiking].contains(activity)
    }

    private var workoutName: String {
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

    private var activityName: String {
        switch scheduled.plan.workout {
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
