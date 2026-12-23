//
//  HealthMetricsModels.swift
//  OpenHealthSync
//
//  Created by Claude on 04/04/2026.
//

import Foundation
import HealthKit

// MARK: - Daily Health Metrics

// Sleep is deliberately absent here: it ships as raw samples (below), never
// as app-computed daily totals — the server owns night attribution and stage
// merging, and ignores legacy sleep fields once it holds samples.
nonisolated struct DailyHealthMetrics: Codable, Sendable {
    let date: String                        // "2026-04-04" (ISO date, no time)
    let restingHeartRate: Double?           // bpm
    let hrvSdnn: Double?                    // ms
    let weight: Double?                     // kg
    let vo2Max: Double?                     // mL/kg/min
    let steps: Int?
    let activeEnergyBurned: Double?         // kcal
    // Resting/BMR burn, as the Watch estimates it. Paired with the active
    // figure above this is the whole of TDEE — workout calories are already
    // inside `activeEnergyBurned`, so adding them again double-counts.
    let basalEnergyBurned: Double?          // kcal
    let bodyFatPercentage: Double?          // 0-100
    let leanBodyMass: Double?               // kg
    let respiratoryRate: Double?            // breaths/min
    let spo2: Double?                       // 0-100 percentage
    // Sleeping wrist temperature, on the day the athlete woke up. Servers
    // older than 0.1.25 ignore the field.
    let wristTemperature: Double?           // °C
    // Columns the server should empty: nil above means "nothing to say", this
    // means "known to be gone". A name in here has no value above. Left out
    // when nil; servers that don't know it ignore it.
    var clear: [String]? = nil

    enum CodingKeys: String, CodingKey {
        case date
        case restingHeartRate = "resting_heart_rate"
        case hrvSdnn = "hrv_sdnn"
        case weight
        case vo2Max = "vo2_max"
        case steps
        case activeEnergyBurned = "active_energy_burned"
        case basalEnergyBurned = "basal_energy_burned"
        case bodyFatPercentage = "body_fat_percentage"
        case leanBodyMass = "lean_body_mass"
        case respiratoryRate = "respiratory_rate"
        case spo2
        case wristTemperature = "wrist_temperature"
        case clear
    }
}

nonisolated extension DailyHealthMetrics {
    /// Rows for days that lost a reading in Apple Health: the figure as it is
    /// now, or the column to empty. Everything else stays as the server has it.
    static func corrections(
        sent: [HealthRecordIndex.Figure: Double], cleared: Set<HealthRecordIndex.Figure>
    ) -> [DailyHealthMetrics] {
        Set(sent.keys.map(\.date) + cleared.map(\.date)).sorted().map { date in
            func value(_ value: HealthRecordIndex.Value) -> Double? { sent[.init(value: value, date: date)] }
            let clear = cleared.filter { $0.date == date }.map(\.value.rawValue).sorted()
            return DailyHealthMetrics(
                date: date,
                restingHeartRate: nil,
                hrvSdnn: nil,
                weight: value(.weight),
                vo2Max: value(.vo2Max),
                steps: nil,
                activeEnergyBurned: nil,
                basalEnergyBurned: nil,
                bodyFatPercentage: value(.bodyFat),
                leanBodyMass: value(.leanMass),
                respiratoryRate: nil,
                spo2: nil,
                wristTemperature: nil,
                clear: clear.isEmpty ? nil : clear
            )
        }
    }
}

// MARK: - Raw Sleep Samples

// Marked `nonisolated` like the bulk payload below, for the same reason.
nonisolated struct SleepSamplePayload: Codable, Hashable, Sendable {
    let start: Date
    let end: Date
    let stage: String                       // rem | core | deep | awake | unspecified | in_bed
    let source: String                      // HealthKit writer's bundle identifier
}

