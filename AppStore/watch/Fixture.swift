//
//  Fixture.swift
//  AppStore/watch
//
//  The made-up week on the Apple Watch screenshots: what the phone app would
//  hand the watch app for a fictional athlete, with the first run today.
//  `install.sh` compiles this file with the app's own `NextRunSnapshot.swift`
//  and `Palettes.swift`, runs it in the watch simulator and puts what it
//  prints where the watch app keeps its snapshot (`NextRunStore`).
//
//  It belongs to no target. Lengths, goals and targets are written out here
//  in the words `SessionSteps.swift` and `NextRunWidgetWriter.swift` have
//  for them in metric units: those two files need the whole app, so they are
//  not compiled in. Nothing in it is anybody's training.
//

import Foundation
import HealthKit
import WorkoutKit

@main
enum Fixture {
    static func main() throws {
        let snapshot = NextRunSnapshot(
            runs: [
                try run(
                    1, intervals, on: day(0, at: 18),
                    length: "11.2 km", figure: ("11.2", "km"), shoe: "Speed trainers",
                    steps: [
                        block(.init(kind: .warmup, goal: "2 km", target: "HR Zone 2")),
                        block(
                            times: 6,
                            .init(kind: .work, goal: "800 m", target: "Pace: 4:55 – 5:05 /km"),
                            .init(kind: .recovery, goal: "400 m")
                        ),
                        block(.init(kind: .cooldown, goal: "2 km")),
                    ]
                ),
                try run(
                    2, steady("Easy run", .time(45, .minutes)), on: day(1, at: 8),
                    length: "45 min", figure: ("45", "min"), shoe: "Daily trainers",
                    steps: [block(.init(kind: .work, goal: "45 min", target: "HR Zone 2"))]
                ),
                try run(
                    3, steady("Long run", .distance(14, .kilometers)), on: day(2, at: 9),
                    length: "14 km", figure: ("14", "km"), shoe: "Daily trainers",
                    steps: [block(.init(kind: .work, goal: "14 km", target: "HR Zone 2"))]
                ),
                try run(
                    4, tempo, on: day(4, at: 7, 30),
                    length: "45 min", figure: ("45", "min"), shoe: "Speed trainers",
                    steps: [
                        block(.init(kind: .warmup, goal: "15 min")),
                        block(.init(kind: .work, goal: "20 min", target: "Pace: 5:20 – 5:34 /km")),
                        block(.init(kind: .cooldown, goal: "10 min")),
                    ]
                ),
            ],
            strength: [
                strength("Lower body + core", on: day(3)),
                strength("Upper body + core", on: day(5)),
            ],
            look: .standard
        )

        // Written and read back the way the watch app does both.
        let data = try JSONEncoder().encode(snapshot)
        let read = try JSONDecoder().decode(NextRunSnapshot.self, from: data)
        guard case .next(.run(let next), _) = NextRunContent(read, at: Date(), calendar: .current),
              next.isToday(at: Date(), calendar: .current) else {
            throw CocoaError(.coderInvalidValue)
        }
        FileHandle.standardOutput.write(data)
    }

    // MARK: - The sessions

    /// Six times 800 m, with a jog between and a warm-up and cooldown around
    /// them: distances throughout, so the session has a length.
    static let intervals = CustomWorkout(
        activity: .running,
        location: .outdoor,
        displayName: "Track intervals",
        warmup: WorkoutStep(goal: .distance(2, .kilometers), alert: HeartRateZoneAlert(zone: 2)),
        blocks: [
            IntervalBlock(
                steps: [
                    IntervalStep(.work, goal: .distance(800, .meters), alert: pace(from: 295, to: 305)),
                    IntervalStep(.recovery, goal: .distance(400, .meters)),
                ],
                iterations: 6
            ),
        ],
        cooldown: WorkoutStep(goal: .distance(2, .kilometers))
    )

    static let tempo = CustomWorkout(
        activity: .running,
        location: .outdoor,
        displayName: "Tempo run",
        warmup: WorkoutStep(goal: .time(15, .minutes)),
        blocks: [
            IntervalBlock(
                steps: [IntervalStep(.work, goal: .time(20, .minutes), alert: pace(from: 320, to: 334))],
                iterations: 1
            ),
        ],
        cooldown: WorkoutStep(goal: .time(10, .minutes))
    )

    /// A run of one length at an easy heart rate.
    static func steady(_ name: String, _ goal: WorkoutGoal) -> CustomWorkout {
        CustomWorkout(
            activity: .running,
            location: .outdoor,
            displayName: name,
            blocks: [
                IntervalBlock(steps: [IntervalStep(.work, goal: goal, alert: HeartRateZoneAlert(zone: 2))], iterations: 1),
            ]
        )
    }

    /// A pace target between two paces, in seconds per kilometer.
    static func pace(from fast: Double, to slow: Double) -> SpeedRangeAlert {
        SpeedRangeAlert(
            target: Measurement(value: 1000 / slow, unit: UnitSpeed.metersPerSecond)...Measurement(value: 1000 / fast, unit: UnitSpeed.metersPerSecond),
            metric: .current
        )
    }

    // MARK: - In the snapshot

    /// A run as the phone writes one: under the session's id, with the session
    /// itself for the Open in Workout button.
    static func run(
        _ number: Int, _ workout: CustomWorkout, on date: DateComponents,
        length: String, figure: (value: String, unit: String), shoe: String,
        steps: [NextRunSnapshot.Block]
    ) throws -> NextRunSnapshot.Run {
        let id = UUID(uuidString: "00000000-0000-4000-8000-00000000000\(number)")!
        return NextRunSnapshot.Run(
            id: id, title: workout.displayName ?? "", date: date,
            length: length, figure: NextRunSnapshot.Figure(value: figure.value, unit: figure.unit), shoe: shoe,
            steps: steps, workout: try WorkoutPlan(.custom(workout), id: id).dataRepresentation
        )
    }

    static func block(times: Int = 1, _ steps: NextRunSnapshot.Step...) -> NextRunSnapshot.Block {
        NextRunSnapshot.Block(times: times, steps: steps)
    }

    static func strength(_ title: String, on date: DateComponents) -> NextRunSnapshot.Strength {
        NextRunSnapshot.Strength(title: title, year: date.year ?? 1, month: date.month ?? 1, day: date.day ?? 1)
    }

    /// The day `offset` days from today, at a time of day or without one.
    static func day(_ offset: Int, at hour: Int = 0, _ minute: Int = 0) -> DateComponents {
        let calendar = Calendar.current.gregorian
        let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: Date())) ?? Date()
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        parts.hour = hour
        parts.minute = minute
        return parts
    }
}
