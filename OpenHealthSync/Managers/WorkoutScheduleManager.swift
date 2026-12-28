//
//  WorkoutScheduleManager.swift
//  OpenHealthSync
//
//  Fetches queued workout compositions from the training API and schedules
//  them on Apple Watch via WorkoutScheduler (composition→CustomWorkout
//  translation lives in WorkoutCompositionBuilder).
//

import Foundation
import HealthKit
import SwiftUI
import SwiftData
import UIKit
import WorkoutKit
import os

@MainActor
@Observable
class WorkoutScheduleManager {
    /// The watch's schedule, with two corrections. A session a workout is
    /// linked to reads as complete: WorkoutKit only completes a session that
    /// was started from the watch's own schedule. And a session taken off the
    /// watch because it was done some other way is still listed.
    private(set) var scheduledWorkouts: [ScheduledWorkoutPlan] = []
    /// The schedule exactly as WorkoutKit reports it.
    private var deviceScheduledWorkouts: [ScheduledWorkoutPlan] = []
    /// Sessions taken off the watch because a workout counts for them.
    private var retired = RetiredSessionStore()
    /// When the watch's sessions were seen open and done, to tell which
    /// workout a session was ticked off with.
    private var completionLog = WatchCompletionLog()
    /// The finished sessions the server was told of this launch.
    private var doneReports = DoneReports()
    /// Which sessions the athlete said will be on a treadmill, or not.
    private var treadmill = TreadmillSessions()
    /// Which sessions the athlete wants as a pacer on the day of a race.
    private var pacers = RacePacerSessions()
    /// The sessions whose version on the watch is being changed right now
    /// (indoors or outdoors, a pacer or its steps), and how many changes
    /// there have been: a pass that read the server before one ended must not
    /// act on what it read.
    private var changingVersion: Set<UUID> = []
    private var versionChanges = 0
    /// Whether the server gave the links this launch. Cached ones are good
    /// enough to draw with, but not to take a session off the watch, nor
    /// for an action to say that every session already has a run.
    private(set) var didFetchSessionLinks = false
    /// Planned session → the workout that counts for it, from the server.
    private(set) var sessionLinks: [UUID: UUID] = [:]
    /// Whether the links were asked for this launch, successfully or not.
    private(set) var didLoadSessionLinks = false
    /// Workouts the coach wrote an analysis of, from the same rows as the
    /// links, so as recent as they are and no further back. For a mark in
    /// lists; the workout's own screen asks the server.
    private(set) var analysedWorkoutIds: Set<UUID> = []
    /// Whether a refresh from the server is under way.
    private(set) var isRefreshing = false

    /// The last refresh the athlete asked for didn't get through, and nothing
    /// has since: what is on screen may be out of date.
    private(set) var refreshFailed = false
    var authorizationState: WorkoutScheduler.AuthorizationState = .notDetermined
    var activePlan: TrainingPlan?
    /// The active strength cycle, if any — display-only (Hevy routine markers),
    /// never scheduled to the watch. Can coexist with an active running plan.
    var activeStrengthPlan: TrainingPlan?
    var planWorkouts: [PlanWorkout] = []
    var isLoadingPlan = true
    var allPlans: [TrainingPlan] = []
    var isLoadingPlans = false
    /// The last attempt to read every plan failed, so an empty list says
    /// nothing about whether there are any.
    private(set) var plansLoadFailed = false
    /// Merged run + strength agenda from /api/schedule/calendar.
    var calendarEntries: [CalendarEntry] = []
    /// The plan the celebration sheet is showing (nil = no sheet). Set by a
    /// banner tap or by the post-sync auto-check.
    var celebrationPlan: TrainingPlan?
    /// Every active plan from the last fetch. `activePlan`/`activeStrengthPlan`
    /// keep one per activity type for the hero cards, but finishable detection
    /// must scan all of them: the coach creates follow-up blocks as `active`
    /// before they start, so a wrapped plan and its successor coexist.
    private(set) var activePlans: [TrainingPlan] = []
    /// Whether the plans have been read this launch, from the cache or the
    /// server. Until they have, an empty list means "not known yet".
    private(set) var didLoadActivePlans = false

    /// Plans whose auto-presented celebration was dismissed this session.
    /// The banner keeps showing (the server's `finishable` flag persists until
    /// someone completes the plan) — this only stops the sheet re-popping
    /// uninvited.
    private var celebrationSnoozedIds: Set<UUID> = []

    private let apiClient: WorkoutAPIClient
    /// Changes to one session, one at a time.
    private let sessionTurns = SessionTurns()
    /// Refreshes and automatic checks, one at a time: two at once would each
    /// take the same edit and put its session on the watch.
    private var passes = SyncTurns()
    /// Uploads missed-workout feedback; owned here so views reach it through
    /// the manager they already hold.
    let feedbackSync: FeedbackSyncService
    /// Posts the "you finished {plan}" local notification when a plan turns
    /// finishable during a background wake. Set once at app init.
    weak var notificationManager: NotificationManager?
    /// Compares a run with its session when the link between them changes.
    weak var runCheckIns: RunCheckInStore?
    /// Sends the runs the server hasn't had, before an edit of the coach's
    /// changes the session one of them was run from. Set once at app init.
    weak var workoutManager: WorkoutManager?
    /// Mirrors the next runs to the Home Screen widget.
    weak var nextRunWidget: NextRunWidgetWriter?
    /// Sets the reminders of planned sessions.
    weak var runReminders: RunReminderScheduler?
    /// Lists the missed sessions, for the banner and the app's icon.
    weak var missedWorkouts: MissedWorkoutDetector?
    /// The run a link asked for: a tap on the widget, or on the link of one
    /// of the app's events in the iOS Calendar. The Training tab opens its
    /// screen as soon as the schedule holds it.
    var requestedRunId: UUID?

