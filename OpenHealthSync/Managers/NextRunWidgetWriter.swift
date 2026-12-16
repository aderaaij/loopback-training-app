//
//  NextRunWidgetWriter.swift
//  OpenHealthSync
//
//  Keeps the Next Run widget's snapshot in step with the app: the next runs
//  on the watch's schedule, and the pair of shoes planned for each. Called
//  whenever one of those has been read again; it writes only when what the
//  widget would show has changed, and then asks iOS to draw the widget anew
//  and hands the new snapshot to the watch app (`WatchLink`).
//
//  Nothing is asked of the server for it. The runs come from the watch's
//  schedule, the planned pairs from the agenda the app loads anyway.
//

import Foundation
import WidgetKit
import WorkoutKit

@MainActor
final class NextRunWidgetWriter {
    weak var scheduleManager: WorkoutScheduleManager?
    weak var shoeStore: ShoeStore?
    /// Whether an account is signed in. Signed out, nothing is written: the
    /// snapshot was removed with the session (`SessionStore`), and the
    /// watch's schedule may still hold the runs of the account that left.
    var isSignedIn: () -> Bool = { false }

    func refresh() {
        guard isSignedIn(), let scheduleManager,
              // Until the schedule has been read this launch, an empty list
              // means "not known yet", not "nothing planned".
              scheduleManager.didLoadScheduledWorkouts else { return }

        let units = DisplayUnits.current
        let sessions = scheduleManager.upcomingWorkouts.map { scheduled in
            NextRunSnapshot.Session(
                id: scheduled.plan.id,
                title: scheduled.plan.displayTitle,
                date: scheduled.date,
                length: scheduled.plan.workout.plannedLength(units: units)
            )
        }

        let runEntries = scheduleManager.calendarEntries.filter { $0.kind == .run }
        let listed = Set(runEntries.compactMap(\.queueId))
        var planned: [UUID: UUID] = [:]
        for entry in runEntries {
            if let session = entry.queueId, let pair = entry.plannedShoeId { planned[session] = pair }
        }
        var names: [UUID: String]?
        if let shoeStore, shoeStore.loadState == .loaded {
            names = Dictionary(shoeStore.shoes.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        }

        let previous = NextRunStore.read()
        let snapshot = NextRunSnapshot.make(
            sessions: sessions,
            listedSessions: listed,
            plannedShoes: planned,
            shoeNames: names,
            previous: previous
        )
        guard snapshot != previous else { return }
        NextRunStore.write(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: NextRunStore.widgetKind)
        WatchLink.shared.send()
    }
}

// MARK: - Building the snapshot

nonisolated extension NextRunSnapshot {
    /// A planned session as the app holds it, before its pair of shoes is
    /// looked up.
    struct Session {
        let id: UUID
        let title: String
        let date: DateComponents
        let length: String?
    }

    /// - Parameters:
    ///   - sessions: the sessions still to do, soonest first.
    ///   - listedSessions: the sessions the server's agenda lists. For one
    ///     it doesn't list (the agenda isn't loaded yet, or the server
    ///     doesn't know the session) the pair isn't known either way.
    ///   - plannedShoes: session → the pair planned for it.
    ///   - shoeNames: pair → its name; nil while the pairs aren't loaded.
    ///   - previous: what the widget has now. Where the pair can't be told
    ///     yet, the one written before stays, so a launch without a
    ///     connection doesn't take the shoes off the widget.
    static func make(
        sessions: [Session],
        listedSessions: Set<UUID>,
        plannedShoes: [UUID: UUID],
        shoeNames: [UUID: String]?,
        previous: NextRunSnapshot?
    ) -> NextRunSnapshot {
        var before: [UUID: String] = [:]
        for run in previous?.runs ?? [] {
            if let shoe = run.shoe { before[run.id] = shoe }
        }

        var seen = Set<UUID>()
        var runs: [Run] = []
        // A schedule can hold the same session twice; the widget shows it once.
        for session in sessions where seen.insert(session.id).inserted {
            let shoe: String?
            if !listedSessions.contains(session.id) {
                shoe = before[session.id]
            } else if let pair = plannedShoes[session.id] {
                shoe = shoeNames.map { $0[pair] } ?? before[session.id]
            } else {
                shoe = nil
            }
            runs.append(Run(
                id: session.id, title: session.title, date: session.date,
                length: session.length, shoe: shoe
            ))
            if runs.count == limit { break }
        }
        return NextRunSnapshot(runs: runs)
    }
}

// MARK: - A session's length

extension WorkoutPlan.Workout {
    /// "18 km" for a session written as distances throughout, "45 min" for
    /// one written as times. Nil for a session that mixes the two, or has an
    /// open step: its total can't be known beforehand.
    func plannedLength(units: DisplayUnits) -> String? {
        switch self {
        case .custom:
            if let meters = totalDistance {
                return IntentPhrasing.plannedDistance(meters: meters, units: units)
            }
            return totalTime.flatMap(Self.plannedTime)
        case .goal(let workout):
            switch workout.goal {
            case .distance(let value, let unit):
                let meters = Measurement(value: value, unit: unit).converted(to: .meters).value
                return IntentPhrasing.plannedDistance(meters: meters, units: units)
            case .time(let value, let unit):
                return Self.plannedTime(Measurement(value: value, unit: unit).converted(to: .seconds).value)
            default:
                return nil
            }
        case .pacer(let workout):
            return IntentPhrasing.plannedDistance(
                meters: workout.distance.converted(to: .meters).value, units: units
            )
        default:
            return nil
        }
    }

    /// The whole workout's time in seconds. Nil when any step has a goal
    /// other than time, since the total is then unknown.
    nonisolated var totalTime: TimeInterval? {
        guard let goals = stepGoals else { return nil }
        var total: TimeInterval = 0
        for (goal, times) in goals {
            guard case .time(let value, let unit) = goal else { return nil }
            total += Measurement(value: value, unit: unit).converted(to: .seconds).value * Double(times)
        }
        return total > 0 ? total : nil
    }

    /// "45 min", "1 hr, 15 min": a planned time, as the session's own screen
    /// writes one.
    private static func plannedTime(_ seconds: TimeInterval) -> String? {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .short
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: seconds)
    }
}
