//
//  WorkoutCopies.swift
//  OpenHealthSync
//
//  One session can be in Apple Health more than once: the watch records it,
//  and another app writes its own copy. The list, the uploads and the figures
//  go by one of them, because the server adds up every workout it is sent.
//  This decides which workouts are copies of each other, and which one stays.
//

import Foundation

/// What is needed of a workout to tell whether it is a copy.
nonisolated struct WorkoutCopy: Sendable {
    let id: UUID
    /// The name of the activity; nil for "other", which is what an app writes
    /// for one Health has no name for, or that it doesn't tell.
    let activity: String?
    let start: Date
    let end: Date
    /// The bundle identifier of what wrote it.
    let source: String

    fileprivate var length: TimeInterval { end.timeIntervalSince(start) }

    /// Recorded by Apple's own Workout app. Its effort rating and the heart
    /// rate after the end are on this copy only.
    fileprivate var isApples: Bool { source.hasPrefix("com.apple.health") }

    /// Most of this one happened during the other.
    fileprivate func isMostly(during other: WorkoutCopy) -> Bool {
        min(end, other.end).timeIntervalSince(max(start, other.start)) > length / 2
    }

    /// Whether the two can be the same session at all. One source doesn't
    /// record a session twice, and a run isn't a copy of a strength session.
    fileprivate func canBeCopy(of other: WorkoutCopy) -> Bool {
        source != other.source && (activity == nil || other.activity == nil || activity == other.activity)
    }
}

/// Two workouts from different sources are copies when the activities don't
/// contradict each other and the time they share is more than half of the
/// **longer** one. Held against the shorter one, a warm-up inside a strength
/// session was a copy of it. Half leaves room for an app that was started late
/// or stopped late, or that counts a pause.
///
/// An app can also cut a session in two. Its pieces are held against the whole
/// together: they are copies when each lies mostly inside it and together they
/// cover more than half of it.
nonisolated enum WorkoutCopies {
    /// The ids of the workouts to go by, one for each session. The order the
    /// workouts come in makes no difference.
    ///
    /// Of two copies stays, in this order: the one that says what the activity
    /// was; one the server has already (`onServer`), since the other would be
    /// counted there next to it; Apple's own; the longer one.
    static func kept(of workouts: [WorkoutCopy], onServer: Set<UUID> = []) -> Set<UUID> {
        let near = candidates(among: workouts)

        func comesFirst(_ a: Int, _ b: Int) -> Bool {
            let (a, b) = (workouts[a], workouts[b])
            if (a.activity == nil) != (b.activity == nil) { return a.activity != nil }
            let (aIsThere, bIsThere) = (onServer.contains(a.id), onServer.contains(b.id))
            if aIsThere != bIsThere { return aIsThere }
            if a.isApples != b.isApples { return a.isApples }
            if a.length != b.length { return a.length > b.length }
            if a.start != b.start { return a.start < b.start }
            return a.id.uuidString < b.id.uuidString
        }

        /// The workouts of `source` that lie mostly inside `whole` cover
        /// more than half of it.
        func covers(_ pieces: [Int], of source: String, _ whole: Int) -> Bool {
            let whole = workouts[whole]
            var covered: TimeInterval = 0
            var until = whole.start
            for piece in pieces.map({ workouts[$0] }).sorted(by: { $0.start < $1.start })
            where piece.source == source && piece.isMostly(during: whole) {
                let from = max(piece.start, until), to = min(piece.end, whole.end)
                guard to > from else { continue }
                covered += to.timeIntervalSince(from)
                until = to
            }
            return covered > whole.length / 2
        }

        var kept: Set<Int> = []
        // The best first, so that a workout only ever makes way for one that
        // stays itself.
        for index in workouts.indices.sorted(by: comesFirst) {
            let stays = near[index].filter(kept.contains)
            let isWholeOfPieces = Set(stays.map { workouts[$0].source }).contains { source in
                covers(stays, of: source, index)
            }
            let isPieceOfWhole = stays.contains { whole in
                workouts[index].isMostly(during: workouts[whole])
                    && covers(near[whole], of: workouts[index].source, whole)
            }
            if !isWholeOfPieces && !isPieceOfWhole { kept.insert(index) }
        }
        return Set(kept.map { workouts[$0].id })
    }

    /// For each workout, the ones it shares time with and can be a copy of.
    /// Goes through them by start and looks back only at those still under
    /// way, which are few however many years there are.
    private static func candidates(among workouts: [WorkoutCopy]) -> [[Int]] {
        var near = Array(repeating: [Int](), count: workouts.count)
        var underWay: [Int] = []
        for index in workouts.indices.sorted(by: { workouts[$0].start < workouts[$1].start }) {
            underWay.removeAll { workouts[$0].end <= workouts[index].start }
            for other in underWay where workouts[index].canBeCopy(of: workouts[other]) {
                near[index].append(other)
                near[other].append(index)
            }
            underWay.append(index)
        }
        return near
    }
}
