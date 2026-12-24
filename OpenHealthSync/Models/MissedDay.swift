//
//  MissedDay.swift
//  OpenHealthSync
//
//  One line in the history of missed workouts (Views/MissedDayStatsView):
//  what this phone has of the check-ins, filled up with what only the server
//  still has after a reinstall or on a new phone.
//
//  The server's part is never written to the phone's own store. What is in
//  there settles missed runs, counts on the icon and is sent, and an answer
//  given on another phone, or a year ago, should do none of that.
//

import Foundation

struct MissedDay: Identifiable {
    /// Says where it came from too: the server keeps the id of the first
    /// check-in on a run with what the last one said, so the same id can be
    /// two different days.
    let id: String
    let workoutId: UUID
    let workoutName: String
    let scheduledDate: Date
    /// Nil for a value this build doesn't know.
    let reason: MissedWorkoutReason?
    let action: MissedWorkoutAction?
    /// The reason in words; one this build doesn't know as the server has it.
    let reasonText: String
    let note: String?
    let dismissed: Bool

    init(_ checkIn: WorkoutFeedback) {
        self.init(checkIn.payload, id: "phone-\(checkIn.id)")
    }

    init(onServer checkIn: WorkoutFeedbackPayload) {
        self.init(checkIn, id: "server-\(checkIn.id)")
    }

    private init(_ checkIn: WorkoutFeedbackPayload, id: String) {
        self.id = id
        workoutId = checkIn.workoutId
        workoutName = checkIn.workoutName
        scheduledDate = checkIn.scheduledDate
        reason = MissedWorkoutReason(rawValue: checkIn.reason)
        action = MissedWorkoutAction(rawValue: checkIn.action)
        reasonText = reason.map { "\($0.emoji) \($0.label)" } ?? checkIn.reason
        note = checkIn.reasonNote
        dismissed = checkIn.dismissed
    }

    /// The missed workouts that were checked in, newest first and each once.
    ///
    /// The phone's own check-in holds, sent or not, unless the server has a
    /// later one on the same miss, given on another phone, and this one has
    /// nothing left to send. Runs moved or skipped ahead of time were plan
    /// changes, not missed days, and are left out. So is what the server has
    /// on a run in `waiting`: the app is asking about that one, so it is
    /// already on the screen and in the count.
    static func history(
        phone: [WorkoutFeedback], server: [WorkoutFeedbackPayload],
        waiting: [MissedWorkoutInfo] = [], calendar: Calendar = .current
    ) -> [MissedDay] {
        // By run and day, not by id (see `id`). A run moved and missed again
        // is another miss.
        func isSame(_ checkIn: WorkoutFeedbackPayload, _ workoutId: UUID, _ date: Date) -> Bool {
            checkIn.workoutId == workoutId && calendar.isDate(checkIn.scheduledDate, inSameDayAs: date)
        }

        let own = phone.lastOfEach(calendar: calendar)
        var overtaken: Set<UUID> = []
        let fromServer = server.filter { checkIn in
            if waiting.contains(where: { isSame(checkIn, $0.id, $0.scheduledDate) }) { return false }
            let same = own.filter { isSame(checkIn, $0.workoutId, $0.scheduledDate) }
            guard same.allSatisfy({ $0.synced && $0.detectedAt < checkIn.detectedAt }) else { return false }
            overtaken.formUnion(same.map(\.id))
            return true
        }

        let days = own.filter { !overtaken.contains($0.id) && !$0.wasFiledAheadOfTime(calendar: calendar) }.map { MissedDay($0) }
            + fromServer.filter { !$0.wasFiledAheadOfTime(calendar: calendar) }.map { MissedDay(onServer: $0) }
        return days.sorted { $0.scheduledDate > $1.scheduledDate }
    }
}
