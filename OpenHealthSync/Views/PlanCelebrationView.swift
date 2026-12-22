//
//  PlanCelebrationView.swift
//  OpenHealthSync
//
//  Plan wrap-up flow: a banner that appears when the server marks a plan
//  finishable, and the celebration sheet that confirms completion with an
//  optional 1–5 rating + free-text feedback. The feedback lands server-side
//  as a plan note the coach LLM reads when shaping the next block.
//

import SwiftUI
import UIKit

// MARK: - Banner

/// Compact call-to-action shown on the training tab while a plan is
/// finishable. Passive by design: it persists until the plan is actually
/// completed (from any surface), and tapping it opens the celebration sheet.
struct PlanCompletionBanner: View {
    let plan: TrainingPlan
    var scheduleManager: WorkoutScheduleManager

    var body: some View {
        Button {
            scheduleManager.presentCelebration(for: plan)
        } label: {
            HStack(spacing: LB.Space.md) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(LB.accent)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accentTint())
                    )

                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    Text("\(plan.name) is wrapped", comment: "Banner when a plan has run its course. The placeholder is the plan's name.")
                        .font(.lbDisplay(.subheadline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .lineLimit(2)
                    Text("Tap to celebrate and close it out")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LB.textTertiary)
            }
            .padding(LB.Space.lg)
            .lbCard(border: LB.accent.opacity(0.35))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Celebration Sheet

struct PlanCelebrationSheet: View {
    let plan: TrainingPlan
    var scheduleManager: WorkoutScheduleManager

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase {
        case form
        case submitting
        case done(nextPlan: TrainingPlan?)
    }

    @State private var phase: Phase = .form
    @State private var rating = 0
    @State private var feedback = ""
    @State private var errorMessage: String?
    @State private var didComplete = false
    /// Another surface (dashboard / coach) completed the plan first — the
    /// only action left is closing the sheet.
    @State private var conflicted = false
    @State private var trophyShown = false
    @State private var showingSummary = false

    /// All queued runs retired vs. the window lapsing with runs left over —
    /// the latter is framed as "wrap up", not a perfect score.
    private var isCleanFinish: Bool {
        guard let progress = plan.progress, progress.runsTotal > 0 else { return true }
        return progress.runsRemaining == 0
    }

    private var isSubmitting: Bool {
        if case .submitting = phase { return true }
        return false
    }

    var body: some View {
        ZStack {
            LB.bg.ignoresSafeArea()

            switch phase {
            case .form, .submitting:
                form
            case .done(let nextPlan):
                doneView(nextPlan: nextPlan)
            }
        }
        .interactiveDismissDisabled(isSubmitting)
        .onDisappear {
            if !didComplete && !conflicted {
                scheduleManager.snoozeCelebration(for: plan.id)
            }
        }
    }

    // MARK: Form

    private var form: some View {
        ScrollView {
            VStack(spacing: 0) {
                trophy
                    .padding(.top, LB.Space.xxl)
                    .padding(.bottom, LB.Space.xl)

                Text(isCleanFinish ? "Plan complete!" : "Time to wrap up")
                    .font(.lbDisplay(.title, .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(LB.textPrimary)

                Text(plan.name)
                    .font(.lbBody(.body))
                    .foregroundStyle(LB.textSecondary)
                    .padding(.top, LB.Space.xs)

                statsRow
                    .padding(.top, LB.Space.xl)

                if !conflicted {
                    starRating
                        .padding(.top, LB.Space.xl)

                    feedbackField
                        .padding(.top, LB.Space.lg)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.amber)
                        .multilineTextAlignment(.center)
                        .padding(.top, LB.Space.lg)
                }

                buttons
                    .padding(.top, LB.Space.xl)
                    .padding(.bottom, LB.Space.xl)
            }
            .padding(.horizontal, LB.Space.xl)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.6)) {
                trophyShown = true
            }
        }
    }

    private var trophy: some View {
        Image(systemName: "trophy.fill")
            .font(.system(size: 44))
            .foregroundStyle(LB.accent)
            .frame(width: 96, height: 96)
            .background(Circle().fill(LB.accentTint()))
            .overlay(Circle().strokeBorder(LB.accent.opacity(0.35), lineWidth: 1))
            .lbGlow(LB.accent, radius: 24)
            .scaleEffect(trophyShown ? 1 : 0.4)
            .opacity(trophyShown ? 1 : 0)
    }

