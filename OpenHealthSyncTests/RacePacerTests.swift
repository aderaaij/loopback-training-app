//
//  RacePacerTests.swift
//  OpenHealthSyncTests
//
//  A race's session as Apple's Pacer (Models/RacePacer.swift): when it is
//  offered, what the watch gets when the race or the session changes after
//  it was chosen, and how the finished run is held against it.
//

import Foundation
import HealthKit
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite("A race day's pacer")
struct RacePacerTests {
    private let id = UUID(uuidString: "4C1D2A77-5D0B-4D7E-8C55-0D6A9B1E7F21")!
    private let raceDay = DateComponents(year: 2027, month: 2, day: 7, hour: 10, minute: 0)
    private let dayAfter = DateComponents(year: 2027, month: 2, day: 8, hour: 10, minute: 0)

    private func race(_ day: String = "2027-02-07", distance: Double? = 21_097.5, time: Double? = 6900) throws -> PlanRace {
        try #require(PlanRace(isoDate: day, name: "Harbour Half", distance: distance, targetTime: time))
    }

    private func session(
        _ goals: [WorkoutGoal], times: Int = 1, warmup: WorkoutGoal? = nil,
        activity: HKWorkoutActivityType = .running, location: HKWorkoutSessionLocationType = .outdoor
    ) -> CustomWorkout {
        CustomWorkout(
            activity: activity, location: location, displayName: "Race: Harbour Half",
            warmup: warmup.map { WorkoutStep(goal: $0) },
            blocks: [IntervalBlock(steps: goals.map { IntervalStep(.work, goal: $0) }, iterations: times)]
        )
    }

    private func isOffered(_ session: CustomWorkout, on day: DateComponents? = nil, for race: PlanRace? = nil) throws -> Bool {
        RacePacer.offered(for: session, on: day ?? raceDay, among: [try race ?? self.race()]) != nil
    }

    // MARK: Offering it

    @Test("Offered for the run on the race's day that is about as long, however the coach wrote it")
    func offered() throws {
        #expect(try isOffered(session([.distance(21.1, .kilometers)])))
        #expect(try isOffered(session([.distance(13.1, .miles)])))
        #expect(try isOffered(session([.distance(1, .kilometers)], times: 21)))
        #expect(try isOffered(session([.distance(5, .kilometers), .distance(11, .kilometers), .distance(5.1, .kilometers)])))
        // A warm-up before the race, or one that is taken out of it.
        #expect(try isOffered(session([.distance(21.1, .kilometers)], warmup: .distance(3, .kilometers))))
        #expect(try isOffered(session([.distance(18.1, .kilometers)], warmup: .distance(3, .kilometers))))
        #expect(try isOffered(session([.distance(21.1, .kilometers)], warmup: .open)))
        #expect(try isOffered(session([.time(115, .minutes)])))
        #expect(try isOffered(session([.open])))
    }

    @Test("Not offered on another day, for a shake-out, a ride or a run indoors")
    func notOffered() throws {
        let whole = session([.distance(21.1, .kilometers)])
        #expect(try !isOffered(whole, on: dayAfter))
        #expect(try !isOffered(session([.distance(3, .kilometers)])))
        #expect(try !isOffered(session([.distance(18, .kilometers)])))
        #expect(try !isOffered(session([.distance(3, .kilometers), .open])))
        #expect(try !isOffered(session([.time(20, .minutes)])))
        #expect(try !isOffered(session([.distance(21.1, .kilometers)], activity: .cycling)))
        #expect(try !isOffered(session([.distance(21.1, .kilometers)], location: .indoor)))
    }

    @Test("Not offered without a distance or a goal time, or for a time nobody runs")
    func noGoal() throws {
        let whole = session([.distance(21.1, .kilometers)])
        #expect(try !isOffered(whole, for: race(time: nil)))
        #expect(try !isOffered(whole, for: race(distance: nil)))
        #expect(try !isOffered(whole, for: race(time: 115)))
    }

