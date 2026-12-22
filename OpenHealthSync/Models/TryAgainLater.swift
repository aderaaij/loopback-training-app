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
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: true
        default: false
        }
    }

    /// Whether sending the same thing later can end differently.
    static func isWorthIt(_ error: any Error) -> Bool {
        if healthWasClosed(error) || error is URLError { return true }
        switch error {
        case WorkoutAPIError.serverError(let code): return code >= 500
        // Settled by signing in again, or by correcting the address.
        case WorkoutAPIError.unauthorized, WorkoutAPIError.redirected: return true
        default: return false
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
