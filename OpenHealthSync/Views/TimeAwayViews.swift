//
//  TimeAwayViews.swift
//  OpenHealthSync
//
//  Telling ahead of time about days away. The card on the Training tab leads
//  to a sheet with the first and the last day, and the runs planned in
//  between: keep, move or skip each, all saved in one go. The same sheet
//  opens for days already told about, to decide about the runs still on them
//  or to remove the days.
//

import SwiftUI
import SwiftData
import WorkoutKit
import os

// MARK: - Training tab card

struct TimeAwayCard: View {
    @Environment(TimeAwayStore.self) private var store
    @Environment(\.hasServer) private var hasServer
    @State private var opened: Opened?

    /// Without a plan there is nothing to settle, but days told about before
    /// can still be seen and removed.
    static func isShown(_ schedule: WorkoutScheduleManager, _ store: TimeAwayStore) -> Bool {
        schedule.activePlan != nil || schedule.activeStrengthPlan != nil || !schedule.upcomingWorkouts.isEmpty || !store.ahead.isEmpty
    }

    private enum Opened: Identifiable {
        case new
        case existing(TimeAway)

        var id: String {
            switch self {
            case .new: return "new"
            case .existing(let away): return away.id
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(store.ahead) { away in
                row(title: Text(verbatim: away.title), detail: away.text.map { Text(verbatim: $0) }, icon: "suitcase.fill") {
                    opened = .existing(away)
                }
                Rectangle()
                    .fill(LB.line)
                    .frame(height: 1)
                    .padding(.leading, LB.Space.lg)
            }
            row(
                title: Text("Plan time away", comment: "Row on the Training tab, and the title of the screen it opens: telling ahead of time that you will be away, on holiday or for work."),
                // Without a server the coach hears of it when the athlete
                // next takes an update along.
                detail: hasServer
                    ? Text("Settle the runs on those days and let your coach know")
                    : Text("Settle the runs on those days and tell your coach in your next update"),
                icon: "suitcase"
            ) {
                opened = .new
            }
        }
        .cardStyle()
        .sheet(item: $opened) { opened in
            switch opened {
            case .new: TimeAwaySheet()
            case .existing(let away): TimeAwaySheet(existing: away)
            }
        }
    }