    // MARK: What the watch gets

    @Test("The course's own distance and the goal time, in kilometres or miles, through WorkoutKit and back")
    func workout() throws {
        for (distance, time) in [(21_097.5, 6900.0), (42_195, 12_645), (10_000, 2999)] {
            let pacer = try #require(RacePacer(race(distance: distance, time: time)))
            for units in DisplayUnits.allCases {
                let plan = WorkoutPlan(.pacer(pacer.workout(location: .outdoor, units: units)), id: id)
                let back = try WorkoutPlan(from: plan.dataRepresentation)
                #expect(back.id == id)
                guard case .pacer(let workout) = back.workout else { Issue.record("not a pacer"); return }
                #expect(workout.distance.unit == (units == .imperial ? .miles : .kilometers))
                #expect(abs(workout.distance.converted(to: .meters).value - distance) < 0.01)
                #expect(workout.time.converted(to: .seconds).value == time)
                #expect(!back.workout.isPacedUnlike(plan.workout))
            }
        }
    }

    private func choices(_ body: (UserDefaults, inout RacePacerSessions) throws -> Void) throws {
        let name = "RacePacerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var sessions = RacePacerSessions(defaults: defaults)
        try body(defaults, &sessions)
    }

    @Test("Without the athlete's choice the session stays as planned")
    func off() throws {
        let race = try race()
        try choices { _, sessions in
            let whole = session([.distance(21.1, .kilometers)])
            let plan = sessions.version(of: whole, id: id, on: raceDay, races: [race], units: .metric)
            #expect(plan == WorkoutPlan(.custom(whole), id: id))
            #expect(sessions.choices.isEmpty)
        }
    }

    @Test("Chosen, it is the pacer under the same id, and its name and steps are kept")
    func on() throws {
        let race = try race()
        try choices { defaults, sessions in
            let whole = session([.distance(21.1, .kilometers)], warmup: .time(10, .minutes))
            let isKept = sessions.set(id, race: race, planned: whole)
            #expect(isKept)
            let plan = sessions.version(of: whole, id: id, on: raceDay, races: [race], units: .metric)
            #expect(plan.id == id && plan.workout.isPacer)

            let later = RacePacerSessions(defaults: defaults)
            #expect(later.choices[id]?.session == whole)
            #expect(RacePacerSessions.name(of: id, defaults: defaults) == "Race: Harbour Half")
            sessions.forget(id)
            #expect(RacePacerSessions(defaults: defaults).choices.isEmpty)
        }
    }

    @Test("A changed goal time is followed; before the plans are read the last known one counts")
    func goalChanged() throws {
        let race = try race()
        let faster = try self.race(time: 6600)
        try choices { _, sessions in
            let whole = session([.distance(21.1, .kilometers)])
            let isKept = sessions.set(id, race: race, planned: whole)
            #expect(isKept)
            let before = sessions.version(of: whole, id: id, on: raceDay, races: nil, units: .metric)
            #expect(before.workout.isPacer)
            let after = sessions.version(of: whole, id: id, on: raceDay, races: [faster], units: .metric)
            #expect(before.workout.isPacedUnlike(after.workout))
            let unread = sessions.version(of: whole, id: id, on: raceDay, races: nil, units: .metric)
            #expect(unread == after)
        }
    }

    @Test("Moved off the race's day, or turned into another run, it has its steps again, and is paced once back")
    func movedAndEdited() throws {
        let race = try race()
        let moved = try self.race("2027-02-08")
        try choices { _, sessions in
            let whole = session([.distance(21.1, .kilometers)])
            let isKept = sessions.set(id, race: race, planned: whole)
            #expect(isKept)
            func version(_ session: CustomWorkout, _ day: DateComponents, _ races: [PlanRace]) -> WorkoutPlan.Workout {
                sessions.version(of: session, id: id, on: day, races: races, units: .metric).workout
            }
            #expect(version(whole, dayAfter, [race]) == .custom(whole))
            #expect(version(whole, dayAfter, [moved]).isPacer)
            #expect(version(whole, raceDay, []) == .custom(whole))

            let easy = session([.distance(5, .kilometers)])
            #expect(version(easy, raceDay, [race]) == .custom(easy))
            // The way back is the session as it now is.
            #expect(sessions.choices[id]?.session == easy)
            #expect(version(whole, raceDay, [race]).isPacer)
        }
    }

