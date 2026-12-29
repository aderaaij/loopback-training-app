//
//  WorkoutManager.swift
//  OpenHealthSync
//
//  Created by Arden de Raaij on 14/03/2026.
//

import Foundation
import Observation
import HealthKit
import WorkoutKit
import os

@MainActor
@Observable
class WorkoutManager {
    var allWorkouts: [WorkoutSummary] = []
    var extractionStatuses: [UUID: WorkoutExtractionStatus] = [:]

    let extractor = WorkoutExtractor()
    @ObservationIgnored
    private lazy var sameRouteFinder = SameRouteFinder(source: .health(extractor), store: .shared)
    @ObservationIgnored
    private lazy var runFormReader = RunFormReader(source: .health())
    let apiClient: WorkoutAPIClient
    weak var scheduleManager: WorkoutScheduleManager?
    /// Compares a run with its session once the run is on the server.
    weak var runCheckIns: RunCheckInStore?
    /// Reminds the athlete to ask the coach about a fresh run.
    weak var analysisNudger: AnalysisNudger?
    /// The workout a notification asked to open: the reminder to ask for a
    /// run's analysis. The Training tab pushes its screen.
    var requestedWorkoutId: UUID?

    private let healthStore = HKHealthStore()
    private nonisolated static let sentKey = "sentWorkoutUUIDs"
    private var sentKey: String { Self.sentKey }
    /// Workouts known to be on the server whatever `sentKey` says: that list
    /// is empty after a reinstall and is cleared to send everything again.
    /// Not there until the server has been asked.
    private nonisolated static let onServerKey = "workoutsOnServer"
    /// Workouts sent soon after they ended, by id, with the end date. The
    /// watch hands the heart rate of the minutes after a workout, the VO2 max
    /// estimate and the effort rating to the phone late, so such a workout is
    /// sent once more when they have had time to arrive.
    private let awaitingLateFiguresKey = "workoutsAwaitingLateFigures"
    /// Workouts that are on the server but have to go once more, by id, kept
    /// until they have.
    private let owedAgainKey = "workoutsOwedAgain"
    /// The last pass left something unsent that can go later: the phone was
    /// locked, or the server out of reach. Not kept between launches, since a
    /// launch starts with a pass.
    private var leftUnfinished = false
    /// Workouts on their way right now, from the moment they are picked up.
    /// The statuses can't say: reading the list writes over them.
    private var beingSent: Set<UUID> = []
    /// Workouts the server broke on or that timed out, since the launch.
    private var tries: [UUID: TryAgainLater.Tries] = [:]
    /// Workouts that can't go again for their rating, since the launch: the
    /// server refused it, or has more of the workout than Health shares now.
    private var staysAsItIs: Set<UUID> = []
    /// How hard the athlete said each workout was, as Health had it when the
    /// workouts were last read. The workout's page follows it.
    private(set) var ratings: [UUID: Double] = [:]
    /// How many of the workouts that are to go this phone has marked as
    /// sent: the line under Settings → Sync. Nil until the workouts have
    /// been read from Health.
    private(set) var uploadCount: WorkoutUploadCount?
    /// Where the workouts Health shares begin, as the last pass found it.
    private var workoutsSharedFrom = Date.distantPast
    private let passes = OnePassAtATime()
    /// How long after a workout's end its late figures can be counted on.
    private static let lateFiguresSettleTime: TimeInterval = 15 * 60

    init(apiClient: WorkoutAPIClient = WorkoutAPIClient()) {
        self.apiClient = apiClient
    }

    // MARK: - Configuration

