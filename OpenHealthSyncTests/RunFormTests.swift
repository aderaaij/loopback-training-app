//
//  RunFormTests.swift
//  OpenHealthSyncTests
//
//  Which earlier runs a run's form is held against, where the usual lies,
//  and what is read to find out. Every run is made up.
//

import Foundation
import HealthKit
import Synchronization
import Testing
@testable import OpenHealthSync

private nonisolated let day: TimeInterval = 86_400
private nonisolated let now = Date(timeIntervalSince1970: 1_780_000_000)

private nonisolated func run(
    daysAgo: Double = 0, pace: Double = 330, distance: Double = 8000, isIndoor: Bool = false,
    recorder: String = "com.apple.health", steps: [RunForm.Run.Step] = []
) -> RunForm.Run {
    let start = now.addingTimeInterval(-daysAgo * day - 6 * 3600)
    let duration = pace * distance / 1000
    return RunForm.Run(
        id: UUID(), start: start, end: start.addingTimeInterval(duration), duration: duration, distance: distance,
        isIndoor: isIndoor, recorder: recorder, steps: steps
    )
}

private nonisolated func step(_ seconds: Double, pace: Double) -> RunForm.Run.Step {
    RunForm.Run.Step(duration: seconds, distance: seconds / pace * 1000)
}

