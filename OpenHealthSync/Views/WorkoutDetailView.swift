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
        (String(localized: "All", comment: "Filter choice in a list of workouts: every kind of activity."), nil),
        (String(localized: "Run", comment: "A kind of workout, as a noun: a run."), .running),
        (String(localized: "Walk", comment: "A kind of workout, as a noun: a walk."), .walking),
        (String(localized: "Cycle", comment: "A kind of workout, as a noun: a bike ride."), .cycling),
        (String(localized: "Hike", comment: "A kind of workout, as a noun: a hike."), .hiking),
        (String(localized: "Swim", comment: "A kind of workout, as a noun: a swim."), .swimming),
        (String(localized: "Strength", comment: "A kind of workout: strength training."), .functionalStrengthTraining),
    ]

    var body: some View {
        List {
            if workoutManager.workouts.isEmpty {
                ContentUnavailableView(
                    "No Workouts",
                    systemImage: "figure.run",
                    description: Text(workoutManager.activeFilter == nil
                                      ? "No workouts found."
                                      : "No workouts found for this filter: \(filterLabel)")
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
                        // Told apart by activity, not by label: two labels
                        // can come out the same in a translation.
                        ForEach(filterOptions, id: \.1) { label, type in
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
            resyncTitle,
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
        filterOptions.first(where: { $0.1 == workoutManager.activeFilter })?.0 ?? filterOptions[0].0
    }

    /// The filter's name stands after a colon, so a translation never has to
    /// fit it into the sentence.
    private var resyncTitle: Text {
        workoutManager.activeFilter == nil
            ? Text("Re-sync all workouts?")
            : Text("Re-sync all workouts under this filter: \(filterLabel)?")
    }
}

// MARK: - Workout Row

struct WorkoutRow: View {
    let summary: WorkoutSummary
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @Environment(ShoeStore.self) private var shoeStore
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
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
                // The distance is what tells one run from the next, so it
                // stands as large as the name, in a column of its own.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                        name
                        Spacer(minLength: 0)
                        distance
                    }
                    VStack(alignment: .leading, spacing: LB.Space.xs) {
                        name
                        distance
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: LB.Space.md) { figures }
                    VStack(alignment: .leading, spacing: LB.Space.xs) { figures }
                }
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)

                if shoeStore.needsCheck(workoutId: summary.id) {
                    Label("Check shoes", systemImage: "shoe.2.fill")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.accent)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var name: some View {
        HStack(spacing: LB.Space.sm) {
            Text(summary.activityName)
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
            if scheduleManager.analysedWorkoutIds.contains(summary.id) {
                WorkoutAnalysisMark()
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            // Here and not at the row's end, where it would push the distance
            // out of its column on some rows and not on others.
            statusIndicator
        }
    }

    @ViewBuilder
    private var distance: some View {
        if let distance = summary.distance, distance > 0 {
            Text(verbatim: units.distance(meters: distance))
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
        }
    }

    @ViewBuilder
    private var figures: some View {
        Text(verbatim: DayText.inList(summary.startDate))
        Text(verbatim: DurationText.compact(summary.duration))
        if let pace {
            Text(verbatim: pace)
        }
    }

    /// Only for what is done on foot: nobody reads a bike ride or a swim in
    /// minutes per kilometer.
    private var pace: String? {
        guard ["running", "walking", "hiking"].contains(summary.activityType),
              let distance = summary.distance, distance > 0 else { return nil }
        return units.pace(duration: summary.duration, meters: distance)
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
                .accessibilityLabel("Synced")
        case .extracting, .sending:
            ProgressView()
                .controlSize(.small)
                .tint(LB.accent)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(LB.red)
                .font(.lbBody(.secondary))
                .accessibilityLabel(Text("Not sent", comment: "Read aloud for a mark on a workout in a list: sending it to the server failed."))
        default:
            EmptyView()
        }
    }
}

// MARK: - Workout Detail

