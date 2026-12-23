//
//  SplitTable.swift
//  OpenHealthSync
//
//  The splits on a workout's page: which one is the fastest, how long each
//  bar is and what the average says. The last split is usually a leftover of
//  a few hundred meters or less, and doesn't compete with the whole ones.
//

import Foundation

struct SplitTable {
    let splits: [Split]
    /// How long a whole split is: 1000 for kilometers, 1609.344 for miles.
    let splitMeters: Double

    private let fastest: Double?
    /// The difference in pace that takes a bar from its longest to its
    /// shortest: the one between the fastest and the slowest split, and never
    /// less than a tenth of the pace. Without that, four seconds apart in an
    /// even run looked like a kilometer run at half the speed.
    private let spread: Double

    init(splits: [Split], splitMeters: Double) {
        self.splits = splits
        self.splitMeters = splitMeters
        let paces = splits.filter { Self.isWhole($0, of: splitMeters) && $0.pace > 0 }.map(\.pace)
        fastest = paces.min()
        let least = (paces.min() ?? 0) * 0.1
        spread = max((paces.max() ?? 0) - (paces.min() ?? 0), least)
    }

    /// The workout's splits in the athlete's unit; nil without a route.
    init?(_ workout: DetailedWorkout, units: DisplayUnits) {
        let splits = units == .imperial ? workout.mileSplits : workout.splits
        guard let splits, !splits.isEmpty else { return nil }
        self.init(splits: splits, splitMeters: units.meters(fromDistanceValue: 1))
    }

    private static func isWhole(_ split: Split, of meters: Double) -> Bool {
        split.distance >= meters * 0.95
    }

    func isWhole(_ split: Split) -> Bool { Self.isWhole(split, of: splitMeters) }

    func isFastest(_ split: Split) -> Bool {
        isWhole(split) && split.pace == fastest
    }

    /// The length of a split's bar, from 0 to 1. A leftover that was faster
    /// or slower than every whole split stays within the scale of those.
    func barFraction(_ split: Split) -> Double {
        guard split.pace > 0 else { return 0 }
        guard let fastest, spread > 0 else { return 1 }
        let fraction = 1 - (split.pace - fastest) / spread * 0.55
        return min(max(fraction, 0.1), 1)
    }

    /// "3" for the third, "0.4" for a leftover of that length.
    func label(at index: Int) -> String {
        let split = splits[index]
        guard split.distance > 0, !isWhole(split) else { return "\(index + 1)" }
        return max(split.distance / splitMeters, 0.1).formatted(decimals: 1)
    }

    /// Seconds per kilometer over all the splits together, so that a leftover
    /// counts for its length. Nil when none has a pace.
    var averagePace: Double? {
        let paced = splits.filter { $0.pace > 0 && $0.distance > 0 }
        let meters = paced.reduce(0) { $0 + $1.distance }
        guard meters > 0 else { return nil }
        return paced.reduce(0) { $0 + $1.pace * $1.distance } / meters
    }
}