    func configure(serverURL: String, alternativeURL: String? = nil, apiKey: String) {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: normalizeURL(trimmed)) else {
            return
        }
        Task {
            await apiClient.configure(
                baseURL: url,
                alternativeURL: alternativeURL.flatMap { URL(string: $0) },
                apiKey: apiKey
            )
        }
    }

    private func normalizeURL(_ urlString: String) -> String {
        if urlString.hasPrefix("https://") || urlString.hasPrefix("http://") {
            return urlString
        }
        return "https://\(urlString)"
    }

    // MARK: - Fetch Workouts

    /// Fetches recent workouts of every kind.
    /// Used by the Training tab to show past workouts alongside scheduled plans.
    /// Covers the history window chosen in Settings → Sync.
    func fetchAllRecentWorkouts() {
        Task { await fetchAllRecentWorkoutsAsync() }
    }

    /// False when Health couldn't be read. The list then stays as it was.
    @discardableResult
    private func fetchAllRecentWorkoutsAsync() async -> Bool {
        guard let summaries = await readRecentWorkouts() else { return false }
        allWorkouts = summaries
        markSentStatuses(for: summaries)
        countUploads()
        return true
    }

    /// The workouts in the history window, newest first. Nil when
    /// Health can't be read, as on a locked phone, which is not the same as
    /// having none.
    private func readRecentWorkouts() async -> [WorkoutSummary]? {
        let predicate = HKQuery.predicateForSamples(
            withStart: WorkoutHistoryWindow.current.startDate(),
            end: nil,
            options: .strictStartDate
        )

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKWorkoutType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
            ) { _, samples, error in
                if let error, TryAgainLater.healthWasClosed(error) {
                    continuation.resume(returning: nil)
                    return
                }
                let summaries: [WorkoutSummary] = autoreleasepool {
                    guard let hkWorkouts = samples as? [HKWorkout] else { return [] }
                    return Self.deduplicateWorkouts(hkWorkouts).map { workout in
                        WorkoutSummary(
                            id: workout.uuid,
                            activityType: Self.activityTypeName(workout.workoutActivityType),
                            activityName: Self.activityDisplayName(workout.workoutActivityType),
                            startDate: workout.startDate,
                            duration: workout.duration,
                            distance: workout.totalDistance?.doubleValue(for: .meter())
                        )
                    }
                }
                continuation.resume(returning: summaries)
            }
            healthStore.execute(query)
        }
    }

    // MARK: - Latest Run

    /// The most recent run in Health, whatever the history window: for an
    /// answer given outside the app's screens, where no list has been loaded.
    /// Nil when there is none; throws when Health can't be read, as on a
    /// locked phone.
    func latestRun() async throws -> WorkoutSummary? {
        try await withCheckedThrowingContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            // A few, not one: the same run can be in Health twice, from two
            // sources, and the list shows only the one deduplication keeps.
            let query = HKSampleQuery(
                sampleType: HKWorkoutType.workoutType(),
                predicate: HKQuery.predicateForWorkouts(with: .running),
                limit: 5,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let latest = Self.deduplicateWorkouts(samples as? [HKWorkout] ?? []).first
                continuation.resume(returning: latest.map { workout in
                    WorkoutSummary(
                        id: workout.uuid,
                        activityType: Self.activityTypeName(workout.workoutActivityType),
                        activityName: Self.activityDisplayName(workout.workoutActivityType),
                        startDate: workout.startDate,
                        duration: workout.duration,
                        distance: workout.totalDistance?.doubleValue(for: .meter())
                    )
                })
            }
            healthStore.execute(query)
        }
    }

    // MARK: - Extract & Send (Manual)

    /// What became of one attempt to send a workout.
    private enum Attempt {
        case sent
        /// Something about this workout or the server's answer that trying
        /// again won't change.
        case failed
        /// Can go later as it is.
        case later
        /// Can go later, and so can everything else: no server to talk to.
        case outOfReach
    }

    func extractAndSend(workoutID: UUID) async {
        await SyncPositions.asOnePass { _ = await attempt(workoutID) }
    }

    /// One workout goes one time at a time: two passes and an action can all
    /// ask for it at once.
    @discardableResult
    private func attempt(_ workoutID: UUID, forItsRating: Bool = false) async -> Attempt {
        // Without knowing what the account shares, a workout the server has
        // would go without its cadence and lose it there.
        guard !DataConsent.isUnasked() else {
            leftUnfinished = true
            return .later
        }
        guard beingSent.insert(workoutID).inserted else { return .sent }
        defer { beingSent.remove(workoutID) }
        let result = forItsRating ? await sendForItsRating(workoutID) : await extractAndSendOnce(workoutID)
        switch result {
        case .later, .outOfReach: leftUnfinished = true
        // Asking the server again would get the same answer.
        case .failed: noteOwedAgain { $0.remove(workoutID.uuidString) }
        case .sent: break
        }
        return result
    }

    private func extractAndSendOnce(_ workoutID: UUID) async -> Attempt {
        guard !SyncPositions.passIsOver else { return .outOfReach }

        // Before the first wait: `sentOnceSettled` goes by it.
        extractionStatuses[workoutID] = .extracting

        // Find the HKWorkout object
        guard let workout = await fetchHKWorkout(id: workoutID) else {
            extractionStatuses[workoutID] = .failed(String(localized: "Workout not found"))
            return .later
        }

        // Try to match this workout to a scheduled plan workout
        let planId = await findPlanWorkoutId(for: workout)

        do {
            let shared = DataConsent.current
            let upload = try await extractor.upload(of: workout, planWorkoutId: planId)

            guard await apiClient.isConfigured else {
                extractionStatuses[workoutID] = .failed(String(localized: "Server not configured"))
                return .outOfReach
            }

            extractionStatuses[workoutID] = .sending
            // After a reinstall the server can have the workout from a time
            // when Health shared more of it, a route or a heart rate that
            // can't be read now. It then stays as it is there.
            if try await apiClient.hasMore(of: workoutID, than: upload, sharing: shared) {
                AppLog.sync.info("Workout \(workoutID, privacy: .public) not sent: the server has more of it than Health shares now")
                markAsSent(workoutID)
                tries[workoutID] = nil
                noteLateFigures(for: workout)
                noteOwedAgain { $0.remove(workoutID.uuidString) }
                extractionStatuses[workoutID] = .sent(Date())
                return .sent
            }

            guard mayStillGo(readWhile: shared) else {
                extractionStatuses[workoutID] = nil
                return .later
            }
            let stored = try await apiClient.send(data: upload.body)

            // If this HK workout fulfilled a prescribed plan workout, mark it completed.
            // Server stamps completed_at idempotently, so the inventory-sync safety net
            // won't clobber this accurate timestamp on a later call.
            // Go by the link the server kept: on a re-send it ignores our match
            // for a workout the athlete linked or unlinked by hand.
            let countedFor = stored.map(\.planWorkoutId) ?? planId
            if let planId = countedFor {
                try? await apiClient.markPlanWorkoutCompleted(id: planId)
                // That may have been the plan's final queued run — the server
                // recomputes `finishable` on every read, so refresh and offer
                // the celebration while the achievement is fresh.
                await scheduleManager?.checkForFinishablePlan()
            }
            // Did the run match the session it counts for? If not, the coach
            // is told how, and the athlete is asked why. The server names a
            // session by its queue id; a session edited before the server
            // kept ids straight is on the watch under another, which is the
            // one our own match found it by.
            let onWatchAs = stored?.planLinkManual == true ? nil : planId
            await runCheckIns?.review(workout, sessionId: countedFor, onWatchAs: onWatchAs)
            // A fresh run the coach hasn't written about: a reminder to ask.
            await analysisNudger?.consider(workout)

            markAsSent(workoutID)
            noteSentRating(upload.effortScore, for: workoutID)
            tries[workoutID] = nil
            noteLateFigures(for: workout)
            noteOwedAgain { $0.remove(workoutID.uuidString) }
            extractionStatuses[workoutID] = .sent(Date())
            return .sent
        } catch {
            extractionStatuses[workoutID] = .failed(error.localizedDescription)
            // Another account signed in meanwhile, which has its own go at it.
            if SyncPositions.passIsOver {
                extractionStatuses[workoutID] = nil
                return .outOfReach
            }
            AppLog.sync.error("Workout \(workoutID, privacy: .public) not sent: \(String(describing: error), privacy: .public)")
            if case WorkoutAPIError.serverError(409) = error {
                // It is on this server under another account, which keeps it.
                // Not to be offered again on every pass.
                markAsSent(workoutID)
                return .failed
            }
            if TryAgainLater.canBeTheWorkoutItself(error) {
                tries[workoutID, default: .init()].note(at: Date())
            }
            if TryAgainLater.serverIsOutOfReach(error) { return .outOfReach }
            return TryAgainLater.isWorthIt(error) ? .later : .failed
        }
    }

    // MARK: - Plan Workout Matching

    /// Matches a HealthKit workout to a prescribed plan_workout (= workout_queue row)
    /// so `/api/workouts` is posted with a populated `plan_workout_id` FK.
    ///
    /// Four steps, the first that answers wins:
    ///
    /// 1. A session the server already counts this workout for is kept. A
    ///    re-send carries the match again, and the server writes whatever it
    ///    carries, so re-deriving it could drop or swap a link once the
    ///    schedule has moved on. An automatic match never replaces a link.
    /// 2. The session the workout was run as, by the plan WorkoutKit kept
    ///    with it (Models/RecordedSession.swift). The only step that finds a
    ///    run opened from the watch app's button on another day than planned.
    ///    `workoutsRunAsASessionSinceSent` picks up a workout that went out
    ///    before this step existed, or before its plan could be read.
    ///    When WorkoutKit doesn't say (`KeptPlans`), step 4 is left out: a
    ///    guess would be kept by step 1, also when the plan turns out to be
    ///    another session's. The workout goes without a session and is noted,
    ///    and gets the rest of the steps once there is an answer.
    /// 3. The session the watch ticked off with this workout, when it was
    ///    started from the watch's schedule. That says which session it was
    ///    whatever day it was planned for, so it comes before the planned
    ///    time: a run done a day early often lands in another run's slot.
    ///    The tick can reach the phone after the workout does, and
    ///    WorkoutKit's `complete` has not always flipped reliably; until it
    ///    has, this step has nothing to say and the next one decides.
    ///    `workoutsTickedOffSinceSent` picks the workout up again when the
    ///    tick arrives after it went out unmatched.
    /// 4. The planned time, for a run recorded any other way. Matches against
    ///    `scheduleManager.planWorkouts` (API objects): same activity type +
    ///    scheduled within ±6h of the HK start date. Exactly one match
    ///    returns that id; zero or multiple return nil (freestyle /
    ///    ambiguous). For legacy items where `scheduledDate` is nil, falls
    ///    back to the iOS-side `scheduledDateMap`.
    private func findPlanWorkoutId(for workout: HKWorkout) async -> UUID? {
        guard let scheduleManager else { return nil }

        await scheduleManager.ensureSessionLinks()
        if let kept = scheduleManager.sessionCounted(for: workout.uuid) {
            return kept
        }

        let ranAs = await sessionRunAs(workout, scheduleManager)
        if case .session(let session) = ranAs {
            AppLog.sync.info("Workout \(workout.uuid, privacy: .public) was run as session \(session, privacy: .public)")
            scheduleManager.noteWorkoutOffered(forSession: session)
            return session
        }

        let this = WatchCompletionLog.Candidate(
            id: workout.uuid,
            activity: Self.activityTypeName(workout.workoutActivityType),
            span: DateInterval(start: workout.startDate, end: workout.endDate)
        )
        if let session = WatchCompletionLog.session(
            for: this,
            ticked: await tickedSessions(scheduleManager).map(\.ticked),
            others: uncountedWorkouts(scheduleManager)
        ) {
            scheduleManager.noteWorkoutOffered(forSession: session)
            return session
        }

        guard ranAs != .noAnswer else {
            notePlanUnanswered { $0.insert(workout.uuid.uuidString) }
            leftUnfinished = true
            return nil
        }
        if scheduleManager.knowsPlanWorkouts {
            notePlanUnanswered { $0.remove(workout.uuid.uuidString) }
        }
        return sessionPlanned(around: workout, scheduleManager)
    }

    /// Step 4 of the match: the one session planned within six hours of the
    /// workout's start.
    private func sessionPlanned(around workout: HKWorkout, _ scheduleManager: WorkoutScheduleManager) -> UUID? {
        let activityKey = Self.activityTypeName(workout.workoutActivityType)
        let sixHours: TimeInterval = 6 * 3600

        let planWorkouts = scheduleManager.planWorkouts
        guard !planWorkouts.isEmpty else { return nil }

        let candidates: [(UUID, TimeInterval)] = planWorkouts.compactMap { pw in
            guard pw.activityType == activityKey else { return nil }
            // A run the athlete skipped isn't the one they just did, and
            // leaving it in makes the exactly-one rule below give up: moving a
            // run onto an occupied day and skipping what was there puts two
            // runs on the same hour by design.
            guard pw.status != "skipped" else { return nil }

            let date = pw.scheduledDate ?? scheduleManager.scheduledDate(for: pw.id)
            guard let date else { return nil }

            let timeDiff = abs(workout.startDate.timeIntervalSince(date))
            guard timeDiff <= sixHours else { return nil }

            // A session that has its workout from some other time, done
            // early or late or counted by hand, is settled. A run that
            // happens to fall in its old slot isn't a second go at it.
            if let counted = scheduleManager.linkedWorkoutId(forSession: pw.id),
               let other = allWorkouts.first(where: { $0.id == counted }),
               abs(other.startDate.timeIntervalSince(date)) > sixHours {
                return nil
            }

            return (pw.id, timeDiff)
        }

        // Exactly-one-match rule: ambiguity → leave null so the server doesn't get a wrong FK.
        guard candidates.count == 1 else { return nil }
        return candidates[0].0
    }

    // MARK: - Sessions Run From Their Plan

    /// The session `workout` was run as, read from the plan WorkoutKit kept
    /// with it.
    private func sessionRunAs(
        _ workout: HKWorkout, _ scheduleManager: WorkoutScheduleManager
    ) async -> RecordedSession.RanAs {
        let answer = await KeptPlans.shared.plan(of: workout)
        if case .noAnswer = answer { return .noAnswer }
        let session = RecordedSession.session(
            ranAs: answer.plan?.id,
            workout: workout.uuid,
            isSession: scheduleManager.isSession,
            countedWorkout: scheduleManager.linkedWorkoutId(forSession:)
        )
        return session.map { .session($0) } ?? .noSession
    }

    /// Workouts that were matched while WorkoutKit didn't say which plan they
    /// were run from, kept until it has.
    private let planUnansweredKey = "workoutsPlanUnanswered"

    private func planUnanswered() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: planUnansweredKey) ?? [])
    }

    private func notePlanUnanswered(_ change: (inout Set<String>) -> Void) {
        let before = planUnanswered()
        var after = before
        change(&after)
        guard after != before else { return }
        SyncPositions.write(after.sorted(), forKey: planUnansweredKey)
    }

    private let foundRunAsSessionKey = "workoutsFoundRunAsSession"

    /// Workouts that went out counting for no session although they were
    /// run as one: sent before the plan they were run from was read for the
    /// match, or while it couldn't be. Sending each once more lets
    /// `findPlanWorkoutId` link it.
    private func workoutsRunAsASessionSinceSent() async -> Set<UUID> {
        guard let scheduleManager else { return [] }
        await scheduleManager.ensureSessionLinks()

        var found = Set(UserDefaults.standard.stringArray(forKey: foundRunAsSessionKey) ?? [])
        let counted = scheduleManager.countedWorkoutIds
        notePlanUnanswered { $0.subtract(counted.map(\.uuidString)) }
        let unanswered = planUnanswered()
        let ids = RecordedSession.worthAskingAgain(
            allWorkouts,
            sent: sentWorkoutIDs(),
            counted: counted,
            found: found,
            unanswered: unanswered,
            now: Date()
        )
        var late: Set<UUID> = []
        for id in ids {
            guard let workout = await fetchHKWorkout(id: id) else { continue }
            let ranAs = await sessionRunAs(workout, scheduleManager)
            let wentUnanswered = unanswered.contains(id.uuidString)
            switch RecordedSession.next(
                ranAs, wentUnanswered: wentUnanswered,
                planned: sessionPlanned(around: workout, scheduleManager),
                knowsSessions: scheduleManager.knowsPlanWorkouts
            ) {
            case .sendAgain:
                if case .session = ranAs { found.insert(id.uuidString) }
                late.insert(id)
            case .leave:
                notePlanUnanswered { $0.remove(id.uuidString) }
            case .askLater:
                if wentUnanswered { leftUnfinished = true }
            }
        }
        if !late.isEmpty {
            SyncPositions.write(Array(found), forKey: foundRunAsSessionKey)
            AppLog.sync.info("Sending \(late.count, privacy: .public) workout(s) again: run as a session, sent without it")
        }
        return late
    }

    // MARK: - Sessions Ticked Off on the Watch

    /// The ticked sessions that await a workout, in the terms the matching
    /// works in, and whether a workout was put forward for each before.
    private func tickedSessions(
        _ scheduleManager: WorkoutScheduleManager
    ) async -> [(ticked: WatchCompletionLog.Ticked, wasOffered: Bool)] {
        await scheduleManager.tickedSessionsAwaitingWorkout().map {
            (
                WatchCompletionLog.Ticked(
                    session: $0.id,
                    activity: Self.activityTypeName($0.activity),
                    window: $0.window
                ),
                $0.wasOffered
            )
        }
    }

    /// Recent workouts that no session counts yet: the ones a ticked session
    /// can have been done with. The summaries carry no end date; start plus
    /// duration falls short of it by the pauses, which is close enough here.
    private func uncountedWorkouts(_ scheduleManager: WorkoutScheduleManager) -> [WatchCompletionLog.Candidate] {
        let counted = scheduleManager.countedWorkoutIds
        return allWorkouts
            .filter { !counted.contains($0.id) }
            .map {
                WatchCompletionLog.Candidate(
                    id: $0.id,
                    activity: $0.activityType,
                    span: DateInterval(start: $0.startDate, duration: $0.duration)
                )
            }
    }

    /// Workouts that were sent before the watch's tick for their session
    /// reached the phone, and so went out unmatched. Sending them once more
    /// lets `findPlanWorkoutId` link them to the session the watch ran. A
    /// session asks once: if the athlete unlinks the two afterwards, asking
    /// again on every pass would keep re-sending the workout for nothing.
    private func workoutsTickedOffSinceSent() async -> Set<UUID> {
        guard let scheduleManager else { return [] }
        await scheduleManager.ensureSessionLinks()

        let sessions = await tickedSessions(scheduleManager).filter { !$0.wasOffered }.map(\.ticked)
        guard !sessions.isEmpty else { return [] }

        let workouts = uncountedWorkouts(scheduleManager)
        let sent = sentWorkoutIDs()
        var late: Set<UUID> = []
        for session in sessions {
            guard let workout = WatchCompletionLog.workout(for: session, among: workouts),
                  sent.contains(workout.uuidString)
            else { continue }
            scheduleManager.noteWorkoutOffered(forSession: session.session)
            late.insert(workout)
        }
        return late
    }

    // MARK: - Auto-Extract New Workouts

    /// Maximum number of workouts to extract concurrently.
    private static let maxConcurrentExtractions = 3

    func extractNewWorkouts() async {
        try? await passes.run { [weak self] in
            await SyncPositions.asOnePass {
                // What goes with a workout depends on what is shared.
                if let client = self?.apiClient { await DataConsentSync.settle(with: client) }
                await self?.learnWhatTheServerHas()
                await self?.extractNewWorkoutsOnce()
            }
        }
    }

    /// Sends what an earlier pass could not: a run that came in while the
    /// phone was locked or the server out of reach, or one that is due to go
    /// again for its late figures. Health reports a workout once, so without
    /// this it would wait for the next workout. Also when the athlete has come
    /// to share more of the past. Costs next to nothing when nothing is
    /// waiting.
    /// Returns whether there was.
    @discardableResult
    func finishInterruptedUploads() async -> Bool {
        if !leftUnfinished, owedAgain().isEmpty, workoutsDueForResend().isEmpty {
            guard let history = await sharedHistory(), history.hasMore else { return false }
        }
        await extractNewWorkouts()
        return true
    }

    /// Another account signed in: what went wrong for the last one says
    /// nothing about its server.
    func forgetAccount() {
        extractionStatuses.removeAll()
        tries.removeAll()
        staysAsItIs.removeAll()
        // The record of what was sent went with the account.
        if uploadCount != nil { countUploads() }
    }

    private func extractNewWorkoutsOnce() async {
        #if DEBUG
        // Sample workouts that are to stay off the server are being written.
        guard !DebugWorkoutSeeder.isHoldingUploads else { return }
        #endif
        guard await apiClient.isConfigured else { return }

        guard !DataConsent.isUnasked() else {
            leftUnfinished = true
            return
        }

        guard let history = await sharedHistory() else {
            leftUnfinished = true
            return
        }
        // Before the list is read, which counts the uploads by it.
        workoutsSharedFrom = history.workoutsFrom

        // Fetch all workout types (not just the UI filter) so strength,
        // flexibility, etc. are also extracted and sent to the Training API.
        guard await fetchAllRecentWorkoutsAsync() else {
            leftUnfinished = true
            return
        }
        // Set again by whatever this pass can't send.
        leftUnfinished = false

        // Filter to only unsent, non-in-progress workouts
        let sent = sentWorkoutIDs()
        let pending = allWorkouts.filter { summary in
            !sent.contains(summary.id.uuidString) &&
            SyncPositions.workoutMayGo(started: summary.startDate) &&
            // Under way at the moment the athlete's limit falls: Health hands
            // over the workout, with its samples from that moment on.
            summary.startDate >= history.workoutsFrom &&
            !beingSent.contains(summary.id)
        }

        // Plus the ones sent before their late figures could have arrived,
        // before the watch's tick for their session had, without the session
        // they were run as, or without samples that weren't shared then. The
        // last three are found only once, so they are written down until they
        // have gone.
        let due = workoutsDueForResend()
        let tickedLate = await workoutsTickedOffSinceSent()
        let ranAs = await workoutsRunAsASessionSinceSent()
        let sharedLate = allWorkouts.filter { summary in
            history.sharedLate?.contains(summary.startDate) == true &&
            sent.contains(summary.id.uuidString) &&
            SyncPositions.workoutMayGo(started: summary.startDate)
        }.map(\.id)
        noteOwedAgain {
            $0.formUnion(tickedLate.union(ranAs).union(sharedLate).map(\.uuidString))
            // One that is no longer in Health, or in the window, can't go.
            $0.formIntersection(allWorkouts.map(\.id.uuidString))
        }
        history.save()
        let again = due.union(owedAgain())
        let resend = allWorkouts.filter { summary in
            again.contains(summary.id.uuidString) &&
            !pending.contains { $0.id == summary.id } &&
            !beingSent.contains(summary.id)
        }

        // And the ones rated since they were sent. One that goes anyway takes
        // its rating along.
        let rated = await workoutsRatedSinceSent(wholeFrom: history.wholeFrom).filter { summary in
            !(pending + resend).contains { $0.id == summary.id } && !beingSent.contains(summary.id)
        }

        // One that keeps going wrong waits longer; a later pass takes it.
        let now = Date()
        func ready(_ summaries: [WorkoutSummary]) -> [WorkoutSummary] {
            let ready = summaries.filter { tries[$0.id]?.mayGo(at: now) ?? true }
            if ready.count < summaries.count { leftUnfinished = true }
            return ready
        }

        // Process concurrently in batches
        await extractInBatches(ready(pending + resend))
        await extractInBatches(ready(rated), forTheirRating: true)
    }

    // MARK: - Rated Later

    /// The workouts on the server whose rating in Health is no longer the one
    /// they went with. What was sent is compared, so whatever woke the app,
    /// and however often, a rating goes once.
    ///
    /// Only workouts that began after every limit the athlete set on sharing:
    /// of an earlier one the server may have more than can be read now.
    private func workoutsRatedSinceSent(wholeFrom: Date) async -> [WorkoutSummary] {
        let start = WorkoutHistoryWindow.current.startDate()
        let window = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        let inHealth: [UUID: Double]
        do {
            inHealth = try await extractor.ratings(of: window)
        } catch {
            // Not to be taken for no ratings.
            if TryAgainLater.healthWasClosed(error) { leftUnfinished = true }
            AppLog.health.error("Ratings not read: \(String(describing: error), privacy: .public)")
            return []
        }
        if ratings != inHealth { ratings = inHealth }

        let sent = sentWorkoutIDs()
        let onServer = allWorkouts.filter { summary in
            sent.contains(summary.id.uuidString) &&
            summary.startDate >= wholeFrom &&
            SyncPositions.workoutMayGo(started: summary.startDate)
        }

        var known = RatingsSent(in: .standard)
        if onServer.contains(where: { !known.knows($0.id) }) {
            var rows: [WorkoutPlanLink]?
            do {
                rows = try await apiClient.fetchWorkoutPlanLinks()
            } catch {
                // What isn't known yet is found out by a later pass.
                if TryAgainLater.isWorthIt(error) { leftUnfinished = true }
            }
            // Read again: another send may have written to it meanwhile.
            known = RatingsSent(in: .standard)
            if let rows {
                known.learn(
                    onServer.map { ($0.id, $0.startDate) },
                    listed: Dictionary(rows.map { ($0.id, $0.effortScore) }, uniquingKeysWith: { first, _ in first }),
                    inHealth: inHealth, now: Date()
                )
                known.save()
            }
        }

        let changed = known.changed(onServer.map(\.id), inHealth: inHealth).subtracting(staysAsItIs)
        if !changed.isEmpty {
            AppLog.sync.info("Sending \(changed.count, privacy: .public) workout(s) again: rated since they were sent")
        }
        return onServer.filter { changed.contains($0.id) }
    }

    /// Sends a workout again with the rating it has now, and with nothing
    /// else changed: it keeps the session the server counts it for, and
    /// neither the check-in nor the reminder to ask for an analysis is set
    /// off by it. It can be months old, so what the server has is looked at
    /// first, and it doesn't go when something of that can't be read any more.
    private func sendForItsRating(_ workoutID: UUID) async -> Attempt {
        guard !SyncPositions.passIsOver else { return .outOfReach }
        guard let workout = await fetchHKWorkout(id: workoutID) else { return .later }
        do {
            guard let there = try await apiClient.fetchWorkout(id: workoutID) else {
                // Deleted there, which a rating doesn't undo.
                noteSentRating(try await extractor.rating(of: workout), for: workoutID)
                return .sent
            }
            let shared = DataConsent.current
            let upload = try await extractor.upload(of: workout, planWorkoutId: there.planWorkoutId)
            // The rating was there a moment ago. A read that failed since must
            // not pass for one that was taken away.
            guard upload.effortScore != nil || ratings[workoutID] == nil else { return .later }
            guard there.isKept(by: upload, sharing: shared) else {
                AppLog.sync.info("Workout \(workoutID, privacy: .public) not sent again for its rating: the server has more of it than Health shares now")
                staysAsItIs.insert(workoutID)
                return .failed
            }
            guard mayStillGo(readWhile: shared) else { return .later }
            try await apiClient.send(data: upload.body)
            noteSentRating(upload.effortScore, for: workoutID)
            tries[workoutID] = nil
            return .sent
        } catch {
            if SyncPositions.passIsOver { return .outOfReach }
            AppLog.sync.error("Workout \(workoutID, privacy: .public) not sent again for its rating: \(String(describing: error), privacy: .public)")
            if TryAgainLater.canBeTheWorkoutItself(error) {
                tries[workoutID, default: .init()].note(at: Date())
            }
            if TryAgainLater.serverIsOutOfReach(error) { return .outOfReach }
            if TryAgainLater.isWorthIt(error) { return .later }
            staysAsItIs.insert(workoutID)
            return .failed
        }
    }

    /// Reading a workout and asking the server about it take a while. When a
    /// kind of data was switched off meanwhile, the upload may still hold it:
    /// it doesn't go, and a later pass reads the workout anew without it.
    private func mayStillGo(readWhile shared: DataDomains) -> Bool {
        DataConsent.current.isSuperset(of: shared)
    }

    private func noteSentRating(_ rating: Double?, for id: UUID) {
        var sent = RatingsSent(in: .standard)
        sent.note(rating, for: id)
        sent.save()
    }

    // MARK: - History Shared Later

    private static let historySentKey = "workoutHistorySent"

    /// How far back Health shares workouts and what was recorded in them,
    /// against how far back it did when they were sent.
    private struct SharedHistory {
        /// Workouts that began earlier are not to be sent.
        var workoutsFrom = Date.distantPast
        /// Workouts that began in here were sent without samples that can be
        /// read now, and are to go once more.
        var sharedLate: Range<Date>?
        /// Nothing in a workout that began later is held back by a limit.
        var wholeFrom = Date.distantPast
        /// Health holds more than when the workouts were sent.
        var hasMore = false
        var sent: HealthHistorySent

        func save() { sent.save(key: WorkoutManager.historySentKey) }
    }

    /// Nil when Health is closed.
    private func sharedHistory() async -> SharedHistory? {
        let access = HealthHistoryAccess(healthStore: healthStore)
        let types = DataConsent.current.workoutSampleTypes
        let names = Set(types.map(\.identifier))
        var sent = HealthHistorySent(key: Self.historySentKey)
        guard let limits = try? await access.limits(on: types, noted: sent) else { return nil }
        sent.note(limits)

        let stretches = sent.toLookInto(
            names, now: limits, from: WorkoutHistoryWindow.current.startDate() ?? .distantPast, calendar: .current
        )
        let readable = await access.readable(types, in: stretches)
        var history = SharedHistory(sent: sent)
        history.workoutsFrom = limits[HKObjectType.workoutType().identifier] ?? .distantPast
        history.wholeFrom = limits.earliest.values.max() ?? .distantPast
        history.sharedLate = sent.toSendAgain(
            workouts: HKObjectType.workoutType().identifier,
            expected: [HKQuantityType(.heartRate).identifier, HKSeriesType.workoutRoute().identifier],
            now: limits, readable: readable
        )
        history.hasMore = !readable.isEmpty
        history.sent.sent(names, now: limits, readable: readable)
        return history
    }

    private func owedAgain() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: owedAgainKey) ?? [])
    }

    private func noteOwedAgain(_ change: (inout Set<String>) -> Void) {
        let before = owedAgain()
        var after = before
        change(&after)
        guard after != before else { return }
        SyncPositions.write(after.sorted(), forKey: owedAgainKey)
    }

    /// `extractNewWorkouts`, and then the wait for any workout that another
    /// pass was already sending.
    func sendNewWorkouts() async {
        await extractNewWorkouts()
        while !beingSent.isEmpty, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    // MARK: - Send One Now

    /// Sends one workout right away and says whether the server has it. For
    /// an action, which can run before the pass above has got to the workout:
    /// Health reports a run to the phone some time after the watch ends it,
    /// and wakes the app for it when it sees fit.
    ///
    /// Only a workout that pass would send is sent here: one inside the
    /// history window, not one from before the sign-in that the athlete left
    /// out, and the copy the list keeps of a workout that is in
    /// Health twice. A send that is already under way is waited for, not
    /// doubled.
    func sendNow(_ id: UUID) async -> Bool {
        guard !hasSentWorkout(id) else { return true }
        #if DEBUG
        guard !DebugWorkoutSeeder.isHoldingUploads else { return false }
        #endif
        guard await apiClient.isConfigured else { return false }

        await learnWhatTheServerHas()

        // The list is also what the match with a planned session weighs the
        // workout against, so it is read first, as the pass above does.
        await fetchAllRecentWorkoutsAsync()
        guard let workout = allWorkouts.first(where: { $0.id == id }),
              SyncPositions.workoutMayGo(started: workout.startDate) else { return false }

        if isBeingSent(id) {
            AppLog.health.info("An action waits for a workout that is being sent")
            while isBeingSent(id), !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
            }
        } else {
            AppLog.health.info("Sending a workout for an action")
            await extractAndSend(workoutID: id)
        }
        let sent = hasSentWorkout(id)
        AppLog.health.info("Workout for an action: \(sent ? "on the server" : "not sent", privacy: .public)")
        return sent
    }

    private func isBeingSent(_ id: UUID) -> Bool {
        beingSent.contains(id)
    }

    // MARK: - Late Figures

    /// The athlete is about to ask the coach about a workout that may still
    /// lack its late figures: it goes again now, with whatever the watch has
    /// handed over since, rather than only at the quarter hour. It stays
    /// remembered, so it still goes then too.
    func sendAgainForLateFigures(_ id: UUID) async {
        let awaiting = UserDefaults.standard.dictionary(forKey: awaitingLateFiguresKey) as? [String: Double] ?? [:]
        guard awaiting[id.uuidString] != nil, !isBeingSent(id) else { return }
        #if DEBUG
        guard !DebugWorkoutSeeder.isHoldingUploads else { return }
        #endif
        guard await apiClient.isConfigured else { return }
        AppLog.health.info("Sending a workout again for its late figures before the coach is asked")
        await extractAndSend(workoutID: id)
    }

    /// After a successful send: remember the workout if it ended too recently
    /// for everything to be in Health, forget it otherwise.
    private func noteLateFigures(for workout: HKWorkout) {
        var awaiting = UserDefaults.standard.dictionary(forKey: awaitingLateFiguresKey) as? [String: Double] ?? [:]
        if Date() < workout.endDate.addingTimeInterval(Self.lateFiguresSettleTime) {
            awaiting[workout.uuid.uuidString] = workout.endDate.timeIntervalSince1970
        } else {
            awaiting[workout.uuid.uuidString] = nil
        }
        SyncPositions.write(awaiting, forKey: awaitingLateFiguresKey)
    }

    /// Ids of remembered workouts whose late figures should be in by now.
    /// Entries too old to still be in any history window are dropped.
    private func workoutsDueForResend() -> Set<String> {
        var awaiting = UserDefaults.standard.dictionary(forKey: awaitingLateFiguresKey) as? [String: Double] ?? [:]
        guard !awaiting.isEmpty else { return [] }
        let now = Date().timeIntervalSince1970
        let stale = awaiting.filter { now - $0.value > 30 * 24 * 3600 }.keys
        if !stale.isEmpty {
            stale.forEach { awaiting[$0] = nil }
            SyncPositions.write(awaiting, forKey: awaitingLateFiguresKey)
        }
        return Set(awaiting.filter { now - $0.value >= Self.lateFiguresSettleTime }.keys)
    }

    // MARK: - Batch Extraction

    /// Processes workouts concurrently in groups of `maxConcurrentExtractions`.
    /// Stops when the server turns out to be out of reach: reading each of the
    /// others from Health only to fail the same way would take minutes with a
    /// long history. They stay unsent and go with a later pass.
    private func extractInBatches(_ summaries: [WorkoutSummary], forTheirRating: Bool = false) async {
        await withTaskGroup(of: Attempt.self) { group in
            var waiting = summaries.makeIterator()

            func startNext() {
                guard let summary = waiting.next() else { return }
                group.addTask { [weak self] in
                    await self?.attempt(summary.id, forItsRating: forTheirRating) ?? .failed
                }
            }

            for _ in 0..<Self.maxConcurrentExtractions { startNext() }
            for await result in group where result != .outOfReach {
                startNext()
            }
        }
    }

    // MARK: - Sent Tracking

    /// Every id marked as sent. Read once per pass: with a long history
    /// window, asking UserDefaults per workout re-reads the whole list each
    /// time.
    private func sentWorkoutIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: sentKey) ?? [])
    }

    private func markSentStatuses(for summaries: [WorkoutSummary]) {
        let sent = sentWorkoutIDs()
        for summary in summaries where sent.contains(summary.id.uuidString) {
            extractionStatuses[summary.id] = .sent(Date())
        }
    }

    /// The workouts the server has, as far as this phone knows. Of two copies
    /// of a session the one in here stays (`deduplicateWorkouts`).
    nonisolated static func workoutsOnServer(in defaults: UserDefaults = .standard) -> Set<UUID> {
        let ids = [sentKey, onServerKey].flatMap { defaults.stringArray(forKey: $0) ?? [] }
        return Set(ids.compactMap(UUID.init(uuidString:)))
    }

    /// Asks the server once which workouts it has, before the first are sent:
    /// after a reinstall it can have the other copy of a session. It names its
    /// latest 200. Without an answer the workouts go all the same, and it is
    /// asked again next time.
    private func learnWhatTheServerHas() async {
        guard UserDefaults.standard.object(forKey: Self.onServerKey) == nil, await apiClient.isConfigured,
              let there = try? await apiClient.fetchWorkoutPlanLinks() else { return }
        SyncPositions.write(there.map(\.id.uuidString), forKey: Self.onServerKey)
    }

    func hasSentWorkout(_ id: UUID) -> Bool {
        let sent = UserDefaults.standard.stringArray(forKey: sentKey) ?? []
        return sent.contains(id.uuidString)
    }

    private func markAsSent(_ id: UUID) {
        var sent = UserDefaults.standard.stringArray(forKey: sentKey) ?? []
        if !sent.contains(id.uuidString) {
            sent.append(id.uuidString)
            SyncPositions.write(sent, forKey: sentKey)
            countUploads()
        }
    }

    /// Counts again: the list was read, or a workout was marked as sent.
    /// From the record itself each time, so that it can't drift from it.
    private func countUploads() {
        let count = WorkoutUploadCount(
            of: allWorkouts.map { (id: $0.id, started: $0.startDate) },
            sent: sentWorkoutIDs(),
            sharedFrom: workoutsSharedFrom
        )
        // A screen that shows it is drawn again only when it changed.
        if uploadCount != count { uploadCount = count }
    }

    // MARK: - Deduplication

    /// The workouts without the copies: a session that the watch and another
    /// app both recorded is in Health twice, and one of the two stays. Which
    /// one is decided in Models/WorkoutCopies.swift; `onServer` are the ones
    /// sent before. The order stays as it was.
    nonisolated static func deduplicateWorkouts(
        _ workouts: [HKWorkout], onServer: Set<UUID> = workoutsOnServer()
    ) -> [HKWorkout] {
        let kept = WorkoutCopies.kept(of: workouts.map { workout in
            WorkoutCopy(
                id: workout.uuid,
                activity: workout.workoutActivityType == .other ? nil : "\(workout.workoutActivityType.rawValue)",
                start: workout.startDate,
                end: workout.endDate,
                source: workout.sourceRevision.source.bundleIdentifier
            )
        }, onServer: onServer)
        return workouts.filter { kept.contains($0.uuid) }
    }

    // MARK: - Helpers

    /// One workout as the lists show it, read from Health by id.
    func summary(ofWorkout id: UUID) async -> WorkoutSummary? {
        await summaries(ofWorkouts: [id])[id]
    }

    /// Several of them in one read, by id. One Health on this phone doesn't
    /// have is left out.
    func summaries(ofWorkouts ids: Set<UUID>) async -> [UUID: WorkoutSummary] {
        guard !ids.isEmpty else { return [:] }
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKWorkoutType.workoutType(),
                predicate: HKQuery.predicateForObjects(with: ids),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples as? [HKWorkout] ?? [])
            }
            healthStore.execute(query)
        }
        let summaries = workouts.map { workout in
            WorkoutSummary(
                id: workout.uuid,
                activityType: Self.activityTypeName(workout.workoutActivityType),
                activityName: Self.activityDisplayName(workout.workoutActivityType),
                startDate: workout.startDate,
                duration: workout.duration,
                distance: workout.totalDistance?.doubleValue(for: .meter())
            )
        }
        return Dictionary(summaries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func fetchHKWorkout(id: UUID) async -> HKWorkout? {
        await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForObject(with: id)
            let query = HKSampleQuery(
                sampleType: HKWorkoutType.workoutType(),
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples?.first as? HKWorkout)
            }
            healthStore.execute(query)
        }
    }

    /// Re-extract a full `DetailedWorkout` (route, HR/cadence/power series, splits,
    /// effort) from HealthKit for on-demand display. Returns `nil` if the workout
    /// can't be found or extraction fails.
    func getDetailedWorkout(for id: UUID) async -> DetailedWorkout? {
        guard let workout = await fetchHKWorkout(id: id) else { return nil }
        return try? await extractor.extractWorkout(workout)
    }

    /// A run's route for a file. Nil without one, or when Health can't be
    /// read now.
    func getRunTrack(for id: UUID) async -> RunTrack? {
        guard let workout = await fetchHKWorkout(id: id) else { return nil }
        return try? await extractor.runTrack(of: workout)
    }

    /// The heart rate of a workout already read, against its zones. Nil when
    /// it has none.
    func getHeartRateProfile(for detailed: DetailedWorkout) async -> HeartRateProfile? {
        guard let workout = await fetchHKWorkout(id: detailed.id) else { return nil }
        return await extractor.heartRateProfile(of: workout, detailed: detailed)
    }

    /// The route of a workout already read, moment by moment.
    func getRouteProfile(for detailed: DetailedWorkout) async -> RouteProfile {
        await extractor.routeProfile(of: detailed)
    }

    /// The earlier runs on the route of a run already read. Nil when there is
    /// no route to go by, or Health can't be read now.
    func getSameRouteRuns(for detailed: DetailedWorkout) async -> SameRouteRuns? {
        guard detailed.activityType == Self.activityTypeName(.running), detailed.route != nil else { return nil }
        return try? await sameRouteFinder.runs(like: detailed)
    }

    /// A run's form next to the athlete's usual. Nil when none of it was
    /// measured, or Health can't be read now.
    func getRunForm(for detailed: DetailedWorkout) async -> RunForm? {
        guard detailed.activityType == Self.activityTypeName(.running) else { return nil }
        return try? await runFormReader.form(of: detailed.id)
    }

    /// What each step of its session came to in a run already read. Nil when
    /// it wasn't run from a structured session, or its records don't fit one.
    func getIntervalResults(for detailed: DetailedWorkout) async -> IntervalResults? {
        let records = IntervalResults.Record.all(in: detailed)
        guard !records.isEmpty, let workout = await fetchHKWorkout(id: detailed.id) else { return nil }
        // The plan the Workout app kept is the one it ran. The session as
        // this phone has it is the next best, when it fits.
        let kept = await KeptPlans.shared.plan(of: workout).plan
        let plan = kept ?? scheduleManager?.sessionCounted(for: workout.uuid).flatMap { session in
            scheduleManager?.scheduledWorkouts.first { $0.plan.id == session }?.plan
        }
        guard case .custom(let custom)? = plan?.workout,
              custom.activity == workout.workoutActivityType, StepWording.isOnFoot(custom.activity)
        else { return nil }
        return IntervalResults(
            plan: custom, records: records, ranAsPlanned: kept != nil,
            alertEvery: DistanceAlert.currentInterval()?.meters
        )
    }

    nonisolated static func activityTypeName(_ type: HKWorkoutActivityType) -> String {
        // Returns a machine-readable identifier for the JSON payload
        activityMap[type]?.0 ?? "other(\(type.rawValue))"
    }

    nonisolated static func activityDisplayName(_ type: HKWorkoutActivityType) -> String {
        // Returns a human-readable name for the UI
        activityMap[type]?.1 ?? String(
            localized: "Workout (\(String(type.rawValue)))",
            comment: "Name for a workout of a kind the app has no name for. The placeholder is Apple Health's number for that kind."
        )
    }

    /// The identifier each kind of workout is uploaded under, and the name it
    /// goes by on screen. The first never changes with the language; the
    /// second is a noun for one workout: "a run", "a swim".
    nonisolated private static let activityMap: [HKWorkoutActivityType: (String, String)] = [
        .running: ("running", String(localized: "Run", comment: "Kind of workout, a noun: one run.")),
        .walking: ("walking", String(localized: "Walk", comment: "Kind of workout, a noun: one walk.")),
        .cycling: ("cycling", String(localized: "Cycle", comment: "Kind of workout, a noun: one bike ride.")),
        .hiking: ("hiking", String(localized: "Hike", comment: "Kind of workout, a noun: one hike.")),
        .swimming: ("swimming", String(localized: "Swim", comment: "Kind of workout, a noun: one swim.")),
        .crossTraining: ("crossTraining", String(localized: "Cross Training", comment: "Kind of workout.")),
        .functionalStrengthTraining: ("functionalStrength", String(localized: "Strength", comment: "Kind of workout: strength training.")),
        .traditionalStrengthTraining: ("traditionalStrength", String(localized: "Strength", comment: "Kind of workout: strength training.")),
        .yoga: ("yoga", String(localized: "Yoga", comment: "Kind of workout.")),
        .pilates: ("pilates", String(localized: "Pilates", comment: "Kind of workout.")),
        .elliptical: ("elliptical", String(localized: "Elliptical", comment: "Kind of workout: on an elliptical trainer.")),
        .rowing: ("rowing", String(localized: "Rowing", comment: "Kind of workout.")),
        .stairClimbing: ("stairClimbing", String(localized: "Stair Climbing", comment: "Kind of workout: on a stair machine.")),
        .highIntensityIntervalTraining: ("hiit", String(localized: "HIIT", comment: "Kind of workout: high-intensity interval training.")),
        .coreTraining: ("coreTraining", String(localized: "Core", comment: "Kind of workout: core training.")),
        .flexibility: ("flexibility", String(localized: "Flexibility", comment: "Kind of workout: stretching.")),
        .cooldown: ("cooldown", String(localized: "Cooldown", comment: "Kind of workout, and the easy last part of one.")),
        .mixedCardio: ("mixedCardio", String(localized: "Mixed Cardio", comment: "Kind of workout.")),
        .cardioDance: ("cardioDance", String(localized: "Cardio Dance", comment: "Kind of workout.")),
        .mindAndBody: ("mindAndBody", String(localized: "Mind & Body", comment: "Kind of workout.")),
        .play: ("play", String(localized: "Play", comment: "Kind of workout: playing, as children do. A noun.")),
        .other: ("other", String(localized: "Other", comment: "The last choice in a list: none of the above.")),
        .socialDance: ("socialDance", String(localized: "Social Dance", comment: "Kind of workout.")),
        .fitnessGaming: ("fitnessGaming", String(localized: "Fitness Gaming", comment: "Kind of workout.")),
        .skatingSports: ("skating", String(localized: "Skating", comment: "Kind of workout.")),
        .snowSports: ("snowSports", String(localized: "Snow Sports", comment: "Kind of workout.")),
        .downhillSkiing: ("downhillSkiing", String(localized: "Downhill Skiing", comment: "Kind of workout.")),
        .crossCountrySkiing: ("crossCountrySkiing", String(localized: "XC Skiing", comment: "Kind of workout: cross-country skiing, kept short.")),
        .snowboarding: ("snowboarding", String(localized: "Snowboarding", comment: "Kind of workout.")),
        .surfingSports: ("surfing", String(localized: "Surfing", comment: "Kind of workout.")),
        .tennis: ("tennis", String(localized: "Tennis", comment: "Kind of workout.")),
        .tableTennis: ("tableTennis", String(localized: "Table Tennis", comment: "Kind of workout.")),
        .badminton: ("badminton", String(localized: "Badminton", comment: "Kind of workout.")),
        .soccer: ("soccer", String(localized: "Soccer", comment: "Kind of workout: football, the one played with the feet.")),
        .basketball: ("basketball", String(localized: "Basketball", comment: "Kind of workout.")),
        .volleyball: ("volleyball", String(localized: "Volleyball", comment: "Kind of workout.")),
        .golf: ("golf", String(localized: "Golf", comment: "Kind of workout.")),
        .boxing: ("boxing", String(localized: "Boxing", comment: "Kind of workout.")),
        .kickboxing: ("kickboxing", String(localized: "Kickboxing", comment: "Kind of workout.")),
        .martialArts: ("martialArts", String(localized: "Martial Arts", comment: "Kind of workout.")),
        .climbing: ("climbing", String(localized: "Climbing", comment: "Kind of workout.")),
        .jumpRope: ("jumpRope", String(localized: "Jump Rope", comment: "Kind of workout.")),
        .stairs: ("stairs", String(localized: "Stairs", comment: "Kind of workout: climbing real stairs.")),
        .wheelchairWalkPace: ("wheelchairWalk", String(localized: "Wheelchair Walk", comment: "Kind of workout: in a wheelchair, at walking pace.")),
        .wheelchairRunPace: ("wheelchairRun", String(localized: "Wheelchair Run", comment: "Kind of workout: in a wheelchair, at running pace.")),
    ]
}