struct WorkoutDetailView: View {
    let summary: WorkoutSummary
    var workoutManager: WorkoutManager

    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var detailed: DetailedWorkout?
    /// Its heart rate against the zones; nil without heart rate.
    @State private var heartRate: HeartRateProfile?
    /// Its session step by step; nil for a run without one.
    @State private var intervals: IntervalResults?
    /// The earlier runs on its route; nil until they were looked for.
    @State private var sameRoute: SameRouteRuns?
    /// Its running form; nil until it was read, and for a run without any.
    @State private var form: RunForm?
    @State private var context: WorkoutContext?
    /// What the coach wrote about this workout; nil hides the Analysis card.
    /// Kept apart from the context, which is replaced when the plan link
    /// changes, while this only goes when the athlete deletes it.
    @State private var analysis: WorkoutAnalysis?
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
    @State private var sharing = false
    @State private var exporting = false
    @Environment(\.scenePhase) private var scenePhase

    /// A run with a distance can be shared as a picture. Other kinds of
    /// workout have no card yet.
    private var canShare: Bool {
        summary.activityType == "running" && (summary.distance ?? 0) > 0
    }

    /// A recent run the coach has not written about gets the sentence that
    /// asks for it, where the analysis will be, and so does a strength
    /// session from the athlete's strength app.
    private var offersAnalysisAsk: Bool {
        analysis == nil && AnalysisAsk.isOffered(
            activityType: summary.activityType,
            strengthApp: context?.strengthApp,
            started: summary.startDate,
            awaitsAnalysis: context?.awaitsAnalysis == true
        )
    }

    @Environment(\.dynamicTypeSize) private var textSize

    private var status: WorkoutExtractionStatus {
        workoutManager.extractionStatuses[summary.id] ?? .notExtracted
    }

    var body: some View {
        LBScrollPage {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                titleHeader

                if loading {
                    // The list knew these already, so they stand where they
                    // will stay while the rest is read.
                    summaryStatGrid
                    loadingTile
                } else {
                    if let d = detailed {
                        figures(d)
                    } else {
                        summaryStatGrid
                    }

                    // Under the figures and over the traces: what the run
                    // came to, then what it meant, then where that shows.
                    if let analysis {
                        WorkoutAnalysisSection(analysis: analysis, delete: deleteAnalysis)
                    } else if offersAnalysisAsk {
                        WorkoutAnalysisAsk(started: summary.startDate, strengthApp: context?.strengthApp)
                    }

                    if let d = detailed {
                        traces(d)
                    }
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

                // The last card on the page: before the others are there it
                // would stand at the top and be pushed off again.
                if !loading {
                    extractionCard
                }
            }
            .padding(LB.Space.lg)
        }
        .background(LB.bg)
        .navigationTitle(summary.activityName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $pickingSession) {
            SessionPickerSheet(workout: summary) { context = $0 }
        }
        .toolbar {
            if canShare {
                ToolbarItem(placement: .topBarTrailing) {
                    RunShareButton(hasRoute: (detailed?.route?.count ?? 0) > 1, sharing: $sharing, exporting: $exporting)
                    // The card is made from what this screen has loaded.
                    .disabled(loading)
                }
            }
        }
        .sheet(isPresented: $sharing) {
            RunShareSheet(summary: summary, detailed: detailed, sessionTitle: sessionTitle)
        }
        .sheet(isPresented: $exporting) {
            RunExportSheet(summary: summary, sessionTitle: sessionTitle, workoutManager: workoutManager)
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the assistant the sentence went to: the analysis it
            // asked for may be there now.
            guard phase == .active, offersAnalysisAsk else { return }
            Task { await lookForAnalysis() }
        }
        // Again when the route has come in, or more of it: the watch can hand
        // it over after the run itself.
        .task(id: detailed?.route?.last?.timestamp) {
            guard let detailed, let found = await workoutManager.getSameRouteRuns(for: detailed) else { return }
            sameRoute = found
        }
        .task(id: detailed?.id) {
            guard let detailed, let found = await workoutManager.getRunForm(for: detailed) else { return }
            form = found
        }
        // Rated on the watch or in the Fitness app while this page was open.
        .onChange(of: workoutManager.ratings[summary.id]) { _, rating in
            guard let detailed, detailed.effortScore != rating else { return }
            Task {
                guard let read = await workoutManager.getDetailedWorkout(for: summary.id) else { return }
                self.detailed = read
            }
        }
        .task {
            // HealthKit detail and server plan-linkage load in parallel; the
            // context call 404s (→ nil) for workouts the server never saw,
            // and any other failure just means no Plan card.
            async let detailedTask = workoutManager.getDetailedWorkout(for: summary.id)
            async let contextTask = workoutManager.apiClient.fetchWorkoutContext(id: summary.id)
            let read = await detailedTask
            // This runs again each time the page comes back on screen, also
            // without a connection: what is there already stays then.
            if let read {
                heartRate = await workoutManager.getHeartRateProfile(for: read)
                intervals = await workoutManager.getIntervalResults(for: read)
                detailed = read
            }
            // The page waits a moment for the server, so that what it knows
            // comes in with the rest, but not for one that can't be reached.
            let patience = Task {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { loading = false }
            }
            defer { patience.cancel() }
            if let answer = try? await contextTask {
                context = answer
                analysis = answer.analysis
                // The lists mark a workout that has an analysis from rows
                // read at launch; this answer is newer.
                scheduleManager.noteAnalysis(onWorkout: summary.id, exists: analysis != nil)
            }
            loading = false
            // A difference the server knows of and this phone doesn't: a new
            // phone, or a reinstall since the run.
            if let record = context?.planDeviation,
               let sessionId = context?.planWorkoutId.flatMap(UUID.init(uuidString:)) {
                runCheckIns.adopt(record, workout: summary, sessionId: sessionId)
            }
            if let shoe = await WorkoutShoeSection.load(
                workoutId: summary.id,
                activityType: summary.activityType,
                store: shoeStore
            ) {
                workoutShoe = shoe
            }
            // The coach reads fuelling under Nutrition, so the card is for
            // athletes who share that. Nil too when the workout isn't on the
            // server yet or the server predates fuelling.
            if DataConsent.current.contains(.nutrition),
               let fuel = await fuelStore.workoutFuel(workoutId: summary.id) {
                workoutFuel = fuel
            }
        }
    }

