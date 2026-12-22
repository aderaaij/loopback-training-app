//
//  TryAgainLater.swift
//  OpenHealthSync
//
//  Tells a failure that goes away by itself from one that doesn't. Health
//  can't be read while the phone is locked, and a server at home can't be
//  reached from everywhere: what was being sent then has to go later, and
//  must not go now with parts missing.
//

import Foundation
import HealthKit

nonisolated enum TryAgainLater {
    /// Health could not be looked into, which says nothing about what is in
    /// it. Any other error is about the kind of data that was asked for (never
    /// asked permission for, none there) and would come back every time.
    static func healthWasClosed(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        return (error as? HKError)?.code == .errorDatabaseInaccessible
    }

    /// No request can get through at the moment, so the ones after this one
    /// need not be tried. A request that timed out is not that: it can be the
    /// one large workout that is too slow.
    static func serverIsOutOfReach(_ error: any Error) -> Bool {
        // Signed out while it was on its way.
        if case WorkoutAPIError.notConfigured = error { return true }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return true
        default: return false
        }
    }

    /// Whether sending the same thing later can end differently.
    static func isWorthIt(_ error: any Error) -> Bool {
        if healthWasClosed(error) || error is URLError { return true }
        switch error {
        case WorkoutAPIError.serverError(let code): return code >= 500
        // Settled by signing in again, or by correcting the address.
        case WorkoutAPIError.unauthorized, WorkoutAPIError.redirected, WorkoutAPIError.notConfigured: return true
        default: return false
        }
    }

    /// Whether the fault can lie with this one workout: the server broke on
    /// it, or it took too long. It would then go wrong every time, so it is
    /// tried less and less often (`Tries`). A server that is being restarted
    /// answers the same way, so it is never given up.
    static func canBeTheWorkoutItself(_ error: any Error) -> Bool {
        if case WorkoutAPIError.serverError(let code) = error { return code >= 500 }
        return (error as? URLError)?.code == .timedOut
    }

    /// How often one workout went wrong in a way that can be its own fault.
    /// The first tries follow each other freely, the later ones an hour apart.
    struct Tries: Equatable, Sendable {
        static let free = 3
        static let pause: TimeInterval = 3600

        private(set) var count = 0
        private(set) var last = Date.distantPast

        mutating func note(at now: Date) {
            count += 1
            last = now
        }

        func mayGo(at now: Date) -> Bool {
            count < Self.free || now.timeIntervalSince(last) >= Self.pause
        }
    }

    /// What `read` found in Health, or nil when that kind of data can't be
    /// had. Throws only when Health was closed, so that a locked phone is
    /// never taken for a phone without the data.
    static func unlessClosed<Value: Sendable>(
        _ read: () async throws -> Value
    ) async throws -> Value? {
        do {
            return try await read()
        } catch where healthWasClosed(error) {
            throw error
        } catch {
            return nil
        }
    }
}
