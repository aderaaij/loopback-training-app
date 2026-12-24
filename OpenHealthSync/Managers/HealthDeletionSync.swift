//
//  HealthDeletionSync.swift
//  OpenHealthSync
//
//  Passes on what the athlete deleted in Apple Health: sleep samples, and
//  readings of weight, body fat, lean mass and VO2 max. The uploads only ever
//  add, so without this a wrong weigh-in stays in the coach's figures.
//
//  Runs at the end of a health sync, after the uploads. What it can't get rid
//  of waits in `HealthRecordStore` for the next one.
//
//  Health keeps deletions for a while and then drops them. One made while the
//  app went unopened for longer than that never reaches the server.
//

import Foundation
import HealthKit
import os
import Synchronization

actor HealthDeletionSync {
    typealias Value = HealthRecordIndex.Value
    typealias Figure = HealthRecordIndex.Figure

    /// What Health reported since an anchor.
    nonisolated struct Changes<Record: Sendable>: Sendable {
        var added: [UUID: Record]
        var deleted: [UUID]
        var anchor: Data
    }

    /// Health, or a made-up one in a test. Without an anchor the changes are
    /// everything recorded since the date.
    nonisolated struct Source: Sendable {
        var sleep: @Sendable (_ anchor: Data?, _ since: Date) async throws -> Changes<SleepSamplePayload>
        var values: @Sendable (_ value: Value, _ anchor: Data?, _ since: Date) async throws -> Changes<Date>
        /// The sleep samples that are there now.
        var sleepBetween: @Sendable (_ start: Date, _ end: Date) async throws -> Set<SleepSamplePayload>
        /// The figure of one day as the server gets it, nil without a reading.
        var reading: @Sendable (_ value: Value, _ day: DateInterval) async throws -> Double?
    }

    /// Samples per request, as in the upload.
    private static let chunkSize = 2000

    private let source: Source
    private let store: HealthRecordStore
    private let apiClient: WorkoutAPIClient

    init(source: Source, store: HealthRecordStore, apiClient: WorkoutAPIClient) {
        self.source = source
        self.store = store
        self.apiClient = apiClient
    }

    /// Throws when Health or the list was closed, as on a locked phone, and
    /// when the server can't be reached. Nothing is lost by that.
    ///
    /// `limits` is from when on Health shares each kind of data. What lies
    /// before it can't be looked up: a reading that is held back looks just
    /// like one that is gone. A deletion there waits until more is shared.
    ///
    /// `shared` is asked again before every request: what is switched off
    /// while this runs doesn't go. Without it `domains` holds throughout.
    func run(
        domains: DataDomains, shared: (@Sendable () -> DataDomains)? = nil, limits: HealthHistoryLimits = HealthHistoryLimits(),
        timeZone: TimeZone = .current, now: Date = Date()
    ) async throws {
        let session = store.session
        var index = try store.read()
        let before = index

        index.keep(only: domains)
        try await readChanges(into: &index, domains: domains, timeZone: timeZone, now: now)
        index.forget(before: now)
        // Before anything is sent: Health reports a deletion once.
        if index != before { try store.write(index, session: session) }

        // Each half by itself: sleep that goes wrong every time must not
        // keep a weight from being taken back.
        var failure: (any Error)?
        let shared = shared ?? { domains }
        for send in [sendSleep, sendValues] {
            let before = index
            do {
                try await send(&index, shared, limits, timeZone, now)
            } catch {
                failure = failure ?? error
            }
            if index != before { try store.write(index, session: session) }
        }
        if let failure { throw failure }
    }

    // MARK: - Reading

    private func readChanges(
        into index: inout HealthRecordIndex, domains: DataDomains, timeZone: TimeZone, now: Date
    ) async throws {
        if domains.contains(.recovery) {
            let anchor = index.sleepAnchor
            let since = HealthRecordIndex.start(of: HealthRecordIndex.sleepReach, before: now)
            if let changes = try await TryAgainLater.unlessClosed({ try await source.sleep(anchor, since) }) {
                index.noteSleep(
                    added: changes.added, deleted: changes.deleted, anchor: changes.anchor,
                    mayGo: { SyncPositions.sleepMayGo(started: $0.start) }
                )
            }
        }
        if domains.contains(.body) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let firstDay = SyncPositions.firstDay(calendar: calendar)
            let since = HealthRecordIndex.start(of: HealthRecordIndex.valueReach, before: now)
            for value in Value.allCases {
                let anchor = index.anchor(for: value)
                guard let changes = try await TryAgainLater.unlessClosed({
                    try await source.values(value, anchor, since)
                }) else { continue }
                index.note(
                    value, added: changes.added, deleted: changes.deleted, anchor: changes.anchor,
                    in: timeZone, mayGo: { $0 >= firstDay }
                )
            }
        }
    }

    // MARK: - Sending

    private func sendSleep(
        _ index: inout HealthRecordIndex, _ shared: @Sendable () -> DataDomains,
        _ limits: HealthHistoryLimits, _ timeZone: TimeZone, _ now: Date
    ) async throws {
        let readable = limits[HKCategoryType(.sleepAnalysis).identifier] ?? .distantPast
        let waiting = index.waitingSleep.filter { $0.start >= readable }
        guard index.mayAsk(at: now),
              let start = waiting.map(\.start).min(),
              let end = waiting.map(\.end).max()
        else { return }

        // The list can lack a sample, one from before the athlete gave
        // permission for instance, so Health has the last word on whether
        // the same one is still there.
        index.sleepIsSettled(try await source.sleepBetween(start, end))

        let gone = index.waitingSleep.intersection(waiting).sorted { $0.start < $1.start }
        var first = 0
        while first < gone.count {
            let chunk = Array(gone[first ..< min(first + Self.chunkSize, gone.count)])
            guard shared().contains(.recovery) else { throw CancellationError() }
            let deleted = try await apiClient.sendSleepDeletions(SleepSamplesUploadPayload(
                timezone: timeZone.identifier, samples: [], deleted: chunk
            ))
            index.serverKnowsDeletions(deleted != nil, at: now)
            guard let deleted else {
                AppLog.health.info("Deleted sleep waits: the server doesn't know deletions")
                return
            }
            index.sleepIsSettled(chunk)
            AppLog.health.info("Deleted sleep: passed on \(chunk.count), server removed \(deleted)")
            first += Self.chunkSize
        }
    }

    private func sendValues(
        _ index: inout HealthRecordIndex, _ shared: @Sendable () -> DataDomains,
        _ limits: HealthHistoryLimits, _ timeZone: TimeZone, _ now: Date
    ) async throws {
        let mayClear = index.mayAsk(at: now)
        var sent: [Figure: Double] = [:]
        var cleared: Set<Figure> = []
        for (figure, zones) in index.waitingFigures(phone: timeZone) {
            var readings: [HealthRecordIndex.Reading] = []
            for zone in zones { readings.append(await reading(figure, limits, in: zone)) }
            switch index.decide(figure, readings: readings) {
            case .send(let value): sent[figure] = value
            case .clear where mayClear: cleared.insert(figure)
            case .clear, .wait: break
            }
        }

        let rows = DailyHealthMetrics.corrections(sent: sent, cleared: cleared)
        guard !rows.isEmpty else { return }
        guard shared().contains(.body) else { throw CancellationError() }
        let answer = try await apiClient.sendHealthMetrics(HealthMetricsBulkPayload(metrics: rows))
        if !cleared.isEmpty { index.serverKnowsDeletions(answer?.cleared != nil, at: now) }
        let done = answer?.cleared != nil ? cleared : []
        index.settle(sent: Set(sent.keys), cleared: done)
        AppLog.health.info("Deleted readings: sent \(sent.count) figure(s) again, cleared \(done.count), waiting \(cleared.count - done.count)")
    }

    private func reading(
        _ figure: Figure, _ limits: HealthHistoryLimits, in zone: TimeZone
    ) async -> HealthRecordIndex.Reading {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let day = ScheduleDay.formatter(timeZone: zone).date(from: figure.date),
              let interval = calendar.dateInterval(of: .day, for: day),
              interval.start >= limits[figure.value.quantityType.identifier] ?? .distantPast
        else { return .closed }
        do {
            return try await source.reading(figure.value, interval).map { .found($0) } ?? .nothing
        } catch {
            return .closed
        }
    }
}