    // MARK: Analysis

    /// Asks the server again whether the coach has written about this
    /// workout. Changes nothing when it has not, or could not be asked.
    private func lookForAnalysis() async {
        let fresh = (try? await workoutManager.apiClient.fetchWorkoutContext(id: summary.id)) ?? nil
        guard let found = fresh?.analysis else { return }
        analysis = found
        scheduleManager.noteAnalysis(onWorkout: summary.id, exists: true)
    }

    /// Deletes the coach's analysis on the server; the card goes once the
    /// server has let go of it, and stays when it couldn't be reached.
    private func deleteAnalysis() async throws {
        try await workoutManager.apiClient.deleteWorkoutAnalysis(workoutId: summary.id)
        analysis = nil
        scheduleManager.noteAnalysis(onWorkout: summary.id, exists: false)
    }

    // MARK: Plan linkage (server context)

    /// The server's authoritative linkage: which queued session this workout
    /// fulfilled, in which plan, with live status and any missed-day feedback.
    private func planSection(context: WorkoutContext, item: WorkoutContextQueueItem) -> some View {
        LBDetailSection(title: String(localized: "Plan", comment: "Section title, a noun: the training plan a workout belongs to."),
                        trailing: context.plan?.name?.localizedUppercase) {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                HStack(spacing: LB.Space.sm) {
                    Text(item.title ?? String(localized: "Planned session"))
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .lineLimit(2)
                    Spacer()
                    if let status = item.status {
                        LBStatusChip(text: statusChipLabel(status), color: statusChipColor(status))
                    }
                }

                if let scheduleLine {
                    Text(scheduleLine)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }

                if let note = CoachNote.shown(item.description) {
                    CoachNoteDisclosure(note: note)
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
                            Text("Change", comment: "Button, a verb: opens the choices for which planned session a workout counts for.")
                                .font(.lbBody(.secondary, .semibold))
                                .foregroundStyle(LB.accent)
                                // A menu is hit where its label is, whatever
                                // shape that has: larger, and laid out as if
                                // it were not.
                                .padding(.vertical, LB.Space.md)
                        }
                        .padding(.vertical, -LB.Space.md)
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

    /// "Planned: Run · Done: Walk" when the workout isn't the kind of session
    /// that was planned. It still counts; this just keeps the swap visible.
    /// Both names stand after a colon, so a translation never has to fit one
    /// into a sentence.
    private func substitutionLine(for item: WorkoutContextQueueItem) -> String? {
        guard let planned = item.activityType, planned != summary.activityType else { return nil }
        let plannedName = Self.plannedActivityName(planned)
        return String(
            localized: "Planned: \(plannedName) · Done: \(summary.activityName)",
            comment: "On a finished workout that was a different kind of activity than its planned session. First the planned kind, then the kind that was done, as in: Planned: Run · Done: Walk."
        )
    }

    /// The name for a planned session's kind, from the server's code. A code
    /// the app doesn't know is shown as it came.
    private static func plannedActivityName(_ code: String) -> String {
        switch code.lowercased() {
        case "running": return String(localized: "Run", comment: "A kind of workout, as a noun: a run.")
        case "walking": return String(localized: "Walk", comment: "A kind of workout, as a noun: a walk.")
        case "cycling": return String(localized: "Cycle", comment: "A kind of workout, as a noun: a bike ride.")
        case "hiking": return String(localized: "Hike", comment: "A kind of workout, as a noun: a hike.")
        case "swimming": return String(localized: "Swim", comment: "A kind of workout, as a noun: a swim.")
        case "strength": return String(localized: "Strength", comment: "A kind of workout: strength training.")
        default: return code
        }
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
        guard Calendar.current.isDate(scheduled, inSameDayAs: summary.startDate) else {
            // Linked across days: the weekday alone no longer says which.
            let day = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            let plannedDay = scheduled.formatted(day)
            let doneDay = summary.startDate.formatted(day)
            return String(
                localized: "Planned \(plannedDay) · done \(doneDay)",
                comment: "On a finished workout counted for a session planned on another day. First the planned day, then the day it was done, as in: Planned Mon 3 Aug · done Wed 5 Aug."
            )
        }
        let planned = scheduled.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        let actual = summary.startDate.formatted(.dateTime.hour().minute())
        return String(
            localized: "Planned \(planned) · ran \(actual)",
            comment: "On a finished workout: when its session was planned and when it started. First a weekday and time, then a time, as in: Planned Mon 08:00 · ran 08:14."
        )
    }

    /// The colour goes by the server's status code, never by the words shown
    /// for it.
    private func statusChipColor(_ status: String) -> Color {
        switch status {
        case "completed": return LB.green
        case "skipped": return LB.textMuted
        case "pending", "scheduled", "queued": return LB.blue
        default: return LB.textSecondary
        }
    }

    /// The words for a planned session's status, from the same code. One the
    /// app doesn't know is shown as it came.
    private func statusChipLabel(_ status: String) -> String {
        switch status {
        case "completed":
            return String(localized: "Completed", comment: "Status of a planned session: done.")
        case "skipped":
            return String(localized: "Skipped", comment: "Status of a planned session: the athlete chose not to do it.")
        case "pending":
            return String(localized: "Pending", comment: "Status of a planned session: on the server, not yet picked up by the phone.")
        case "scheduled":
            return String(localized: "Scheduled", comment: "Status of a planned session: it has a day and is waiting to be done.")
        case "queued":
            return String(localized: "Queued", comment: "Status of a planned session: waiting to be sent to the watch.")
        case "fetched":
            return String(localized: "Fetched", comment: "Status of a planned session: the phone has picked it up from the server.")
        case "synced":
            return String(localized: "Synced", comment: "Status of a planned session: it is on the watch.")
        default:
            return status
        }
    }

    // MARK: Header

    /// The planned session's name for a workout that counts for one, as on the
    /// picture to share: "Tempo 6 km" says more than "Run". Not for one that
    /// was swapped for another kind of activity.
    private var title: String { sessionTitle ?? summary.activityName }

    private var sessionTitle: String? {
        guard let item = context?.queueItem, let name = item.title, !name.isEmpty,
              item.activityType == nil || item.activityType == summary.activityType
        else { return nil }
        return name
    }

    private var titleHeader: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(title)
                .font(.lbDisplay(.title, .bold))
                .tracking(-0.6)
                .foregroundStyle(LB.textPrimary)
            Text(metaLine)
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
            if let weather = RunWeather(metadata: detailed?.metadata) {
                Text(weather.line())
                    .textCase(.uppercase)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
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

    /// The workout in numbers.
    @ViewBuilder
    private func figures(_ d: DetailedWorkout) -> some View {
        statSection(d)
        afterWorkoutTiles(d)
    }

    /// The workout over its course: where, how hard, how fast.
    @ViewBuilder
    private func traces(_ d: DetailedWorkout) -> some View {
        if let route = d.route, route.count > 1 {
            LBDetailSection(title: "Route", trailing: routeTrailing(d), fill: LB.surfaceSunken) {
                RouteExplorerLink(workout: d, route: route, workoutManager: workoutManager)
            }
        }

        if let sameRoute, !sameRoute.earlier.isEmpty {
            SameRouteSection(runs: sameRoute, units: units, workoutManager: workoutManager)
        }

        if let hr = d.heartRate, let heartRate {
            LBDetailSection(title: "Heart rate", trailing: hrTrailing(hr)) {
                LBHeartRateZones(profile: heartRate)
            }
        }

        if let intervals {
            LBDetailSection(title: String(
                localized: "Step by step",
                comment: "Section title on a finished run: each step of its planned session, planned against run."
            )) {
                LBIntervalResults(results: intervals)
            }
        }

        if let splits = SplitTable(d, units: units) {
            LBDetailSection(title: units == .imperial ? "1 mile splits" : "1 km splits", trailing: splitsTrailing(splits)) {
                LBSplitsList(table: splits, units: units)
            }
        }

        if let form {
            RunFormSection(form: form, units: units)
        }
    }

    // MARK: Stat grid + effort gauge (equal-height row)

    /// `label` is already in the reader's language: `LBStatTile` shows a
    /// `String` as it stands.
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
            specs.append(StatSpec(label: String(localized: "Distance"), value: units.distanceNumber(meters: dist), unit: units.distanceUnit))
        }
        specs.append(StatSpec(label: String(localized: "Duration"), value: formatDuration(d.duration)))
        if let dist = d.totalDistance, dist > 0 {
            specs.append(StatSpec(label: String(localized: "Avg pace", comment: "Label over a workout's average pace, kept short."),
                                  value: paceValue(duration: d.duration, distance: dist),
                                  unit: units.paceUnit, accent: true))
        }
        if let hr = avgHR(d) {
            specs.append(StatSpec(
                label: String(localized: "Avg HR", comment: "Label over a workout's average heart rate, kept short."),
                value: "\(hr)", unit: UnitLabel.bpm))
        }
        return specs
    }

    @ViewBuilder
    private func statSection(_ d: DetailedWorkout) -> some View {
        let specs = statSpecs(d)
        if let effort = d.effortScore ?? d.estimatedEffortScore {
            // Stat rows stretch to match the (taller) gauge so the bottoms
            // align. In large type the two need a row each.
            let wide = textSize > .large
            let layout = wide
                ? AnyLayout(VStackLayout(spacing: LB.Space.md))
                : AnyLayout(HStackLayout(alignment: .top, spacing: LB.Space.md))
            layout {
                statColumn(specs, stretch: !wide)
                LBEffortGauge(score: effort,
                              estimated: d.effortScore == nil,
                              zone: effortZone(d),
                              wide: wide)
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
            specs.append(StatSpec(
                label: String(localized: "HR drop 1 min", comment: "Label over how far heart rate fell in the first minute after a workout, kept short."),
                value: "\(recovery.dropAfterOneMinute)", unit: UnitLabel.bpm))
            if let two = recovery.dropAfterTwoMinutes {
                specs.append(StatSpec(
                    label: String(localized: "HR drop 2 min", comment: "Label over how far heart rate fell in the two minutes after a workout, kept short."),
                    value: "\(two)", unit: UnitLabel.bpm))
            }
        }
        if let vo2Max = d.vo2Max {
            specs.append(StatSpec(label: String(localized: "VO2 max"), value: vo2Max.formatted(decimals: 1)))
        }
        return specs
    }

    @ViewBuilder
    private func afterWorkoutTiles(_ d: DetailedWorkout) -> some View {
        let specs = afterWorkoutSpecs(d)
        if textSize.isAccessibilitySize, specs.count > 2 {
            // Three across cut the two labels off at the same letter.
            statColumn(specs, stretch: false)
        } else if !specs.isEmpty {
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
            specs.append(StatSpec(label: String(localized: "Distance"), value: units.distanceNumber(meters: distance), unit: units.distanceUnit))
        }
        specs.append(StatSpec(label: String(localized: "Duration"), value: formatDuration(summary.duration)))
        if let distance = summary.distance, distance > 0 {
            specs.append(StatSpec(label: String(localized: "Avg pace", comment: "Label over a workout's average pace, kept short."),
                                  value: paceValue(duration: summary.duration, distance: distance),
                                  unit: units.paceUnit, accent: true))
        }
        return statColumn(specs, stretch: false)
    }

    // MARK: Derived strings

    private var metaLine: String {
        let kind = summary.activityName.localizedUppercase
        let date = summary.startDate.formatted(.dateTime.day().month(.abbreviated).year()).localizedUppercase
        let time = summary.startDate.formatted(.dateTime.hour().minute())
        return "\(kind) · \(date) · \(time)"
    }

    private func avgHR(_ d: DetailedWorkout) -> Int? {
        d.heartRate?.averageHeartRate
    }

    /// The zone the average heart rate falls in, by the same zones as the
    /// heart-rate card.
    private func effortZone(_ d: DetailedWorkout) -> LBEffortZone? {
        guard let heartRate, let avg = avgHR(d) else { return nil }
        let zone = heartRate.zones.zone(for: Double(avg))
        let zoneNumber = String(localized: "Zone \(zone)", comment: "A heart-rate zone by its number, 1 to 5.")
        return LBEffortZone(
            type: zone <= 3
                ? String(localized: "Aerobic", comment: "Kind of effort a workout mostly was, by heart rate.")
                : String(localized: "Anaerobic", comment: "Kind of effort a workout mostly was, by heart rate."),
            detail: "\(zoneNumber) · \(HeartRateZones.name(zone: zone))",
            color: LB.zone(zone)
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
        return String(
            localized: "\(avg) avg · \(mx) max",
            comment: "Beside the heart-rate chart of a workout: the average and the highest heart rate in beats per minute, kept short."
        )
    }

    private func splitsTrailing(_ splits: SplitTable) -> String {
        guard let average = splits.averagePace else { return "" }
        return String(
            localized: "avg \(units.paceNumber(secondsPerKm: average))",
            comment: "Beside a workout's splits, per kilometer or per mile: their average pace, kept short, as in: avg 5:42."
        )
    }

    private var extractionCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Extraction", comment: "Label of a row: reading a workout out of Apple Health and sending it to the server.")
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
                Text("Sent \(date.formatted(date: .omitted, time: .shortened))",
                     comment: "A workout was sent to the server. The placeholder is the time of day it was sent.")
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
                .lbLineTarget()
            }
            .buttonStyle(.plain)
        }
    }

    private var isSent: Bool {
        if case .sent = status { return true }
        return false
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        DurationText.exact(seconds)
    }

    private func paceValue(duration: TimeInterval, distance: Double) -> String {
        units.paceNumber(duration: duration, meters: distance)
    }
}
