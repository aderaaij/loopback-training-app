//
//  MissedDayStore.swift
//  OpenHealthSync
//
//  The check-ins on missed workouts as the server has them, for the history
//  under Trends. Read when that is opened and kept in memory only: see
//  Models/MissedDay.swift for why they stay out of the phone's own store.
//

import Foundation
import os

@MainActor
@Observable
final class MissedDayStore {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed
    }

    private(set) var checkIns: [WorkoutFeedbackPayload] = []
    private(set) var loadState: LoadState = .loading

    private let apiClient: WorkoutAPIClient
    /// Goes up when what is here is dropped. An answer that was still under
    /// way then belongs to the account before.
    private var round = 0

    init(apiClient: WorkoutAPIClient) {
        self.apiClient = apiClient
    }

    /// A failure keeps what is already shown.
    func load() async {
        let round = round
        if loadState == .failed { loadState = .loading }
        do {
            let answer = try await apiClient.fetchFeedback()
            guard round == self.round else { return }
            checkIns = answer
            loadState = .loaded
        } catch {
            // Leaving the screen stops the request, which is no failure.
            guard !Task.isCancelled, round == self.round else { return }
            AppLog.sync.error("Failed to load the check-in history: \(String(describing: error), privacy: .public)")
            if loadState != .loaded { loadState = .failed }
        }
    }

    func reset() {
        round += 1
        checkIns = []
        loadState = .loading
    }
}
