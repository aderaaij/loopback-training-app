//
//  DataDomains.swift
//  OpenHealthSync
//
//  What the athlete has agreed to share, expressed as domains rather than as
//  individual HealthKit types.
//
//  This exists because iOS cannot answer the question we actually need
//  answered. HealthKit read authorization is deliberately unreadable —
//  `authorizationStatus(for:)` reflects *share* access only, and
//  `getRequestStatusForAuthorization` says whether we'd show a sheet, i.e.
//  whether we've asked, never whether the athlete said yes. So an athlete who
//  denied sleep is indistinguishable from one who simply doesn't wear a watch
//  at night, and neither is distinguishable from consent.
//
//  Three layers keep those apart:
//
//    Intent   — this file. Our own state, set in onboarding, edited in
//               Settings. Gates screens, sync paths, and the coach's tools.
//    Grant    — the OS permission. Requested for the intended domains only,
//               and never treated as queryable state.
//    Evidence — whether a domain has actually produced samples recently
//               (`HealthMetricsSyncer.lastSampleDates`). The only honest signal
//               that a domain is working, and the one that drives "check your
//               Health settings" affordances.
//
//  The rule: intent gates surfaces, evidence gates content. Intent off means
//  the surface doesn't exist and we never nag. Intent on with no evidence
//  means we show the fixup path.
//

import Foundation
import HealthKit
import SwiftUI
import os

// MARK: - Domains

/// A set of health-data domains the athlete has agreed to share.
///
/// Domains — not individual `HKObjectType`s — are the unit of consent because
/// they're the unit everything else already groups by: read-authorization
/// batches, sync paths, server tables, Trends sections, and MCP tools.
///
/// `nonisolated` because the `HealthMetricsSyncer` actor reads it constantly
/// and types default to `@MainActor` in this module. Only the presentation
/// extension below stays on the main actor, since it reaches into `LB`.
nonisolated struct DataDomains: OptionSet, Sendable, Hashable {
    let rawValue: Int

    init(rawValue: Int) { self.rawValue = rawValue }

    /// Workouts, routes, in-workout heart rate, effort. Not optional: without
    /// it there is no training history, which is the whole app.
    static let training  = DataDomains(rawValue: 1 << 0)
    /// Sleep, resting heart rate, HRV, respiratory rate, blood oxygen,
    /// sleeping wrist temperature.
    static let recovery  = DataDomains(rawValue: 1 << 1)
    /// Weight, body composition, VO₂ max.
    static let body      = DataDomains(rawValue: 1 << 2)
    /// Steps, active and basal energy.
    static let activity  = DataDomains(rawValue: 1 << 3)
    /// Logged food and drink.
    static let nutrition = DataDomains(rawValue: 1 << 4)

    /// The floor. Every stored value is unioned with this — a set without
    /// training would leave the app unable to do the one thing it's for.
    static let required: DataDomains = [.training]
    static let all: DataDomains = [.training, .recovery, .body, .activity, .nutrition]

    /// Display order, and the iteration order for everything below.
    static let ordered: [DataDomains] = [.training, .recovery, .body, .activity, .nutrition]

    /// The individual domains this set contains, in display order. Lets the
    /// per-domain metadata below stay defined on single flags.
    var elements: [DataDomains] { Self.ordered.filter { contains($0) } }

    /// The domains an athlete can actually turn off, in display order.
    static var optional: [DataDomains] { ordered.filter { $0 != .training } }

    var isRequired: Bool { self == .training }
}

// MARK: - Presentation

@MainActor
extension DataDomains {
    // The three texts below are only ever shown. Nothing is sent or compared
    // by them: the server gets `wireValue`, and code tells domains apart by
    // the flags themselves.

    var title: String {
        switch self {
        case .training:
            return String(localized: "Training")
        case .recovery:
            return String(localized: "Recovery", comment: "Name of a kind of health data the athlete can share with the coach: sleep, resting heart rate, HRV and the like.")
        case .body:
            return String(localized: "Body", comment: "Name of a kind of health data the athlete can share with the coach: weight, body composition, VO₂ max.")
        case .activity:
            return String(localized: "Daily activity", comment: "Name of a kind of health data the athlete can share with the coach: steps and energy burned.")
        case .nutrition:
            return String(localized: "Nutrition")
        default:
            return String(localized: "Health data")
        }
    }