    /// Maps workout plan UUIDs to the DateComponents they were scheduled at.
    /// Needed by WorkoutScheduler.remove(_:at:) to identify which workout to remove.
    private var scheduledDateMap: [UUID: DateComponents] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "scheduledDateMap"),
                  let decoded = try? JSONDecoder().decode([String: CodableDateComponents].self, from: data)
            else { return [:] }
            return decoded.reduce(into: [:]) { result, pair in
                guard let uuid = UUID(uuidString: pair.key) else { return }
                result[uuid] = pair.value.dateComponents
            }
        }
        set {
            let encodable = newValue.reduce(into: [String: CodableDateComponents]()) { result, pair in
                result[pair.key.uuidString] = CodableDateComponents(pair.value)
            }
            if let data = try? JSONEncoder().encode(encodable) {
                UserDefaults.standard.set(data, forKey: "scheduledDateMap")
            }
        }
    }

    init(apiClient: WorkoutAPIClient) {
        self.apiClient = apiClient
        self.feedbackSync = FeedbackSyncService(apiClient: apiClient, turns: sessionTurns)
    }

    /// Fallback source of truth for plan workouts whose API-supplied `scheduled_date`
    /// is null (pre ~2026-03-18 legacy queue items). Reads the locally-persisted
    /// DateComponents written at schedule time.
    func scheduledDate(for id: UUID) -> Date? {
        guard let components = scheduledDateMap[id] else { return nil }
        return Calendar.current.date(from: components)
    }

    // MARK: - Authorization

    /// Returns whether the athlete allowed it just now, so that nothing
    /// could go to the watch until this moment.
    func requestAuthorization() async -> Bool {
        let before = await WorkoutScheduler.shared.authorizationState
        let state = await WorkoutScheduler.shared.requestAuthorization()
        authorizationState = state
        return before == .notDetermined && state == .authorized
    }

    /// Planned runs the app may not put on the watch. Only while it isn't
    /// allowed to: otherwise a run is off the watch for a moment at most, on
    /// its way there or to another day.
    var runsOffWatch: [CalendarEntry] {
        guard authorizationState == .denied || authorizationState == .restricted else { return [] }
        return calendarEntries.runsOffWatch(
            scheduled: Set(scheduledWorkouts.map(\.plan.id)), done: Set(sessionLinks.keys)
        )
    }

    // MARK: - Load Scheduled Workouts

    func loadScheduledWorkouts() async {
        await SyncPositions.asOnePass { await readSchedule() }
    }

    private func readSchedule() async {
        await reconcileWatchWithLinks()
        let current = await WorkoutScheduler.shared.scheduledWorkouts
        // The athlete can change their mind in the Watch app meanwhile.
        let authorization = await WorkoutScheduler.shared.authorizationState
        guard !SyncPositions.passIsOver else { return }
        authorizationState = authorization
        deviceScheduledWorkouts = current
        completionLog.note(current)
        applySessionLinks()

        // Backfill the date map for any workouts not yet tracked (e.g. legacy workouts
        // scheduled before the date map existed).
        var map = scheduledDateMap
        var didChange = false
        for scheduled in current {
            if map[scheduled.plan.id] == nil {
                map[scheduled.plan.id] = scheduled.date
                didChange = true
            }
        }
        if didChange {
            scheduledDateMap = map
        }

        didLoadScheduledWorkouts = true
        nextRunWidget?.refresh()
        runReminders?.refresh()
        missedWorkouts?.refresh()
        await missedWorkouts?.badge?.settled()
        await syncCalendar()
    }

    /// The sessions still to do from today on, soonest first.
    var upcomingWorkouts: [ScheduledWorkoutPlan] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        func date(_ scheduled: ScheduledWorkoutPlan) -> Date {
            calendar.date(from: scheduled.date) ?? .distantFuture
        }
        return scheduledWorkouts
            .filter { !$0.complete && date($0) >= startOfToday }
            .sorted { date($0) < date($1) }
    }

    // MARK: - iOS Calendar

    /// Whether each half of the schedule has been read this launch. Until it
    /// has, an empty list means "not known yet", and syncing it would delete
    /// that half's events from the iOS Calendar only to add them back.
    private(set) var didLoadScheduledWorkouts = false
    private(set) var didLoadAgenda = false

    /// Mirrors the schedule into the iOS Calendar when the user has switched
    /// that on (Settings → Training). Cheap when nothing changed. Sessions
    /// already done are included, from the watch and from the active plan, so
    /// one that left the watch or predates the switch still gets its entry.
    /// Strength
    /// sessions come from the server; while it hasn't answered and nothing is
    /// cached, the ones already in Calendar are left as they are.
    func syncCalendar() async {
        guard CalendarSync.isEnabled, didLoadScheduledWorkouts else { return }
        await CalendarSync.shared.sync(
            items: CalendarSyncItem.items(
                scheduled: scheduledWorkouts,
                entries: calendarEntries,
                planWorkouts: planWorkouts
            ),
            strengthKnown: didLoadAgenda
        )
    }

    // MARK: - Cache-First Rendering

    private var didRestoreFromCache = false

    /// Renders the last successful server responses instantly (and offline)
    /// while the network refresh runs. One-shot per launch; live fetches
    /// overwrite whatever this restores. The cache is cleared on sign-out, so
    /// a restored payload always belongs to the signed-in account.
    private func restoreFromCache() async {
        guard !didRestoreFromCache else { return }
        didRestoreFromCache = true

        if let plans = await apiClient.cachedActivePlans() {
            // The plan and its sessions together: shown before them, its card
            // has no progress yet and grows a moment later.
            var workouts: [PlanWorkout]?
            if let plan = plans.first(where: { !$0.isStrength }) {
                workouts = await apiClient.cachedPlanWorkouts(planId: plan.id)
            }
            applyActivePlans(plans)
            if let workouts { planWorkouts = workouts }
            // A cache hit is a known state (even "no plans") — no spinner.
            isLoadingPlan = false
        }
        if let response = await apiClient.cachedScheduleCalendar() {
            calendarEntries = response.entries
            didLoadAgenda = true
        }
        if let links = await apiClient.cachedWorkoutPlanLinks() {
            setSessionLinks(from: links)
            setAnalysedWorkouts(from: links)
        }
        if let plans = await apiClient.cachedAllPlans() {
            allPlans = plans
        }
    }

    /// Whether `planWorkouts` can be gone by: empty between two answers of
    /// the server is not the same as a plan that isn't there.
    var knowsPlanWorkouts: Bool {
        didLoadActivePlans && (activePlan == nil || !planWorkouts.isEmpty)
    }

    private func applyActivePlans(_ plans: [TrainingPlan]) {
        activePlans = plans
        didLoadActivePlans = true
        activePlan = plans.first { !$0.isStrength }
        activeStrengthPlan = plans.first { $0.isStrength }
    }

    // MARK: - Active Plan

    func loadActivePlan() async {
        await restoreFromCache()
        // Show the loading state only when there's nothing to render yet —
        // with cached content on screen the refresh happens silently.
        if activePlans.isEmpty {
            isLoadingPlan = true
        }
        defer { isLoadingPlan = false }
        do {
            // A running plan and a strength cycle can both be active.
            let plans = try await apiClient.fetchActivePlans()
            let before = activePlan?.id
            applyActivePlans(plans)
            if let plan = activePlan, plan.id != before {
                // Another plan's sessions must not stand under this one when
                // its own can't be fetched.
                planWorkouts = await apiClient.cachedPlanWorkouts(planId: plan.id) ?? []
            }

            if let plan = activePlan {
                planWorkouts = try await apiClient.fetchPlanWorkouts(planId: plan.id)
            } else {
                planWorkouts = []
            }
        } catch {
            AppLog.sync.error("Failed to load active plan: \(String(describing: error), privacy: .public)")
        }

        await loadSessionLinks()
        await followRaces()
        await loadScheduleCalendar()
    }

    // MARK: - Linking Workouts to Sessions

    /// The workout that counts for a planned session, if any.
    func linkedWorkoutId(forSession id: UUID) -> UUID? {
        sessionLinks[id]
    }

    /// The name of the plan a run on the watch belongs to. Nil for a run in
    /// no plan, and for one outside the calendar the server sent (two weeks
    /// back to eight ahead).
    func planName(forSession id: UUID) -> String? {
        calendarEntries.planName(forRun: id)
    }

    /// The same, but only for a run that is not in the running plan whose
    /// card heads the Training tab: the card already names that one. Nil
    /// while that plan is still being fetched, when every run would be
    /// named for a moment and most of them lose the name again.
    func otherPlanName(forSession id: UUID) -> String? {
        guard !isLoadingPlan else { return nil }
        return calendarEntries.planName(forRun: id, unless: activePlan?.id)
    }

    /// Whether it is known which sessions a workout counts for: from this
    /// launch, or from the server's last answer when it can't be reached.
    var knowsSessionLinks: Bool {
        didFetchSessionLinks || (didLoadSessionLinks && didRestoreFromCache)
    }

    /// Makes the links known before anything judges a session missed: the
    /// last ones the server gave (also offline), then this launch's. Without
    /// them a session counted by hand looks incomplete.
    func ensureSessionLinks() async {
        await restoreFromCache()
        if !didLoadSessionLinks {
            await loadSessionLinks()
        }
    }

    /// The schedule without a word from the server, for a tap that has to be
    /// answered now: which sessions a workout counts for comes from its last
    /// answer. Nil when the phone may not read the watch's schedule, which
    /// is not the same as an empty one.
    func sessionsKnownToPhone() async -> [MissedWorkoutBadge.Session]? {
        guard await watchScheduleIsReadable() else { return nil }
        await restoreFromCache()
        await loadScheduledWorkouts()
        return missableSessions
    }

    /// The sessions the server has as skipped.
    var skippedSessions: Set<UUID> {
        MissedWorkoutBadge.skipped(in: planWorkouts, and: calendarEntries)
    }

    /// The sessions the athlete may leave out.
    var optionalSessions: Set<UUID> {
        OptionalSession.ids(in: planWorkouts, and: calendarEntries)
    }

    /// Whether one session is. For a row, which asks about its own only.
    func isOptional(session id: UUID) -> Bool {
        planWorkouts.contains { $0.id == id && $0.isOptional }
            || calendarEntries.contains { $0.queueId == id && $0.isOptionalRun }
    }

    /// The watch's schedule, as far as missed workouts are about it.
    var missableSessions: [MissedWorkoutBadge.Session] {
        let skipped = skippedSessions
        let optional = optionalSessions
        return scheduledWorkouts.map {
            MissedWorkoutBadge.Session(
                $0, isSkipped: skipped.contains($0.plan.id), isOptional: optional.contains($0.plan.id),
                calendar: .current
            )
        }
    }

    func loadSessionLinks() async {
        do {
            let links = try await apiClient.fetchWorkoutPlanLinks()
            setAnalysedWorkouts(from: links)
            let changed = setSessionLinks(from: links)
            let firstFetch = !didFetchSessionLinks
            didFetchSessionLinks = true
            if changed || firstFetch {
                // A run recorded outside the plan may now count for a session
                // the watch still offers, or have stopped counting for one.
                await loadScheduledWorkouts()
            }
        } catch {
            AppLog.sync.error("Failed to load workout plan links: \(String(describing: error), privacy: .public)")
        }
        didLoadSessionLinks = true
    }

    /// Reads the schedule again once Health has reported a workout and it
    /// has been sent: that workout may have been the next planned run, and
    /// the app may not be opened for days. What mirrors the schedule (the
    /// widget, the iOS Calendar) then moves on by itself. The links are
    /// worth a few seconds and no more: Health is waiting to hear that the
    /// app is done.
    func rereadAfterWorkoutSync() async {
        let manager = self
        _ = try? await withTimeLimit(5) { await manager.loadSessionLinks() }
        // The agenda says whether a strength session has been done, which
        // only matters to a widget that shows one.
        if NextRunStore.read()?.strength != nil {
            _ = try? await withTimeLimit(5) { await manager.loadScheduleCalendar() }
        }
        await loadScheduledWorkouts()
        await runReminders?.settled()
    }

    /// Returns whether anything changed.
    @discardableResult
    private func setSessionLinks(from links: [WorkoutPlanLink]) -> Bool {
        var map: [UUID: UUID] = [:]
        // Newest first; the server keeps one workout per session, so a
        // duplicate can only be a stale row and the newest wins.
        for link in links {
            if let session = link.planWorkoutId, map[session] == nil {
                map[session] = link.id
            }
        }
        guard map != sessionLinks else { return false }
        sessionLinks = map
        applySessionLinks()
        return true
    }

    private func setAnalysedWorkouts(from links: [WorkoutPlanLink]) {
        let ids = Set(links.filter { $0.hasAnalysis == true }.map(\.id))
        guard ids != analysedWorkoutIds else { return }
        // A reminder to ask for an analysis the coach has written since.
        notificationManager?.clearAnalysisNudges(workoutIds: ids.subtracting(analysedWorkoutIds))
        analysedWorkoutIds = ids
    }

    /// The workout's own screen found an analysis the list didn't know of
    /// yet, or the athlete removed one there.
    func noteAnalysis(onWorkout id: UUID, exists: Bool) {
        guard analysedWorkoutIds.contains(id) != exists else { return }
        if exists {
            analysedWorkoutIds.insert(id)
            notificationManager?.clearAnalysisNudges(workoutIds: [id])
        } else {
            analysedWorkoutIds.remove(id)
        }
    }

    private func applySessionLinks() {
        let onDevice = Set(deviceScheduledWorkouts.map(\.plan.id))
        let device = deviceScheduledWorkouts.map { scheduled in
            guard !scheduled.complete, sessionLinks[scheduled.plan.id] != nil else { return scheduled }
            var done = scheduled
            done.complete = true
            return done
        }
        // One the watch hadn't ticked off, and that is no longer linked,
        // reads as any session that wasn't done.
        let offWatch = retired.sessions.values
            .filter { !onDevice.contains($0.plan.id) }
            .map { session in
                var session = session
                session.complete = session.complete || sessionLinks[session.plan.id] != nil
                return session
            }
        scheduledWorkouts = device + offWatch
    }

    /// Brings the watch in line with the links. A session a workout counts
    /// for leaves the watch when it is planned for today or later, because
    /// the watch would keep offering it; it is kept in `retired` so it stays
    /// in the calendar. Earlier ones are left alone: the watch no longer
    /// offers them. A retired session that stopped counting and is still due
    /// goes back on the watch.
    private func reconcileWatchWithLinks() async {
        guard didFetchSessionLinks,
              await WorkoutScheduler.shared.authorizationState == .authorized else { return }

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        func isDue(_ scheduled: ScheduledWorkoutPlan) -> Bool {
            (calendar.date(from: scheduled.date) ?? .distantPast) >= startOfToday
        }

        let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
        for scheduled in onDevice {
            let id = scheduled.plan.id
            guard !scheduled.complete, sessionLinks[id] != nil, isDue(scheduled) else {
                // The watch has it (again), so its copy is the one to go by.
                retired.remove(id: id)
                continue
            }
            guard retired.add(scheduled) else { continue }
            await WorkoutScheduler.shared.remove(scheduled.plan, at: scheduledDateMap[id] ?? scheduled.date)
            AppLog.scheduling.info("Took session \(id, privacy: .public) off the watch: a workout counts for it")
        }

        let present = Set(onDevice.map(\.plan.id))
        for session in retired.sessions.values
        where sessionLinks[session.plan.id] == nil && isDue(session) && !present.contains(session.plan.id) {
            // With no room for it, it stays kept here and is tried again.
            guard await putOnWatch(session.plan, at: session.date) else { continue }
            retired.remove(id: session.plan.id)
            AppLog.scheduling.info("Put session \(session.plan.id, privacy: .public) back on the watch: no workout counts for it now")
        }
    }

    /// Whether this is one of our sessions: on the watch's schedule, taken
    /// off it after a workout counted for it, scheduled by this phone, or in
    /// the plan or the calendar the server sent. A plan another app put on
    /// the watch is none of these.
    func isSession(_ id: UUID) -> Bool {
        deviceScheduledWorkouts.contains { $0.plan.id == id }
            || retired.sessions[id] != nil
            || scheduledDateMap[id] != nil
            || planWorkouts.contains { $0.id == id }
            || calendarEntries.contains { $0.queueId == id }
    }

    /// The session the server already counts this workout for, if any.
    func sessionCounted(for workoutId: UUID) -> UUID? {
        sessionLinks.first { $0.value == workoutId }?.key
    }

    /// The workouts that already count for a session.
    var countedWorkoutIds: Set<UUID> {
        Set(sessionLinks.values)
    }

    /// A session the watch has ticked off and no workout counts for yet.
    struct TickedSession {
        let id: UUID
        let activity: HKWorkoutActivityType
        let window: WatchCompletionLog.Window
        /// A workout was put forward for it before.
        let wasOffered: Bool
    }

    /// The sessions the watch has ticked off without a workout counting for
    /// them: started from the watch's schedule, which offers a session for
    /// days either side of its own, so on any day and at any hour. Only
    /// those seen to go from open to done, since that is what says when.
    func tickedSessionsAwaitingWorkout() async -> [TickedSession] {
        let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
        completionLog.note(onDevice)
        return onDevice.compactMap { scheduled in
            let id = scheduled.plan.id
            guard scheduled.complete, sessionLinks[id] == nil,
                  let activity = scheduled.plan.activityType,
                  let window = completionLog.window(for: id)
            else { return nil }
            return TickedSession(id: id, activity: activity, window: window, wasOffered: completionLog.wasOffered(id))
        }
    }

    /// Remembers that a workout was put forward for a ticked session.
    func noteWorkoutOffered(forSession id: UUID) {
        completionLog.markOffered(id)
    }

    /// Counts a recorded workout for a planned session, or with a nil session
    /// stops counting it. The server decides; nothing changes here when it
    /// can't be reached. A session that is still due leaves the watch, since
    /// it has now been done, and keeps its place in the calendar.
    @discardableResult
    func setPlanLink(workoutId: UUID, sessionId: UUID?) async throws -> WorkoutContext {
        let context = try await apiClient.setWorkoutPlanLink(workoutId: workoutId, planWorkoutId: sessionId)

        // The server opened the session this workout leaves behind again.
        if let left = sessionCounted(for: workoutId), left != sessionId { doneReports.noteReopened(left) }

        var links = sessionLinks.filter { $0.value != workoutId }
        if let sessionId {
            links[sessionId] = workoutId
        }
        sessionLinks = links
        // Applies the links, and moves sessions on or off the watch for them.
        await loadScheduledWorkouts()
        // The run now counts for another session, or for none: whether it
        // matched is a new question.
        await runCheckIns?.review(workoutId: workoutId, sessionId: sessionId)

        Task { await refreshAfterPlanChange() }
        return context
    }

    // MARK: - Plan Completion (celebration flow)

    /// First active plan the server says is ready to wrap up — drives the
    /// celebration banner on the training tab. Scans every active plan, not
    /// just the hero-card ones: the finishable plan is often shadowed by its
    /// already-active successor block.
    var finishablePlan: TrainingPlan? {
        activePlans.first { $0.isFinishable }
    }

    /// Banner tap: always presents, even if the auto-check was snoozed.
    func presentCelebration(for plan: TrainingPlan) {
        celebrationPlan = plan
    }

    /// Called when the celebration sheet is dismissed without completing, so
    /// the auto-check doesn't immediately re-present it this session.
    func snoozeCelebration(for planId: UUID) {
        celebrationSnoozedIds.insert(planId)
    }

    /// Refreshes the active plans and auto-presents the celebration when one
    /// is finishable — e.g. right after syncing the workout that completed the
    /// plan's final queued run, or a plan whose window quietly lapsed.
    func checkForFinishablePlan() async {
        await loadActivePlan()
        guard let plan = finishablePlan else { return }

        // Woken in the background (HealthKit delivered the final run while
        // the app was closed): the sheet can't present, so announce with a
        // local notification. Tapping it opens the app, which lands in the
        // auto-present below on the next check.
        if UIApplication.shared.applicationState != .active {
            await notificationManager?.notifyPlanFinishable(plan)
        }

        guard celebrationPlan == nil,
              !celebrationSnoozedIds.contains(plan.id) else { return }
        celebrationPlan = plan
    }

    /// Completes a plan on the server (optionally with rating/feedback) and
    /// refreshes every plan surface. Returns the already-active follow-up plan
    /// of the same activity type, or nil when nothing is lined up.
    func completePlan(_ plan: TrainingPlan, feedback: String?, rating: Int?) async throws -> TrainingPlan? {
        let response = try await apiClient.completePlan(id: plan.id, feedback: feedback, rating: rating)
        celebrationSnoozedIds.insert(plan.id)
        notificationManager?.clearPlanFinishableNotification(planId: plan.id)
        await loadActivePlan()
        if !allPlans.isEmpty {
            await loadAllPlans()
        }
        return response.nextPlan
    }

    // MARK: - Unified Schedule Calendar

    private static let calendarDayFormatter = ScheduleDay.formatter()

    /// Refreshes the merged run + strength agenda: two weeks back (so
    /// completed strength sessions keep their ✓ on the timeline) through
    /// eight weeks ahead.
    func loadScheduleCalendar() async {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let from = calendar.date(byAdding: .day, value: -14, to: today),
              let to = calendar.date(byAdding: .day, value: 56, to: today) else { return }

        do {
            let response = try await apiClient.fetchScheduleCalendar(
                from: Self.calendarDayFormatter.string(from: from),
                to: Self.calendarDayFormatter.string(from: to)
            )
            calendarEntries = response.entries
            didLoadAgenda = true
        } catch {
            // Best-effort: keep whatever agenda we already have.
            AppLog.sync.error("Failed to load schedule calendar: \(String(describing: error), privacy: .public)")
        }
        // The agenda says which pair of shoes is planned for a run.
        nextRunWidget?.refresh()
        runReminders?.refresh()
        // And, with the plan read before it, which sessions are skipped.
        missedWorkouts?.refresh()
        await syncCalendar()
    }

    /// Fetches a plan's expanded cadence (dated sessions + conflict warnings)
    /// on demand for the plan detail screen.
    func schedule(forPlan planId: UUID) async -> PlanScheduleResponse? {
        do {
            return try await apiClient.fetchPlanSchedule(planId: planId)
        } catch {
            AppLog.sync.error("Failed to load schedule for plan \(planId, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // MARK: - Plan Summary

    /// What the summary screen showed last time, to open with.
    func cachedSummary(forPlan planId: UUID) async -> PlanSummary? {
        await apiClient.cachedPlanSummary(planId: planId)
    }

    /// How a plan went. Nil when the server has no summaries to give (one
    /// older than 0.1.44); throws when it could not be reached.
    func summary(forPlan planId: UUID) async throws -> PlanSummary? {
        try await apiClient.fetchPlanSummary(planId: planId)
    }

    /// Removes the coach's review of a plan, and takes its mark off the
    /// plan in the list.
    func deleteReview(forPlan planId: UUID) async throws {
        try await apiClient.deletePlanReview(planId: planId)
        if !allPlans.isEmpty {
            await loadAllPlans()
        }
    }

    /// Loads every plan so the plans browser can group them into
    /// upcoming / current / archived.
    func loadAllPlans() async {
        await restoreFromCache()
        isLoadingPlans = allPlans.isEmpty
        plansLoadFailed = false
        defer { isLoadingPlans = false }
        do {
            allPlans = try await apiClient.fetchAllPlans()
        } catch {
            plansLoadFailed = true
            AppLog.sync.error("Failed to load plans: \(String(describing: error), privacy: .public)")
        }
    }

    /// Fetches the workouts for a specific plan on demand (used by the plan
    /// detail view for plans other than the active one).
    func workouts(forPlan planId: UUID) async -> [PlanWorkout] {
        do {
            return try await apiClient.fetchPlanWorkouts(planId: planId)
        } catch {
            AppLog.sync.error("Failed to load workouts for plan \(planId, privacy: .public): \(String(describing: error), privacy: .public)")
            return []
        }
    }

    // MARK: - Sync Workout Inventory to Server

    /// Reports all locally-scheduled workout IDs to the server so the LLM can
    /// target them for edit/delete actions, even if they predate the queue system.
    func syncWorkoutInventory() async {
        await SyncPositions.asOnePass { await sendInventory() }
    }

    private func sendInventory() async {
        let workouts = await WorkoutScheduler.shared.scheduledWorkouts
        let inventory = workouts.map { scheduled in
            return WorkoutInventoryItem(
                id: scheduled.plan.id,
                displayName: scheduled.plan.displayTitle,
                date: Calendar.current.gregorian(scheduled.date),
                complete: scheduled.complete
            )
        }

        do {
            try await apiClient.syncInventory(inventory)

            // Safety net: mark any locally-complete workouts as completed server-side.
            // The primary completion signal is per-ingest in WorkoutManager.extractAndSend;
            // the server stamps completed_at idempotently so this double-write is safe.
            // Only those it doesn't have as completed yet: the watch keeps its
            // finished sessions, and a request for each on every sync added up.
            await restoreFromCache()
            let known = Set(planWorkouts.filter { $0.status == "completed" }.map(\.id))
                .union(calendarEntries.filter(\.completed).compactMap(\.queueId))
            for id in doneReports.toSend(done: inventory.filter(\.complete).map(\.id), completedOnServer: known) {
                guard !SyncPositions.passIsOver else { return }
                do {
                    try await apiClient.markPlanWorkoutCompleted(id: id)
                    doneReports.noteSent(id)
                } catch WorkoutAPIError.serverError(404) {
                    // Not a session of this server's, and it won't become one.
                    doneReports.noteSent(id)
                } catch {
                    AppLog.sync.info("Couldn't report session \(id, privacy: .public) as done: \(String(describing: error), privacy: .public)")
                }
            }
        } catch {
            AppLog.sync.error("Failed to sync workout inventory: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Auto Sync

    /// Lightweight check for pending queue items and actions.
    /// Runs the full refresh silently if there's work to do. With a refresh
    /// or another check under way it waits for that one instead: it does the
    /// same work.
    func autoSync(modelContext: ModelContext? = nil) async {
        await SyncPositions.asOnePass {
            await passes.runOrJoin { await self.checkForWork(modelContext: modelContext) }
        }
    }

    private func checkForWork(modelContext: ModelContext?) async {
        // Check-ins that couldn't be sent when they were given. Before the
        // schedule is read, which they change.
        if let modelContext {
            await feedbackSync.syncUnsyncedFeedback(modelContext: modelContext)
        }

        do {
            let queue = try await apiClient.fetchQueue()
            let actions = try await apiClient.fetchPendingActions()
            show(refreshFailed: false)

            if !queue.isEmpty || !actions.isEmpty {
                AppLog.sync.info("Auto-sync found \(queue.count) queued workouts, \(actions.count) pending actions")
                await refresh()
                await loadActivePlan()
            } else {
                // Nothing new, but this device may still lack runs it never
                // received (reinstall, new phone). Before the inventory, so
                // the server hears about what was restored.
                await restoreMissingWorkouts()
                // Still sync inventory to report completion status
                await syncWorkoutInventory()
                // The agenda is read by `loadActivePlan`, which every caller
                // goes on to.
            }
        } catch {
            // Silent failure — auto-sync is best-effort
            AppLog.sync.error("Auto-sync check failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Refresh from Server

    /// Waits its turn when another pass is under way, and then runs all the
    /// same: what that one read may be older than what asked for this.
    func refreshFromServer(modelContext: ModelContext? = nil) async {
        await SyncPositions.asOnePass {
            await passes.run {
                // Sync any unsynced feedback entries first
                if let modelContext {
                    await self.feedbackSync.syncUnsyncedFeedback(modelContext: modelContext)
                }
                let gotThrough = await self.refresh()
                self.show(refreshFailed: !gotThrough)
            }
        }
    }

    private func show(refreshFailed failed: Bool) {
        guard !SyncPositions.passIsOver else { return }
        refreshFailed = failed
    }

    /// One whose account is gone has nothing to say, and a state it left
    /// behind would hold up the next one.
    private func show(refreshing: Bool) {
        guard !SyncPositions.passIsOver else { return }
        isRefreshing = refreshing
    }

    /// Every loop in here and in what it calls stops once another account
    /// signs in: what it still had to do is the previous one's.
    /// False when the server couldn't be read.
    @discardableResult
    private func refresh() async -> Bool {
        show(refreshing: true)
        defer { show(refreshing: false) }
        await syncWorkoutInventory()
        await syncEditsAndDeletes()

        do {
            // Soonest first: of more sessions than the watch holds, the
            // nearest are the ones to get on.
            let queue = try await apiClient.fetchQueue()
                .sorted { $0.scheduledDate < $1.scheduledDate }

            for composition in queue {
                guard !SyncPositions.passIsOver else { return true }

                do {
                    try await scheduleOnWatch(composition)
                    // Delivered either way. One the watch had no room for
                    // is then among the sessions the restore pass expects,
                    // and that brings it once there is room.
                    try await apiClient.updateQueueItemStatus(id: composition.id, status: "synced")
                } catch {
                    AppLog.scheduling.error("Failed to schedule '\(composition.displayName, privacy: .public)': \(String(describing: error), privacy: .public)")
                }
            }

            // After the pending items, so a new run gets its place before
            // any older one is restored.
            let changed = await restoreMissingWorkouts()
            if changed > 0 {
                // The inventory went up at the start of this refresh, before
                // the restored runs existed and the skipped ones went.
                await syncWorkoutInventory()
            }

            await loadScheduledWorkouts()
            return true
        } catch {
            AppLog.sync.error("Refresh from the server failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Builds a composition's CustomWorkout and puts it on the watch under
    /// the queue item's id. False when the watch had no room for it.
    @discardableResult
    private func scheduleOnWatch(_ composition: QueuedWorkoutComposition) async throws -> Bool {
        let dateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: composition.scheduledDate
        )

        return await putOnWatch(try watchPlan(for: composition, on: dateComponents), at: dateComponents)
    }

    /// The session as it goes on the watch, where the athlete said they run
    /// it, and as a pacer where they asked for one. Its id stays the
    /// session's.
    private func watchPlan(for composition: QueuedWorkoutComposition, on day: DateComponents) throws -> WorkoutPlan {
        let workout = try WorkoutCompositionBuilder.buildCustomWorkout(
            from: composition.asRun(treadmill.choices),
            alertEvery: DistanceAlert.currentInterval(),
            paceAlert: PaceAlert.stored()
        )
        return watchPlan(of: workout, id: composition.id, on: day)
    }

    private func watchPlan(of session: CustomWorkout, id: UUID, on day: DateComponents) -> WorkoutPlan {
        pacers.version(of: session, id: id, on: day, races: knownRaces, units: .current)
    }

    /// The session as planned: what the watch has, or the steps a pacer
    /// there stands in for.
    private func plannedSession(of scheduled: ScheduledWorkoutPlan) -> CustomWorkout? {
        if case .custom(let session) = scheduled.plan.workout { return session }
        return scheduled.plan.workout.isPacer ? pacers.choices[scheduled.plan.id]?.session : nil
    }

    // MARK: - Room on the Watch

    /// How many sessions WorkoutKit holds for the app, finished ones
    /// included. It never drops one itself, and it doesn't turn one too many
    /// away either: scheduling into a full schedule throws out all of it but
    /// the earliest session and the new one. Seen on iOS 26.5, also when the
    /// session being scheduled was already there.
    private static let watchCapacity = WorkoutScheduler.maxAllowedScheduledWorkoutCount

    /// How long a session is left on the watch after its day. The watch goes
    /// on offering one for some days, and ticks it off when it is done then.
    static let daysKeptOnWatch = 14

    /// The last change that put a session on the watch. The next waits for
    /// it: two that each saw one free place would overfill the schedule.
    private var lastWatchChange: Task<Void, Never>?

    /// Puts a session on the watch, and is the only way one gets there. When
    /// the schedule is full, room is made first, see `sessionToTakeOff`. A
    /// session from weeks ago moves into `retired`, which keeps its row in
    /// the calendar; a later one that comes off is not kept, since the
    /// server still expects it and the restore pass brings it back. Records
    /// the date `remove(_:at:)` will need. False when the session didn't
    /// fit or the app isn't allowed to schedule, and then it is not on the
    /// watch.
    @discardableResult
    private func putOnWatch(_ plan: WorkoutPlan, at date: DateComponents) async -> Bool {
        let previous = lastWatchChange
        let change = Task {
            await previous?.value
            return await putOnWatchInTurn(plan, at: date)
        }
        lastWatchChange = Task { _ = await change.value }
        return await change.value
    }

    /// `putOnWatch`, once it is its turn.
    private func putOnWatchInTurn(_ plan: WorkoutPlan, at date: DateComponents) async -> Bool {
        // Waited its turn behind another change, or on the server's answer,
        // while another account signed in.
        guard !SyncPositions.passIsOver else { return false }
        let scheduler = WorkoutScheduler.shared
        // Until the athlete allows it, scheduling does nothing and the
        // schedule reads as empty.
        guard await scheduler.authorizationState == .authorized else { return false }
        var onDevice = await scheduler.scheduledWorkouts

        // Below the limit, scheduling a session that is already there
        // replaces it. In a full schedule it has to come off first.
        if onDevice.count >= Self.watchCapacity, let existing = onDevice.first(where: { $0.plan.id == plan.id }) {
            await scheduler.remove(existing.plan, at: scheduledDateMap[plan.id] ?? existing.date)
            onDevice = await scheduler.scheduledWorkouts
        }

        if onDevice.count >= Self.watchCapacity {
            guard let room = Self.sessionToTakeOff(for: date, onDevice: onDevice) else {
                AppLog.scheduling.info("No room on the watch for session \(plan.id, privacy: .public): none of the \(onDevice.count) it holds can make way")
                return false
            }
            let id = room.session.plan.id
            // Stored before it leaves the watch, or it would be lost.
            if room.keep, !retired.add(room.session) {
                return false
            }
            await scheduler.remove(room.session.plan, at: scheduledDateMap[id] ?? room.session.date)
            AppLog.scheduling.info("Took session \(id, privacy: .public) off the watch to make room: \(room.keep ? "weeks old, kept in the app" : "the furthest ahead", privacy: .public)")

            onDevice = await scheduler.scheduledWorkouts
            guard onDevice.count < Self.watchCapacity else {
                AppLog.scheduling.error("Couldn't make room on the watch for session \(plan.id, privacy: .public)")
                return false
            }
        }

        guard !SyncPositions.passIsOver else { return false }
        await scheduler.schedule(plan, at: date)
        scheduledDateMap[plan.id] = date
        return true
    }

    /// The session that leaves a full watch so that one planned for `date`
    /// fits, and whether the app keeps it. First the oldest from more than
    /// `daysKeptOnWatch` days ago, done or not: the watch no longer offers
    /// it. Failing that, for a session due today or later, the open one
    /// furthest ahead if it is later still, so the nearest sessions are the
    /// ones on the watch. Nil when the session is itself the furthest.
    static func sessionToTakeOff(
        for date: DateComponents,
        onDevice: [ScheduledWorkoutPlan],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (session: ScheduledWorkoutPlan, keep: Bool)? {
        let startOfToday = calendar.startOfDay(for: now)
        let dated = onDevice.compactMap { scheduled in
            calendar.date(from: scheduled.date).map { (session: scheduled, day: $0) }
        }

        if let cutoff = calendar.date(byAdding: .day, value: -daysKeptOnWatch, to: startOfToday),
           let oldest = dated.filter({ $0.day < cutoff }).min(by: { $0.day < $1.day }) {
            return (oldest.session, true)
        }

        guard let wanted = calendar.date(from: date), wanted >= startOfToday else { return nil }
        let furthest = dated
            .filter { !$0.session.complete && $0.day > wanted }
            .max { $0.day < $1.day }
        return furthest.map { ($0.session, false) }
    }

    // MARK: - Alert Settings

    /// The distance or pace alert setting changed (`AlertRebuild`), and the
    /// runs already on the watch are to follow; new ones pick it up as they
    /// are scheduled. The restore pass does it, now or, when the server
    /// can't be reached, with a later sync. Waits its turn behind a sync,
    /// which may do it first.
    func reapplyAlertSettings() async {
        await SyncPositions.asOnePass {
            await passes.run {
                guard AlertRebuild.owed() != nil else { return }
                await self.restoreMissingWorkouts()
            }
        }
    }

    /// Rebuilds the runs on the watch if a changed alert setting asks for
    /// it, from what the server just gave. Each run keeps the day the watch
    /// has it on. Asked for until every run was done.
    private func rebuildForAlertSettings(_ expected: [QueuedWorkoutComposition]) async {
        guard let change = AlertRebuild.owed() else { return }
        let alertEvery = DistanceAlert.currentInterval()
        let paceAlert = PaceAlert.stored()
        let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
        var rebuilt = 0
        var isComplete = true
        for composition in expected {
            guard !SyncPositions.passIsOver else { return }
            guard let current = onDevice.first(where: { $0.plan.id == composition.id }), !current.complete,
                  let workout = try? WorkoutCompositionBuilder.buildCustomWorkout(
                      from: composition.asRun(treadmill.choices),
                      alertEvery: alertEvery, paceAlert: paceAlert
                  )
            else { continue }
            if plannedSession(of: current) == workout { continue }

            let date = scheduledDateMap[composition.id] ?? current.date
            // A pacer has no alerts; the session behind it now has the new ones.
            let plan = watchPlan(of: workout, id: composition.id, on: date)
            if current.plan.workout.isPacer, !current.plan.workout.isPacedUnlike(plan.workout) { continue }
            await WorkoutScheduler.shared.remove(current.plan, at: date)
            guard await putOnWatch(plan, at: date) else {
                isComplete = false
                continue
            }
            rebuilt += 1
        }
        guard !SyncPositions.passIsOver else { return }
        if isComplete { AlertRebuild.settle(change) }
        guard rebuilt > 0 else { return }
        AppLog.scheduling.info("Rebuilt \(rebuilt) runs for the alert settings")
        await loadScheduledWorkouts()
    }

    // MARK: - Restore Missing Workouts

    /// Re-schedules delivered runs this device's watch doesn't have. The
    /// server marks a queue item `synced` once for the whole account, so after
    /// a reinstall or on a new phone the pending queue is empty while the plan
    /// still has upcoming runs, and without this the watch, calendar and
    /// "Upcoming" list stay empty. It is also what brings the later runs of
    /// a plan with more of them than the watch holds, as earlier ones make
    /// room. Nothing is confirmed back, since the items are already
    /// `synced`. The other way round, a run that was skipped without this
    /// phone leaves the watch. Returns how many runs came or went.
    @discardableResult
    func restoreMissingWorkouts() async -> Int {
        // Without WorkoutKit authorization nothing can be scheduled, and an
        // unreadable schedule would make every run look missing.
        guard await WorkoutScheduler.shared.authorizationState == .authorized else { return 0 }

        let changesBefore = versionChanges
        let expected: [QueuedWorkoutComposition]
        do {
            expected = try await apiClient.fetchScheduledQueue(from: Calendar.current.startOfDay(for: Date()))
        } catch {
            // Best-effort. A server before 0.1.14 404s here; Settings already
            // flags it as behind, and pending-queue sync is unaffected.
            AppLog.sync.error("Failed to fetch scheduled workouts for restore: \(String(describing: error), privacy: .public)")
            return 0
        }
        await alignLocations(with: expected, changesBefore: changesBefore)
        await rebuildForAlertSettings(expected)
        // First, for the room it makes.
        let removed = await takeOffSkippedElsewhere(expected: expected)

        let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
        let missing = Self.workoutsToRestore(
            expected: expected,
            // A retired session isn't missing. The server stops expecting
            // one once it is completed, which can land a moment later. One
            // that is being swapped is off the watch for a moment only.
            onDevice: Set(onDevice.map(\.plan.id)).union(retired.sessions.keys).union(changingVersion)
        )
        guard !missing.isEmpty else { return removed }

        var restored = 0
        for composition in missing {
            guard !SyncPositions.passIsOver else { return 0 }
            do {
                // Soonest first, so the first with no room ends it: the
                // watch is full of nearer sessions, and the rest wait for a
                // later sync.
                guard try await scheduleOnWatch(composition) else { break }
                restored += 1
            } catch {
                AppLog.scheduling.error("Failed to restore '\(composition.displayName, privacy: .public)': \(String(describing: error), privacy: .public)")
            }
        }
        // A plan longer than the watch holds leaves some waiting on every
        // sync; that is no change worth a reload.
        guard restored > 0 else { return removed }
        AppLog.sync.info("Restored \(restored) of \(missing.count) workouts missing from this device")
        await loadScheduledWorkouts()
        return removed + restored
    }

    /// Takes the runs off the watch that the coach, or the athlete on another
    /// phone, has skipped (`SkippedElsewhere`). The server is only asked when
    /// the watch has a run it no longer expects. Skipped no longer, a run is
    /// among the expected ones again, and is restored like any other.
    private func takeOffSkippedElsewhere(expected: [QueuedWorkoutComposition]) async -> Int {
        let sessions = SkippedElsewhere.toAskAbout(
            onWatch: await WorkoutScheduler.shared.scheduledWorkouts,
            expected: Set(expected.map(\.id)).union(sessionLinks.keys)
        )
        guard !sessions.isEmpty else { return 0 }
        return await SkippedElsewhere(
            agenda: { try await self.apiClient.fetchScheduleCalendar(from: $0, to: $1, keepsCopy: false).entries },
            sendRuns: { await self.sendRunsFirst() },
            isDone: { await self.isDone($0) },
            remove: { await self.removeWorkout(id: $0) },
            turns: sessionTurns
        ).takeOff(sessions)
    }

    /// The expected runs missing from the device, soonest first: when a plan
    /// has more than the watch holds, the nearest are the ones to get on.
    static func workoutsToRestore(
        expected: [QueuedWorkoutComposition],
        onDevice: Set<UUID>
    ) -> [QueuedWorkoutComposition] {
        expected
            .filter { !onDevice.contains($0.id) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    // MARK: - On a Treadmill

    /// Whether the session goes on a treadmill: the athlete said so, or the
    /// coach planned it indoors. Nil when the schedule doesn't have it.
    func isOnTreadmill(_ id: UUID) -> Bool? {
        if let choice = treadmill.choices[id] { return choice }
        guard let scheduled = scheduledWorkouts.first(where: { $0.plan.id == id }),
              let workout = plannedSession(of: scheduled) else { return nil }
        return workout.location == .indoor
    }

    /// Plans a run on a treadmill, or outdoors again. The server hears
    /// first, like any change to a run that isn't due yet: throws when it
    /// can't be told, and then nothing has changed, or when it isn't known
    /// whether it saved it (`SessionLocationUnclear`), and then the next sync
    /// goes by what the server has. False when the watch kept the version it
    /// had; the next sync tries again.
    func setTreadmill(_ onTreadmill: Bool, forSession id: UUID) async throws -> Bool {
        try await SyncPositions.asOnePass {
            try await sessionTurns.run(id) { try await changeLocation(onTreadmill, ofSession: id) }
        }
    }

    private func changeLocation(_ onTreadmill: Bool, ofSession id: UUID) async throws -> Bool {
        changingVersion.insert(id)
        defer {
            changingVersion.remove(id)
            versionChanges += 1
        }
        let session: QueuedWorkoutComposition
        do {
            session = try await apiClient.setSessionLocation(
                id: id, to: onTreadmill ? QueuedWorkoutComposition.indoor : QueuedWorkoutComposition.outdoor
            )
        } catch let error as SessionLocationUnclear {
            if !SyncPositions.passIsOver { treadmill.forget(id) }
            throw error
        }
        guard !SyncPositions.passIsOver else { throw CancellationError() }
        treadmill.set(id, onTreadmill)
        let onWatch = await swapOnWatch(id) { try? self.watchPlan(for: session, on: $0) }
        // The widget's snapshot carries the session for the watch app, and
        // follows the schedule.
        await loadScheduledWorkouts()
        return onWatch
    }

    /// Replaces the watch's version of a session by the one `build` gives
    /// for the day the watch has it on. Waits its turn like `putOnWatch`.
    private func swapOnWatch(_ id: UUID, for build: @escaping (DateComponents) -> WorkoutPlan?) async -> Bool {
        let previous = lastWatchChange
        let change = Task {
            await previous?.value
            guard !SyncPositions.passIsOver,
                  await WorkoutScheduler.shared.authorizationState == .authorized,
                  let current = await WorkoutScheduler.shared.scheduledWorkouts.first(where: { $0.plan.id == id }),
                  let plan = build(current.date) else { return false }
            return await SessionSwap.replace(
                with: plan, at: scheduledDateMap[id], in: WorkoutScheduler.shared
            )
        }
        lastWatchChange = Task { _ = await change.value }
        let swapped = await change.value
        if !swapped {
            AppLog.scheduling.warning("The watch kept the earlier version of session \(id, privacy: .public)")
        }
        return swapped
    }

    /// Writes the athlete's choice for a session on the server again, where
    /// an edit of the coach's, which replaces the whole session, says
    /// otherwise.
    private func noteLocation(of composition: QueuedWorkoutComposition) async {
        let wanted = composition.asRun(treadmill.choices)
        guard wanted.location != composition.location else { return }
        do {
            _ = try await apiClient.setSessionLocation(id: composition.id, to: wanted.location)
        } catch {
            AppLog.sync.info("Couldn't note where session \(composition.id, privacy: .public) is run: \(String(describing: error), privacy: .public)")
        }
    }

    /// Brings the server and the watch in line on where each run is: the
    /// server gets the athlete's choice where it doesn't have it, and a run
    /// the watch still has the other way is swapped.
    private func alignLocations(with expected: [QueuedWorkoutComposition], changesBefore: Int) async {
        // An athlete's change came in between: what was read is old.
        func isCurrent() -> Bool {
            changingVersion.isEmpty && versionChanges == changesBefore && !SyncPositions.passIsOver
        }
        guard isCurrent() else { return }
        treadmill.keep(only: Set(expected.map(\.id)))

        let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
        guard isCurrent() else { return }
        // A finished session goes on taking its name from the choice.
        pacers.keep(only: Set(expected.map(\.id)).union(onDevice.map(\.plan.id)).union(retired.sessions.keys))
        var swapped = false
        for composition in expected where composition.isRun {
            await sessionTurns.run(composition.id) {
                guard isCurrent() else { return }
                await noteLocation(of: composition)
                let wanted = composition.asRun(treadmill.choices)
                guard isCurrent(),
                      let current = onDevice.first(where: { $0.plan.id == composition.id }), !current.complete
                else { return }
                if let existing = plannedSession(of: current) {
                    guard (existing.location == .indoor) != wanted.isIndoor else { return }
                } else {
                    // A pacer this phone has no choice for has no switch
                    // either: the session goes back in its place.
                    guard current.plan.workout.isPacer else { return }
                }
                if await swapOnWatch(wanted.id, for: { try? self.watchPlan(for: wanted, on: $0) }) { swapped = true }
            }
        }
        if swapped { await loadScheduledWorkouts() }
    }

    // MARK: - A Race Day's Pacer

    /// The races of the running plans; nil while the plans haven't been read.
    private var knownRaces: [PlanRace]? {
        didLoadActivePlans ? activePlans.filter { !$0.isStrength }.flatMap(\.races) : nil
    }

    /// The pacer a session can have, or has: on the day of a race with a goal
    /// time, for a run about as long.
    func racePacer(for scheduled: ScheduledWorkoutPlan) -> RacePacer? {
        let choice = scheduled.plan.workout.isPacer ? pacers.choices[scheduled.plan.id] : nil
        return plannedSession(of: scheduled).flatMap {
            RacePacer.offered(for: $0, on: scheduled.date, among: knownRaces ?? [])
        } ?? choice.flatMap { RacePacer($0.race) }
    }

    /// Whether the planned session starts with a warm-up, which a pacer has
    /// no room for.
    func hasWarmup(_ scheduled: ScheduledWorkoutPlan) -> Bool {
        plannedSession(of: scheduled)?.warmup != nil
    }

    /// Puts the race's session on the watch as a pacer, or the planned
    /// session back. The server has no part in it, so it works without a
    /// connection. False when the watch kept what it had, and then nothing
    /// has changed.
    func setPacer(_ isOn: Bool, forSession id: UUID) async -> Bool {
        await SyncPositions.asOnePass {
            await sessionTurns.run(id) { await changePacer(isOn, ofSession: id) }
        }
    }

    private func changePacer(_ isOn: Bool, ofSession id: UUID) async -> Bool {
        changingVersion.insert(id)
        defer {
            changingVersion.remove(id)
            versionChanges += 1
        }
        let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
        guard !SyncPositions.passIsOver,
              let current = onDevice.first(where: { $0.plan.id == id }),
              let session = plannedSession(of: current) else { return false }

        let changed: Bool
        if isOn {
            guard let pacer = racePacer(for: current), pacers.set(id, race: pacer.race, planned: session) else { return false }
            changed = await swapOnWatch(id) { self.watchPlan(of: session, id: id, on: $0) }
            if !changed, !SyncPositions.passIsOver { pacers.forget(id) }
        } else {
            changed = await swapOnWatch(id) { _ in WorkoutPlan(.custom(session), id: id) }
            if changed, !SyncPositions.passIsOver { pacers.forget(id) }
        }
        await loadScheduledWorkouts()
        return changed
    }

    /// Has the paced sessions follow their races once the plans have been
    /// read: another goal time, or a race that moved to another day.
    private func followRaces() async {
        await SyncPositions.asOnePass {
            guard !pacers.choices.isEmpty,
                  await WorkoutScheduler.shared.authorizationState == .authorized else { return }
            let today = Calendar.current.startOfDay(for: Date())
            var swapped = false
            for id in pacers.choices.keys {
                await sessionTurns.run(id) {
                    let onDevice = await WorkoutScheduler.shared.scheduledWorkouts
                    // One that was run stays as it was run. The watch doesn't
                    // tick off every run, so its day counts too.
                    guard !SyncPositions.passIsOver, sessionLinks[id] == nil,
                          let current = onDevice.first(where: { $0.plan.id == id }), !current.complete,
                          let day = Calendar.current.date(from: current.date), day >= today,
                          let session = pacers.choices[id]?.session,
                          current.plan.workout.isPacedUnlike(watchPlan(of: session, id: id, on: current.date).workout)
                    else { return }
                    changingVersion.insert(id)
                    defer {
                        changingVersion.remove(id)
                        versionChanges += 1
                    }
                    if await swapOnWatch(id, for: { self.watchPlan(of: session, id: id, on: $0) }) { swapped = true }
                }
            }
            if swapped { await loadScheduledWorkouts() }
        }
    }

    // MARK: - Remove All

    func removeAll() async {
        // One on its way to the watch lands first, or it would stay.
        await lastWatchChange?.value
        await WorkoutScheduler.shared.removeAllWorkouts()
        scheduledDateMap = [:]
        retired.removeAll()
        completionLog.removeAll()
        doneReports = DoneReports()
        await loadScheduledWorkouts()
    }

    // MARK: - Another Account

    /// The session ended: what was read of its plans, agenda and links goes,
    /// so the next account doesn't open on them. What the phone keeps for the
    /// account stays, in case it signs in again.
    func reset() {
        scheduledWorkouts = []
        deviceScheduledWorkouts = []
        didLoadScheduledWorkouts = false
        sessionLinks = [:]
        didFetchSessionLinks = false
        didLoadSessionLinks = false
        analysedWorkoutIds = []
        activePlan = nil
        activeStrengthPlan = nil
        activePlans = []
        didLoadActivePlans = false
        planWorkouts = []
        isLoadingPlan = true
        allPlans = []
        plansLoadFailed = false
        calendarEntries = []
        didLoadAgenda = false
        didRestoreFromCache = false
        celebrationPlan = nil
        celebrationSnoozedIds = []
        requestedRunId = nil
        isRefreshing = false
        refreshFailed = false
        // The next account's sync must not join, or wait for, this one's.
        passes = SyncTurns()
    }

    /// Another account signed in: the sessions on the watch are the previous
    /// one's. They come off, and with them their events ahead in the iOS
    /// Calendar. The new account's own come with its first sync.
    func forgetAccount() async {
        reset()
        treadmill.removeAll()
        pacers.removeAll()
        // None of the runs on the watch stay, and the next account's are
        // built with the settings as they are.
        AlertRebuild.forget()
        await removeAll()
    }

    // MARK: - Remove Single Workout

    func removeWorkout(id: UUID) async -> Bool {
        if await isAbsentFromDevice(id), retired.remove(id: id) {
            scheduledDateMap.removeValue(forKey: id)
            await loadScheduledWorkouts()
            return true
        }

        guard let dateComponents = scheduledDateMap[id] else {
            AppLog.scheduling.warning("No stored date for workout \(id, privacy: .public), cannot remove")
            return false
        }

        // Find the matching plan in the scheduler
        let allScheduled = await WorkoutScheduler.shared.scheduledWorkouts
        guard let match = allScheduled.first(where: { $0.plan.id == id }) else {
            AppLog.scheduling.warning("Workout \(id, privacy: .public) not found in scheduler")
            scheduledDateMap.removeValue(forKey: id)
            return false
        }

        await WorkoutScheduler.shared.remove(match.plan, at: dateComponents)
        scheduledDateMap.removeValue(forKey: id)
        await loadScheduledWorkouts()
        return true
    }

    /// True only when WorkoutKit is readable and doesn't hold the workout.
    /// Unauthorized, an empty read proves nothing.
    private func isAbsentFromDevice(_ id: UUID) async -> Bool {
        guard await WorkoutScheduler.shared.authorizationState == .authorized else { return false }
        return !(await WorkoutScheduler.shared.scheduledWorkouts).contains { $0.plan.id == id }
    }

    // MARK: - Reschedule Workout (same workout, new date)

    /// Moves a workout to a new date without changing its content.
    /// Used by the missed workout feedback flow when the user taps "Reschedule".
    func rescheduleWorkout(id: UUID, to newDate: Date) async -> Bool {
        // Find the existing plan in the scheduler, or among the sessions
        // taken off the watch: one that was unlinked after its day can
        // still be moved.
        let allScheduled = await WorkoutScheduler.shared.scheduledWorkouts
        guard let scheduled = allScheduled.first(where: { $0.plan.id == id }) ?? retired.sessions[id] else {
            AppLog.scheduling.warning("Workout \(id, privacy: .public) not found in scheduler for reschedule")
            return false
        }

        // Remove from old date
        let removed = await removeWorkout(id: id)
        if !removed {
            AppLog.scheduling.warning("Could not remove workout \(id, privacy: .public) from old date for reschedule")
        }

        // Schedule at new date
        let newDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: newDate
        )

        // Away from the day of its race a paced session has its steps again.
        let plan = plannedSession(of: scheduled).map { watchPlan(of: $0, id: id, on: newDateComponents) } ?? scheduled.plan
        let onWatch = await putOnWatch(plan, at: newDateComponents)
        if !onWatch {
            AppLog.scheduling.warning("Couldn't put workout \(id, privacy: .public) on the watch on its new date")
            // A copy kept with the old day would hold the restore pass off,
            // which is what brings the run once the watch takes it.
            retired.remove(id: id)
        }
        await loadScheduledWorkouts()
        return onWatch
    }

    /// Whether the schedule has the session on `day`. After a move, that is
    /// whether it got onto the watch: the server can have the new day while
    /// the watch was full or didn't let the app schedule.
    static func isScheduled(_ id: UUID, on day: Date, in schedule: [ScheduledWorkoutPlan], calendar: Calendar = .current) -> Bool {
        schedule.contains { scheduled in
            scheduled.plan.id == id
                && calendar.date(from: scheduled.date).map { calendar.isDate($0, inSameDayAs: day) } == true
        }
    }

    // MARK: - Change Plans Ahead of Time

    /// Skips a run that isn't due yet, for a reason, and files the check-in.
    /// Throws when the server can't be told, and then nothing has changed.
    /// The caller runs `refreshAfterPlanChange()` afterwards.
    func skipUpcoming(
        _ workout: MissedWorkoutInfo,
        reason: MissedWorkoutReason,
        note: String?,
        modelContext: ModelContext
    ) async throws {
        let feedback = WorkoutFeedback(
            workoutId: workout.id,
            workoutName: workout.displayName,
            scheduledDate: workout.scheduledDate,
            reason: reason,
            action: .skip,
            reasonNote: note
        )
        try await skipUpcomingWorkout(feedback.payload)
        feedback.synced = true
        modelContext.insert(feedback)
    }

    /// Moves a run that isn't due yet to `newDate`, for a reason, and files
    /// the check-in. `others` are the runs on that day to skip to make room;
    /// the ones the server couldn't be told about are returned, and stay on.
    /// Throws when the server can't be told about the move itself, and then
    /// nothing has changed. The caller runs `refreshAfterPlanChange()`
    /// afterwards.
    func moveUpcoming(
        _ workout: MissedWorkoutInfo,
        to newDate: Date,
        reason: MissedWorkoutReason,
        note: String?,
        skipping others: [MissedWorkoutInfo],
        modelContext: ModelContext
    ) async throws -> [MissedWorkoutInfo] {
        let feedback = WorkoutFeedback(
            workoutId: workout.id,
            workoutName: workout.displayName,
            scheduledDate: workout.scheduledDate,
            reason: reason,
            action: .move,
            reasonNote: note,
            newDate: newDate
        )
        try await moveUpcomingWorkout(feedback.payload, to: newDate)
        feedback.synced = true
        modelContext.insert(feedback)
        return await skipToMakeRoom(others, for: workout, modelContext: modelContext)
    }

    /// The server hears first: the restore pass re-adds any due run the
    /// server still expects, so removing it from the watch before the skip
    /// lands would only bring it back.
    private func skipUpcomingWorkout(_ feedback: WorkoutFeedbackPayload) async throws {
        try await sessionTurns.run(feedback.workoutId) {
            try await apiClient.submitFeedback(feedback)
            if !(await removeWorkout(id: feedback.workoutId)) {
                AppLog.scheduling.warning("Skipped workout \(feedback.workoutId, privacy: .public) on the server but couldn't remove it from the watch")
            }
        }
    }

    /// The server hears first, so a failure leaves the run where it was on
    /// both sides. If the watch then can't re-date it, the server already has
    /// the new day.
    private func moveUpcomingWorkout(_ feedback: WorkoutFeedbackPayload, to newDate: Date) async throws {
        try await sessionTurns.run(feedback.workoutId) {
            try await apiClient.submitFeedback(feedback)
            if !(await rescheduleWorkout(id: feedback.workoutId, to: newDate)) {
                AppLog.scheduling.warning("Moved workout \(feedback.workoutId, privacy: .public) on the server but couldn't re-date it on the watch")
            }
        }
    }

    /// Brings a run planned for a later day forward to today, in one step and
    /// without asking why: doing a run early is no setback to explain. The
    /// server takes a reason from a fixed list, and none of them is "I felt
    /// like it sooner", so the note says what happened. Otherwise as
    /// `moveUpcoming`.
    func bringForwardToToday(
        _ workout: MissedWorkoutInfo,
        skipping others: [MissedWorkoutInfo],
        modelContext: ModelContext
    ) async throws -> [MissedWorkoutInfo] {
        try await moveUpcoming(
            workout,
            to: workout.time(on: Date()),
            reason: .other,
            // The note stands in for one the athlete would have typed, so it
            // is in their language; the coach reads it as written.
            note: String(localized: "Brought forward to do today", comment: "A note the app writes on a run the athlete moved to today. The athlete sees it in their history and the coach reads it."),
            skipping: others,
            modelContext: modelContext
        )
    }

    /// The sessions on `day` that are still to do, other than the one with
    /// `id`: what a run moved onto that day would share it with.
    func openSessions(on day: Date, otherThan id: UUID) -> [MissedWorkoutInfo] {
        let calendar = Calendar.current
        return scheduledWorkouts.compactMap { scheduled in
            guard !scheduled.complete, scheduled.plan.id != id,
                  let date = calendar.date(from: scheduled.date),
                  calendar.isDate(date, inSameDayAs: day)
            else { return nil }
            return MissedWorkoutInfo(id: scheduled.plan.id, displayName: scheduled.plan.displayTitle, scheduledDate: date)
        }
    }

    /// Skips the runs on the day `moved` went to. Returns the ones the server
    /// couldn't be told about, which stay on the watch.
    func skipToMakeRoom(
        _ others: [MissedWorkoutInfo],
        for moved: MissedWorkoutInfo,
        modelContext: ModelContext
    ) async -> [MissedWorkoutInfo] {
        await SyncPositions.asOnePass { await skip(others, for: moved, modelContext: modelContext) }
    }

    private func skip(
        _ others: [MissedWorkoutInfo],
        for moved: MissedWorkoutInfo,
        modelContext: ModelContext
    ) async -> [MissedWorkoutInfo] {
        var stillOn: [MissedWorkoutInfo] = []
        for other in others {
            guard !SyncPositions.passIsOver else { return stillOn }
            do {
                let note = String(
                    localized: "Made room for \(moved.displayName)",
                    comment: "A note the app writes on a run that was skipped because another run moved onto its day. The placeholder is that other run's name. The athlete sees it in their history and the coach reads it."
                )
                try await skipUpcoming(other, reason: .other, note: note, modelContext: modelContext)
            } catch {
                AppLog.scheduling.error("Failed to skip workout \(other.id, privacy: .public) to make room: \(String(describing: error), privacy: .public)")
                stillOn.append(other)
            }
        }
        return stillOn
    }

    /// The coach reads the device inventory, and the plan card counts the
    /// plan's runs, so both should reflect a change right away. Run once after
    /// a whole change (a move plus the skips it made room with), so two
    /// inventory uploads can't race each other.
    func refreshAfterPlanChange() async {
        await syncWorkoutInventory()
        await loadActivePlan()
    }

    // MARK: - Edit Workout (remove + re-schedule)

    func editWorkout(id: UUID, composition: QueuedWorkoutComposition) async -> Bool {
        // The watch's copy says what was run and that it was done. Replacing
        // it would offer the session once more, and compare the run with a
        // version nobody had yet.
        if await isDone(id) {
            AppLog.scheduling.info("Left session \(id, privacy: .public) as it was run: it was done before the edit arrived")
            return true
        }

        // Remove the old version
        let removed = await removeWorkout(id: id)
        if !removed {
            AppLog.scheduling.warning("Could not remove old workout \(id, privacy: .public) for edit")
        }

        // Schedule the updated version. One the watch has no room for still
        // counts as edited: acknowledging the edit stores the new version on
        // the server, and that is the one the restore pass brings later.
        do {
            try await scheduleOnWatch(composition)
            await loadScheduledWorkouts()
            return true
        } catch {
            AppLog.scheduling.error("Failed to schedule edited workout: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Whether the watch ticked the session off, or a workout counts for it.
    private func isDone(_ id: UUID) async -> Bool {
        if sessionLinks[id] != nil { return true }
        return await WorkoutScheduler.shared.scheduledWorkouts.contains { $0.plan.id == id && $0.complete }
    }

    // MARK: - Sync Edits and Deletes from Server

    /// How long an edit or a skip waits for the runs that are still to be
    /// sent. The upload goes on after it.
    private static let uploadHeadStart: Double = 20

    func syncEditsAndDeletes() async {
        do {
            let actions = try await apiClient.fetchPendingActions()

            // A run done before the phone heard of the edit was run as the
            // session stood. It goes first, so that it is matched and
            // compared with that; acknowledging the edit replaces the
            // session on the server too.
            if !actions.isEmpty { await sendRunsFirst() }

            for action in actions {
                guard !SyncPositions.passIsOver else { return }
                await sessionTurns.run(action.workoutId) { await apply(action) }
            }
        } catch {
            AppLog.sync.error("Failed to sync edits/deletes: \(String(describing: error), privacy: .public)")
        }
    }

    private func sendRunsFirst() async {
        guard let workoutManager else { return }
        await waitAtMost(Self.uploadHeadStart, for: Task { await workoutManager.sendNewWorkouts() })
        await ensureSessionLinks()
    }

    /// Applies one edit or delete on the watch and acknowledges it, which
    /// has the server do the same.
    private func apply(_ action: PendingWorkoutAction) async {
        switch action.action {
        case "delete":
            var success = await removeWorkout(id: action.workoutId)
            // Not on this device (a fresh install that never got
            // it) is already what the delete asks for. Ack it, so the
            // server retires the item as skipped; unacked, the action
            // would sit forever and the restore pass would keep
            // putting the run back.
            if !success {
                success = await isAbsentFromDevice(action.workoutId)
            }
            if success {
                try? await apiClient.acknowledgePendingAction(id: action.id)
            }

        case "edit":
            guard let composition = action.composition else {
                AppLog.sync.warning("Edit action \(action.id, privacy: .public) missing composition")
                return
            }
            let success = await editWorkout(id: action.workoutId, composition: composition)
            guard success, (try? await apiClient.acknowledgePendingAction(id: action.id)) != nil else { return }
            await noteLocation(of: composition)

        default:
            AppLog.sync.warning("Unknown action type: \(action.action, privacy: .public)")
        }
    }

}