nonisolated extension SleepSamplePayload {
    /// The payload for one HealthKit sample, or nil for a sample the server
    /// would turn down.
    ///
    /// Timestamps travel as whole seconds, so that is what is kept and
    /// compared here. A sample that starts and ends inside the same second is
    /// longer than nothing on the phone but reaches the server with its end
    /// equal to its start, and the server rejects the whole request for one
    /// such sample, the valid ones included.
    init?(sampleStart: Date, sampleEnd: Date, stage: String, source: String) {
        let start = Date(timeIntervalSince1970: sampleStart.timeIntervalSince1970.rounded(.down))
        let end = Date(timeIntervalSince1970: sampleEnd.timeIntervalSince1970.rounded(.down))
        guard end > start else { return nil }
        self.init(start: start, end: end, stage: stage, source: source)
    }

    init?(sample: HKCategorySample) {
        let stage: String
        switch sample.value {
        case HKCategoryValueSleepAnalysis.asleepREM.rawValue: stage = "rem"
        case HKCategoryValueSleepAnalysis.asleepCore.rawValue: stage = "core"
        case HKCategoryValueSleepAnalysis.asleepDeep.rawValue: stage = "deep"
        case HKCategoryValueSleepAnalysis.awake.rawValue: stage = "awake"
        case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue: stage = "unspecified"
        case HKCategoryValueSleepAnalysis.inBed.rawValue: stage = "in_bed"
        default: return nil
        }
        // Failable: a sample with no length once cut to whole seconds would
        // have the server reject the whole request it travels in.
        self.init(
            sampleStart: sample.startDate,
            sampleEnd: sample.endDate,
            stage: stage,
            source: sample.sourceRevision.source.bundleIdentifier
        )
    }
}

/// How the sleep upload has been going, for the Sync settings. Kept across
/// launches, because most syncs run in the background where nobody is looking.
nonisolated struct SleepSyncStatus: Codable, Sendable, Equatable {
    struct Failure: Codable, Sendable, Equatable {
        let date: Date
        let message: String
    }

    /// When the last few nights were last read and uploaded without error.
    var lastSuccess: Date?
    /// Set while the newest attempt at those nights has failed: sleep is not
    /// reaching the server.
    var recentFailure: Failure?
    /// Set while the newest catch-up pass has failed. Recent nights still
    /// arrive; readings that Apple Health received days late may not.
    var lateFailure: Failure?
}

extension Notification.Name {
    /// Posted by the health syncer whenever `SleepSyncStatus` is rewritten.
    nonisolated static let sleepSyncStatusChanged = Notification.Name("sleepSyncStatusChanged")
}

nonisolated struct SleepSamplesUploadPayload: Codable, Sendable {
    let timezone: String                    // IANA identifier, e.g. Europe/Amsterdam
    let samples: [SleepSamplePayload]
    /// Samples that are no longer in Apple Health, exactly as they were sent.
    var deleted: [SleepSamplePayload]? = nil
}

nonisolated struct SleepSamplesUploadResponse: Codable, Sendable {
    let stored: Int
    let daysUpdated: [String]               // "yyyy-MM-dd" days whose rollups re-derived
    /// How many stored samples went. Nil from a server that doesn't know
    /// deletions.
    let deleted: Int?

    enum CodingKeys: String, CodingKey {
        case stored
        case daysUpdated = "days_updated"
        case deleted
    }
}

// MARK: - Bulk Payload

// Marked `nonisolated` so its Codable conformance can be used from the
// WorkoutAPIClient actor (types default to @MainActor in this project).
nonisolated struct HealthMetricsBulkPayload: Codable, Sendable {
    let metrics: [DailyHealthMetrics]
}

// MARK: - Sync Response

// Shared by the metrics and nutrition upserts, which both answer
// `{"upserted": N}`. `nonisolated` for the same reason as the payloads above:
// the nutrition upload decodes this from inside the WorkoutAPIClient actor.
nonisolated struct HealthMetricsSyncResponse: Codable, Sendable {
    let upserted: Int
    /// How many figures were emptied. Nil from a server that doesn't know
    /// `clear`, and from the nutrition upsert.
    let cleared: Int?
}