    /// The concrete metrics behind the domain name. Athletes consent to
    /// specifics, not to categories, so every surface that offers a toggle
    /// shows this line next to it.
    var subtitle: String {
        switch self {
        case .training:
            return String(
                localized: "Runs, routes, heart rate, speed, power, running form and effort",
                comment: "What the Training kind of health data covers, shown under its name where the athlete reviews what they share. Running form stands for stride length, vertical oscillation and ground contact time."
            )
        case .recovery:  return String(localized: "Sleep, resting heart rate, HRV, breathing, blood oxygen and wrist temperature")
        case .body:      return String(localized: "Weight, body composition and VO₂ max")
        case .activity:  return String(localized: "Steps and energy burned across the day")
        case .nutrition: return String(localized: "Food and drink you log, and what you take on a run")
        default:         return ""
        }
    }

    /// Why the coach wants it — shown in onboarding, where the athlete is
    /// deciding rather than reviewing.
    var rationale: String {
        switch self {
        case .training:
            return String(localized: "How your training is actually going.", comment: "What sharing training data tells the coach. Under “What should your coach see?” in onboarding.")
        case .recovery:
            return String(localized: "Whether you're absorbing the work or digging a hole.", comment: "What sharing recovery data (sleep, resting heart rate) tells the coach: whether the athlete recovers from training or wears down. Under “What should your coach see?” in onboarding.")
        case .body:
            return String(localized: "Long-range changes in fitness and body composition.", comment: "What sharing body data tells the coach. Under “What should your coach see?” in onboarding.")
        case .activity:
            return String(localized: "What you do on the other 23 hours of the day.", comment: "What sharing daily activity tells the coach: the day outside the run. Under “What should your coach see?” in onboarding.")
        case .nutrition:
            return String(localized: "Whether you're fuelling the training you're doing.", comment: "What sharing nutrition data tells the coach: whether the athlete eats enough for the training. Under “What should your coach see?” in onboarding.")
        default:
            return ""
        }
    }

    var symbol: String {
        switch self {
        case .training:  return "figure.run"
        case .recovery:  return "moon.zzz"
        case .body:      return "figure.stand"
        case .activity:  return "flame"
        case .nutrition: return "fork.knife"
        default:         return "heart"
        }
    }

    var tint: Color {
        switch self {
        case .training:  return LB.accent
        case .recovery:  return LB.violet
        case .body:      return LB.blue
        case .activity:  return LB.amber
        case .nutrition: return LB.green
        default:         return LB.accent
        }
    }
}

// MARK: - Wire format

nonisolated extension DataDomains {
    /// Stable snake_case identifier. The server stores these on the user record
    /// and the MCP layer filters its advertised tool list against them, so the
    /// strings are API surface — renaming one silently revokes a domain.
    var wireValue: String {
        switch self {
        case .training:  return "training"
        case .recovery:  return "recovery"
        case .body:      return "body"
        case .activity:  return "activity"
        case .nutrition: return "nutrition"
        default:         return "unknown"
        }
    }

    var wireValues: [String] { elements.map(\.wireValue) }

    /// The domains a server names. One this build doesn't know is left out.
    init(wireValues: [String]) {
        self.init(Self.ordered.filter { wireValues.contains($0.wireValue) })
        formUnion(.required)
    }
}

/// Answer of `GET /api/me/data-consent`.
nonisolated struct DataConsentAnswer: Decodable, Sendable {
    let domains: [String]
    /// When the app last said what is shared; nil when it never did. The
    /// domains are then the server's stand-in, not a choice anybody made.
    let reportedAt: String?

    /// What the athlete chose, or nil when they never did.
    var choice: DataDomains? { reportedAt == nil ? nil : DataDomains(wireValues: domains) }
}

/// Body of `PUT /api/me/data-consent`. The server records it on the user and
/// the MCP layer advertises only the tools whose domain appears here.
nonisolated struct DataConsentPayload: Encodable, Sendable {
    let domains: [String]

    init(_ domains: DataDomains) {
        self.domains = domains.wireValues
    }
}