    private var statsRow: some View {
        HStack(spacing: LB.Space.sm) {
            if let progress = plan.progress, progress.runsTotal > 0 {
                statBlock(
                    value: "\(progress.runsCompleted)",
                    label: String(localized: "Sessions", comment: "Label under a number: the sessions done in a plan.")
                )
                if progress.runsSkipped > 0 {
                    statBlock(
                        value: "\(progress.runsSkipped)",
                        // Its own key: "Skipped" elsewhere describes one session.
                        label: String(localized: "plan.skipped", defaultValue: "Skipped",
                                      comment: "Label under a number: how many of a plan's sessions were skipped.")
                    )
                }
            }
            if let weeks = plan.totalWeeks {
                // The label stands under the number rather than in a sentence
                // with it, so the two forms are two texts picked by the count.
                statBlock(
                    value: "\(weeks)",
                    label: weeks == 1
                        ? String(localized: "Week", comment: "Label under the number 1: a plan that lasted one week.")
                        : String(localized: "Weeks", comment: "Label under a number: how many weeks a plan lasted.")
                )
            }
        }
    }

    private func statBlock(value: String, label: String) -> some View {
        VStack(spacing: LB.Space.xs) {
            Text(value)
                .font(.lbMono(.metric, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text(label)
                .textCase(.uppercase)
                .font(.lbBody(.caption, .semibold))
                .tracking(0.5)
                .foregroundStyle(LB.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.md)
        .padding(.horizontal, LB.Space.xs)
        .lbCard(fill: LB.surfaceAlt, radius: LB.Radius.inner)
        .accessibilityElement(children: .combine)
    }

    private var starRating: some View {
        VStack(spacing: LB.Space.sm) {
            Text("How was this block?", comment: "Above the star rating when a plan is wrapped up. A block is a training plan.")
                .textCase(.uppercase)
                .font(.lbBody(.caption, .semibold))
                .tracking(0.6)
                .foregroundStyle(LB.textTertiary)

            HStack(spacing: LB.Space.md) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        // Tapping the current rating clears it — both fields
                        // are optional, a bare completion is valid.
                        rating = (rating == star) ? 0 : star
                    } label: {
                        Image(systemName: star <= rating ? "star.fill" : "star")
                            .font(.system(size: 28))
                            .foregroundStyle(star <= rating ? LB.accent : LB.textMuted)
                            .lbTapTarget(32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(star) of \(5)")
                    .accessibilityAddTraits(star == rating ? .isSelected : [])
                }
            }
        }
    }

    private var feedbackField: some View {
        TextField(
            // No title. A plain string, so nothing empty lands in the catalog.
            "" as String,
            text: $feedback,
            prompt: Text("What worked, what didn't? Your coach reads this when shaping the next block.")
                .font(.lbBody(.body))
                .foregroundStyle(LB.textMuted),
            axis: .vertical
        )
        .font(.lbBody(.body))
        .foregroundStyle(LB.textPrimary)
        .lineLimit(3...6)
        .padding(LB.Space.lg)
        .lbCard(fill: LB.surfaceAlt, radius: LB.Radius.inner)
    }

    private var buttons: some View {
        VStack(spacing: LB.Space.md) {
            if conflicted {
                Button {
                    dismiss()
                } label: {
                    Text("Close")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, LB.Space.lg)
                        .lbCard(fill: LB.surfaceTile, radius: LB.Radius.inner)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    submit()
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView().tint(LB.onAccent)
                        } else {
                            Text("Complete Plan")
                                .font(.lbBody(.body, .semibold))
                        }
                    }
                    .foregroundStyle(LB.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, LB.Space.lg)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accent)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)

                Button {
                    dismiss()
                } label: {
                    Text("Not now")
                        .font(.lbBody(.body, .medium))
                        .foregroundStyle(LB.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, LB.Space.md)
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)
            }
        }
    }

    // MARK: Done

    private func doneView(nextPlan: TrainingPlan?) -> some View {
        VStack(spacing: 0) {
            Spacer()

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 52))
                .foregroundStyle(LB.green)
                .lbGlow(LB.green, radius: 20)
                .padding(.bottom, LB.Space.xl)

            Text("That's a wrap")
                .font(.lbDisplay(.title, .semibold))
                .tracking(-0.4)
                .foregroundStyle(LB.textPrimary)

            Text("\(plan.name) is in the books.", comment: "After a plan is marked complete. The placeholder is the plan's name.")
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
                .padding(.top, LB.Space.xs)

            Group {
                if let nextPlan {
                    nextUpCard(nextPlan)
                } else {
                    nudgeCard
                }
            }
            .padding(.top, LB.Space.xxl)

            if rating > 0 || !feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label("Your feedback is saved for the coach.", systemImage: "checkmark.circle")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
                    .padding(.top, LB.Space.lg)
            }

            Spacer()

            // Only a running plan has a summary (see `hasSummary`).
            if plan.isRunning {
                Button {
                    showingSummary = true
                } label: {
                    Text("See how it went", comment: "Button after a plan is marked complete: opens the plan's summary, with its figures and goals.")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, LB.Space.lg)
                        .lbCard(fill: LB.surfaceTile, radius: LB.Radius.inner)
                }
                .buttonStyle(.plain)
                .padding(.bottom, LB.Space.md)
            }

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, LB.Space.lg)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accent)
                    )
            }
            .buttonStyle(.plain)
            .padding(.bottom, LB.Space.xl)
        }
        .padding(.horizontal, LB.Space.xl)
        .sheet(isPresented: $showingSummary) {
            NavigationStack {
                PlanSummaryView(plan: plan, scheduleManager: scheduleManager)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showingSummary = false }
                        }
                    }
            }
        }
    }

    private func nextUpCard(_ next: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text("Next up", comment: "Heading above the plan that follows the one just completed.")
                .textCase(.uppercase)
                .font(.lbBody(.caption, .semibold))
                .tracking(0.6)
                .foregroundStyle(LB.accent)
            Text(next.name)
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
            if let start = next.start {
                Text(start > Date()
                     ? "Starts \(PlanFormat.medium.string(from: start))"
                     : "Already underway")
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(LB.Space.lg)
        .lbCard(fill: LB.surfaceAlt, border: LB.accent.opacity(0.25))
    }

    private var nudgeCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Label("What's next?", systemImage: "bubble.left.and.bubble.right")
                .font(.lbBody(.body, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text(nothingLinedUp)
                .font(.lbBody(.body))
                .foregroundStyle(LB.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(LB.Space.lg)
        .lbCard(fill: LB.surfaceAlt)
    }

    /// One sentence per kind of plan: the activity is a code from the server,
    /// and a code dropped into a sentence can't be translated. A kind not
    /// listed here gets the sentence without one.
    private var nothingLinedUp: String {
        switch plan.activityType.lowercased() {
        case "running", "run":
            String(localized: "No running plan lined up yet — start a conversation with your coach to shape the next block.")
        case "strength":
            String(localized: "No strength plan lined up yet — start a conversation with your coach to shape the next block.")
        case "cycling":
            String(localized: "No cycling plan lined up yet — start a conversation with your coach to shape the next block.")
        default:
            String(localized: "No plan lined up yet — start a conversation with your coach to shape the next block.")
        }
    }

    // MARK: Submit

    private func submit() {
        phase = .submitting
        errorMessage = nil
        Task {
            let trimmed = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                let next = try await scheduleManager.completePlan(
                    plan,
                    feedback: trimmed.isEmpty ? nil : trimmed,
                    rating: rating == 0 ? nil : rating
                )
                didComplete = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8)) {
                    phase = .done(nextPlan: next)
                }
            } catch WorkoutAPIError.planNotActive {
                // Someone completed it via the dashboard or the coach first.
                // Refresh so the banner drops, and leave only "Close".
                conflicted = true
                errorMessage = WorkoutAPIError.planNotActive.errorDescription
                phase = .form
                await scheduleManager.loadActivePlan()
            } catch {
                errorMessage = error.localizedDescription
                phase = .form
            }
        }
    }
}
