//
//  WorkoutDetailView.swift
//  OpenHealthSync
//
//  Created by Arden de Raaij on 14/03/2026.
//

import SwiftUI
import HealthKit
import os

// MARK: - Workout List

struct WorkoutListView: View {
    var workoutManager: WorkoutManager
    @State private var showResyncConfirmation = false
    @State private var isResyncing = false

    private let filterOptions: [(String, HKWorkoutActivityType?)] = [
        ("All", nil),
        ("Run", .running),
        ("Walk", .walking),
        ("Cycle", .cycling),
        ("Hike", .hiking),
        ("Swim", .swimming),
        ("Strength", .functionalStrengthTraining),
    ]

    var body: some View {
        List {
            if workoutManager.workouts.isEmpty {
                ContentUnavailableView(
                    "No Workouts",
                    systemImage: "figure.run",
                    description: Text("No \(filterLabel.lowercased()) workouts found.")
                )
            } else {
                ForEach(workoutManager.workouts) { summary in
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
            }
        }
        .lbList()
        .navigationTitle("Workouts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: LB.Space.md) {
                    Button {
                        showResyncConfirmation = true
                    } label: {
                        if isResyncing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Re-sync All", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(isResyncing || workoutManager.workouts.isEmpty)

                    Menu {
                        ForEach(filterOptions, id: \.0) { label, type in
                            Button {
                                workoutManager.activeFilter = type
                                workoutManager.fetchRecentWorkouts()
                            } label: {
                                if workoutManager.activeFilter == type {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    } label: {
                        Label(filterLabel, systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
            }
        }
        .confirmationDialog(
            "Re-sync all \(filterLabel.lowercased()) workouts?",
            isPresented: $showResyncConfirmation,
            titleVisibility: .visible
        ) {
            Button("Re-sync All (\(workoutManager.workouts.count) workouts)") {
                isResyncing = true
                Task {
                    await workoutManager.resyncAll()
                    isResyncing = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will re-extract and re-send all workouts to the server.")
        }
        .onAppear {
            workoutManager.fetchRecentWorkouts()
        }
    }

    private var filterLabel: String {
        filterOptions.first(where: { $0.1 == workoutManager.activeFilter })?.0 ?? "All"
    }
}

// MARK: - Workout Row

struct WorkoutRow: View {
    let summary: WorkoutSummary
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @Environment(ShoeStore.self) private var shoeStore
    var status: WorkoutExtractionStatus?

    var body: some View {
        HStack(spacing: LB.Space.md) {
            Image(systemName: iconName)
                .font(.system(size: 20))
                .foregroundStyle(LB.accent)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.surfaceTile)
                )

            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(summary.activityName)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)

                HStack(spacing: LB.Space.sm) {
                    Text(summary.startDate, style: .date)
                    if let distance = summary.distance {
                        Text(formatDistance(distance))
                    }
                    Text(formatDuration(summary.duration))
                }
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)

                if shoeStore.needsCheck(workoutId: summary.id) {
                    Label("Check shoes", systemImage: "shoe.2.fill")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.accent)
                }
            }

            Spacer()

            statusIndicator
        }
    }

    private var iconName: String {
        switch summary.activityType {
        case "running": return "figure.run"
        case "walking": return "figure.walk"
        case "cycling": return "figure.outdoor.cycle"
        case "hiking": return "figure.hiking"
        case "swimming": return "figure.pool.swim"
        case "yoga": return "figure.yoga"
        case "functionalStrength", "traditionalStrength": return "figure.strengthtraining.functional"
        case "coreTraining": return "figure.core.training"
        case "hiit": return "figure.highintensity.intervaltraining"
        case "cooldown": return "figure.cooldown"
        case "flexibility": return "figure.flexibility"
        case "pilates": return "figure.pilates"
        case "cardioDance", "socialDance": return "figure.dance"
        case "elliptical": return "figure.elliptical"
        case "rowing": return "figure.rower"
        case "crossTraining", "mixedCardio": return "figure.mixed.cardio"
        case "jumpRope": return "figure.jumprope"
        case "climbing": return "figure.climbing"
        case "boxing", "kickboxing": return "figure.boxing"
        case "tennis", "tableTennis", "badminton": return "figure.tennis"
        case "soccer": return "figure.soccer"
        case "basketball": return "figure.basketball"
        case "golf": return "figure.golf"
        case "snowboarding", "downhillSkiing", "snowSports": return "figure.snowboarding"
        case "crossCountrySkiing": return "figure.skiing.crosscountry"
        case "surfing": return "figure.surfing"
        case "mindAndBody": return "brain.head.profile"
        default: return "figure.mixed.cardio"
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch status {
        case .sent:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(LB.green)
                .font(.lbBody(.secondary))
        case .extracting, .sending:
            ProgressView()
                .controlSize(.small)
                .tint(LB.accent)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(LB.red)
                .font(.lbBody(.secondary))
        default:
            EmptyView()
        }
    }

    private func formatDistance(_ meters: Double) -> String {
        units.distance(meters: meters)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let secs = Int(seconds) % 60
        if minutes >= 60 {
            let hours = minutes / 60
            let mins = minutes % 60
            return "\(hours)h \(mins)m"
        }
        return "\(minutes):\(String(format: "%02d", secs))"
    }
}

// MARK: - Workout Detail

struct WorkoutDetailView: View {
    let summary: WorkoutSummary
    var workoutManager: WorkoutManager

    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var detailed: DetailedWorkout?
    @State private var context: WorkoutContext?
    /// The pair on this workout; nil hides the Shoes card.
    @State private var workoutShoe: WorkoutShoe?
    @Environment(ShoeStore.self) private var shoeStore
    /// What was taken on this workout; nil hides the Fuelling card.
    @State private var workoutFuel: WorkoutFuel?
    @Environment(FuelStore.self) private var fuelStore
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @Environment(RunCheckInStore.self) private var runCheckIns
    @State private var loading = true
    @State private var pickingSession = false
    @State private var isUnlinking = false
    @State private var unlinkFailed = false

    private var status: WorkoutExtractionStatus {
        workoutManager.extractionStatuses[summary.id] ?? .notExtracted
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                titleHeader

                if loading {
                    loadingTile
                } else if let d = detailed {
                    richContent(d)
                } else {
                    summaryStatGrid
                }

                if let context, let item = context.queueItem {
                    planSection(context: context, item: item)
                } else if context != nil {
                    // On the server but not counted for any session.
                    linkPrompt
                }

                // How the run differed from its session, and why. Its own
                // card: the session can be gone from the server while the
                // difference is still on record.
                RunCheckInSection(workoutId: summary.id)

                if let workoutShoe {
                    WorkoutShoeSection(workoutId: summary.id, initial: workoutShoe)
                }

                if let workoutFuel {
                    WorkoutFuelSection(workoutId: summary.id, initial: workoutFuel)
                }

                extractionCard
            }
            .padding(LB.Space.lg)
        }
        .background(LB.bg)
        .navigationTitle(summary.activityName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $pickingSession) {
            SessionPickerSheet(workout: summary) { context = $0 }
        }
        .task {
            // HealthKit detail and server plan-linkage load in parallel; the
            // context call 404s (→ nil) for workouts the server never saw,
            // and any other failure just means no Plan card.
            async let detailedTask = workoutManager.getDetailedWorkout(for: summary.id)
            async let contextTask = workoutManager.apiClient.fetchWorkoutContext(id: summary.id)
            detailed = await detailedTask
            context = (try? await contextTask) ?? nil
            loading = false
            // A difference the server knows of and this phone doesn't: a new
            // phone, or a reinstall since the run.
            if let record = context?.planDeviation,
               let sessionId = context?.planWorkoutId.flatMap(UUID.init(uuidString:)) {
                runCheckIns.adopt(record, workout: summary, sessionId: sessionId)
            }
            workoutShoe = await WorkoutShoeSection.load(
                workoutId: summary.id,
                activityType: summary.activityType,
                store: shoeStore
            )
            // The coach reads fuelling under Nutrition, so the card is for
            // athletes who share that. Nil too when the workout isn't on the
            // server yet or the server predates fuelling.
            if DataConsent.current.contains(.nutrition) {
                workoutFuel = await fuelStore.workoutFuel(workoutId: summary.id)
            }
        }
    }

    // MARK: Plan linkage (server context)

    /// The server's authoritative linkage: which queued session this workout
    /// fulfilled, in which plan, with live status and any missed-day feedback.
    private func planSection(context: WorkoutContext, item: WorkoutContextQueueItem) -> some View {
        LBDetailSection(title: "Plan", trailing: context.plan?.name?.uppercased()) {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                HStack(spacing: LB.Space.sm) {
                    Text(item.title ?? "Planned session")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .lineLimit(2)
                    Spacer()
                    if let status = item.status {
                        LBStatusChip(text: status, color: statusChipColor(status))
                    }
                }

                if let scheduleLine {
                    Text(scheduleLine)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }

                if let line = feedbackLine(from: context.feedback) {
                    Text(line)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                }

                if let line = substitutionLine(for: item) {
                    Text(line)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                }

                Rectangle().fill(LB.line).frame(height: 1)

                HStack {
                    Text(context.planLinkManual == true ? "Linked by you" : "Matched automatically")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                    Spacer()
                    if isUnlinking {
                        ProgressView().controlSize(.small).tint(LB.accent)
                    } else {
                        Menu {
                            Button {
                                pickingSession = true
                            } label: {
                                Label("Count for Another Session…", systemImage: "arrow.left.arrow.right")
                            }
                            Button(role: .destructive) {
                                unlink()
                            } label: {
                                Label("Unlink", systemImage: "link.badge.minus")
                            }
                        } label: {
                            Text("Change")
                                .font(.lbBody(.secondary, .semibold))
                                .foregroundStyle(LB.accent)
                        }
                    }
                }

                if unlinkFailed {
                    Text("Couldn't unlink. Try again once you're connected.")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.amber)
                }
            }
        }
    }

    /// Offered on a workout the server has but no session counts: the run
    /// started without the planned session, done on another day, or swapped
    /// for something else.
    private var linkPrompt: some View {
        Button {
            pickingSession = true
        } label: {
            HStack(spacing: LB.Space.md) {
                Image(systemName: "link")
                    .font(.system(size: 18))
                    .frame(width: 32)
                    .foregroundStyle(LB.accent)

                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    Text("Count for a planned session")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text("Not linked to your plan yet")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundStyle(LB.textMuted)
            }
            .padding(LB.Space.lg)
            .lbCard()
        }
        .buttonStyle(.plain)
    }

    private func unlink() {
        isUnlinking = true
        unlinkFailed = false
        Task {
            defer { isUnlinking = false }
            do {
                context = try await scheduleManager.setPlanLink(workoutId: summary.id, sessionId: nil)
            } catch {
                AppLog.sync.error("Failed to unlink workout \(summary.id, privacy: .public): \(String(describing: error), privacy: .public)")
                unlinkFailed = true
            }
        }
    }

    /// "Done as a walk instead" when the workout isn't the kind of session
    /// that was planned. It still counts; this just keeps the swap visible.
    private func substitutionLine(for item: WorkoutContextQueueItem) -> String? {
        guard let planned = item.activityType, planned != summary.activityType else { return nil }
        return "Done as \(summary.activityName.lowercased()) instead of \(planned)"
    }

    /// "Skipped — 😴 Tired / low energy" from the missed-day check-in, when
    /// one exists. Raw strings match MissedWorkout{Action,Reason} raw values;
    /// unknown values fall back to the raw string rather than hiding the line.
    private func feedbackLine(from feedback: WorkoutContextFeedback?) -> String? {
        guard let feedback, feedback.dismissed != true else { return nil }
        var parts: [String] = []
        if let action = feedback.action {
            parts.append(MissedWorkoutAction(rawValue: action)?.label ?? action)
        }
        if let reason = feedback.reason {
            let mapped = MissedWorkoutReason(rawValue: reason)
            parts.append([mapped?.emoji, mapped?.label ?? reason].compactMap(\.self).joined(separator: " "))
        }
        if let note = feedback.reasonNote, !note.isEmpty {
            parts.append("“\(note)”")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " — ")
    }

    /// "Planned Mon 08:00 · ran 08:14" — scheduled vs actual start.
    private var scheduleLine: String? {
        guard let scheduled = parseServerDate(context?.queueItem?.scheduledDate) else { return nil }
        let planned = Self.plannedFormatter.string(from: scheduled)
        guard Calendar.current.isDate(scheduled, inSameDayAs: summary.startDate) else {
            // Linked across days: the weekday alone no longer says which.
            let day = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            return "Planned \(scheduled.formatted(day)) · done \(summary.startDate.formatted(day))"
        }
        let actual = summary.startDate.formatted(.dateTime.hour().minute())
        return "Planned \(planned) · ran \(actual)"
    }

    private func statusChipColor(_ status: String) -> Color {
        switch status {
        case "completed": return LB.green
        case "skipped": return LB.textMuted
        case "pending", "scheduled", "queued": return LB.blue
        default: return LB.textSecondary
        }
    }

    private static let plannedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE HH:mm"
        return f
    }()

    // MARK: Header

    private var titleHeader: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(summary.activityName)
                .font(.lbDisplay(.title, .bold))
                .tracking(-0.6)
                .foregroundStyle(LB.textPrimary)
            Text(metaLine)
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var loadingTile: some View {
        HStack(spacing: LB.Space.sm) {
            ProgressView().tint(LB.accent)
            Text("Loading workout data…")
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
            Spacer()
        }
        .padding(LB.Space.lg)
        .lbCard()
    }

    // MARK: Rich content (from DetailedWorkout)

    @ViewBuilder
    private func richContent(_ d: DetailedWorkout) -> some View {
        statSection(d)
        afterWorkoutTiles(d)

        if let route = d.route, route.count > 1 {
            LBDetailSection(title: "Route", trailing: routeTrailing(d), fill: LB.surfaceSunken) {
                LBRouteMap(route: route)
            }
        }

        if let hr = d.heartRate, hr.count > 1 {
            LBDetailSection(title: "Heart rate", trailing: hrTrailing(hr), fill: LB.surfaceSunken) {
                LBHeartRateChart(series: hr)
            }
        }

        if let splits = d.splits, !splits.isEmpty {
            LBDetailSection(title: "1 km splits", trailing: splitsTrailing(splits)) {
                LBSplitsList(splits: splits)
            }
        }
    }

    // MARK: Stat grid + effort gauge (equal-height row)

    private struct StatSpec: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        var unit: String? = nil
        var accent: Bool = false
    }

    private func statSpecs(_ d: DetailedWorkout) -> [StatSpec] {
        var specs: [StatSpec] = []
        if let dist = d.totalDistance, dist > 0 {
            specs.append(StatSpec(label: "Distance", value: units.distanceNumber(meters: dist), unit: units.distanceUnit))
        }
        specs.append(StatSpec(label: "Duration", value: formatDuration(d.duration)))
        if let dist = d.totalDistance, dist > 0 {
            specs.append(StatSpec(label: "Avg pace",
                                  value: paceValue(duration: d.duration, distance: dist),
                                  unit: units.paceUnit, accent: true))
        }
        if let hr = avgHR(d) {
            specs.append(StatSpec(label: "Avg HR", value: "\(hr)", unit: "bpm"))
        }
        return specs
    }

    @ViewBuilder
    private func statSection(_ d: DetailedWorkout) -> some View {
        let specs = statSpecs(d)
        if let effort = d.effortScore ?? d.estimatedEffortScore {
            // Stat rows stretch to match the (taller) gauge so the bottoms align.
            HStack(alignment: .top, spacing: LB.Space.md) {
                statColumn(specs, stretch: true)
                LBEffortGauge(score: effort,
                              estimated: d.effortScore == nil,
                              zone: effortZone(d))
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            statColumn(specs, stretch: false)
        }
    }

    /// Figures the watch produces around the workout instead of during it:
    /// how far heart rate fell in the two minutes after the end, and the
    /// VO2 max estimate Health recorded for it. Each shows only when there is
    /// a reading to stand behind it.
    private func afterWorkoutSpecs(_ d: DetailedWorkout) -> [StatSpec] {
        var specs: [StatSpec] = []
        if let recovery = d.heartRateRecovery {
            specs.append(StatSpec(label: "HR drop 1 min", value: "\(recovery.dropAfterOneMinute)", unit: "bpm"))
            if let two = recovery.dropAfterTwoMinutes {
                specs.append(StatSpec(label: "HR drop 2 min", value: "\(two)", unit: "bpm"))
            }
        }
        if let vo2Max = d.vo2Max {
            specs.append(StatSpec(label: "VO2 max", value: String(format: "%.1f", vo2Max)))
        }
        return specs
    }

    @ViewBuilder
    private func afterWorkoutTiles(_ d: DetailedWorkout) -> some View {
        let specs = afterWorkoutSpecs(d)
        if !specs.isEmpty {
            LBTileRow {
                ForEach(specs) { spec in
                    LBStatTile(label: spec.label, value: spec.value, unit: spec.unit)
                }
            }
        }
    }

    private func statColumn(_ specs: [StatSpec], stretch: Bool) -> some View {
        let rows = stride(from: 0, to: specs.count, by: 2).map {
            Array(specs[$0..<min($0 + 2, specs.count)])
        }
        // One card, two figures across, split by hairlines.
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { ri in
                if ri > 0 {
                    Rectangle().fill(LB.line).frame(height: 1)
                }
                HStack(spacing: 0) {
                    ForEach(rows[ri].indices, id: \.self) { ci in
                        let spec = rows[ri][ci]
                        if ci > 0 {
                            Rectangle().fill(LB.line).frame(width: 1)
                        }
                        LBStatTile(label: spec.label, value: spec.value,
                                   unit: spec.unit, accent: spec.accent, stretch: stretch)
                    }
                    if rows[ri].count == 1 {
                        Rectangle().fill(LB.line).frame(width: 1)
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                // Stretching rows share the height on offer; otherwise a row
                // is as tall as its figures, and the hairline follows.
                .fixedSize(horizontal: false, vertical: !stretch)
                .frame(maxHeight: stretch ? .infinity : nil)
            }
        }
        .lbCard()
    }

    // MARK: Fallback (summary only)

    private var summaryStatGrid: some View {
        var specs: [StatSpec] = []
        if let distance = summary.distance, distance > 0 {
            specs.append(StatSpec(label: "Distance", value: units.distanceNumber(meters: distance), unit: units.distanceUnit))
        }
        specs.append(StatSpec(label: "Duration", value: formatDuration(summary.duration)))
        if let distance = summary.distance, distance > 0 {
            specs.append(StatSpec(label: "Avg pace",
                                  value: paceValue(duration: summary.duration, distance: distance),
                                  unit: units.paceUnit, accent: true))
        }
        return statColumn(specs, stretch: false)
    }

    // MARK: Derived strings

    private var metaLine: String {
        let kind = summary.activityName.uppercased()
        let date = summary.startDate.formatted(.dateTime.day().month(.abbreviated).year()).uppercased()
        let time = summary.startDate.formatted(.dateTime.hour().minute())
        return "\(kind) · \(date) · \(time)"
    }

    private func avgHR(_ d: DetailedWorkout) -> Int? {
        guard let hr = d.heartRate else { return nil }
        let vals = hr.map(\.value).filter { $0 > 0 }
        guard !vals.isEmpty else { return nil }
        return Int((vals.reduce(0, +) / Double(vals.count)).rounded())
    }

    /// Average heart-rate zone, estimated from avg HR vs an assumed max HR
    /// (we don't have the athlete's true max, so this is approximate).
    private func effortZone(_ d: DetailedWorkout) -> LBEffortZone? {
        guard let hr = d.heartRate else { return nil }
        let vals = hr.map(\.value).filter { $0 > 0 }
        guard !vals.isEmpty else { return nil }
        let avg = vals.reduce(0, +) / Double(vals.count)
        let maxHR = max(vals.max() ?? 0, 190)
        let pct = avg / maxHR
        let zone: Int
        switch pct {
        case ..<0.60: zone = 1
        case ..<0.70: zone = 2
        case ..<0.80: zone = 3
        case ..<0.90: zone = 4
        default:      zone = 5
        }
        let names   = ["", "Recovery", "Easy", "Moderate", "Threshold", "Max"]
        let colors  = [LB.zone1, LB.zone1, LB.zone2, LB.zone3, LB.zone4, LB.zone5]
        return LBEffortZone(
            type: zone <= 3 ? "Aerobic" : "Anaerobic",
            detail: "Zone \(zone) · \(names[zone])",
            color: colors[zone]
        )
    }

    private func routeTrailing(_ d: DetailedWorkout) -> String {
        guard let dist = d.totalDistance, dist > 0 else { return "GPS" }
        return "GPS · \(units.distance(meters: dist))"
    }

    private func hrTrailing(_ hr: [TimeSeries]) -> String {
        let vals = hr.map(\.value).filter { $0 > 0 }
        guard !vals.isEmpty else { return "" }
        let avg = Int((vals.reduce(0, +) / Double(vals.count)).rounded())
        let mx = Int(vals.max() ?? 0)
        return "\(avg) avg · \(mx) max"
    }

    private func splitsTrailing(_ splits: [Split]) -> String {
        let paces = splits.map(\.pace).filter { $0 > 0 }
        guard !paces.isEmpty else { return "" }
        let avg = paces.reduce(0, +) / Double(paces.count)
        // The splits themselves stay 1 km long; only their pace converts, so
        // say which pace this is when it isn't per km.
        let suffix = units == .metric ? "" : " \(units.paceUnit)"
        return "avg \(units.paceNumber(secondsPerKm: avg))\(suffix)"
    }

    private var extractionCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Extraction")
                    .font(.lbBody(.body))
                    .foregroundStyle(LB.textBright)
                Spacer()
                extractionStatusRow
            }
            .padding(.vertical, LB.Space.md)

            Rectangle().fill(LB.line).frame(height: 1)

            extractButton
                .padding(.vertical, LB.Space.md)
        }
        .padding(.horizontal, LB.Space.lg)
        .lbCard()
    }

    @ViewBuilder
    private var extractionStatusRow: some View {
        switch status {
        case .notExtracted:
            Text("Not extracted")
                .font(.lbMono(.value))
                .foregroundStyle(LB.textTertiary)
        case .extracting:
            HStack(spacing: LB.Space.sm) {
                ProgressView().controlSize(.small).tint(LB.accent)
                Text("Extracting…").font(.lbMono(.value)).foregroundStyle(LB.textSecondary)
            }
        case .sending:
            HStack(spacing: LB.Space.sm) {
                ProgressView().controlSize(.small).tint(LB.accent)
                Text("Sending…").font(.lbMono(.value)).foregroundStyle(LB.textSecondary)
            }
        case .sent(let date):
            HStack(spacing: LB.Space.sm) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(LB.green)
                Text("Sent \(date.formatted(date: .omitted, time: .shortened))")
                    .font(.lbMono(.value))
                    .foregroundStyle(LB.textSecondary)
            }
        case .failed(let message):
            HStack(spacing: LB.Space.sm) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(LB.red)
                Text(message)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textSecondary)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private var extractButton: some View {
        switch status {
        case .extracting, .sending:
            HStack {
                Text("Working…")
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.textMuted)
                Spacer()
            }
        default:
            Button {
                Task { await workoutManager.extractAndSend(workoutID: summary.id) }
            } label: {
                HStack {
                    Text(isSent ? "Re-extract & send" : "Extract & send")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.accent)
                    Spacer()
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 16))
                        .foregroundStyle(LB.accent)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var isSent: Bool {
        if case .sent = status { return true }
        return false
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let secs = Int(seconds) % 60
        if minutes >= 60 {
            let hours = minutes / 60
            let mins = minutes % 60
            return "\(hours)h \(mins)m \(secs)s"
        }
        return "\(minutes):\(String(format: "%02d", secs))"
    }

    private func paceValue(duration: TimeInterval, distance: Double) -> String {
        units.paceNumber(duration: duration, meters: distance)
    }
}