    @Test("Sessions the phone no longer has are forgotten")
    func kept() throws {
        let race = try race()
        try choices { defaults, sessions in
            let other = UUID()
            let whole = session([.distance(21.1, .kilometers)])
            let isKept = sessions.set(id, race: race, planned: whole) && sessions.set(other, race: race, planned: whole)
            #expect(isKept)
            sessions.keep(only: [id])
            #expect(Set(RacePacerSessions(defaults: defaults).choices.keys) == [id])
        }
    }

    // MARK: Elsewhere in the app

    @Test("The widget and the watch app get its length, and its time and pace in place of steps")
    func snapshot() throws {
        let workout = WorkoutPlan.Workout.pacer(try #require(RacePacer(race())).workout(location: .outdoor, units: .imperial))
        #expect(workout.snapshotSteps(units: .metric) == nil)
        #expect(workout.snapshotPacer(units: .metric) == "1:55:00 · 5:27 /km")
        #expect(workout.snapshotPacer(units: .imperial) == "1:55:00 · 8:46 /mi")
        #expect(abs(try #require(workout.totalDistance) - 21_097.5) < 0.01)
        #expect(WorkoutPlan.Workout.custom(session([.open])).snapshotPacer(units: .metric) == nil)
    }

    // MARK: The finished run

    private func deviation(meters: Double, seconds: Double, steps: [RecordedStep] = []) throws -> PlanDeviation? {
        let pacer = WorkoutPlan.Workout.pacer(try #require(RacePacer(race())).workout(location: .outdoor, units: .metric))
        let run = RecordedRun(
            distance: meters, duration: seconds, steps: steps, tailSeconds: steps.isEmpty ? nil : 0, recordedOnWatch: true
        )
        let sides = try #require(PlanComparison.sides(pacer, run, activity: .running))
        return PlanComparison.compare(plan: sides.plan, run: sides.run)
    }

    @Test("A race that measured long, or missed its time, is no other run than planned")
    func finished() throws {
        #expect(try deviation(meters: 21_420, seconds: 6960) == nil)
        #expect(try deviation(meters: 21_300, seconds: 8400) == nil)
        // Whatever the watch calls the record of a pacer.
        let record = RecordedStep(keyPath: "7", distance: 21_300, duration: 6900)
        #expect(try deviation(meters: 21_300, seconds: 6900, steps: [record]) == nil)
    }

    @Test("A race that was given up is a shorter run")
    func givenUp() throws {
        let short = try #require(try deviation(meters: 12_000, seconds: 4200))
        #expect(short.kind == .shorter && short.measure == .distance)
        #expect(abs(short.planned - 21_097.5) < 0.01)
    }

    @Test("A run is held against the version it was run as, when that is this session's")
    func versionRun() throws {
        let steps = WorkoutPlan(.custom(session([.distance(21.1, .kilometers)])), id: id)
        let pacer = WorkoutPlan(.pacer(try #require(RacePacer(race())).workout(location: .outdoor, units: .metric)), id: id)
        #expect(PlanComparison.planRun(kept: pacer, session: steps, ids: [id]) == pacer)
        #expect(PlanComparison.planRun(kept: steps, session: pacer, ids: [id]) == steps)
        #expect(PlanComparison.planRun(kept: nil, session: pacer, ids: [id]) == pacer)
        let another = WorkoutPlan(pacer.workout, id: UUID())
        #expect(PlanComparison.planRun(kept: another, session: steps, ids: [id]) == steps)
    }
}