    private func row(title: Text, detail: Text?, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: LB.Space.md) {
                Image(systemName: icon)
                    .font(.lbBody(.body))
                    .foregroundStyle(LB.accent)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: LB.Space.xxs) {
                    title
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    detail?
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                        .lineLimit(3)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(LB.Space.lg)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - The sheet

struct TimeAwaySheet: View {
    /// Nil tells about new days.
    let existing: TimeAway?

    @Environment(TimeAwayStore.self) private var store
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hasServer) private var hasServer

    @State private var first: Date
    @State private var last: Date
    @State private var canRun: Bool
    @State private var text: String
    /// Stays the same however often saving is tried.
    @State private var token: String
    @State private var agenda: AwayAgenda?
    @State private var loadFailed = false
    @State private var choices: [UUID: AwayChoice] = [:]
    @State private var changes: AwayChanges
    @State private var isSaving = false
    @State private var saveFailed = false
    /// The coach changed the plan while this was open, so nothing was sent.
    @State private var plansChanged = false
    /// Runs changed from here that a newer agenda no longer has on these days.
    @State private var settled: [AwaySession] = []
    /// Everything is saved, but these runs aren't on the watch on their new day.
    @State private var offWatch: [AwaySession] = []
    @State private var confirmsRemoval = false
    @State private var removalFailed = false

    private let calendar = Calendar.current

    init(existing: TimeAway? = nil, agenda: AwayAgenda? = nil) {
        self.existing = existing
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        _first = State(initialValue: existing?.first.date ?? tomorrow)
        _last = State(initialValue: existing?.last.date ?? Calendar.current.date(byAdding: .day, value: 6, to: tomorrow) ?? tomorrow)
        _canRun = State(initialValue: existing?.canRun ?? false)
        _text = State(initialValue: existing?.text ?? "")
        _token = State(initialValue: existing?.token ?? String(UUID().uuidString.prefix(8)))
        _changes = State(initialValue: AwayChanges(toldCoach: existing != nil))
        _agenda = State(initialValue: agenda)
    }

    private var away: TimeAway {
        TimeAway(first: SetbackDay(first), last: SetbackDay(last), canRun: canRun, text: text, token: token)
    }

    /// Days already told about: a second note would say the same twice.
    private var clash: TimeAway? {
        guard existing == nil, !changes.hasStarted else { return nil }
        return store.periods.first { $0.overlaps(away) }
    }

    /// The runs shown: the ones to decide about, and the ones already changed
    /// from here.
    private var sessions: [AwaySession] {
        let open = agenda?.open(from: first, to: last) ?? []
        return (open + settled.filter { gone in !open.contains { $0.id == gone.id } }).sorted { $0.date < $1.date }
    }

    private var isFinished: Bool { !offWatch.isEmpty }

    private var canSave: Bool {
        guard agenda != nil, !isSaving, clash == nil else { return false }
        return existing == nil || sessions.contains { choice(for: $0) != .keep }
    }

    var body: some View {
        NavigationStack {
            Form {
                daysSection
                if let agenda {
                    runsSection(agenda)
                } else if loadFailed {
                    LBSection {
                        Text("Couldn't load your plans. Check the connection to your server.")
                            .foregroundStyle(LB.textSecondary)
                        Button("Retry") { Task { await load() } }
                    }
                } else {
                    LBSection { ProgressView().frame(maxWidth: .infinity) }
                }
                outcomeSection
                if existing != nil { removeSection }
            }
            .lbList()
            .disabled(isSaving)
            .navigationTitle(existing.map { Text(verbatim: $0.title) } ?? Text("Plan time away"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isFinished {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        // Nothing to cancel once part of it is saved.
                        Button(changes.hasSaved || existing != nil ? "Close" : "Cancel") { dismiss() }
                            .disabled(isSaving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if isSaving {
                            ProgressView()
                        } else {
                            Button(saveFailed ? "Retry" : "Save", action: save)
                                .disabled(!canSave)
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .presentationBackground(LB.bg)
        .task {
            if agenda == nil { await load() } else { suggest() }
        }
        .onChange(of: first) { _, day in
            if last < day { last = day }
            suggest()
        }
        .onChange(of: last) { _, _ in suggest() }
        .onChange(of: canRun) { _, _ in suggest() }
    }

    // MARK: The days

    @ViewBuilder
    private var daysSection: some View {
        if existing == nil {
            let today = calendar.startOfDay(for: Date())
            let furthest = calendar.date(byAdding: .day, value: TimeAway.daysAhead, to: today) ?? today
            LBSection {
                DatePicker("First day", selection: $first, in: today...furthest, displayedComponents: .date)
                DatePicker("Last day", selection: $last, in: min(first, furthest)...furthest, displayedComponents: .date)
                Toggle("I can run there", isOn: $canRun)
                TextField("Where you'll be (optional)", text: $text, axis: .vertical)
                    .lineLimit(1...4)
            } footer: {
                if let clash {
                    Text("You already told your coach about \(clash.dates). To change the dates, remove those days on the Training tab and add them again.", comment: "Under the dates of new time away that overlap with days told about before. The placeholder is those dates, as '3 – 10 Jan'.")
                        .foregroundStyle(LB.amber)
                } else if hasServer {
                    Text("Your coach reads this and plans around it. You can go up to a year ahead.")
                } else {
                    Text("It goes to your coach with your next update. You can go up to a year ahead.")
                }
            }
            // Once sent, or tried, the days are what the coach may have.
            .disabled(changes.hasStarted)
        } else if let text = existing?.text {
            LBSection { Text(verbatim: text) }
        }
    }

    // MARK: The runs

    @ViewBuilder
    private func runsSection(_ agenda: AwayAgenda) -> some View {
        let races = agenda.races(from: first, to: last)
        LBSection {
            ForEach(races, id: \.day) { race in
                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    Label {
                        Text(verbatim: race.name ?? String(localized: "Your race"))
                            .font(.lbBody(.body, .semibold))
                            .foregroundStyle(LB.textPrimary)
                    } icon: {
                        Image(systemName: "flag.checkered")
                            .foregroundStyle(LB.amber)
                    }
                    Text(verbatim: day(race.day))
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                    Text("A race isn't moved or skipped here. If you can't run it, talk it over with your coach.")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                }
            }
            ForEach(sessions) { session in
                row(session, in: agenda)
            }
            if sessions.isEmpty, races.isEmpty {
                Text("No runs planned on these days.")
                    .foregroundStyle(LB.textSecondary)
            }
        } header: {
            Text("Planned on these days", comment: "Heading over the runs that are planned while the athlete is away.")
        } footer: {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                if !sessions.isEmpty, !changes.hasSaved {
                    if existing == nil {
                        Text("These are suggestions: change what doesn't suit you. Nothing changes until you save.")
                    } else {
                        Text("Nothing changes until you save.")
                    }
                }
                if agenda.hasStrength(from: first, to: last) {
                    Text("There is strength training on these days too. That stays as it is: ask your coach to move it.")
                }
            }
        }
    }

    private func row(_ session: AwaySession, in agenda: AwayAgenda) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.xs) {
            Text(verbatim: session.name)
                .font(.lbBody(.body, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text(verbatim: day(session.date))
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
            if let done = changes.done[session.id] {
                Label {
                    Text(verbatim: outcome(done))
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .font(.lbBody(.secondary, .medium))
                .foregroundStyle(LB.green)
                .padding(.vertical, LB.Space.xs)
            } else {
                Picker(session.name, selection: binding(session)) {
                    Text("Keep", comment: "What to do with a run planned while the athlete is away: leave it where it is. In a menu, beside 'Skip' and 'Move to …'.").tag(AwayChoice.keep)
                    Text("Skip").tag(AwayChoice.skip)
                    ForEach(agenda.freeDays(for: session, from: first, to: last, now: Date(), taken: taken(besides: session)), id: \.self) { free in
                        Text("Move to \(day(free))", comment: "What to do with a run planned while the athlete is away. In a menu. The placeholder is a day, as 'Mon 11 Jan'.").tag(AwayChoice.move(free))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(LB.accent)
                // A change that failed may have reached the server all the
                // same, so trying again repeats it as it was.
                .disabled(changes.tried.contains(session.id))
                // A menu's own inset would set it in from the lines above.
                .padding(.leading, -LB.Space.md)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choice(for session: AwaySession) -> AwayChoice {
        choices[session.id] ?? .keep
    }

    private func binding(_ session: AwaySession) -> Binding<AwayChoice> {
        Binding(get: { choice(for: session) }, set: { choices[session.id] = $0 })
    }

    /// The days the other runs go to: two runs never end up on one.
    private func taken(besides session: AwaySession) -> Set<Date> {
        Set(sessions.compactMap { other in
            guard other.id != session.id, case .move(let day) = choice(for: other) else { return nil }
            return day
        })
    }

    private func outcome(_ choice: AwayChoice) -> String {
        switch choice {
        case .move(let to):
            return String(localized: "Moved to \(day(to))", comment: "What became of a run planned while the athlete is away. The placeholder is its new day, as 'Mon 11 Jan'.")
        case .skip, .keep:
            return MissedWorkoutAction.skip.label
        }
    }

    private func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    // MARK: What came of it

    @ViewBuilder
    private var outcomeSection: some View {
        if saveFailed {
            LBSection {
                Group {
                    if changes.hasSaved, existing == nil || !changes.done.isEmpty {
                        Text("Not everything is saved. Your coach knows about the days, and the runs with a check mark are changed. The rest still has to be saved. Trying again does nothing twice.")
                    } else {
                        Text(MissedWorkoutFeedbackSheet.unsavedMessage)
                    }
                }
                .font(.lbBody(.body))
                .foregroundStyle(LB.amber)
            }
        }
        if plansChanged {
            LBSection {
                Text("Your plans changed in the meantime. The runs above are up to date now: look them over, then save again.", comment: "On the screen for time away, when the coach changed the planned runs while it was open and Save was tapped.")
                    .font(.lbBody(.body))
                    .foregroundStyle(LB.amber)
            }
        }
        if isFinished {
            LBSection {
                ForEach(offWatch) { session in
                    Text(MissedWorkoutFeedbackSheet.offWatchMessage(moved: session.info))
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.amber)
                }
            }
        }
    }

    // MARK: Removing

    private var removeSection: some View {
        LBSection {
            Button("Remove", role: .destructive) { confirmsRemoval = true }
                .confirmationDialog("Remove this time away?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                    Button("Remove", role: .destructive, action: remove)
                } message: {
                    removalExplanation
                }
            if removalFailed {
                Text("Couldn't save. Check the connection to your server and try again.")
                    .foregroundStyle(LB.red)
            }
        } footer: {
            removalExplanation
        }
    }

    @ViewBuilder
    private var removalExplanation: some View {
        if hasServer {
            Text("Once removed, your coach no longer sees it. Runs you moved or skipped don't go back by themselves: move them again, or ask your coach.")
        } else {
            Text("Once removed, it is no longer in your next update. Runs you moved or skipped don't go back by themselves: move them again, or ask your coach.")
        }
    }

    // MARK: Doing it

    private func load() async {
        loadFailed = false
        do {
            agenda = try await readAgenda()
            suggest()
        } catch is CancellationError {
            // The sheet closed.
        } catch {
            AppLog.sync.error("Failed to load the runs for time away: \(String(describing: error), privacy: .public)")
            loadFailed = true
        }
    }

    private func readAgenda() async throws -> AwayAgenda {
        let done = Set(scheduleManager.scheduledWorkouts.filter(\.complete).map(\.plan.id))
            .union(scheduleManager.sessionLinks.keys)
        return try await store.agenda(done: done)
    }

    /// For days told about before, everything stays until the athlete says
    /// otherwise: what is still there was kept, or planned since.
    private func suggest() {
        guard let agenda, !changes.hasStarted else { return }
        plansChanged = false
        choices = suggestions(in: agenda)
    }

    private func suggestions(in agenda: AwayAgenda) -> [UUID: AwayChoice] {
        existing == nil ? agenda.suggestions(from: first, to: last, canRun: canRun, now: Date()) : [:]
    }

    /// The plans as they are now: the coach may have moved a run since the
    /// sheet opened. Returns whether what was chosen still fits them.
    private func isUpToDate() async throws -> Bool {
        let fresh = try await readAgenda()
        let done = sessions.filter { changes.done[$0.id] != nil }
        var review = fresh.review(
            choices, for: sessions.filter { changes.done[$0.id] == nil }, tried: changes.tried,
            suggested: suggestions(in: fresh), from: first, to: last, now: Date()
        )
        // One changed from here is settled, wherever it went since.
        review.changed.subtract(changes.done.keys)
        review.choices = review.choices.filter { changes.done[$0.key] == nil }
        changes.reopen(review.changed)
        settled = done + review.landed
        agenda = fresh
        choices.merge(review.choices) { $1 }
        return review.changed.isEmpty
    }

    private func save() {
        isSaving = true
        saveFailed = false
        plansChanged = false
        Task { await SyncPositions.asOnePass { await saveOnce() } }
    }

    private func saveOnce() async {
        do {
            guard try await isUpToDate() else {
                isSaving = false
                plansChanged = true
                return
            }
        } catch {
            AppLog.sync.error("Failed to read the plans before saving time away: \(String(describing: error), privacy: .public)")
            isSaving = false
            saveFailed = true
            return
        }
        // Told about on another device meanwhile: the note under the dates
        // says so.
        guard clash == nil else {
            isSaving = false
            return
        }
        let away = away
        let decided = sessions.map { (session: $0, choice: choice(for: $0)) }
        let onWatchBefore = Set(scheduleManager.scheduledWorkouts.map(\.plan.id))
        let all = await changes.carryOut(decided) {
            try await store.save(away)
        } change: { session, choice in
            try await change(session, choice, for: away)
        }
        isSaving = false
        if !changes.done.isEmpty {
            Task { await scheduleManager.refreshAfterPlanChange() }
        }
        guard all else {
            saveFailed = true
            return
        }
        offWatch = decided.map(\.session).filter { session in
            guard case .move(let day) = changes.done[session.id], onWatchBefore.contains(session.id) else { return false }
            return !WorkoutScheduleManager.isScheduled(session.id, on: day, in: scheduleManager.scheduledWorkouts)
        }
        if offWatch.isEmpty {
            Haptics.done()
            dismiss()
        }
    }

    /// The same change the "Change plans" sheet makes, with the days away as
    /// the reason. The server's list of reasons has none for it, so it goes
    /// as "other" with a note.
    private func change(_ session: AwaySession, _ choice: AwayChoice, for away: TimeAway) async throws {
        let run = session.info
        switch choice {
        case .keep:
            break
        case .skip:
            try await scheduleManager.skipUpcoming(run, reason: .other, note: away.title, modelContext: modelContext)
        case .move(let day):
            _ = try await scheduleManager.moveUpcoming(
                run, to: run.time(on: day), reason: .other, note: away.title, skipping: [], modelContext: modelContext
            )
        }
    }

    private func remove() {
        guard let existing else { return }
        isSaving = true
        removalFailed = false
        Task {
            do {
                try await store.remove(existing)
                Haptics.done()
                dismiss()
            } catch {
                removalFailed = true
            }
            isSaving = false
        }
    }
}