// MARK: - Apple Health

nonisolated extension HealthRecordIndex.Value {
    var quantityType: HKQuantityType {
        switch self {
        case .weight: HKQuantityType(.bodyMass)
        case .bodyFat: HKQuantityType(.bodyFatPercentage)
        case .leanMass: HKQuantityType(.leanBodyMass)
        case .vo2Max: HKQuantityType(.vo2Max)
        }
    }

    /// The day's figure from its readings, oldest first, as the daily upload
    /// works it out: the last one, and for VO2 max the average.
    func figure(of readings: [HKQuantity]) -> Double? {
        guard let last = readings.last else { return nil }
        switch self {
        case .weight, .leanMass:
            return last.doubleValue(for: .gramUnit(with: .kilo))
        case .bodyFat:
            return last.doubleValue(for: .percent()) * 100
        case .vo2Max:
            let unit = HKUnit(from: "ml/kg*min")
            return readings.map { $0.doubleValue(for: unit) }.reduce(0, +) / Double(readings.count)
        }
    }
}

nonisolated extension HealthDeletionSync.Source {
    static var health: Self {
        let health = HKHealthStore()

        /// The date only bounds the first read. After that the anchor does,
        /// and a late reading of an old day has to come through.
        @Sendable func changes<Record: Sendable>(
            of type: HKSampleType, since anchorData: Data?, or start: Date,
            _ record: @escaping @Sendable (HKSample) -> Record?
        ) async throws -> HealthDeletionSync.Changes<Record> {
            let anchor = anchorData.flatMap {
                try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0)
            }
            let predicate = anchor == nil ? HKQuery.predicateForSamples(withStart: start, end: nil) : nil
            return try await withCheckedThrowingContinuation { continuation in
                health.execute(HKAnchoredObjectQuery(
                    type: type, predicate: predicate, anchor: anchor, limit: HKObjectQueryNoLimit
                ) { _, samples, deleted, newAnchor, error in
                    if let error { return continuation.resume(throwing: error) }
                    guard let newAnchor, let data = try? NSKeyedArchiver.archivedData(
                        withRootObject: newAnchor, requiringSecureCoding: true
                    ) else { return continuation.resume(throwing: HKError(.errorNoData)) }
                    var added: [UUID: Record] = [:]
                    for sample in samples ?? [] { added[sample.uuid] = record(sample) }
                    continuation.resume(returning: .init(
                        added: added, deleted: (deleted ?? []).map(\.uuid), anchor: data
                    ))
                })
            }
        }

        return Self(
            sleep: { anchor, since in
                try await changes(of: HKCategoryType(.sleepAnalysis), since: anchor, or: since) {
                    ($0 as? HKCategorySample).flatMap(SleepSamplePayload.init(sample:))
                }
            },
            values: { value, anchor, since in
                try await changes(of: value.quantityType, since: anchor, or: since) { $0.startDate }
            },
            sleepBetween: { start, end in
                // A second more on either side: what is kept is cut to whole
                // seconds, the samples are not.
                let predicate = HKQuery.predicateForSamples(withStart: start - 1, end: end + 1)
                let samples = try await HKSampleQueryDescriptor(
                    predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
                    sortDescriptors: []
                ).result(for: health)
                return Set(samples.compactMap(SleepSamplePayload.init(sample:)))
            },
            reading: { value, day in
                let predicate = HKQuery.predicateForSamples(
                    withStart: day.start, end: day.end, options: .strictStartDate
                )
                let samples = try await HKSampleQueryDescriptor(
                    predicates: [.quantitySample(type: value.quantityType, predicate: predicate)],
                    sortDescriptors: [SortDescriptor(\.startDate)]
                ).result(for: health)
                return value.figure(of: samples.map(\.quantity))
            }
        )
    }
}

