//
//  FeedbackSyncService.swift
//  OpenHealthSync
//
//  Uploads missed-workout feedback to the training API and keeps the local
//  SwiftData entries' `synced` flag honest. Uploads are best-effort: a failed
//  attempt stays unsynced and is retried by the next refresh cycle.
//

import Foundation
import SwiftData
import os

final class FeedbackSyncService {
    private let apiClient: WorkoutAPIClient
    /// A check-in can give its session another day on the server.
    private let turns: SessionTurns

    init(apiClient: WorkoutAPIClient, turns: SessionTurns) {
        self.apiClient = apiClient
        self.turns = turns
    }

    /// Fire-and-forget upload of feedback to the training API.
    /// Marks the SwiftData entry as synced on success.
    func syncFeedback(_ payload: WorkoutFeedbackPayload, feedbackId: UUID, modelContext: ModelContext) {
        Task { await upload(payload, feedbackId: feedbackId, modelContext: modelContext) }
    }

    /// The same, for a caller that has to know when it is over: iOS may stop
    /// the app right after.
    func upload(_ payload: WorkoutFeedbackPayload, feedbackId: UUID, modelContext: ModelContext) async {
        do {
            try await turns.run(payload.workoutId) { try await apiClient.submitFeedback(payload) }
            markFeedbackSynced(id: feedbackId, modelContext: modelContext)
        } catch {
            AppLog.sync.error("Feedback sync failed (will retry on next sync): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Retry uploading any feedback entries that haven't been synced yet.
    /// Called by every sync to catch entries that failed on first attempt.
    func syncUnsyncedFeedback(modelContext: ModelContext) async {
        await SyncPositions.asOnePass { await sendUnsynced(modelContext) }
    }

    private func sendUnsynced(_ modelContext: ModelContext) async {
        guard let entries = try? modelContext.fetch(FetchDescriptor<WorkoutFeedback>()),
              entries.contains(where: { !$0.synced }) else { return }

        let (unsent, overtaken) = Self.unsent(in: entries)
        for feedback in overtaken { feedback.synced = true }

        var waiting: Set<UUID> = []
        for feedback in unsent where !waiting.contains(feedback.workoutId) {
            do {
                try await turns.run(feedback.workoutId) {
                    // One given while this pass was sending the others.
                    guard !Self.isOvertaken(feedback, in: modelContext.container) else { return }
                    try await apiClient.submitFeedback(feedback.payload)
                }
                // Another account signed in meanwhile: these are deleted,
                // and the ones left are not for its coach.
                guard !SyncPositions.passIsOver else { return }
                feedback.synced = true
            } catch {
                guard !SyncPositions.passIsOver else { return }
                // What came after it for the same run waits with it.
                waiting.insert(feedback.workoutId)
                AppLog.sync.error("Retry sync failed for feedback \(feedback.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }

        try? modelContext.save()
    }

    /// Whether a later check-in on the same run has been sent by now. Read
    /// anew: the answer to a notification is saved through a context of its
    /// own.
    private static func isOvertaken(_ feedback: WorkoutFeedback, in container: ModelContainer) -> Bool {
        let id = feedback.id
        guard let entries = try? ModelContext(container).fetch(FetchDescriptor<WorkoutFeedback>()) else { return false }
        return unsent(in: entries).overtaken.contains { $0.id == id }
    }

    /// The check-ins still to send, oldest first, and the unsent ones a later
    /// check-in on the same run has overtaken. The server keeps one check-in
    /// per run and gives the run the day the last one names, so sending an
    /// overtaken move would take the run back to a day it has since left.
    static func unsent(in entries: [WorkoutFeedback]) -> (send: [WorkoutFeedback], overtaken: [WorkoutFeedback]) {
        var lastSent: [UUID: Date] = [:]
        for entry in entries where entry.synced {
            lastSent[entry.workoutId] = max(lastSent[entry.workoutId] ?? .distantPast, entry.detectedAt)
        }
        let unsent = entries.filter { !$0.synced }.sorted { $0.detectedAt < $1.detectedAt }
        func isOvertaken(_ entry: WorkoutFeedback) -> Bool {
            lastSent[entry.workoutId].map { entry.detectedAt < $0 } ?? false
        }
        return (unsent.filter { !isOvertaken($0) }, unsent.filter(isOvertaken))
    }

    private func markFeedbackSynced(id: UUID, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<WorkoutFeedback>(
            predicate: #Predicate<WorkoutFeedback> { $0.id == id }
        )
        if let feedback = try? modelContext.fetch(descriptor).first {
            feedback.synced = true
            try? modelContext.save()
        }
    }
}
