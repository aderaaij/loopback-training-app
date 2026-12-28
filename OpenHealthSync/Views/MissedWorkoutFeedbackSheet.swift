//
//  MissedWorkoutFeedbackSheet.swift
//  OpenHealthSync
//
//  Bottom sheet for collecting feedback when a workout is missed, or when the
//  athlete moves or skips a run before it's due ("Change of plans").
//  Two steps: reason picker (tappable chips) + action picker.
//  Handles multi-miss batching by advancing through the queue.
//

import SwiftUI
import SwiftData
import os

// MARK: - Feedback Flow (multi-workout wrapper)

struct MissedWorkoutFeedbackFlow: View {
    /// Nil when changing an upcoming run, which the detector never lists.
    private let detector: MissedWorkoutDetector?
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @Environment(\.dismiss) private var dismiss

    @State private var queue: CheckInQueue
    private let pickingDay: Bool

    /// `pickingDay` opens the choice of a day at once, for a run that has its
    /// reason.
    init(missedWorkouts: [MissedWorkoutInfo], detector: MissedWorkoutDetector? = nil, pickingDay: Bool = false) {
        self.detector = detector
        self.pickingDay = pickingDay
        _queue = State(initialValue: CheckInQueue(missedWorkouts))
    }

    var body: some View {
        NavigationStack {
            if let workout = queue.current {
                MissedWorkoutFeedbackSheet(
                    workout: workout,
                    currentIndex: queue.position,
                    totalCount: queue.count,
                    scheduleManager: scheduleManager,
                    opensDayPicker: pickingDay,
                    onComplete: { handledWorkout in
                        // Remove from detector so banner/indicators update immediately
                        detector?.missedWorkouts.removeAll { $0.id == handledWorkout.id }
                        queue.advance()
                        if queue.current == nil { dismiss() }
                    }
                )
                // Each run starts with its own reason and note, or none.
                .id(workout.id)
            }
        }
        .interactiveDismissDisabled(false)
        .onAppear {
            detector?.isCheckingIn = true
            // The notification that asks the same.
            let asked = queue
            Task {
                await scheduleManager.notificationManager?.clearWhatNext { !asked.contains($0.id) }
            }
        }
        .onDisappear { detector?.isCheckingIn = false }
    }
}

// MARK: - Single Workout Feedback Sheet

struct MissedWorkoutFeedbackSheet: View {
    let workout: MissedWorkoutInfo
    let currentIndex: Int
    let totalCount: Int
    let scheduleManager: WorkoutScheduleManager
    var opensDayPicker = false
    let onComplete: (MissedWorkoutInfo) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(SetbackStore.self) private var setbackStore
    @Environment(\.hasServer) private var hasServer

    @State private var selectedReason: MissedWorkoutReason?
    @State private var reasonNote = ""
    /// The reason given before, on the notification or here. Its setback, if
    /// it opened one, is on record.
    @State private var reasonGiven: MissedWorkoutReason?
    @State private var didLookForReason = false
    @State private var showReschedulePicker = false
    @State private var showWorkoutPicker = false
    @State private var showAdjustConfirmation = false
    /// A change is on its way to the server; the actions are locked meanwhile.
    @State private var isSaving = false
    /// Shown under the actions when the server couldn't be told, so nothing changed.
    @State private var saveError: String?
    /// The move went through but a run it should have made room for is still on.
    @State private var partialFailure: String?
    /// The new day is saved, but the run isn't on the watch.
    @State private var isOffWatch = false

    static let unsavedMessage = String(localized: "Couldn't reach your server, so nothing changed. Try again once you're connected.")

    /// For a move the watch didn't take. The server has the new day, or gets
    /// it with the check-in, and every sync puts the runs it expects and the
    /// watch lacks back on.
    static func offWatchMessage(moved: MissedWorkoutInfo) -> String {
        String(
            localized: "The new day is saved, but \(moved.displayName) couldn't be put on your watch. Loopback tries again when it syncs with your server.",
            comment: "After moving a run to another day. The placeholder is the run's name."
        )
    }