// MARK: - What is kept

/// The list, in one file. It says when the athlete slept and was weighed, so
/// it is locked with the phone, stays out of backups, goes nowhere, and is
/// deleted on sign-out. Health is locked at the same times, so nothing is
/// missed by that.
nonisolated final class HealthRecordStore: Sendable {
    static let shared = HealthRecordStore(
        fileURL: URL.applicationSupportDirectory.appendingPathComponent("health-records.plist")
    )

    private let fileURL: URL
    /// Counts the sign-outs, so that a pass cut off by one doesn't write its
    /// list back.
    private let signOuts = Mutex(0)

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    var session: Int { signOuts.withLock { $0 } }

    /// An empty list when there is no file, or one that can't be made out.
    /// Throws when the file is there and can't be read: taking that for no
    /// file would throw away what it says.
    func read() throws -> HealthRecordIndex {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return HealthRecordIndex()
        }
        guard let index = try? PropertyListDecoder().decode(HealthRecordIndex.self, from: data),
              index.version == HealthRecordIndex.currentVersion
        else { return HealthRecordIndex() }
        return index
    }

    /// Throws `CancellationError` when the account signed out meanwhile.
    func write(_ index: HealthRecordIndex, session: Int) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(index)
        try signOuts.withLock { current in
            guard current == session else { throw CancellationError() }
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            // Anew each time, since each write makes a new file. A copy in a
            // backup would be the list of another phone's Health.
            var url = fileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        }
    }

    func clear() {
        signOuts.withLock {
            $0 += 1
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
