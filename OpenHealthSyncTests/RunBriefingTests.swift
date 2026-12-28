//
//  RunBriefingTests.swift
//  OpenHealthSyncTests
//
//  A run as the text the athlete takes to their assistant when there is no
//  server for the coach to look it up on (WithoutServer/RunBriefing.swift).
//

import Foundation
import Testing
import WorkoutKit
@testable import OpenHealthSync

@Suite("A run in words for the coach")
struct RunBriefingTests {
    /// A phone in Lisbon whose weeks start on Monday.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// A made-up long run on a Sunday morning.
    private static let longRun = RunBriefing(
        started: at(2027, 1, 10, 7, 42),
        duration: 4160,
        distance: 12_100,
        averageHeartRate: 148,
        highestHeartRate: 169,
        climb: 64,
        temperature: 3,
        effort: .rated(6),
        planned: .init(
            title: "Long run 12 km", plan: "Meadow Half Marathon 1:52", day: at(2027, 1, 10),
            note: "Keep it in zone 2.\nNo faster than 5:40."
        ),
        laps: [
            .init(distance: 1000, duration: 352, heartRate: 136.4, up: 4, down: 2),
            .init(distance: 1000, duration: 344, heartRate: 147),
            .init(distance: 100, duration: 34, heartRate: 150),
        ],
        zones: HeartRateZones(lowerBounds: [114, 133, 152, 171], basis: .health),
        timeInZones: [130, 2465, 1201, 364, 0],
        weeksBefore: [21_300, 24_000, 18_200, 26_100],
        longestBefore: 11_000
    )

    private func text(_ run: RunBriefing, miles: Bool = false, language: String? = nil) -> String {
        run.text(miles: miles, calendar: Self.calendar, language: language)
    }

    // MARK: The text