@Suite struct RunFormTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func form(_ value: Double, earlier: [Double], of this: RunForm.Run = run()) throws -> RunForm {
        try #require(RunForm(
            of: this, figures: .init([.cadence: value]), earlier: earlier.map { .init([.cadence: $0]) }, since: now
        ))
    }

    // MARK: Which runs count

    @Test func onlyRunsAtAboutTheSamePaceCount() {
        let this = run()
        let near = [run(daysAgo: 3, pace: 314), run(daysAgo: 4, pace: 346)]
        let far = [run(daysAgo: 5, pace: 312), run(daysAgo: 6, pace: 348), run(daysAgo: 7, distance: 0)]
        #expect(RunForm.similar(to: this, among: near + far) == near)
    }

    @Test func treadmillOtherAppsShortOnesAndLaterRunsAreLeftOut() {
        let this = run(daysAgo: 10)
        let others = [
            run(daysAgo: 12, isIndoor: true), run(daysAgo: 13, recorder: "com.example.run"),
            run(daysAgo: 14, distance: 900), run(daysAgo: 3), this,
        ]
        #expect(RunForm.similar(to: this, among: others).isEmpty)

        let indoors = run(isIndoor: true)
        #expect(RunForm.similar(to: indoors, among: others).map(\.isIndoor) == [true])
    }

    @Test func aNewWatchIsTheSameRecorder() {
        let first = RunForm.Run.recorder(ofApp: "com.apple.health.11111111-1111-1111-1111-111111111111")
        #expect(first == RunForm.Run.recorder(ofApp: "com.apple.health.22222222-2222-2222-2222-222222222222"))
        #expect(first != RunForm.Run.recorder(ofApp: "com.example.run"))
    }

    @Test func theAverageOfAnIntervalSessionDoesNotStandForIt() {
        let reps = [step(600, pace: 380)] + (0..<6).flatMap { _ in [step(180, pace: 260), step(90, pace: 480)] }
        let seconds = reps.reduce(0) { $0 + $1.duration }
        let meters = reps.reduce(0) { $0 + ($1.distance ?? 0) }
        let intervals = run(daysAgo: 2, pace: seconds / meters * 1000, distance: meters, steps: reps)
        #expect(!intervals.keepsOnePace)

        let even = run(pace: intervals.pace ?? 0)
        #expect(RunForm.similar(to: even, among: [intervals]).isEmpty)
        #expect(RunForm.similar(to: intervals, among: [run(daysAgo: 4, pace: intervals.pace ?? 0)]).isEmpty)
    }

    @Test func anEasyRunCutIntoKilometersKeepsOnePace() {
        #expect(run(steps: (0..<8).map { step(330 + Double($0 % 3) * 8, pace: 330 + Double($0 % 3) * 8) }).keepsOnePace)
        // A slow warmup and cooldown around the run itself.
        #expect(run(steps: [step(300, pace: 390), step(2040, pace: 322), step(300, pace: 390)]).keepsOnePace)
        // Steps Health has no distance for say nothing.
        #expect(run(steps: [.init(duration: 600, distance: nil), .init(duration: 900, distance: nil)]).keepsOnePace)
    }

    @Test func aUsualGoesBackThreeMonths() throws {
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 31, hour: 7)))
        let this = RunForm.Run(id: UUID(), start: start, end: start, duration: 1, distance: 1, isIndoor: false, recorder: "")
        #expect(RunForm.start(for: this, calendar: calendar)
            == calendar.date(from: DateComponents(year: 2026, month: 2, day: 28, hour: 7)))
    }

    // MARK: The usual

    @Test func theUsualIsTheMedianAndTheSpreadAroundIt() throws {
        let usual = try #require(RunForm.Usual([160, 170, 164, 166, 165]))
        #expect(abs(usual.low - (165 - 3.2249)) < 0.001)
        #expect(abs(usual.high - (165 + 3.2249)) < 0.001)
        #expect(RunForm.Usual([160, 170, 164, 166]) == nil)
        let even = try #require(RunForm.Usual([160, 162, 164, 166, 168, 170]))
        #expect(abs((even.low + even.high) / 2 - 165) < 0.001)
    }

    @Test func withTooFewRunsTheValuesStandAlone() throws {
        let form = try form(166, earlier: [164, 165, 166])
        #expect(form.basis == .tooFew(3))
        #expect(form.rows.map(\.value) == [166])
        #expect(form.rows.first?.usual == nil)
        #expect(try self.form(166, earlier: [164, 165, 166, 167, 165]).basis == .runs(5))
    }

    @Test func aFigureThatFewRunsHaveGetsNoUsual() throws {
        let earlier = (0..<6).map { index in
            RunForm.Figures(index < 2 ? [.cadence: 165, .power: 230] : [.cadence: 165 + Double(index)])
        }
        let form = try #require(RunForm(of: run(), figures: .init([.power: 235, .cadence: 166]), earlier: earlier, since: now))
        #expect(form.basis == .runs(6))
        #expect(form.rows.map(\.metric) == [.cadence, .power])
        #expect(form.rows.map { $0.usual != nil } == [true, false])
    }

    @Test func aRunWithoutFiguresHasNoForm() {
        #expect(RunForm(of: run(), figures: .init(), earlier: [], since: now) == nil)
        // Steps for a part of the run only, and nonsense.
        #expect(RunForm.Figures([.cadence: 31, .groundContact: 0, .power: .nan]).isEmpty)
    }

    @Test func aRunWithoutADistanceSaysSo() throws {
        #expect(try form(166, earlier: [], of: run(distance: 0)).basis == .noPace)
    }

    // MARK: As written

    @MainActor
    @Test func theWordGoesByTheFiguresAsWritten() throws {
        func standing(_ value: Double, _ metric: RunForm.Metric, _ earlier: [Double], _ units: DisplayUnits) throws -> UsualStanding? {
            let form = try #require(RunForm(
                of: run(), figures: .init([metric: value]), earlier: earlier.map { .init([metric: $0]) }, since: now
            ))
            return form.rows[0].standing(units: units)
        }
        let same = Array(repeating: 167.9, count: 5)
        #expect(try standing(168.4, .cadence, same, .metric) == .within)
        #expect(try standing(168.6, .cadence, same, .metric) == .above)
        #expect(try standing(167.4, .cadence, same, .metric) == .below)
        #expect(try standing(168.4, .cadence, [168, 169], .metric) == nil)
        // 8.61 and 8.64 cm are 8.6 both, and 3.39 and 3.40 inches.
        #expect(try standing(8.64, .verticalOscillation, Array(repeating: 8.61, count: 5), .metric) == .within)
        #expect(try standing(8.64, .verticalOscillation, Array(repeating: 8.61, count: 5), .imperial) == .above)
    }

    @MainActor
    @Test func lengthsFollowTheUnits() {
        #expect(RunForm.Metric.verticalOscillation.shown(8.64, units: .metric) == 8.6)
        #expect(RunForm.Metric.verticalOscillation.shown(8.64, units: .imperial) == 3.4)
        #expect(RunForm.Metric.strideLength.shown(1.086, units: .metric) == 1.09)
        #expect(RunForm.Metric.strideLength.shown(1.086, units: .imperial) == 3.56)
        #expect(RunForm.Metric.groundContact.shown(251.6, units: .imperial) == 252)
        #expect(RunForm.Metric.power.unit(.imperial) == RunForm.Metric.power.unit(.metric))
    }

    @MainActor
    @Test func theMarkerIsInTheBandWhenTheWordSaysSo() throws {
        let row = try form(168.4, earlier: Array(repeating: 167.9, count: 5)).rows[0]
        let track = try #require(row.track(units: .metric))
        let recent = try #require(track.recent)
        #expect(track.low <= recent && recent <= track.high)
    }
}

/// Runs in a made-up Health, which notes what it was asked for.
private nonisolated final class FormHealth: Sendable {
    struct State {
        var recorded: [RunFormReader.Recorded] = []
        var samples: [UUID: RunForm.Figures] = [:]
        var asked: [UUID] = []
        var limit: Date?
        var isClosed = false
    }

    let state = Mutex(State())

    /// `carried` comes with the workout, `samples` has to be asked for.
    func add(_ run: RunForm.Run, carried: RunForm.Figures = .init(), samples: RunForm.Figures = .init()) {
        state.withLock {
            $0.recorded.append(.init(run: run, figures: carried))
            $0.samples[run.id] = samples
        }
    }

    func takeAsked() -> Set<UUID> {
        state.withLock {
            defer { $0.asked = [] }
            return Set($0.asked)
        }
    }

    var source: RunFormReader.Source {
        .init(
            run: { id in self.state.withLock { $0.recorded.first { $0.run.id == id } } },
            runs: { during in self.state.withLock { $0.recorded.filter { during.contains($0.run.start) } } },
            averages: { id, metrics in
                try self.state.withLock {
                    if $0.isClosed { throw HKError(.errorDatabaseInaccessible) }
                    $0.asked.append(id)
                    return ($0.samples[id] ?? .init()).only(metrics)
                }
            },
            sharedFrom: { self.state.withLock { $0.limit } }
        )
    }
}