    /// For a move that went through while a run it should have made room for
    /// is still on. One sentence for a single run and one for several: the
    /// verb and the "it" that follow the names differ between the two in
    /// most languages.
    static func partialMoveMessage(moved: MissedWorkoutInfo, stillOn: [MissedWorkoutInfo]) -> String {
        if stillOn.count == 1, let other = stillOn.first {
            return String(
                localized: "\(moved.displayName) is on its new day, but \(other.displayName) couldn't be skipped because your server was unreachable. You can skip it from its own screen.",
                comment: "After moving a run. First placeholder: the run that was moved. Second: the one run that should have been skipped to make room."
            )
        }
        let names = stillOn.map(\.displayName).formatted(.list(type: .and))
        return String(
            localized: "\(moved.displayName) is on its new day, but \(names) couldn't be skipped because your server was unreachable. You can skip them from their own screens.",
            comment: "After moving a run. First placeholder: the run that was moved. Second: the runs that should have been skipped to make room, two or more, as 'Easy 6K and Strides'."
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LB.Space.xl) {
                // Header
                headerSection

                // Done after all: no reason to give, so it sits above them.
                actionButton(
                    title: workout.isUpcoming ? "I already did this" : "I did this",
                    subtitle: "Count a workout you recorded for it",
                    icon: "link",
                    style: .secondary
                ) {
                    showWorkoutPicker = true
                }
                .disabled(isSaving)
                .padding(.horizontal, LB.Space.lg)

                // Reason picker
                reasonSection

                // Note: asked for with "Other", optional with sick or injured
                if let reason = selectedReason, reason == .other || reason.setbackKind != nil {
                    TextField(notePrompt(for: reason), text: $reasonNote, axis: .vertical)
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textPrimary)
                        .lineLimit(2...4)
                        .padding(LB.Space.md)
                        .background(
                            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).fill(LB.optionOff)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous).strokeBorder(LB.line, lineWidth: 1)
                        )
                        .padding(.horizontal, LB.Space.lg)
                }

                // The log of illness and injury is a server's.
                if hasServer, let kind = selectedReason?.setbackKind {
                    Text(setbackExplanation(for: kind))
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                        .padding(.horizontal, LB.Space.lg)
                }

                // Action buttons
                if selectedReason != nil {
                    actionSection
                }
            }
            .padding(.vertical, LB.Space.lg)
        }
        .background(LB.bg)
        .scrollContentBackground(.hidden)
        .presentationBackground(LB.bg)
        .presentationDragIndicator(.visible)
        .navigationTitle(workout.isUpcoming ? "Change plans" : "Check in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
                    .disabled(isSaving)
            }
        }
        .onAppear(perform: fillInReason)
        .sheet(isPresented: $showReschedulePicker) {
            RescheduleDatePicker(
                workout: workout,
                onConfirm: { newDate, skipping in
                    move(to: newDate, skipping: skipping)
                }
            )
        }
        .sheet(isPresented: $showWorkoutPicker) {
            WorkoutPickerSheet(session: workout) {
                onComplete(workout)
            }
        }
        .alert(
            isOffWatch ? "Moved, but not on your watch yet" : "Moved, but not everything",
            isPresented: Binding(
                get: { partialFailure != nil },
                set: { if !$0 { partialFailure = nil } }
            )
        ) {
            Button("OK") { onComplete(workout) }
        } message: {
            Text(partialFailure ?? "")
        }
        .overlay {
            if showAdjustConfirmation {
                adjustConfirmationOverlay
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            if totalCount > 1 {
                Text("\(currentIndex) of \(totalCount)", comment: "Which of several missed runs is being asked about, as '2 of 3'.")
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
                    .padding(.horizontal, LB.Space.lg)
            }

            HStack(spacing: LB.Space.md) {
                Image(systemName: workout.isUpcoming ? "calendar.badge.clock" : "exclamationmark.triangle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(workout.isUpcoming ? LB.accent : LB.amber)

                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    Text(workout.isUpcoming ? "Change of plans" : "Missed workout")
                        .font(.lbDisplay(.headline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text(verbatim: "\(workout.displayName) · \(workout.scheduledDate.formatted(.dateTime.day().month(.abbreviated)))")
                        .textCase(.uppercase)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
            }
            .padding(.horizontal, LB.Space.lg)
        }
    }

    // MARK: - Reason Picker

    private var reasonSection: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            LBSectionHeader(title: "What happened?")
                .padding(.horizontal, LB.Space.lg)

            FlowLayout(spacing: LB.Space.sm) {
                ForEach(MissedWorkoutReason.allCases) { reason in
                    ReasonChip(
                        reason: reason,
                        isSelected: selectedReason == reason
                    ) {
                        withAnimation(LB.Motion.settle) {
                            selectedReason = reason
                            if reason != .other && reason.setbackKind == nil {
                                reasonNote = ""
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, LB.Space.lg)
        }
    }

    // MARK: - Action Section

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            LBSectionHeader(
                title: String(localized: "Then what?", comment: "Heading over the choices of what to do with a run that was missed or won't go as planned, once a reason is picked.")
            )
            .padding(.horizontal, LB.Space.lg)

            VStack(spacing: LB.Space.sm) {
                actionButton(
                    title: "Reschedule",
                    subtitle: "Move to another day",
                    icon: "calendar.badge.clock",
                    style: .prominent
                ) {
                    showReschedulePicker = true
                }

                if workout.isUpcoming {
                    actionButton(
                        title: "Skip this run",
                        subtitle: "Takes it off your watch",
                        icon: "forward.fill",
                        style: .secondary
                    ) {
                        skipUpcoming()
                    }
                } else {
                    actionButton(
                        title: "Adjust plan",
                        subtitle: "We'll bring this up next time you review your plan",
                        icon: "arrow.triangle.branch",
                        style: .secondary
                    ) {
                        saveFeedback(action: .adjust)
                        withAnimation(LB.Motion.settle) { showAdjustConfirmation = true }
                    }

                    actionButton(
                        title: "Skip this one",
                        subtitle: "No changes needed",
                        icon: "forward.fill",
                        style: .secondary
                    ) {
                        saveFeedback(action: .skip)
                        Haptics.done()
                        onComplete(workout)
                    }
                }
            }
            .disabled(isSaving)
            .padding(.horizontal, LB.Space.lg)

            if isSaving {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, LB.Space.sm)
            } else if let saveError {
                Text(saveError)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.amber)
                    .padding(.horizontal, LB.Space.lg)
                    .padding(.top, LB.Space.xs)
            }
        }
    }

    // MARK: - Adjust Confirmation Overlay

    private var adjustConfirmationOverlay: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            confirmationCard
        }
        .transition(.opacity)
    }

    private var confirmationCard: some View {
        VStack(spacing: LB.Space.lg) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(LB.green)
            Text("Got it")
                .font(.lbDisplay(.headline, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text("We'll bring this up next time you review your plan.")
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(LB.Space.xxl)
        .background(
            RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous).fill(LB.surfaceAlt)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous).strokeBorder(LB.line, lineWidth: 1)
        )
        .padding(40)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .onAppear {
            Haptics.done()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                showAdjustConfirmation = false
                onComplete(workout)
            }
        }
    }

    // MARK: - Save

    private func makeFeedback(action: MissedWorkoutAction, newDate: Date? = nil) -> WorkoutFeedback? {
        guard let reason = selectedReason else { return nil }
        return WorkoutFeedback(
            workoutId: workout.id,
            workoutName: workout.displayName,
            scheduledDate: workout.scheduledDate,
            reason: reason,
            action: action,
            reasonNote: trimmedNote(for: reason),
            newDate: newDate
        )
    }

    /// A missed run that only got its reason so far starts with it, and
    /// leaves the choice of what to do with the run.
    private func fillInReason() {
        guard !didLookForReason else { return }
        didLookForReason = true
        guard !workout.isUpcoming,
              let given = try? modelContext.fetch(FetchDescriptor<WorkoutFeedback>())
                  .latest(for: workout.id, scheduledOn: workout.scheduledDate),
              given.answer == .reasonOnly else { return }
        selectedReason = given.reason
        reasonGiven = given.reason
        reasonNote = given.reasonNote ?? ""
        if opensDayPicker { showReschedulePicker = true }
    }

    private func trimmedNote(for reason: MissedWorkoutReason) -> String? {
        reason.note(from: reasonNote)
    }

    private func notePrompt(for reason: MissedWorkoutReason) -> String {
        switch reason {
        case .sick: return String(localized: "Symptoms (optional)")
        case .injured: return String(localized: "What hurts? (optional)")
        default: return String(localized: "What happened?")
        }
    }

    private func setbackExplanation(for kind: SetbackKind) -> String {
        let day = min(SetbackDay(workout.scheduledDate), .today)
        let alreadyLogged = setbackStore.setback(kind: kind, covering: day) != nil
            || setbackStore.active.contains(where: { $0.kind == kind })
        return kind.checkInExplanation(alreadyLogged: alreadyLogged)
    }

    /// A run lost to sickness or injury opens (or extends) the setback
    /// itself, so it is on record beyond this one run.
    private func noteSetbackIfNeeded() {
        guard let reason = selectedReason, reason != reasonGiven, let kind = reason.setbackKind else { return }
        let note = trimmedNote(for: reason)
        let date = workout.scheduledDate
        let store = setbackStore
        Task { await store.noteSetback(kind: kind, on: date, note: note) }
    }

    /// Records a missed-run check-in locally and uploads it fire-and-forget;
    /// a failed upload is retried by the next refresh.
    private func saveFeedback(action: MissedWorkoutAction, newDate: Date? = nil) {
        guard let feedback = makeFeedback(action: action, newDate: newDate) else { return }
        modelContext.insert(feedback)
        // The list of missed runs is made from what is saved.
        try? modelContext.save()
        scheduleManager.feedbackSync.syncFeedback(feedback.payload, feedbackId: feedback.id, modelContext: modelContext)
        noteSetbackIfNeeded()
    }

    /// Skips a run that isn't due yet. Unlike a missed-run check-in this
    /// waits for the server: until the server knows, the watch keeps the run.
    private func skipUpcoming() {
        guard let reason = selectedReason else { return }
        isSaving = true
        saveError = nil
        Task {
            defer { isSaving = false }
            do {
                try await scheduleManager.skipUpcoming(
                    workout, reason: reason, note: trimmedNote(for: reason), modelContext: modelContext
                )
            } catch {
                AppLog.scheduling.error("Failed to skip workout \(workout.id, privacy: .public): \(String(describing: error), privacy: .public)")
                saveError = Self.unsavedMessage
                return
            }
            noteSetbackIfNeeded()
            Task { await scheduleManager.refreshAfterPlanChange() }
            Haptics.done()
            onComplete(workout)
        }
    }

    /// Moves the run, then skips whatever already sits on the new day when the
    /// athlete chose "Move & skip". A missed run moves the way it always has
    /// (locally first, uploaded fire-and-forget); an upcoming one waits for
    /// the server, like a skip.
    private func move(to newDate: Date, skipping others: [MissedWorkoutInfo]) {
        guard let reason = selectedReason else { return }
        isSaving = true
        saveError = nil
        Task {
            defer { isSaving = false }
            let stillOn: [MissedWorkoutInfo]
            if workout.isUpcoming {
                do {
                    stillOn = try await scheduleManager.moveUpcoming(
                        workout, to: newDate, reason: reason, note: trimmedNote(for: reason),
                        skipping: others, modelContext: modelContext
                    )
                } catch {
                    AppLog.scheduling.error("Failed to move workout \(workout.id, privacy: .public): \(String(describing: error), privacy: .public)")
                    saveError = Self.unsavedMessage
                    return
                }
                noteSetbackIfNeeded()
            } else {
                guard let feedback = makeFeedback(action: .move, newDate: newDate) else { return }
                modelContext.insert(feedback)
                try? modelContext.save()
                scheduleManager.feedbackSync.syncFeedback(feedback.payload, feedbackId: feedback.id, modelContext: modelContext)
                if !(await scheduleManager.rescheduleWorkout(id: workout.id, to: newDate)) {
                    AppLog.scheduling.error("Failed to reschedule workout \(workout.id, privacy: .public) to \(newDate, privacy: .public)")
                }
                noteSetbackIfNeeded()
                stillOn = await scheduleManager.skipToMakeRoom(others, for: workout, modelContext: modelContext)
            }

            if workout.isUpcoming || !others.isEmpty {
                Task { await scheduleManager.refreshAfterPlanChange() }
            }
            isOffWatch = !WorkoutScheduleManager.isScheduled(
                workout.id, on: newDate, in: scheduleManager.scheduledWorkouts
            )
            var problems: [String] = []
            if isOffWatch { problems.append(Self.offWatchMessage(moved: workout)) }
            if !stillOn.isEmpty { problems.append(Self.partialMoveMessage(moved: workout, stillOn: stillOn)) }
            if problems.isEmpty {
                Haptics.done()
                onComplete(workout)
            } else {
                partialFailure = problems.joined(separator: "\n\n")
            }
        }
    }

    // MARK: - Action Button Helper

    private enum ActionButtonStyle { case prominent, secondary }

    private func actionButton(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        icon: String,
        style: ActionButtonStyle,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: LB.Space.md) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .frame(width: 32)
                    .foregroundStyle(style == .prominent ? LB.accent : LB.textSecondary)

                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    Text(title)
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text(subtitle)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundStyle(LB.textMuted)
            }
            .padding(LB.Space.lg)
            .background(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .fill(style == .prominent ? LB.accentTint(0.10) : LB.optionOff)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .strokeBorder(style == .prominent ? LB.accent.opacity(0.35) : LB.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Reason Chip

private struct ReasonChip: View {
    let reason: MissedWorkoutReason
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: LB.Space.sm) {
                Text(reason.emoji)
                    .font(.lbBody(.body))
                Text(reason.label)
                    .font(.lbBody(.body, .semibold))
            }
            .padding(.horizontal, LB.Space.lg)
            .padding(.vertical, LB.Space.md)
            .background(
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .fill(isSelected ? LB.accentTint() : LB.optionOff)
            )
            .foregroundStyle(isSelected ? LB.accent : LB.textBright)
            .overlay {
                RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                    .strokeBorder(isSelected ? LB.accent.opacity(0.45) : LB.line, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Flow Layout

/// A simple flow layout that wraps chips to the next line when they don't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrange(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: ProposedViewSize(result.sizes[index])
            )
        }
    }

    private struct ArrangementResult {
        var positions: [CGPoint]
        var sizes: [CGSize]
        var size: CGSize
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> ArrangementResult {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var sizes: [CGSize] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            // An item wider than a whole line gets the line and wraps inside
            // it. Left at its own width it would make the layout, and with it
            // the screen it sits on, wider than what was offered.
            if size.width > maxWidth {
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            sizes.append(size)
            if currentX + size.width > maxWidth, currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            positions.append(CGPoint(x: currentX, y: currentY))
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
            totalWidth = max(totalWidth, currentX - spacing)
        }

        return ArrangementResult(
            positions: positions,
            sizes: sizes,
            size: CGSize(width: totalWidth, height: currentY + lineHeight)
        )
    }
}

// MARK: - Previews

#Preview("Feedback Sheet") {
    let workout = MissedWorkoutInfo(
        id: UUID(),
        displayName: "Easy 6K",
        scheduledDate: Calendar.current.date(byAdding: .day, value: -1, to: Date())!
    )

    NavigationStack {
        MissedWorkoutFeedbackSheet(
            workout: workout,
            currentIndex: 1,
            totalCount: 1,
            scheduleManager: WorkoutScheduleManager(apiClient: WorkoutAPIClient()),
            onComplete: { _ in }
        )
    }
    .modelContainer(for: WorkoutFeedback.self, inMemory: true)
    .environment(SetbackStore(apiClient: WorkoutAPIClient()))
}