    @Test("the whole text of a run with everything")
    func everything() {
        #expect(text(Self.longRun, language: "Dutch") == """
        Go through this run with me. Answer in Dutch.

        Run on Sun 10 Jan 2027 at 07:42: 12.1 km in 1:09:20, 5:44/km. Heart rate 148 avg, 169 max. 64 m up. 3 °C outside. Effort I gave it: 6 of 10.

        Planned: Long run 12 km, from my plan "Meadow Half Marathon 1:52". Keep it in zone 2. No faster than 5:40.

        Splits per km:
        1: 5:52/km, HR 136, +4 -2 m
        2: 5:44/km, HR 147
        3, 100 m long: 5:40/km, HR 150

        Time in my heart-rate zones, from Apple Health: zone 1 (<114) 2:10, zone 2 (114–132) 41:05, zone 3 (133–151) 20:01, zone 4 (152–170) 6:04, zone 5 (171+) 0:00.

        Running in the 4 weeks before this one, oldest first: 21.3, 24, 18.2, 26.1 km. Longest run in them: 11 km.
        """)
    }

    @Test("a run with nothing but its time says so and asks in English")
    func bare() {
        let run = RunBriefing(started: Self.at(2026, 12, 28, 18, 5), duration: 1800)
        #expect(text(run) == """
        Go through this run with me.

        Run on Mon 28 Dec 2026 at 18:05: 30:00, no distance recorded.

        No splits: the run has no route.
        """)
    }

    @Test("a time is cut off and a pace rounded, as on the run's own page")
    func rounding() {
        let run = RunBriefing(started: Self.at(2026, 12, 28, 6, 40), duration: 1799.6, distance: 5000)
        #expect(text(run).contains("5 km in 29:59, 6:00/km."))
    }

    @Test("in miles, feet and Fahrenheit for an athlete who reads in miles")
    func miles() {
        var run = Self.longRun
        run.laps = [.init(distance: 1609.344, duration: 553, heartRate: 140, up: 12, down: 3)]
        run.steps = [.init(role: .work, goal: .distance(400), distance: 400, duration: 98)]
        let text = text(run, miles: true)
        #expect(text.contains("7.52 mi in 1:09:20, 9:13/mi."))
        #expect(text.contains("210 ft up. 37 °F outside."))
        #expect(text.contains("- Work, 0.25 mi: 0.25 mi in 1:38"))
        #expect(text.contains("Splits per mi:\n1: 9:13/mi, HR 140, +39 -10 ft"))
        #expect(text.contains("oldest first: 13.2, 14.9, 11.3, 16.2 mi. Longest run in them: 6.8 mi."))
    }

    @Test("each step of the session with what it came to")
    func steps() {
        var run = Self.longRun
        run.steps = [
            .init(role: .warmup, goal: .time(600), distance: 1720, duration: 600, heartRate: 131),
            .init(role: .work, number: 1, count: 2, goal: .distance(400), distance: 402, duration: 98, heartRate: 168),
            .init(role: .recovery, number: 1, count: 2, goal: .distance(200), duration: 80, heartRate: 150.4),
            .init(role: .work, number: 2, count: 2, goal: .distance(400), outcome: .cutShort, distance: 310, duration: 76, heartRate: 171),
            .init(role: .recovery, number: 2, count: 2, goal: .distance(200), outcome: .notRun),
            .init(role: .cooldown, goal: .open, outcome: .notRun),
        ]
        #expect(text(run).contains("""
        Steps, planned and run (the length of a short step comes from GPS and is rough):
        - Warm-up, 10:00: 1.72 km in 10:00, HR 131
        - Work 1 of 2, 400 m: 402 m in 1:38, HR 168
        - Recovery 1 of 2, 200 m: 1:20, HR 150
        - Work 2 of 2, 400 m: 310 m in 1:16, HR 171, cut short
        - Recovery 2 of 2, 200 m: not run
        - Cool-down: not run

        Splits per km:
        """))
    }

    @Test("a session planned for another day says which, and a long note is cut")
    func session() {
        var run = Self.longRun
        run.planned = .init(title: "Easy 7.5 km", day: Self.at(2027, 1, 12), note: String(repeating: "easy ", count: 200))
        let text = text(run)
        #expect(text.contains("Planned: Easy 7.5 km, planned for Tue 12 Jan 2027. easy easy"))
        let note = text.split(separator: "\n\n")[2].dropFirst("Planned: Easy 7.5 km, planned for Tue 12 Jan 2027. ".count)
        #expect(note.count <= RunBriefing.longestNote + 1)
        #expect(note.hasSuffix("easy…"))

        run.planned = nil
        #expect(!self.text(run).contains("Planned"))
    }

    @Test("the watch's estimate of the effort is called that, and estimated zones too")
    func estimates() {
        var run = Self.longRun
        run.effort = .estimated(4.5)
        run.zones = .estimated(highestReading: 169)
        let text = text(run)
        #expect(text.contains("Effort the watch estimated: 4.5 of 10."))
        #expect(text.contains("Time in my heart-rate zones, estimated from a highest heart rate of 190 that nobody measured: zone 1 (<114) 2:10"))
    }

    @Test("no line about zones without any time in them, and weeks without runs are said to be")
    func nothingToTell() {
        var run = Self.longRun
        run.timeInZones = []
        run.weeksBefore = [0, 0, 0, 0]
        run.longestBefore = nil
        let text = text(run)
        #expect(!text.contains("zones"))
        #expect(text.hasSuffix("No runs in Apple Health in the 4 weeks before this one."))

        run.weeksBefore = []
        #expect(self.text(run).hasSuffix("3, 100 m long: 5:40/km, HR 150"))
    }

    // MARK: The weeks before

    @Test("the four whole weeks before the run's own, oldest first")
    func weeksBefore() {
        let runs: [(start: Date, meters: Double)] = [
            (Self.at(2026, 12, 6), 30_000),         // the Sunday before the first of the four
            (Self.at(2026, 12, 7, 0, 30), 5_000),
            (Self.at(2026, 12, 12), 8_000),
            (Self.at(2026, 12, 16), 10_000),
            (Self.at(2026, 12, 28), 6_000),
            (Self.at(2027, 1, 3, 23, 30), 14_000),
            (Self.at(2027, 1, 4, 0, 30), 9_000),    // the run's own week
        ]
        let found = RunBriefing.weeks(before: Self.at(2027, 1, 10, 7, 42), among: runs, calendar: Self.calendar)
        #expect(found.totals == [13_000, 10_000, 0, 20_000])
        #expect(found.longest == 14_000)

        let none = RunBriefing.weeks(before: Self.at(2027, 1, 10), among: [], calendar: Self.calendar)
        #expect(none.totals == [0, 0, 0, 0])
        #expect(none.longest == nil)
    }

    @Test("the answer is asked for in the athlete's language, unless that is English",
          arguments: [("nl_NL", "Dutch"), ("pt-PT", "Portuguese"), ("es-ES", "Spanish"), ("de", "German"), ("en_GB", nil), ("en", nil)])
    func language(identifier: String, name: String?) {
        #expect(RunBriefing.language(of: Locale(identifier: identifier)) == name)
    }

    // MARK: From a run's page

    private static func split(_ meters: Double, _ seconds: Double) -> Split {
        Split(index: 0, distance: meters, duration: seconds, pace: seconds / meters * 1000, averageHeartRate: nil,
              averageCadence: nil, averagePower: nil, elevationGain: nil, elevationLoss: nil,
              startDate: at(2027, 1, 10, 7, 42), endDate: at(2027, 1, 10, 7, 48))
    }

    private static func context(activity: String) throws -> WorkoutContext {
        let json = """
        {"workout_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1","plan_workout_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
         "plan_link_manual":false,
         "queue_item":{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","title":"Long run 12 km","description":"Keep it easy.",
                       "activity_type":"\(activity)","status":"completed","scheduled_date":"2027-01-12T07:00:00Z",
                       "plan_id":"cccccccc-cccc-4ccc-8ccc-ccccccccccc1","completed_at":null},
         "plan":{"id":"cccccccc-cccc-4ccc-8ccc-ccccccccccc1","name":"Meadow Half Marathon 1:52","activity_type":"running","status":"active"}}
        """
        return try JSONDecoder().decode(WorkoutContext.self, from: Data(json.utf8))
    }

    @Test("what the run's page has read of a run is what the text is made of")
    func fromThePage() throws {
        let start = Self.at(2027, 1, 10, 7, 42)
        let id = UUID()
        let summary = WorkoutSummary(id: id, activityType: "running", activityName: "Run", startDate: start, duration: 4100, distance: 12_000)
        let detailed = DetailedWorkout(
            id: id, planWorkoutId: nil, activityType: "running", startDate: start, endDate: start.addingTimeInterval(4200),
            duration: 4160, totalDistance: 12_100, totalEnergyBurned: nil, source: "test", sourceName: nil, route: nil,
            heartRate: [
                TimeSeries(timestamp: start, value: 140),
                TimeSeries(timestamp: start.addingTimeInterval(60), value: 0),
                TimeSeries(timestamp: start.addingTimeInterval(120), value: 170),
            ],
            cadence: nil, power: nil, speed: nil, strideLength: nil, verticalOscillation: nil,
            groundContactTime: nil, splits: [Self.split(1000, 352)], activities: nil, events: nil,
            metadata: ["HKElevationAscended": "6400 cm", "HKWeatherTemperature": "37.4 degF"],
            effortScore: nil, estimatedEffortScore: 5, endHeartRate: nil, heartRateAfter1Min: nil,
            heartRateAfter2Min: nil, vo2Max: nil, mileSplits: [Self.split(1609.344, 553)]
        )
        let rep = IntervalResults.Row(
            role: .work, part: 1, number: 2, count: 6, goal: .distance(0.4, .kilometers), target: nil, state: .cutShort,
            result: .init(keyPath: "1.1.0", distance: 310, duration: 76, heartRate: 171)
        )
        let workouts = [
            summary,
            WorkoutSummary(id: UUID(), activityType: "running", activityName: "Run", startDate: Self.at(2027, 1, 3), duration: 4800, distance: 14_000),
            WorkoutSummary(id: UUID(), activityType: "walking", activityName: "Walk", startDate: Self.at(2027, 1, 2), duration: 3600, distance: 5_000),
        ]

        let run = RunBriefing(
            summary: summary, detailed: detailed, heartRate: nil, intervals: nil,
            context: try Self.context(activity: "running"), workouts: workouts, miles: false, calendar: Self.calendar
        )
        #expect(run.started == start)
        #expect(run.duration == 4160)
        #expect(run.distance == 12_100)
        #expect(run.averageHeartRate == 155)
        #expect(run.highestHeartRate == 170)
        #expect(run.climb == 64)
        #expect(abs((run.temperature ?? 0) - 3) < 0.01)
        #expect(run.effort == .estimated(5))
        #expect(run.planned == .init(
            title: "Long run 12 km", plan: "Meadow Half Marathon 1:52",
            day: Date(timeIntervalSince1970: 1_799_737_200), note: "Keep it easy."
        ))
        #expect(run.steps.isEmpty)
        #expect(RunBriefing.Step(rep) == .init(
            role: .work, number: 2, count: 6, goal: .distance(400), outcome: .cutShort, distance: 310, duration: 76, heartRate: 171
        ))
        let cooldown = IntervalResults.Row(
            role: .cooldown, part: 2, number: 1, count: 1, goal: .time(5, .minutes), target: nil, state: .notRun, result: nil
        )
        #expect(RunBriefing.Step(cooldown) == .init(role: .cooldown, goal: .time(300), outcome: .notRun))
        #expect(run.laps == [.init(distance: 1000, duration: 352)])
        #expect(run.zones == nil)
        #expect(run.weeksBefore == [0, 0, 0, 14_000])
        #expect(run.longestBefore == 14_000)

        // In miles the splits are the ones per mile, and a session swapped
        // for another kind of activity doesn't name the run. Without what
        // Health holds of the run, the list's own figures stand.
        let other = RunBriefing(
            summary: summary, detailed: nil, heartRate: nil, intervals: nil,
            context: try Self.context(activity: "cycling"), workouts: [], miles: true, calendar: Self.calendar
        )
        #expect(other.planned == nil)
        #expect(other.duration == 4100)
        #expect(other.distance == 12_000)
        #expect(other.laps.isEmpty)
        let inMiles = RunBriefing(
            summary: summary, detailed: detailed, heartRate: nil, intervals: nil,
            context: nil, workouts: [], miles: true, calendar: Self.calendar
        )
        #expect(inMiles.laps == [.init(distance: 1609.344, duration: 553)])
    }
}
