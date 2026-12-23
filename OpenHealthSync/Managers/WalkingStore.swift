//
//  WalkingStore.swift
//  OpenHealthSync
//
//  Behind the card about walking during an injury (`Views/WalkingCard.swift`):
//  whether the athlete wants it, the question to Health, and the figures.
//
//  The figures stay in memory, for the card. They are not stored, not logged
//  and not sent: nothing in here knows the server.
//

import Foundation
import HealthKit
import os

@MainActor
@Observable
final class WalkingStore {
    enum Phase: Equatable {
        /// Not looked at yet.
        case idle
        /// The athlete is still to choose, or Health still to be asked: on a
        /// phone restored from a backup the choice is there and the
        /// permission isn't.
        case offer
        case loaded(WalkingComparison, HealthHistoryLimits.Notice?)
        case failed
    }

    /// What was found, and for which injury.
    private var found: (injury: UUID, phase: Phase)?
    /// By the setback's id. Kept, so that a "no" stays one.
    private(set) var choices: [UUID: WalkingChoice]

    private let healthStore = HKHealthStore()
    private let defaults: UserDefaults
    private static let choicesKey = "walkingCardChoices"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let kept = defaults.dictionary(forKey: Self.choicesKey) as? [String: String] ?? [:]
        choices = kept.reduce(into: [:]) { choices, entry in
            guard let id = UUID(uuidString: entry.key) else { return }
            choices[id] = WalkingChoice(rawValue: entry.value)
        }
    }

    // MARK: - Which injury

    /// The injury the card is about. None while Recovery isn't shared, or on
    /// a device without Health.
    func injury(in setbacks: [Setback], sharing shared: DataDomains) -> Setback? {
        guard shared.contains(.recovery), HKHealthStore.isHealthDataAvailable() else { return nil }
        return WalkingCardRule.injury(in: setbacks, choices: choices, today: Date(), calendar: .current)
    }

    /// Whether the injury's own screen offers the card: it isn't there, and
    /// could be.
    func canBeAdded(for setback: Setback, sharing shared: DataDomains) -> Bool {
        shared.contains(.recovery) && HKHealthStore.isHealthDataAvailable()
            && choices[setback.id] != .shown
            && WalkingCardRule.fits(setback, today: Date(), calendar: .current)
    }

    func phase(for setback: Setback) -> Phase {
        guard choices[setback.id] == .shown else { return .offer }
        return found?.injury == setback.id ? found?.phase ?? .idle : .idle
    }

    // MARK: - The athlete's choice

    /// The athlete wants the card: the only place Health is asked for these.
    /// False when it couldn't be asked. What was answered Health doesn't say.
    func show(for setback: Setback) async -> Bool {
        guard DataConsent.current.contains(.recovery) else { return false }
        do {
            try await healthStore.requestAuthorization(toShare: [], read: DataDomains.walkingReadTypes)
        } catch {
            AppLog.health.error("Asking Health for the walking figures failed: \(String(describing: error), privacy: .public)")
            return false
        }
        found = nil
        choose(.shown, for: setback)
        return true
    }

    func hide(for setback: Setback) {
        found = nil
        choose(.hidden, for: setback)
    }

    private func choose(_ choice: WalkingChoice, for setback: Setback) {
        choices[setback.id] = choice
        defaults.set(
            Dictionary(uniqueKeysWithValues: choices.map { ($0.key.uuidString, $0.value.rawValue) }),
            forKey: Self.choicesKey
        )
    }

    /// Another account signed in: the injuries were the last one's.
    func reset() {
        found = nil
        choices = [:]
        defaults.removeObject(forKey: Self.choicesKey)
    }

    // MARK: - The figures

    /// Reads them for this injury. Never asks: without an answer in Health
    /// the card goes back to offering.
    func load(for setback: Setback, among setbacks: [Setback]) async {
        guard choices[setback.id] == .shown, DataConsent.current.contains(.recovery) else {
            found = nil
            return
        }
        let phase = await read(for: setback, among: setbacks)
        // Cut off, hidden or switched off while Health was answering.
        guard !Task.isCancelled, choices[setback.id] == .shown, DataConsent.current.contains(.recovery) else { return }
        // What is there is better than nothing.
        if phase == .failed, found?.injury == setback.id, case .loaded = found?.phase { return }
        found = (setback.id, phase)
    }

    private func read(for setback: Setback, among setbacks: [Setback]) async -> Phase {
        let calendar = Calendar.current
        let types = DataDomains.walkingReadTypes
        let days = WalkingDays(
            start: setback.start.date,
            others: setbacks.filter { $0.id != setback.id }.map { ($0.start.date, $0.end?.date) },
            today: Date(), calendar: calendar
        )
        do {
            guard try await healthStore.statusForAuthorizationRequest(toShare: [], read: types) != .shouldRequest else {
                return .offer
            }
            let limits = try await HealthHistoryAccess(healthStore: healthStore)
                .limits(on: types, noted: HealthHistorySent())
            async let asymmetry = daily(.walkingAsymmetryPercentage, .percent(), from: days.first, limits, calendar)
            async let speed = daily(
                .walkingSpeed, HKUnit.meter().unitDivided(by: .second()), from: days.first, limits, calendar
            )
            let comparison = try await WalkingComparison(asymmetry: asymmetry, speed: speed, days: days)

            // Only where it explains a missing comparison.
            var notice: HealthHistoryLimits.Notice?
            if !comparison.asymmetry.hasUsual || !comparison.speed.hasUsual,
               let found = limits.notice(for: Set(types.map(\.identifier)), calendar: calendar), found.from > days.first {
                notice = found
            }
            return .loaded(comparison, notice)
        } catch {
            AppLog.health.error("Reading the walking figures failed: \(String(describing: error), privacy: .public)")
            return .failed
        }
    }

    /// The average of each day that has a reading.
    private func daily(
        _ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date,
        _ limits: HealthHistoryLimits, _ calendar: Calendar
    ) async throws -> [Date: Double] {
        let type = HKQuantityType(identifier)
        let first = limits.firstDay(of: type.identifier, from: start, calendar: calendar)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: first, end: nil)),
            options: .discreteAverage,
            anchorDate: first,
            intervalComponents: DateComponents(day: 1)
        )
        let days = try await query.result(for: healthStore)
        return days.statistics().reduce(into: [:]) { values, day in
            guard let average = day.averageQuantity() else { return }
            values[calendar.startOfDay(for: day.startDate)] = average.doubleValue(for: unit)
        }
    }
}