// MARK: - HealthKit types

nonisolated extension DataDomains {
    /// Read types for a single domain. Requesting per domain — rather than the
    /// old single union of every type — keeps the system sheet short at
    /// onboarding and stops us holding authorization we've no intention of
    /// using.
    private var ownReadTypes: Set<HKObjectType> {
        switch self {
        case .training:
            return [
                HKObjectType.workoutType(),
                HKSeriesType.workoutRoute(),
                HKQuantityType(.heartRate),
                // The other series WorkoutExtractor reads for a run. A query
                // for a type that was never asked about fails rather than
                // coming back empty, and the extractor sends the run without
                // that series, so each has to be listed here.
                HKQuantityType(.runningSpeed),
                HKQuantityType(.runningPower),
                HKQuantityType(.runningStrideLength),
                HKQuantityType(.runningVerticalOscillation),
                HKQuantityType(.runningGroundContactTime),
                // Workout effort (RPE 1–10), consumed by WorkoutExtractor.
                HKQuantityType(.workoutEffortScore),
                HKQuantityType(.estimatedWorkoutEffortScore),
                // Read once during onboarding to seed a single age observation
                // for the coach. Rides with training because training is the
                // domain that's always granted; it's a characteristic, so there
                // is no sample stream behind it.
                HKCharacteristicType(.dateOfBirth),
            ]
        case .recovery:
            return [
                HKCategoryType(.sleepAnalysis),
                HKQuantityType(.restingHeartRate),
                HKQuantityType(.heartRateVariabilitySDNN),
                HKQuantityType(.respiratoryRate),
                HKQuantityType(.oxygenSaturation),
                // Apple Watch Series 8 and later, one reading per night.
                HKQuantityType(.appleSleepingWristTemperature),
            ]
        case .body:
            return [
                HKQuantityType(.bodyMass),
                HKQuantityType(.bodyFatPercentage),
                HKQuantityType(.leanBodyMass),
                HKQuantityType(.vo2Max),
            ]
        case .activity:
            return [
                HKQuantityType(.stepCount),
                HKQuantityType(.activeEnergyBurned),
                HKQuantityType(.basalEnergyBurned),
            ]
        case .nutrition:
            return Self.dietaryReadTypes
        default:
            return []
        }
    }

    /// Every read type across the domains in this set.
    var healthKitReadTypes: Set<HKObjectType> {
        elements.reduce(into: Set<HKObjectType>()) { $0.formUnion($1.ownReadTypes) }
    }

    /// How the athlete walks, as the iPhone measures it. It belongs to
    /// Recovery and is only ever shown on the phone, on the card during an
    /// injury (`WalkingStore`), so it is kept out of `healthKitReadTypes`:
    /// what is in there is asked of every athlete at launch, and what is
    /// synced and what Settings says about limited history goes by it.
    static let walkingReadTypes: Set<HKQuantityType> = [
        HKQuantityType(.walkingAsymmetryPercentage),
        HKQuantityType(.walkingSpeed),
    ]

    /// The read types that have samples, which are the ones the athlete can
    /// share only the recent part of.
    var sampleTypes: Set<HKSampleType> {
        Set(healthKitReadTypes.compactMap { $0 as? HKSampleType })
    }

    /// The sample types that go with a workout: those of Training, and the two
    /// from another domain while that one is shared.
    var workoutSampleTypes: Set<HKSampleType> {
        var types = DataDomains.training.sampleTypes
        if contains(.body) { types.insert(HKQuantityType(.vo2Max)) }
        // The cadence is made of them.
        if contains(.activity) { types.insert(HKQuantityType(.stepCount)) }
        return types
    }

    /// The type whose newest sample stands in for the whole domain when
    /// measuring evidence. Each is the one an athlete sharing that domain would
    /// certainly have: no sample here means the domain isn't flowing, whatever
    /// the athlete intended.
    var sentinelType: HKSampleType? {
        switch self {
        case .training:  return HKObjectType.workoutType()
        case .recovery:  return HKCategoryType(.sleepAnalysis)
        case .body:      return HKQuantityType(.bodyMass)
        case .activity:  return HKQuantityType(.stepCount)
        case .nutrition: return HKQuantityType(.dietaryEnergyConsumed)
        default:         return nil
        }
    }

    /// Types worth a background-delivery observer, with how often iOS should
    /// wake us. Registering these per domain means we stop being woken for data
    /// we would only discard.
    var observedTypes: [(type: HKSampleType, frequency: HKUpdateFrequency)] {
        switch self {
        case .training:
            return [
                (HKObjectType.workoutType(), .immediate),
                // Given on the watch or in the Fitness app, often long after
                // the workout itself. A few a week.
                (HKQuantityType(.workoutEffortScore), .immediate),
            ]
        case .recovery:
            return [
                (HKCategoryType(.sleepAnalysis), .hourly),
                (HKQuantityType(.restingHeartRate), .hourly),
                (HKQuantityType(.heartRateVariabilitySDNN), .hourly),
            ]
        case .body:
            return [(HKQuantityType(.bodyMass), .immediate)]
        case .activity:
            return [
                (HKQuantityType(.stepCount), .hourly),
                (HKQuantityType(.activeEnergyBurned), .hourly),
            ]
        case .nutrition:
            // One dietary observer covers all of nutrition: food-logging apps
            // write every nutrient of a meal together, so an energy sample
            // landing means the rest did too, and syncMetrics() re-reads
            // everything anyway. `.hourly` on purpose — a logged lunch isn't
            // time-critical, and `.immediate` on a type that fires several
            // times per meal is wasted wakeups.
            return [(HKQuantityType(.dietaryEnergyConsumed), .hourly)]
        default:
            return []
        }
    }

    /// Dietary types backing nutrition sync, split out only for readability.
    static let dietaryReadTypes: Set<HKObjectType> = [
        HKQuantityType(.dietaryEnergyConsumed),
        HKQuantityType(.dietaryCarbohydrates),
        HKQuantityType(.dietaryProtein),
        HKQuantityType(.dietaryFatTotal),
        HKQuantityType(.dietaryFatSaturated),
        HKQuantityType(.dietaryFiber),
        HKQuantityType(.dietarySugar),
        HKQuantityType(.dietarySodium),
        HKQuantityType(.dietaryPotassium),
        HKQuantityType(.dietaryCholesterol),
        HKQuantityType(.dietaryWater),
        HKQuantityType(.dietaryCaffeine),
        // Micros. Cheap to read and free to store (they ride in the payload's
        // open `micros` dictionary), but the key set must stay stable.
        HKQuantityType(.dietaryIron),
        HKQuantityType(.dietaryCalcium),
        HKQuantityType(.dietaryMagnesium),
        HKQuantityType(.dietaryVitaminC),
    ]
}

