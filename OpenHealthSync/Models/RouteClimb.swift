//
//  RouteClimb.swift
//  OpenHealthSync
//
//  How much a route climbs and drops, from the heights of its points.
//
//  The heights waver by a meter or so while standing still, so adding up
//  every change invents climbing: tens of meters on a flat run. A move
//  counts once it reaches two meters. That is the rule of Loopback Server
//  (`backend/app/elevation.py`), which works a split's climb out again by it
//  whenever it reads a workout, so the phone's figure and the server's are
//  the same one. The price is the same too: rises and dips smaller than that
//  are missing, so on rolling ground the figure can be well under what was
//  climbed.
//
//  The watch has a figure of its own for the whole run
//  (`RunShareRun.elevationGain`). The two stand beside each other and are
//  never mixed.
//

import Foundation

nonisolated enum RouteClimb {
    /// About how exact a height from GPS is: a smaller move is jitter.
    static let countsFrom = 2.0

    /// A move up (positive) or down (negative), and the point of the route
    /// it was completed at.
    struct Move: Equatable, Sendable {
        var at: Int
        var meters: Double
    }

    /// The moves along a route's heights. They are found over the whole
    /// route: starting afresh in every split would lose up to two meters of
    /// a slow climb at each border.
    static func moves(along altitudes: [Double]) -> [Move] {
        guard var reference = altitudes.first else { return [] }
        var moves: [Move] = []
        for (index, altitude) in altitudes.enumerated().dropFirst() {
            let delta = altitude - reference
            guard abs(delta) >= countsFrom else { continue }
            reference = altitude
            moves.append(Move(at: index, meters: delta))
        }
        return moves
    }

    /// What the moves completed after one point of the route, up to and
    /// with another, come to. A move on a border is the earlier split's.
    static func total(of moves: [Move], after start: Int, through end: Int) -> (up: Double, down: Double) {
        var up = 0.0, down = 0.0
        for move in moves where move.at > start && move.at <= end {
            if move.meters > 0 { up += move.meters } else { down -= move.meters }
        }
        return (up, down)
    }
}
