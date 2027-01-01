//
//  SplitMarks.swift
//  OpenHealthSync
//
//  The splits of a run as the watch marked them itself.
//
//  The Workout app marks each whole kilometer and each whole mile at the
//  moment the distance it measures passes it, and keeps the marks with the
//  workout as `segment` events: one chain per kilometer and one per mile,
//  both beginning with the workout, each mark beginning where the one
//  before ended, the last one the remainder. The Fitness app's splits are
//  these. A pause is inside the mark it fell in.
//
//  The route is another recording, and its length is not the watch's
//  distance. It can be some percent shorter, and splits cut from the route
//  then end later and read slower than the watch's own, and do not add up
//  to the run.
//
//  Apple documents none of this. It was read off the marks of nearly three
//  hundred runs from one watch, recorded from 2024 to 2026 (looked at in
//  December 2026): a chain of kilometers that counts up to the run's
//  distance was there on every one that has a route, and what was left for
//  its last mark was never less than nothing. The marks carry no label, and
//  the Workout app's own distance alerts are said to add marks that look
//  the same, so a chain is only taken when it counts up to the distance the
//  watch recorded. Without such a chain there is no answer here, and the
//  splits are cut from the route as before. Other apps keep segments of
//  their own kind with a workout, so only a run the watch's Workout app
//  recorded is asked (`WorkoutExtractor`).
//

import Foundation

nonisolated enum SplitMarks {
    /// One split: when it began and ended on the clock, and how far it was.
    struct Mark: Equatable, Sendable {
        var start: Date
        var end: Date
        var meters: Double
    }

    /// How much more than a whole split the last mark may hold: the distance
    /// the watch recorded can be a little past a mark it never made.
    static let slack = 10.0
    /// Two moments this close are one moment: a mark begins where the one
    /// before ended.
    static let sameMoment = 1.0
    /// The first marks begin with the workout, give or take this.
    static let beginsWithin = 2.0
    /// The watch's marks every so many meters, or nil when its marks don't
    /// say: there are none, no chain counts up to the distance, or more
    /// than one does.
    static func marks(
        every unit: Double, among segments: [DateInterval], start: Date, distance: Double
    ) -> [Mark]? {
        guard unit > 0, distance > 0 else { return nil }

        // Marks in order, one of each: an alert can repeat a mark.
        var marks: [DateInterval] = []
        for segment in segments.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) })
        where segment.duration >= sameMoment {
            if let last = marks.last, isSame(last.start, segment.start), isSame(last.end, segment.end) { continue }
            marks.append(segment)
        }

        // What is left for the last of so many marks: more than nothing,
        // and no more than a whole one. Nothing at all is not let through:
        // a run just short of a mile can have its two kilometer marks and
        // no mark for the mile, and they are not two miles.
        func remainder(after count: Int) -> Double { distance - Double(count - 1) * unit }
        func fits(_ count: Int) -> Bool {
            remainder(after: count) > 0 && remainder(after: count) <= unit + slack
        }
        let longest = Int((distance + slack) / unit) + 1

        // From each mark: how many marks a chain from it to a mark nothing
        // follows can have, and in how many ways (2 for more than one). A
        // mark is long enough to begin after the one before it began, so
        // this ends.
        var known: [Int: [Int: Int]] = [:]
        func following(_ mark: Int) -> [Int] {
            marks.indices.filter { isSame(marks[$0].start, marks[mark].end) }
        }
        func lengths(from mark: Int) -> [Int: Int] {
            if let counted = known[mark] { return counted }
            let next = following(mark)
            var counted: [Int: Int] = next.isEmpty ? [1: 1] : [:]
            for other in next {
                for (count, ways) in lengths(from: other) where count < longest {
                    counted[count + 1] = min(2, (counted[count + 1] ?? 0) + ways)
                }
            }
            known[mark] = counted
            return counted
        }

        // The one chain that begins with the workout and counts up to the
        // distance.
        let found = marks.indices
            .filter { abs(marks[$0].start.timeIntervalSince(start)) <= beginsWithin }
            .flatMap { first in lengths(from: first).filter { fits($0.key) }.map { (first, $0.key, $0.value) } }
        guard found.count == 1, let (first, count, ways) = found.first, ways == 1 else { return nil }

        var chain = [first]
        while chain.count < count, let last = chain.last {
            let left = count - chain.count
            guard let next = following(last).first(where: { lengths(from: $0)[left] != nil }) else { return nil }
            chain.append(next)
        }

        return chain.enumerated().map { index, mark in
            Mark(
                start: marks[mark].start, end: marks[mark].end,
                meters: index == count - 1 ? min(unit, max(0, remainder(after: count))) : unit
            )
        }
    }

    private static func isSame(_ a: Date, _ b: Date) -> Bool {
        abs(a.timeIntervalSince(b)) < sameMoment
    }
}