// MARK: - Storage

/// Reads and writes the athlete's intent. Plain `UserDefaults` because both the
/// `HealthMetricsSyncer` actor and SwiftUI views need it, and `@AppStorage`
/// only serves the latter — views bind to `DataDomains.appStorageKey` and see
/// the same bytes.
nonisolated enum DataConsent {
    /// Key backing both this store and the views' `@AppStorage`.
    static let appStorageKey = "dataDomains"
    private static let legacyEnabledKey = "healthMetricsSyncEnabled"
    private static let onboardingKey = "hasCompletedOnboarding"
    private static let notAskedKey = "dataDomainsNotAsked"
    private static let questionKey = "dataDomainsQuestion"

    /// What the athlete has agreed to share right now.
    static var current: DataDomains { current(in: .standard) }

    static func current(in defaults: UserDefaults) -> DataDomains {
        guard let raw = defaults.object(forKey: appStorageKey) as? Int else {
            // `migrateIfNeeded()` runs at launch, so this is only reachable
            // before it does. The floor is the safe answer: it syncs nothing
            // the athlete hasn't been asked about.
            return .required
        }
        return DataDomains(rawValue: raw).union(.required)
    }

    static func set(_ domains: DataDomains, in defaults: UserDefaults = .standard) {
        // First, so that whoever watches the value finds it answered.
        defaults.removeObject(forKey: notAskedKey)
        defaults.removeObject(forKey: questionKey)
        defaults.set(domains.union(.required).rawValue, forKey: appStorageKey)
    }

    /// The floor is only the floor: nobody on this phone has been asked what
    /// to share with the account signed in. That is so after a reinstall and
    /// on a new phone, where an account with a plan skips onboarding. The
    /// account may well have a choice, made on the phone before
    /// (`DataConsentSync`). A domain switched on in Settings is an answer.
    static func isUnasked(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: notAskedKey) && current(in: defaults) == .required
    }

    /// Back to the floor, for an account that hasn't been asked: what the
    /// last one agreed to share is not this one's choice.
    static func forget(in defaults: UserDefaults = .standard) {
        set(.required, in: defaults)
        defaults.set(true, forKey: notAskedKey)
        openQuestion(in: defaults)
    }

    // MARK: The question what to share

    /// Where the question stands while nobody on this phone has answered it.
    /// Kept on the phone, so that quitting the app doesn't lose it.
    private enum Question: String {
        /// To be asked, unless the account turns out to have a choice.
        case open
        /// The server said that the account never chose.
        case due
    }

    /// At a sign-in, and on a fresh install. Not for a phone that is signed
    /// in already and only gets an update: that goes on as it was.
    static func openQuestion(in defaults: UserDefaults = .standard) {
        guard isUnasked(in: defaults) else { return }
        defaults.set(Question.open.rawValue, forKey: questionKey)
    }

    /// Whether to ask now: neither this phone nor the server has a choice.
    /// Not known yet is not due.
    static func isQuestionDue(in defaults: UserDefaults = .standard) -> Bool {
        isUnasked(in: defaults) && defaults.string(forKey: questionKey) == Question.due.rawValue
    }

    /// The server said that the account never chose. The question is due
    /// then, and the floor holds until it is answered. A phone that has no
    /// question open takes the floor for its choice.
    fileprivate static func accountNeverChose(in defaults: UserDefaults) {
        if defaults.string(forKey: questionKey) == nil {
            set(.required, in: defaults)
        } else {
            defaults.set(Question.due.rawValue, forKey: questionKey)
        }
    }

    /// Establishes intent for installs that predate it. Call once at launch,
    /// before anything reads `current`.
    ///
    /// Existing athletes had a single "sync health data" switch covering every
    /// type at once. It defaulted to on and only went off if they turned it
    /// off, so on-or-absent has to mean everything — mapping it to anything
    /// narrower would revoke, on their behalf, consent they'd already given.
    ///
    /// A fresh install has the same absent key but hasn't been asked anything
    /// yet, so it starts at the floor and onboarding fills in the rest.
    static func migrateIfNeeded(in defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: appStorageKey) == nil else { return }

        guard defaults.bool(forKey: onboardingKey) else {
            forget(in: defaults)
            return
        }

        let wasSyncing = defaults.object(forKey: legacyEnabledKey) as? Bool ?? true
        set(wasSyncing ? .all : .required, in: defaults)
    }
}

/// The athlete's choice belongs to the account, which outlives the install.
nonisolated enum DataConsentSync {
    /// Takes over what the account shares while nobody on this phone has been
    /// asked. iOS still asks for permission to read each of those kinds. An
    /// account that never chose is to be asked (`DataConsent.isQuestionDue`).
    ///
    /// False when the server didn't say. The floor then holds, and must not
    /// be reported: it would take the place of the choice kept there. Nor is
    /// the athlete asked, who may have chosen on another phone.
    @discardableResult
    static func settle(with client: WorkoutAPIClient, in defaults: UserDefaults = .standard) async -> Bool {
        guard DataConsent.isUnasked(in: defaults) else { return true }
        do {
            let answer = try await client.fetchDataConsent()
            // It may have been answered here while the server was asked.
            guard DataConsent.isUnasked(in: defaults) else { return true }
            if let answer, answer.choice == nil {
                DataConsent.accountNeverChose(in: defaults)
            } else {
                // A server without the endpoint can't keep an answer, and
                // would have it asked again on every new phone.
                DataConsent.set(answer?.choice ?? .required, in: defaults)
            }
            return true
        } catch {
            AppLog.health.info("What the account shares is not known yet: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}
