//
//  PaceAlert.swift
//  OpenHealthSync
//
//  The athlete's choice of what the watch holds against a step's pace target:
//  the pace of the moment, which jumps about, or an average, which is calmer
//  and slower to come round. Apple doesn't say what the average is taken over
//  (the step or the run so far), so the app doesn't either.
//

import Foundation
import WorkoutKit

nonisolated enum PaceAlert: String, CaseIterable, Identifiable, Sendable {
    case current
    case average

    /// `@AppStorage` key.
    static let storageKey = "paceAlert"

    var id: String { rawValue }

    var metric: WorkoutAlertMetric {
        switch self {
        case .current: .current
        case .average: .average
        }
    }

    static func stored(in defaults: UserDefaults = .standard) -> PaceAlert {
        defaults.string(forKey: storageKey).flatMap(PaceAlert.init) ?? .current
    }
}