@Suite struct RunFormReaderTests {
    private let health = FormHealth()
    private let all = Set(RunForm.Metric.allCases)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func full(_ cadence: Double) -> RunForm.Figures {
        .init([.cadence: cadence, .groundContact: 250, .verticalOscillation: 8.6, .strideLength: 1.1, .power: 230])
    }

    private func form(_ reader: RunFormReader, _ id: UUID, _ metrics: Set<RunForm.Metric>? = nil, reach: Date? = nil) async throws -> RunForm? {
        try await reader.form(of: id, metrics: metrics ?? all, reach: reach, calendar: calendar, now: now)
    }

    @Test func whatAWorkoutCarriesIsNotAskedFor() async throws {
        let this = run()
        health.add(this, carried: full(166))
        for ago in 2...7 { health.add(run(daysAgo: Double(ago)), carried: full(160 + Double(ago))) }
        let found = try #require(try await form(RunFormReader(source: health.source), this.id))
        #expect(found.basis == .runs(6))
        #expect(found.rows.map(\.metric) == RunForm.Metric.allCases)
        #expect(health.takeAsked().isEmpty)
    }

    @Test func missingFiguresAreReadOnceAndOnlyForSimilarRuns() async throws {
        let this = run(), other = run(daysAgo: 8, pace: 400)
        let similar = (2...6).map { run(daysAgo: Double($0)) }
        health.add(this, samples: full(166))
        health.add(other, samples: full(150))
        // Too long ago.
        health.add(run(daysAgo: 120), samples: full(150))
        for run in similar { health.add(run, carried: .init([.cadence: 165]), samples: full(100)) }

        let reader = RunFormReader(source: health.source)
        let found = try #require(try await form(reader, this.id))
        #expect(health.takeAsked() == Set(similar.map(\.id) + [this.id]))
        #expect(found.basis == .runs(5))
        // What the workout carries goes before its samples.
        #expect(found.rows.first?.usual?.low == 165)

        // Only the run of today, whose samples may still be coming in.
        #expect(try await form(reader, this.id) == found)
        #expect(health.takeAsked() == [this.id])
    }

    @Test func aFigureSharedLaterIsReadThen() async throws {
        let this = run()
        health.add(this, carried: full(166))
        for ago in 2...6 { health.add(run(daysAgo: Double(ago)), samples: full(165)) }
        let reader = RunFormReader(source: health.source)
        #expect(try await form(reader, this.id, [.power])?.basis == .runs(5))
        #expect(try await form(reader, this.id, [.power, .cadence])?.rows.first?.usual?.low == 165)
    }

    @Test func aFigureThatIsNotSharedIsNotShown() async throws {
        #expect(RunFormReader.metrics(sharing: [.training]) == all.subtracting([.cadence]))
        #expect(RunFormReader.metrics(sharing: [.training, .activity]) == all)
        let this = run()
        health.add(this, carried: .init([.cadence: 166]))
        #expect(try await form(RunFormReader(source: health.source), this.id, RunFormReader.metrics(sharing: [.training])) == nil)
    }

    @Test func aLimitInHealthIsNamed() async throws {
        let this = run()
        health.add(this, carried: full(166))
        for ago in [2.0, 5, 8, 20, 25, 30] { health.add(run(daysAgo: ago), carried: full(165)) }
        let limit = now.addingTimeInterval(-10 * day)
        health.state.withLock { $0.limit = limit }
        let found = try #require(try await form(RunFormReader(source: health.source), this.id))
        #expect(found.isLimited && found.since == limit)
        #expect(found.basis == .tooFew(3))

        // One from before the usual begins changes nothing.
        health.state.withLock { $0.limit = now.addingTimeInterval(-300 * day) }
        #expect(try await form(RunFormReader(source: health.source), this.id)?.isLimited == false)
    }

    @Test func itReachesNoFurtherThanTheAppReadsWorkouts() async throws {
        let this = run()
        health.add(this, carried: full(166))
        for ago in 1...8 { health.add(run(daysAgo: Double(ago) * 5), carried: full(165)) }
        let found = try await form(RunFormReader(source: health.source), this.id, reach: now.addingTimeInterval(-18 * day))
        #expect(found?.basis == .tooFew(3))
    }

    @Test func aLockedPhoneIsNotARunWithoutForm() async throws {
        let this = run()
        health.add(this, samples: full(166))
        health.state.withLock { $0.isClosed = true }
        let reader = RunFormReader(source: health.source)
        await #expect(throws: (any Error).self) { try await form(reader, this.id) }
        health.state.withLock { $0.isClosed = false }
        #expect(try await form(reader, this.id) != nil)
    }
}
