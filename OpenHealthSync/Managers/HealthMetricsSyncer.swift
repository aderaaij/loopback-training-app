//
//  HealthMetricsSyncer.swift
//  OpenHealthSync
//
//  Created by Claude on 04/04/2026.
//

import Foundation
import HealthKit
import os

actor HealthMetricsSyncer {
    private let healthStore = HKHealthStore()
    private let apiClient: WorkoutAPIClient

    private let lastSyncKey = "healthMetricsLastSyncDate"
    private let lastNutritionSyncKey = "nutritionLastSyncDate"
    /// Set while the server still lacks the nutrition half of the history
    /// push, which can fail by itself.
    private let nutritionHistoryOwedKey = "nutritionHistoryOwed"
    private let sleepAnchorKey = "sleepSamplesAnchor"
    private let sleepStatusKey = "sleepSyncStatus"
    private let backfillDoneKey = "healthHistoryBackfillDone"
    /// Separate from `backfillDoneKey`, which is already `true` on every
    /// install that shipped before basal energy existed and so can never
    /// re-run. See `syncQuantityMetrics` for what this one-shot does.
    private let basalBackfillKey = "basalEnergyBackfillDone"
    /// The same one-shot for sleeping wrist temperature, which arrived later
    /// still. Counts attempts rather than storing a flag: the deep pass can
    /// run before the athlete has answered the permission sheet for the new
    /// type and come back empty, so it is retried a few times, and given up
    /// on for a watch that records none.
    private let wristTemperatureBackfillKey = "wristTemperatureBackfillAttempts"
    private let wristTemperatureBackfillDone = 3
    /// How far back each kind of data was shared when its history was sent
    /// (`HealthHistorySent`).
    private let historySentKey = "healthHistorySent"
    /// From when on Health lets the app read, as every pass finds it before it
    /// reads anything else.
    private var limits = HealthHistoryLimits()
    /// Asked for anew each time. The app can live on for days, and a calendar
    /// kept from its start would go on cutting days at the midnights of the
    /// zone the athlete has since left.
    private nonisolated var calendar: Calendar { .current }

    /// How far the one-shot history backfill reaches. A year comfortably
    /// covers the corrupted period and gives the server a real baseline.
    private let backfillMonths = 12
    /// How many days back every sync re-reads sleep by date, so that a day
    /// or two without any sync is still covered by the next one.
    private let sleepRecentDays = 3
    /// Samples per POST, to keep request bodies modest on flaky mobile links.
    private let uploadChunkSize = 2000
    /// Nutrition day rows per POST, same reasoning at day granularity.
    private let nutritionChunkSize = 400

    /// Share of a day's logged food entries that must actually carry a
    /// micronutrient before its daily sum is sent. Below this the sum is a
    /// partial subtotal masquerading as a total, so it's omitted instead.
    ///
    /// The exact figure is a judgement call, not a derived constant: 0.8 keeps
    /// a couple of unlabelled items from voiding an otherwise complete day
    /// while still rejecting the sparse case, where only a handful of entries
    /// in a day carry the field.
    private let microCoverageThreshold = 0.8

    /// Observers fire in bursts: one for each kind of data the watch hands
    /// over, one for each nutrient of a logged meal, all of them when the app
    /// starts. A pass is some thirty Health queries and up to four uploads.
    private let passes = OnePassAtATime()

    /// The one-shot history pass can also be started from Settings, so it
    /// needs a guard of its own against a second twelve-month upload.
    private var historyBackfillInFlight = false

    /// What was deleted in Apple Health, on its way to the server.
    private let deletions: HealthDeletionSync

    /// What the athlete shares at this moment.
    private let shared: @Sendable () -> DataDomains

    init(apiClient: WorkoutAPIClient, shared: @escaping @Sendable () -> DataDomains = { DataConsent.current }) {
        self.apiClient = apiClient
        self.shared = shared
        deletions = HealthDeletionSync(source: .health, store: .shared, apiClient: apiClient)
    }

    // MARK: - Authorization
    //
    // Read types are grouped by domain in `DataDomains`, and we ask only for
    // the domains the athlete consented to — a shorter sheet at onboarding, and
    // no authorization held for data we've no intention of reading.

    /// Requests read access for the consented domains.
    ///
    /// Runs on every launch, not only the first: HealthKit shows its sheet only
    /// for types it hasn't already asked about, so a repeat call is free, and
    /// it's what picks up domains enabled later in Settings and types added by
    /// a new build. Without it those types stay unauthorized and every query
    /// against them silently returns nothing.
    ///
    /// The return value means "the sheet was presented without error", nothing
    /// more — iOS will not report what the athlete chose for read access. See
    /// `DataDomains` for why, and `lastSampleDates(for:)` for what we use in
    /// its place.
    @discardableResult
    func requestAuthorization(for domains: DataDomains) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let types = domains.healthKitReadTypes
        guard !types.isEmpty else { return true }
        do {
            try await healthStore.requestAuthorization(toShare: [], read: types)
            return true
        } catch {
            AppLog.health.error("HealthKit authorization failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Whether `requestAuthorization` has something to ask the athlete.
    func wouldAskPermission(for domains: DataDomains) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let status = try? await healthStore.statusForAuthorizationRequest(
            toShare: [], read: domains.healthKitReadTypes
        )
        return status == .shouldRequest
    }

    // MARK: - Evidence

    /// When each domain last produced a sample, or nil if it never has within
    /// the search window.
    ///
    /// This is the closest thing to a read-permission check that HealthKit
    /// allows. It cannot separate "denied" from "nothing recorded" — an athlete
    /// who withheld sleep and one who doesn't wear a watch overnight look
    /// identical here — so it drives suggestions ("we're not seeing this"),
    /// never assertions about what the athlete did or granted.
    func lastSampleDates(for domains: DataDomains) async -> [DataDomains: Date] {
        var result: [DataDomains: Date] = [:]
        for domain in domains.elements {
            guard let type = domain.sentinelType else { continue }
            if let date = await mostRecentSampleDate(of: type) {
                result[domain] = date
            }
        }
        return result
    }

    private func mostRecentSampleDate(of type: HKSampleType) async -> Date? {
        await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
            ) { _, samples, _ in
                // An error and an empty result mean the same thing to the
                // caller: no evidence. Denied read access surfaces as one or
                // the other depending on the type, and neither is reportable
                // as denial.
                continuation.resume(returning: samples?.first?.startDate)
            }
            healthStore.execute(query)
        }
    }

    // MARK: - Characteristics

    /// The user's date of birth, if readable. Characteristic authorization
    /// can't be queried, so we just attempt the read (after requesting auth)
    /// and return nil on denial/absence. Used once during onboarding.
    func dateOfBirthComponents() -> DateComponents? {
        try? healthStore.dateOfBirthComponents()
    }

    // MARK: - Sync

    func syncMetrics() async throws {
        try await passes.run {
            // Health wakes the app after a sign-out too.
            guard await self.apiClient.isConfigured else { return }
            try await SyncPositions.asOnePass { try await self.syncMetricsOnce() }
        }
    }

    /// Asked before every upload. A pass goes by what was shared when it
    /// began, and with a year of history to send it can take minutes: what is
    /// switched off meanwhile must not go. The pass ends there, and the change
    /// starts one of its own for the rest.
    private func checkStillShared(_ domains: DataDomains) throws {
        guard shared().isSuperset(of: domains) else { throw CancellationError() }
    }

    private func syncMetricsOnce() async throws {
        let domains = shared()

        // Training-only athletes never reach HealthKit here: their workouts
        // arrive through WorkoutManager's own path, and every leg below reads
        // data they've declined to share.
        guard !domains.intersection([.recovery, .body, .activity, .nutrition]).isEmpty else { return }

        try await readLimits(for: domains)

        // One-shot history push, retried on every sync trigger until it lands,
        // and idempotent server-side so a half-finished attempt costs nothing.
        // It sits here rather than on the sleep path because it covers every
        // domain — an athlete sharing nutrition but not recovery still needs
        // their history uploaded.
        if !UserDefaults.standard.bool(forKey: backfillDoneKey), !historyBackfillInFlight {
            do {
                try await backfillHealthHistory(domains: domains)
            } catch {
                AppLog.health.error("History backfill failed: \(String(describing: error), privacy: .public)")
            }
        } else if !historyBackfillInFlight {
            await sendNewlySharedHistory(domains: domains)
        }

        // Sleep ships as raw samples on its own path; its errors are recorded
        // rather than thrown so a sleep hiccup can't starve the quantity
        // metrics below, and vice versa.
        if domains.contains(.recovery) {
            await syncSleepSamples()
        }

        let now = Date()
        // Captured before the quantity pass advances `lastSyncKey`, so
        // nutrition's window reaches back from the *previous* sync rather than
        // from this one.
        let nutritionStart = nutritionWindowStart(now)

        // The quantity error is held rather than thrown immediately: nutrition
        // ships on its own endpoint and must still run, exactly as sleep does
        // above. It's rethrown at the end so callers keep the old contract.
        var quantityError: Error?
        if !domains.intersection([.recovery, .body, .activity]).isEmpty {
            do {
                try await syncQuantityMetrics(now: now, domains: domains)
            } catch {
                quantityError = error
            }
        }

        // Nutrition ships on its own endpoint; its errors are logged rather
        // than thrown so a food-logging hiccup can't starve the quantity
        // metrics.
        if domains.contains(.nutrition) {
            do {
                try await syncNutrition(from: nutritionStart, to: now)
            } catch {
                AppLog.health.error("Nutrition sync failed: \(String(describing: error), privacy: .public)")
            }
        }

        // Last, so that it can't hold up anything new, and after the uploads
        // on purpose: what it reads from Health is then newer than what they
        // sent. Not during a history push, which could put back what this
        // takes away.
        if !historyBackfillInFlight {
            do {
                try await deletions.run(domains: domains.intersection(shared()), shared: shared, limits: limits)
            } catch {
                AppLog.health.error("Passing on deletions failed: \(String(describing: error), privacy: .public)")
            }
        }

        if let quantityError { throw quantityError }
    }

    // MARK: - Limited history
    //
    // On iOS 27 the athlete can share only the recent part of a kind of data,
    // and the rest later (`Models/HealthHistoryLimits.swift`).

    private var historyAccess: HealthHistoryAccess { HealthHistoryAccess(healthStore: healthStore) }

    /// Finds out from when on the consented data can be read, and notes the
    /// limits that are new.
    private func readLimits(for domains: DataDomains) async throws {
        let types = Self.dailyTypes(domains)
        var sent = HealthHistorySent(key: historySentKey)
        let found = try await historyAccess.limits(on: types, noted: sent)
        limits.update(Set(types.map(\.identifier)), with: found)
        sent.note(found)
        sent.save(key: historySentKey)
    }

    /// What this syncer reads. Workouts and what is recorded during them are
    /// `WorkoutManager`'s.
    private static func dailyTypes(_ domains: DataDomains) -> Set<HKSampleType> {
        domains.subtracting(.training).sampleTypes
    }

    /// The kinds of data that turn out to be readable from before what was
    /// sent of them. Empty without a query for whoever never set a limit.
    private func newlyReadable(in domains: DataDomains, from start: Date) async -> Set<String> {
        let types = Self.dailyTypes(domains)
        let stretches = HealthHistorySent(key: historySentKey).toLookInto(
            Set(types.map(\.identifier)), now: limits, from: start, calendar: calendar
        )
        return await historyAccess.readable(types, in: stretches)
    }

    /// The athlete shares more of the past than when it was sent: it goes
    /// again, once, for the domains it is about.
    private func sendNewlySharedHistory(domains: DataDomains) async {
        // After signing in to another account, what was recorded before is
        // not to be sent, whatever Health shares of it.
        let start = max(historyStart(Date()), SyncPositions.healthBegins() ?? .distantPast)
        let readable = await newlyReadable(in: domains, from: start)
        let widened = domains.elements.filter { domain in
            Self.dailyTypes(domain).contains { readable.contains($0.identifier) }
        }
        guard !widened.isEmpty else { return }
        AppLog.health.info("Health shares older data now, sending the history again")
        do {
            _ = try await backfillOnce(domains: DataDomains(widened))
        } catch {
            AppLog.health.error("Sending newly shared history failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// The domains of which Health holds an older part back, for the athlete
    /// to see. Empty when it tells of no limit, which is not the same as
    /// sharing everything.
    func historyNotices(for domains: DataDomains) async -> [DataDomains: HealthHistoryLimits.Notice] {
        guard let found = try? await historyAccess.limits(
            on: domains.sampleTypes, noted: HealthHistorySent(key: historySentKey)
        ) else { return [:] }
        return domains.elements.reduce(into: [:]) { notices, domain in
            notices[domain] = found.notice(for: Set(domain.sampleTypes.map(\.identifier)), calendar: calendar)
        }
    }

    private func syncQuantityMetrics(now: Date, domains: DataDomains) async throws {
        let startDate: Date

        // One-shot deep pass the first time a build with basal energy syncs.
        // Basal is a new read type, so every day already stored carries a null
        // in that column while the Watch has been writing basal the whole time;
        // widening the window once fills them in. Safe against the existing
        // rows — the server upserts field-by-field, and every other metric in
        // the window recomputes to the same whole-day value it already holds.
        // Only meaningful when daily activity is shared — basal energy lives in
        // that domain, so an athlete who hasn't shared it has nothing to fill
        // in and mustn't pay for a twelve-month pass.
        let isBasalBackfill = domains.contains(.activity)
            && !UserDefaults.standard.bool(forKey: basalBackfillKey)

        // The same deep pass for sleeping wrist temperature (recovery domain).
        // Its history is what the server compares an illness against.
        let wristAttempts = UserDefaults.standard.integer(forKey: wristTemperatureBackfillKey)
        let isWristBackfill = domains.contains(.recovery) && wristAttempts < wristTemperatureBackfillDone

        if isBasalBackfill || isWristBackfill {
            startDate = historyStart(now)
        } else if let lastSync = UserDefaults.standard.object(forKey: lastSyncKey) as? Date {
            // A week further back, as nutrition does: a ring's app that
            // writes only when it is opened, or a watch out of reach for a
            // weekend, fills in days after they were sent. The window must
            // open on a local midnight: these are whole-day totals and the
            // server upsert overwrites whole fields, so a window edge landing
            // mid-day truncates every re-sent day to its tail — the July
            // sleep/steps corruption.
            startDate = Self.windowStart(lastSync: lastSync, now: now, calendar: calendar)
        } else {
            // First sync: last 7 days
            startDate = Self.windowStart(lastSync: nil, now: now, calendar: calendar)
        }

        let firstDay = SyncPositions.firstDay(calendar: calendar)
        let metrics = try await fetchMetrics(from: startDate, to: now, domains: domains).filter { $0.date >= firstDay }
        if isWristBackfill, metrics.isEmpty {
            // Nothing to upload, but the attempt still counts.
            SyncPositions.write(wristAttempts + 1, forKey: wristTemperatureBackfillKey)
        }
        guard !metrics.isEmpty else { return }

        try checkStillShared(domains.intersection([.recovery, .body, .activity]))
        let payload = HealthMetricsBulkPayload(metrics: metrics)
        try await apiClient.sendHealthMetrics(payload)

        SyncPositions.write(now, forKey: lastSyncKey)
        // Only after the upload landed: a throw above leaves the flag unset so
        // the next sync retries the deep pass rather than skipping it forever.
        if isBasalBackfill {
            SyncPositions.write(true, forKey: basalBackfillKey)
        }
        if isWristBackfill {
            // Done once it found readings; otherwise one attempt nearer giving up.
            let found = metrics.contains { $0.wristTemperature != nil }
            SyncPositions.write(
                found ? wristTemperatureBackfillDone : wristAttempts + 1,
                forKey: wristTemperatureBackfillKey
            )
        }
        AppLog.health.info("Synced \(metrics.count) days of health metrics")
    }

    // MARK: - Fetch All Metrics

    /// Every reading by day begins here: not on the day the athlete's limit
    /// cuts, whose total would be its tail.
    private func firstDay(of type: HKSampleType, from start: Date) -> Date {
        limits.firstDay(of: type.identifier, from: start, calendar: calendar)
    }

    /// Nil for a kind of data that can't be had, which leaves it out of the
    /// day. Throws when Health is closed: days would come out empty or with
    /// holes, and the sync would count as done.
    private func ifOpen<Value: Sendable>(
        _ read: @Sendable () async throws -> Value
    ) async throws -> Value? {
        try await TryAgainLater.unlessClosed(read)
    }

    private func fetchMetrics(
        from startDate: Date,
        to endDate: Date,
        domains: DataDomains
    ) async throws -> [DailyHealthMetrics] {
        let dateFormatter = ScheduleDay.formatter(timeZone: calendar.timeZone)

        let recovery = domains.contains(.recovery)
        let body = domains.contains(.body)
        let activity = domains.contains(.activity)

        // Fetch all consented metric types concurrently; an unconsented one
        // resolves to an empty dictionary without touching HealthKit, so the
        // day rows below simply carry nil for it and the server reads that as
        // "not tracked". Sleep is absent by design: it goes to the server as
        // raw samples (see syncSleepSamples), never as an app-computed total.
        async let restingHRData = ifOpen { try await self.fetchAverageByDay(.restingHeartRate, unit: .beatsPerMinute(), from: startDate, to: endDate, enabled: recovery) }
        async let hrvData = ifOpen { try await self.fetchAverageByDay(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: startDate, to: endDate, enabled: recovery) }
        async let weightData = ifOpen { try await self.fetchLatestByDay(.bodyMass, unit: .gramUnit(with: .kilo), from: startDate, to: endDate, enabled: body) }
        async let vo2Data = ifOpen { try await self.fetchAverageByDay(.vo2Max, unit: HKUnit(from: "ml/kg*min"), from: startDate, to: endDate, enabled: body) }
        async let stepsData = ifOpen { try await self.fetchSumByDay(.stepCount, unit: .count(), from: startDate, to: endDate, enabled: activity) }
        async let energyData = ifOpen { try await self.fetchSumByDay(.activeEnergyBurned, unit: .kilocalorie(), from: startDate, to: endDate, enabled: activity) }
        // Cumulative like active energy, so the same whole-day sum applies —
        // and the same midnight-snapped window is what keeps it whole.
        async let basalData = ifOpen { try await self.fetchSumByDay(.basalEnergyBurned, unit: .kilocalorie(), from: startDate, to: endDate, enabled: activity) }
        async let bodyFatData = ifOpen { try await self.fetchLatestByDay(.bodyFatPercentage, unit: .percent(), from: startDate, to: endDate, enabled: body) }
        async let leanMassData = ifOpen { try await self.fetchLatestByDay(.leanBodyMass, unit: .gramUnit(with: .kilo), from: startDate, to: endDate, enabled: body) }
        async let respRateData = ifOpen { try await self.fetchAverageByDay(.respiratoryRate, unit: .beatsPerMinute(), from: startDate, to: endDate, enabled: recovery) }
        async let spo2Data = ifOpen { try await self.fetchAverageByDay(.oxygenSaturation, unit: .percent(), from: startDate, to: endDate, enabled: recovery) }
        async let wristTempData = ifOpen { try await self.fetchSleepingWristTemperatureByWakeDay(from: startDate, to: endDate, enabled: recovery) }

        let restingHR = try await restingHRData ?? [:]
        let hrv = try await hrvData ?? [:]
        let weight = try await weightData ?? [:]
        let vo2 = try await vo2Data ?? [:]
        let steps = try await stepsData ?? [:]
        let energy = try await energyData ?? [:]
        let basal = try await basalData ?? [:]
        let bodyFat = try await bodyFatData ?? [:]
        let leanMass = try await leanMassData ?? [:]
        let respRate = try await respRateData ?? [:]
        let spo2 = try await spo2Data ?? [:]
        let wristTemp = try await wristTempData ?? [:]

        // Collect all dates that have any data
        var allDates = Set<Date>()
        for dict in [restingHR, hrv, weight, vo2, steps, energy, basal, bodyFat, leanMass, respRate, spo2, wristTemp] {
            allDates.formUnion(dict.keys)
        }

        return allDates.sorted().compactMap { dayStart in
            let dateString = dateFormatter.string(from: dayStart)

            // Skip days with no data at all
            let hasAnyMetric = restingHR[dayStart] != nil || hrv[dayStart] != nil ||
                weight[dayStart] != nil || vo2[dayStart] != nil ||
                steps[dayStart] != nil || energy[dayStart] != nil ||
                basal[dayStart] != nil ||
                bodyFat[dayStart] != nil || leanMass[dayStart] != nil ||
                respRate[dayStart] != nil || spo2[dayStart] != nil ||
                wristTemp[dayStart] != nil

            guard hasAnyMetric else { return nil }

            // Convert body fat and SpO2 from 0-1 to 0-100
            let bodyFatPct = bodyFat[dayStart].map { $0 * 100 }
            let spo2Pct = spo2[dayStart].map { $0 * 100 }

            return DailyHealthMetrics(
                date: dateString,
                restingHeartRate: restingHR[dayStart],
                hrvSdnn: hrv[dayStart],
                weight: weight[dayStart],
                vo2Max: vo2[dayStart],
                steps: steps[dayStart].map { Int($0) },
                activeEnergyBurned: energy[dayStart],
                basalEnergyBurned: basal[dayStart],
                bodyFatPercentage: bodyFatPct,
                leanBodyMass: leanMass[dayStart],
                respiratoryRate: respRate[dayStart],
                spo2: spo2Pct,
                wristTemperature: wristTemp[dayStart]
            )
        }
    }

    // MARK: - Nutrition
    //
    // Dietary intake ships to POST /api/nutrition as whole-day totals. Every
    // dietary quantity in HealthKit is cumulative, so each field is a
    // `fetchSumByDay` — the same query shape steps and active energy use.

    private func syncNutrition(from startDate: Date, to endDate: Date) async throws {
        let days = try await fetchNutritionDays(from: startDate, to: endDate)
        // Nothing logged in the window is a normal state, not an error — and
        // it's indistinguishable from denied dietary authorization, so it must
        // never be reported as a fact about what the athlete ate.
        if !days.isEmpty {
            try await uploadNutrition(days)
            AppLog.health.info("Synced \(days.count) days of nutrition")
        }
        SyncPositions.write(endDate, forKey: lastNutritionSyncKey)
        SyncPositions.remove(nutritionHistoryOwedKey)
    }

    /// Chunked day upsert. A rolling sync sends a handful of days and a
    /// 12-month backfill about 365, so the chunk only ever bites if
    /// `backfillMonths` grows a lot — it's here to bound the body, not because
    /// today's payloads are large.
    func uploadNutrition(_ all: [DailyNutrition]) async throws {
        let firstDay = SyncPositions.firstDay(calendar: calendar)
        let days = all.filter { $0.date >= firstDay }
        var index = 0
        while index < days.count {
            let chunk = Array(days[index ..< min(index + nutritionChunkSize, days.count)])
            try checkStillShared(.nutrition)
            try await apiClient.sendNutrition(NutritionBulkPayload(days: chunk))
            index += nutritionChunkSize
        }
    }

    /// Nutrition is logged retroactively — dinner entered next morning, a day
    /// corrected days later — so the window reaches back further than the
    /// metrics window's 1-day overlap. Statistics queries are cheap; a missed
    /// retroactive edit is permanent.
    ///
    /// The `startOfDay` is load-bearing, not hygiene: these are whole-day
    /// totals and the server upsert overwrites field-by-field, so a window edge
    /// landing mid-day would store that day's *tail* — the exact mechanism that
    /// corrupted July's sleep and steps.
    ///
    /// Counted from nutrition's own last sync: the metrics can have gone well
    /// for weeks while this endpoint failed, and an athlete who shares only
    /// nutrition has no metrics sync at all. The metrics' date stands in on a
    /// phone that has yet to write this one.
    private func nutritionWindowStart(_ now: Date) -> Date {
        if UserDefaults.standard.bool(forKey: nutritionHistoryOwedKey) {
            return historyStart(now)
        }
        let lastSync = (UserDefaults.standard.object(forKey: lastNutritionSyncKey)
            ?? UserDefaults.standard.object(forKey: lastSyncKey)) as? Date
        return Self.windowStart(lastSync: lastSync, now: now, calendar: calendar)
    }

    /// Where a sync of whole days opens: on the midnight a week before the
    /// last one. A last sync still to come was written while the phone's clock
    /// was ahead. Taken at its word, the window would open after today, and
    /// nothing would go until that day had come.
    static func windowStart(lastSync: Date?, now: Date, calendar: Calendar) -> Date {
        let from = min(lastSync ?? now, now)
        return calendar.startOfDay(for: calendar.date(byAdding: .day, value: -7, to: from) ?? from)
    }

    /// Where a pass over the whole history opens.
    private func historyStart(_ now: Date) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .month, value: -backfillMonths, to: now) ?? now)
    }

    private func fetchNutritionDays(from startDate: Date, to endDate: Date) async throws -> [DailyNutrition] {
        let dateFormatter = ScheduleDay.formatter(timeZone: calendar.timeZone)

        async let energyData = ifOpen { try await self.fetchSumByDay(.dietaryEnergyConsumed, unit: .kilocalorie(), from: startDate, to: endDate) }
        async let carbsData = ifOpen { try await self.fetchSumByDay(.dietaryCarbohydrates, unit: .gram(), from: startDate, to: endDate) }
        async let proteinData = ifOpen { try await self.fetchSumByDay(.dietaryProtein, unit: .gram(), from: startDate, to: endDate) }
        async let fatData = ifOpen { try await self.fetchSumByDay(.dietaryFatTotal, unit: .gram(), from: startDate, to: endDate) }
        async let satFatData = ifOpen { try await self.fetchSumByDay(.dietaryFatSaturated, unit: .gram(), from: startDate, to: endDate) }
        async let fiberData = ifOpen { try await self.fetchSumByDay(.dietaryFiber, unit: .gram(), from: startDate, to: endDate) }
        async let sugarData = ifOpen { try await self.fetchSumByDay(.dietarySugar, unit: .gram(), from: startDate, to: endDate) }
        async let sodiumData = ifOpen { try await self.fetchSumByDay(.dietarySodium, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let potassiumData = ifOpen { try await self.fetchSumByDay(.dietaryPotassium, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let cholesterolData = ifOpen { try await self.fetchSumByDay(.dietaryCholesterol, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let waterData = ifOpen { try await self.fetchSumByDay(.dietaryWater, unit: .literUnit(with: .milli), from: startDate, to: endDate) }
        async let caffeineData = ifOpen { try await self.fetchSumByDay(.dietaryCaffeine, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let ironData = ifOpen { try await self.fetchSumByDay(.dietaryIron, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let calciumData = ifOpen { try await self.fetchSumByDay(.dietaryCalcium, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let magnesiumData = ifOpen { try await self.fetchSumByDay(.dietaryMagnesium, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let vitaminCData = ifOpen { try await self.fetchSumByDay(.dietaryVitaminC, unit: .gramUnit(with: .milli), from: startDate, to: endDate) }
        async let entryData = ifOpen { try await self.fetchDietaryEntries(from: startDate, to: endDate) }
        // Coverage counts for the gate below: how many of a day's logged
        // entries actually carried each micronutrient.
        async let ironCountData = ifOpen { try await self.fetchSampleCountByDay(.dietaryIron, from: startDate, to: endDate) }
        async let calciumCountData = ifOpen { try await self.fetchSampleCountByDay(.dietaryCalcium, from: startDate, to: endDate) }
        async let magnesiumCountData = ifOpen { try await self.fetchSampleCountByDay(.dietaryMagnesium, from: startDate, to: endDate) }
        async let vitaminCCountData = ifOpen { try await self.fetchSampleCountByDay(.dietaryVitaminC, from: startDate, to: endDate) }

        let energy = try await energyData ?? [:]
        let carbs = try await carbsData ?? [:]
        let protein = try await proteinData ?? [:]
        let fat = try await fatData ?? [:]
        let satFat = try await satFatData ?? [:]
        let fiber = try await fiberData ?? [:]
        let sugar = try await sugarData ?? [:]
        let sodium = try await sodiumData ?? [:]
        let potassium = try await potassiumData ?? [:]
        let cholesterol = try await cholesterolData ?? [:]
        let water = try await waterData ?? [:]
        let caffeine = try await caffeineData ?? [:]
        let iron = try await ironData ?? [:]
        let calcium = try await calciumData ?? [:]
        let magnesium = try await magnesiumData ?? [:]
        let vitaminC = try await vitaminCData ?? [:]
        let entries = try await entryData ?? (counts: [:], sources: [:])
        let ironCount = try await ironCountData ?? [:]
        let calciumCount = try await calciumCountData ?? [:]
        let magnesiumCount = try await magnesiumCountData ?? [:]
        let vitaminCCount = try await vitaminCCountData ?? [:]

        // Only days that actually carry a dietary sample get a row. Every date
        // here came from some dictionary's keys, so a row is never all-null.
        var allDates = Set<Date>()
        for dict in [energy, carbs, protein, fat, satFat, fiber, sugar, sodium,
                     potassium, cholesterol, water, caffeine,
                     iron, calcium, magnesium, vitaminC] {
            allDates.formUnion(dict.keys)
        }
        allDates.formUnion(entries.counts.keys)

        // How many micro readings were dropped as too sparse to mean anything,
        // logged once per pass so the gate's effect is visible rather than
        // silent.
        var suppressedMicros = 0

        /// True when enough of the day's logged entries carried the nutrient for
        /// its daily sum to be worth sending. See `microCoverageThreshold`.
        func isCovered(_ sampleCounts: [Date: Int], on dayStart: Date) -> Bool {
            // No entry count means coverage can't be computed at all, and an
            // unverifiable reading is treated exactly like a sparse one.
            guard let logged = entries.counts[dayStart], logged > 0,
                  let withNutrient = sampleCounts[dayStart] else { return false }
            return Double(withNutrient) / Double(logged) >= microCoverageThreshold
        }

        let days = allDates.sorted().map { dayStart in
            // A micronutrient sum over a sparse subset of entries is not a
            // daily total — food databases carry macros on nearly every entry
            // and micros on a fraction, and `cumulativeSum` faithfully adds up
            // only the few that had the field. Sending one anyway produced iron
            // at ~10% of any plausible intake, which reads to the coach as
            // severe deficiency. So a micro ships only when it's well covered;
            // otherwise it's omitted, which the server already reads as "not
            // tracked" rather than zero.
            //
            // This also means the field heals itself: a food logger with
            // complete nutrient data (Cronometer and similar pull from
            // USDA/NCCDB) clears the threshold on its own, and `sources`
            // records which app earned the trust.
            var micros: [String: Double] = [:]
            for (key, values, counts) in [
                ("iron_mg", iron, ironCount),
                ("calcium_mg", calcium, calciumCount),
                ("magnesium_mg", magnesium, magnesiumCount),
                ("vitamin_c_mg", vitaminC, vitaminCCount),
            ] {
                guard let value = values[dayStart] else { continue }
                if isCovered(counts, on: dayStart) {
                    micros[key] = value
                } else {
                    suppressedMicros += 1
                }
            }

            return DailyNutrition(
                date: dateFormatter.string(from: dayStart),
                energyKcal: energy[dayStart],
                carbsG: carbs[dayStart],
                proteinG: protein[dayStart],
                fatG: fat[dayStart],
                saturatedFatG: satFat[dayStart],
                fiberG: fiber[dayStart],
                sugarG: sugar[dayStart],
                sodiumMg: sodium[dayStart],
                potassiumMg: potassium[dayStart],
                cholesterolMg: cholesterol[dayStart],
                waterMl: water[dayStart],
                caffeineMg: caffeine[dayStart],
                micros: micros.isEmpty ? nil : micros,
                entryCount: entries.counts[dayStart],
                sources: entries.sources[dayStart],
                // Today's totals are always incomplete — the athlete hasn't
                // finished eating. The value is real, just partial; the flag
                // keeps it out of server-side averages until a later sync
                // re-sends the day complete.
                partial: calendar.isDateInToday(dayStart)
            )
        }

        if suppressedMicros > 0 {
            AppLog.health.info("Nutrition: omitted \(suppressedMicros) micronutrient reading(s) across \(days.count) day(s) — too few logged entries carried them to be a daily total")
        }
        return days
    }

    /// Entry count and writing apps per day, from one sample query over the
    /// whole window (not one per day). Dietary energy stands in for every
    /// nutrient: food-logging apps write a meal's nutrients together.
    private func fetchDietaryEntries(
        from startDate: Date,
        to endDate: Date
    ) async throws -> (counts: [Date: Int], sources: [Date: [String]]) {
        let startDate = firstDay(of: HKQuantityType(.dietaryEnergyConsumed), from: startDate)
        guard startDate < endDate else { return ([:], [:]) }
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKQuantityType(.dietaryEnergyConsumed),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                var counts: [Date: Int] = [:]
                var sources: [Date: Set<String>] = [:]
                for sample in samples ?? [] {
                    let dayStart = self.calendar.startOfDay(for: sample.startDate)
                    counts[dayStart, default: 0] += 1
                    sources[dayStart, default: []].insert(sample.sourceRevision.source.name)
                }
                continuation.resume(returning: (counts, sources.mapValues { $0.sorted() }))
            }

            healthStore.execute(query)
        }
    }

    /// Number of samples per day for one dietary type. Paired with the dietary
    /// entry count, this measures what share of a day's logged food actually
    /// reported the nutrient — the difference between a daily total and a sum
    /// over whichever entries happened to carry the field.
    private func fetchSampleCountByDay(
        _ identifier: HKQuantityTypeIdentifier,
        from startDate: Date,
        to endDate: Date
    ) async throws -> [Date: Int] {
        let startDate = firstDay(of: HKQuantityType(identifier), from: startDate)
        guard startDate < endDate else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKQuantityType(identifier),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var counts: [Date: Int] = [:]
                for sample in samples ?? [] {
                    counts[self.calendar.startOfDay(for: sample.startDate), default: 0] += 1
                }
                continuation.resume(returning: counts)
            }

            healthStore.execute(query)
        }
    }

    /// Most recent body-mass reading within the last 90 days. Read locally for
    /// the Trends screen's protein-per-kg figure — when the body domain is
    /// shared the app already holds that authorization, so one number doesn't
    /// need a server round-trip. Returns nil when it isn't, and the caller
    /// drops the per-kg figure rather than guessing a weight.
    func latestBodyMassKg() async -> Double? {
        guard DataConsent.current.contains(.body) else { return nil }
        let end = Date()
        guard let start = calendar.date(byAdding: .day, value: -90, to: end) else { return nil }
        let byDay = (try? await fetchLatestByDay(
            .bodyMass, unit: .gramUnit(with: .kilo), from: start, to: end
        )) ?? [:]
        return byDay.max { $0.key < $1.key }?.value
    }

    // MARK: - Sum by Day (steps, active energy)

    /// `enabled: false` returns an empty result without running a query. That's
    /// the domain gate: an unconsented type is never read, rather than read and
    /// then discarded.
    private func fetchSumByDay(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        from startDate: Date,
        to endDate: Date,
        enabled: Bool = true
    ) async throws -> [Date: Double] {
        guard enabled else { return [:] }
        let quantityType = HKQuantityType(identifier)
        let startDate = firstDay(of: quantityType, from: startDate)
        guard startDate < endDate else { return [:] }
        let interval = DateComponents(day: 1)
        let anchorDate = calendar.startOfDay(for: startDate)

        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: anchorDate,
                intervalComponents: interval
            )

            query.initialResultsHandler = { _, results, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                var dayValues: [Date: Double] = [:]
                results?.enumerateStatistics(from: startDate, to: endDate) { stats, _ in
                    if let sum = stats.sumQuantity() {
                        let dayStart = self.calendar.startOfDay(for: stats.startDate)
                        dayValues[dayStart] = sum.doubleValue(for: unit)
                    }
                }
                continuation.resume(returning: dayValues)
            }

            healthStore.execute(query)
        }
    }

    // MARK: - Average by Day (resting HR, HRV, VO2Max, respiratory rate, SpO2)

    private func fetchAverageByDay(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        from startDate: Date,
        to endDate: Date,
        enabled: Bool = true
    ) async throws -> [Date: Double] {
        guard enabled else { return [:] }
        let quantityType = HKQuantityType(identifier)
        let startDate = firstDay(of: quantityType, from: startDate)
        guard startDate < endDate else { return [:] }
        let interval = DateComponents(day: 1)
        let anchorDate = calendar.startOfDay(for: startDate)

        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: .discreteAverage,
                anchorDate: anchorDate,
                intervalComponents: interval
            )

            query.initialResultsHandler = { _, results, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                var dayValues: [Date: Double] = [:]
                results?.enumerateStatistics(from: startDate, to: endDate) { stats, _ in
                    if let avg = stats.averageQuantity() {
                        let dayStart = self.calendar.startOfDay(for: stats.startDate)
                        dayValues[dayStart] = avg.doubleValue(for: unit)
                    }
                }
                continuation.resume(returning: dayValues)
            }

            healthStore.execute(query)
        }
    }

    // MARK: - Sleeping wrist temperature

    /// One reading per night, in °C, keyed by the day the athlete woke up.
    ///
    /// Not a statistics query like the others: the sample spans the whole
    /// night, so it usually starts on the evening before, and bucketing by
    /// start would file last night's reading under yesterday. The day it ends
    /// on is the day it describes, which is also how the server attributes
    /// sleep. Two readings ending on one day (a nap the watch measured) keep
    /// the later one.
    private func fetchSleepingWristTemperatureByWakeDay(
        from startDate: Date,
        to endDate: Date,
        enabled: Bool = true
    ) async throws -> [Date: Double] {
        guard enabled else { return [:] }
        let quantityType = HKQuantityType(.appleSleepingWristTemperature)
        let startDate = firstDay(of: quantityType, from: startDate)
        guard startDate < endDate else { return [:] }
        // Any sample that ends inside the window, wherever it started.
        let predicate = NSPredicate(
            format: "%K >= %@ AND %K <= %@",
            HKPredicateKeyPathEndDate, startDate as NSDate,
            HKPredicateKeyPathEndDate, endDate as NSDate
        )

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var dayValues: [Date: Double] = [:]
                for case let sample as HKQuantitySample in samples ?? [] {
                    let wakeDay = self.calendar.startOfDay(for: sample.endDate)
                    dayValues[wakeDay] = sample.quantity.doubleValue(for: .degreeCelsius())
                }
                continuation.resume(returning: dayValues)
            }
            healthStore.execute(query)
        }
    }

    // MARK: - Latest by Day (weight, body fat, lean mass)

    private func fetchLatestByDay(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        from startDate: Date,
        to endDate: Date,
        enabled: Bool = true
    ) async throws -> [Date: Double] {
        guard enabled else { return [:] }
        let quantityType = HKQuantityType(identifier)
        let startDate = firstDay(of: quantityType, from: startDate)
        guard startDate < endDate else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                var dayValues: [Date: Double] = [:]
                for sample in (samples as? [HKQuantitySample]) ?? [] {
                    let dayStart = self.calendar.startOfDay(for: sample.startDate)
                    // Keep the latest sample per day (overwrites earlier ones)
                    dayValues[dayStart] = sample.quantity.doubleValue(for: unit)
                }
                continuation.resume(returning: dayValues)
            }

            healthStore.execute(query)
        }
    }

    // MARK: - Sleep Samples (raw)
    //
    // Sleep is never aggregated on-device. Raw samples — every stage,
    // including `unspecified` and `in_bed` — go to POST /api/health/sleep/samples;
    // the server merges overlaps (sweep-line, one winner per slice) and
    // attributes nights noon-to-noon, so merge logic can iterate without app
    // releases.

    private func syncSleepSamples() async {
        // Two passes that share nothing but the upload call, so that one
        // going wrong cannot keep the other from running. The recent pass
        // goes first: it is the one the athlete's nights depend on.
        do {
            try await syncRecentSleepSamples()
            recordSleepSuccess(.recent)
        } catch {
            recordSleepFailure(.recent, error)
        }
        do {
            try await syncLateSleepSamples()
            recordSleepSuccess(.late)
        } catch {
            recordSleepFailure(.late, error)
        }
    }

    /// Re-reads the last few days by date and sends them all, every sync.
    ///
    /// It keeps no position between runs, so there is nothing saved on the
    /// phone that can go stale and quietly stop it. The server stores each
    /// sample once and rebuilds a night from everything it holds, so sending
    /// the same nights again changes nothing.
    private func syncRecentSleepSamples() async throws {
        let now = Date()
        let start = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: -sleepRecentDays, to: now) ?? now
        )
        let samples = try await fetchSleepSampleHistory(from: start, to: now)
        guard !samples.isEmpty else { return }
        let result = try await uploadSleepSamples(samples)
        if result.stored > 0 {
            AppLog.health.info("Recent sleep: sent \(samples.count), server stored \(result.stored) across \(result.daysUpdated) day(s)")
        }
    }

    /// Catches what the recent pass cannot see: samples Apple Health received
    /// more than a few days after the night they belong to.
    private func syncLateSleepSamples() async throws {
        // The anchored query resumes from HealthKit's change log, so samples
        // a watch delivers late still reach the server no matter which night
        // they belong to. First run bounds the dump to recent nights; deep
        // history arrives via the backfill.
        let anchor = storedSleepAnchor()
        let predicate: NSPredicate? = anchor == nil
            ? HKQuery.predicateForSamples(
                withStart: calendar.date(byAdding: .day, value: -14, to: Date()),
                end: nil
            )
            : nil

        let (samples, anchorData) = try await fetchNewSleepSamples(predicate: predicate, anchor: anchor)
        if !samples.isEmpty {
            let result = try await uploadSleepSamples(samples)
            AppLog.health.info("Sleep samples: sent \(samples.count), server stored \(result.stored) across \(result.daysUpdated) day(s)")
        }
        // Persist the anchor only after every chunk landed — a failed upload
        // throws above, and the next sync re-reads from the old anchor (the
        // server skips re-sent samples).
        if let anchorData {
            SyncPositions.write(anchorData, forKey: sleepAnchorKey)
        }
    }

    // MARK: - Sleep sync status

    private enum SleepPass: String {
        case recent, late
    }

    /// What Sync settings shows about the sleep upload.
    func sleepSyncStatus() -> SleepSyncStatus {
        guard let data = UserDefaults.standard.data(forKey: sleepStatusKey),
              let status = try? JSONDecoder().decode(SleepSyncStatus.self, from: data)
        else { return SleepSyncStatus() }
        return status
    }

    private func saveSleepSyncStatus(_ status: SleepSyncStatus) {
        guard let data = try? JSONEncoder().encode(status) else { return }
        SyncPositions.write(data, forKey: sleepStatusKey)
        NotificationCenter.default.post(name: .sleepSyncStatusChanged, object: nil)
    }

    private func recordSleepSuccess(_ pass: SleepPass) {
        var status = sleepSyncStatus()
        switch pass {
        case .recent:
            status.lastSuccess = Date()
            status.recentFailure = nil
        case .late:
            status.lateFailure = nil
        }
        saveSleepSyncStatus(status)
    }

    private func recordSleepFailure(_ pass: SleepPass, _ error: Error) {
        AppLog.health.error("Sleep sample sync (\(pass.rawValue, privacy: .public)) failed: \(String(describing: error), privacy: .public)")

        // A locked phone keeps Health data encrypted, so a background wake
        // fails here by design and the next sync with the phone unlocked puts
        // it right. Nothing the athlete can act on, so it is not shown.
        if let healthError = error as? HKError, healthError.code == .errorDatabaseInaccessible { return }
        if error is CancellationError { return }

        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        let failure = SleepSyncStatus.Failure(date: Date(), message: message)
        var status = sleepSyncStatus()
        switch pass {
        case .recent: status.recentFailure = failure
        case .late: status.lateFailure = failure
        }
        saveSleepSyncStatus(status)
    }

    /// History repair, safe to run repeatedly: re-posts the last
    /// `backfillMonths` of raw sleep samples (the server stores each once)
    /// and restarts the sleep catch-up pass from a fresh position,
    /// then recomputes the quantity metrics over the same window as whole-day
    /// totals and lets the server overwrite — which heals the tail-of-day
    /// truncated steps/energy values the old delta window left behind. Finally
    /// it re-reads dietary intake over the same window, which is how a fresh
    /// install gets intake history at all: the rolling sync only reaches back a
    /// week, so anything older would otherwise never be uploaded. It also
    /// clears any day left stuck at `partial: true` by a sync gap wider than
    /// the rolling window.
    ///
    /// Settings exposes a manual trigger for re-runs, which passes the athlete's
    /// current domains — so a repair covers exactly what they share today, and
    /// re-running after enabling a domain is how its history gets uploaded.
    @discardableResult
    func backfillHealthHistory(domains: DataDomains = DataConsent.current) async throws -> HealthHistoryBackfillResult {
        SyncPositions.includeEarlierHealth()
        return try await SyncPositions.asOnePass { try await backfillOnce(domains: domains) }
    }

    private func backfillOnce(domains: DataDomains) async throws -> HealthHistoryBackfillResult {
        historyBackfillInFlight = true
        defer { historyBackfillInFlight = false }

        let end = Date()
        let start = historyStart(end)
        try await readLimits(for: domains)
        let readable = await newlyReadable(in: domains, from: start)

        var samples: [SleepSamplePayload] = []
        var result: (stored: Int, daysUpdated: Int) = (0, 0)
        if domains.contains(.recovery) {
            samples = try await fetchSleepSampleHistory(from: start, to: end)
            result = try await uploadSleepSamples(samples)
            // Everything in the window is on the server now, so the catch-up
            // pass can start over from a fresh position. That is the way out
            // when its saved position has gone stale or its backlog holds
            // something the server keeps refusing.
            SyncPositions.remove(sleepAnchorKey)
            recordSleepSuccess(.recent)
            recordSleepSuccess(.late)
        }

        let firstDay = SyncPositions.firstDay(calendar: calendar)
        let metrics = try await fetchMetrics(from: start, to: end, domains: domains).filter { $0.date >= firstDay }
        if !metrics.isEmpty {
            try checkStillShared(domains.intersection([.recovery, .body, .activity]))
            try await apiClient.sendHealthMetrics(HealthMetricsBulkPayload(metrics: metrics))
        }

        // Nutrition is isolated even here, where a human is watching: sleep and
        // metrics have already landed by this point, so letting a nutrition
        // failure throw would report the whole repair as failed. A server
        // without the endpoint yet is exactly that case.
        var nutritionDays: Int?
        if domains.contains(.nutrition) {
            do {
                let days = try await fetchNutritionDays(from: start, to: end)
                if !days.isEmpty {
                    try await uploadNutrition(days)
                }
                nutritionDays = days.count
            } catch {
                AppLog.health.error("History backfill: nutrition failed: \(String(describing: error), privacy: .public)")
                // The flag below ends the history push, so this half is left
                // to the regular nutrition sync, unless the server has no
                // place for it.
                if TryAgainLater.isWorthIt(error) {
                    SyncPositions.write(true, forKey: nutritionHistoryOwedKey)
                }
            }
        }

        SyncPositions.write(true, forKey: backfillDoneKey)
        // This pass already covered the same window with basal included, so a
        // fresh install needn't turn round and repeat it in syncQuantityMetrics.
        // Only true if activity was actually in scope — otherwise the deep pass
        // still owes us those columns if the athlete enables it later.
        if domains.contains(.activity) {
            SyncPositions.write(true, forKey: basalBackfillKey)
        }
        // Likewise for wrist temperature, when recovery was in scope and the
        // pass actually found readings.
        if domains.contains(.recovery), metrics.contains(where: { $0.wristTemperature != nil }) {
            SyncPositions.write(wristTemperatureBackfillDone, forKey: wristTemperatureBackfillKey)
        }
        var sent = HealthHistorySent(key: historySentKey)
        sent.sent(Set(Self.dailyTypes(domains).map(\.identifier)), now: limits, readable: readable)
        sent.save(key: historySentKey)
        AppLog.health.info("History backfill: sent \(samples.count) sleep samples (server stored \(result.stored) across \(result.daysUpdated) day(s)), \(metrics.count) days of metrics, and \(nutritionDays.map(String.init) ?? "no") days of nutrition")
        return HealthHistoryBackfillResult(
            sleepSamplesStored: result.stored,
            daysUpdated: result.daysUpdated,
            metricDays: metrics.count,
            nutritionDays: nutritionDays
        )
    }

    @discardableResult
    func uploadSleepSamples(_ all: [SleepSamplePayload]) async throws -> (stored: Int, daysUpdated: Int) {
        // The night the athlete's limit cuts stays out: the server would
        // store what is left of it as the whole night.
        let firstNight = limits[HKCategoryType(.sleepAnalysis).identifier].map {
            HealthHistoryLimits.firstWholeNight(from: $0, calendar: calendar)
        } ?? .distantPast
        let samples = all.filter { $0.start >= firstNight && SyncPositions.sleepMayGo(started: $0.start) }
        var stored = 0
        var daysUpdated = Set<String>()
        let timezone = TimeZone.current.identifier
        var index = 0
        while index < samples.count {
            let chunk = Array(samples[index ..< min(index + uploadChunkSize, samples.count)])
            try checkStillShared(.recovery)
            let response = try await apiClient.sendSleepSamples(
                SleepSamplesUploadPayload(timezone: timezone, samples: chunk)
            )
            stored += response.stored
            daysUpdated.formUnion(response.daysUpdated)
            index += uploadChunkSize
        }
        return (stored, daysUpdated.count)
    }

    private func fetchSleepSampleHistory(from startDate: Date, to endDate: Date) async throws -> [SleepSamplePayload] {
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKCategoryType(.sleepAnalysis),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let payloads = ((samples as? [HKCategorySample]) ?? []).compactMap(SleepSamplePayload.init(sample:))
                continuation.resume(returning: payloads)
            }

            healthStore.execute(query)
        }
    }

    /// Returns new-since-anchor samples plus the fresh anchor, already
    /// serialized: `Data` is what gets persisted, and it crosses back into
    /// the actor without `Sendable` friction.
    private func fetchNewSleepSamples(
        predicate: NSPredicate?,
        anchor: HKQueryAnchor?
    ) async throws -> (samples: [SleepSamplePayload], anchorData: Data?) {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKAnchoredObjectQuery(
                type: HKCategoryType(.sleepAnalysis),
                predicate: predicate,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, _, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let payloads = ((samples as? [HKCategorySample]) ?? []).compactMap(SleepSamplePayload.init(sample:))
                let anchorData = newAnchor.flatMap {
                    try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
                }
                continuation.resume(returning: (payloads, anchorData))
            }

            healthStore.execute(query)
        }
    }

    private func storedSleepAnchor() -> HKQueryAnchor? {
        guard let data = UserDefaults.standard.data(forKey: sleepAnchorKey) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }
}

// MARK: - Backfill result

/// What one run of `backfillHealthHistory()` actually landed, so Settings can
/// report it instead of guessing. `nonisolated` because it crosses from the
/// syncer actor to the main actor (types default to @MainActor here).
///
/// `nutritionDays` is nil when the nutrition leg failed — distinct from 0,
/// which means it succeeded and there was simply nothing logged.
nonisolated struct HealthHistoryBackfillResult: Sendable {
    let sleepSamplesStored: Int
    let daysUpdated: Int
    let metricDays: Int
    let nutritionDays: Int?
}

// MARK: - HKUnit helpers

private extension HKUnit {
    static func beatsPerMinute() -> HKUnit {
        .count().unitDivided(by: .minute())
    }
}
