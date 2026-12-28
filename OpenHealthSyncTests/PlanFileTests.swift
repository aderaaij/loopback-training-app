//
//  PlanFileTests.swift
//  OpenHealthSyncTests
//
//  Which plans the app takes from an assistant, and what it says about one
//  it doesn't (WithoutServer/PlanFile.swift).
//

import Foundation
import Testing
@testable import OpenHealthSync

@Suite("A plan an assistant wrote")
struct PlanFileTests {
    /// A phone in Lisbon, on the Sunday before the plans here start.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }()

    private static func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func read(
        _ text: String, today: Date = PlanFileTests.noon(2026, 12, 27), calendar: Calendar = PlanFileTests.calendar
    ) -> PlanFile.Reading {
        PlanFile.read(text, today: today, calendar: calendar)
    }

    private func taken(_ reading: PlanFile.Reading, sourceLocation: SourceLocation = #_sourceLocation) throws -> PlanFile {
        switch reading {
        case .plan(let file):
            return file
        case .refused(let problems):
            Issue.record("Refused: \(problems.map(\.text))", sourceLocation: sourceLocation)
            throw CancellationError()
        }
    }

    private func problems(_ text: String) -> [PlanFile.Problem] {
        if case .refused(let problems) = read(text) { return problems }
        return []
    }

    // MARK: - Taken

    @Test("The plan Claude wrote on a phone is taken whole")
    func fromAPhone() throws {
        let file = try taken(read(PlanFileFixtures.fromAPhone))
        #expect(file.plan.name == "Meadow Half Marathon 1:52")
        #expect(file.plan.start == "2026-12-28")
        #expect(file.plan.end == "2027-03-21")
        #expect(file.sessions.count == 16)
        #expect(file.sessions.map(\.date) == file.sessions.map(\.date).sorted())

        // A day alone is that day at seven, by the phone's clock.
        let first = Self.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: file.sessions[0].date)
        #expect([first.year, first.month, first.day, first.hour, first.minute] == [2026, 12, 29, 7, 0])

        // The field the format doesn't have is left out, and said so.
        #expect(file.remarks.count == 1)
        #expect(file.remarks.first?.contains("metadata_note") == true)
        guard case .object(let metadata)? = file.plan.metadata else {
            Issue.record("The plan lost its metadata")
            return
        }
        #expect(metadata["metadata_note"] == nil)
        #expect(Set(metadata.keys) == ["goals", "guardrails", "phases", "weeks"])

        let repeats = try #require(file.sessions.first { $0.composition.displayName == "6 x 400 m" })
        #expect(repeats.composition.id == repeats.id)
        #expect(repeats.composition.warmup?.goal.value == 2)
        #expect(repeats.composition.warmup?.goal.unit == "kilometers")
        #expect(repeats.composition.blocks.map(\.iterations) == [6])
        #expect(repeats.composition.blocks[0].steps.map(\.purpose) == ["work", "recovery"])
        #expect(repeats.composition.blocks[0].steps[0].goal.unit == "meters")
        #expect(repeats.composition.blocks[0].steps[0].alert?.min == 3.36)
        #expect(repeats.composition.blocks[0].steps[0].alert?.unit == "metersPerSecond")
        #expect(repeats.note?.hasPrefix("Short repeats") == true)
    }

    @Test("A code fence and words around the plan are left out")
    func wordsAround() throws {
        let fence = String(repeating: "`", count: 3)
        let text = "Here is your plan:\n\n\(fence)json\n\(PlanFileFixtures.plan())\n\(fence)\n\nGood luck {really}!"
        #expect(try taken(read(text)).sessions.count == 1)
    }

    @Test("A time beside the day is the phone's own, and one with an offset is that moment")
    func times() throws {
        let evening = try taken(read(PlanFileFixtures.plan(days: ["2027-01-05T18:30"])))
        let parts = Self.calendar.dateComponents([.day, .hour, .minute], from: evening.sessions[0].date)
        #expect([parts.day, parts.hour, parts.minute] == [5, 18, 30])

        // Lisbon is an hour behind the offset in January.
        let offset = try taken(read(PlanFileFixtures.plan(days: ["2027-01-05T07:00:00+01:00"])))
        let moment = Self.calendar.dateComponents([.day, .hour], from: offset.sessions[0].date)
        #expect([moment.day, moment.hour] == [5, 6])
    }

    @Test("The days are the Gregorian calendar's on a phone that counts the years otherwise")
    func otherCalendar() throws {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = Self.calendar.timeZone
        let file = try taken(read(PlanFileFixtures.plan(), calendar: buddhist))
        #expect(Self.calendar.component(.year, from: file.sessions[0].date) == 2027)
    }

    @Test("Worth a look, and taken all the same")
    func remarks() throws {
        let text = PlanFileFixtures.plan(days: ["2027-01-05", "2027-01-05"], beside: #","surface":"trail""#)
        let file = try taken(read(text, today: Self.noon(2027, 1, 6)))
        #expect(file.sessions.count == 2)
        #expect(file.remarks.contains { $0.contains("\"surface\" is not in the format") })
        #expect(file.remarks.contains { $0.contains("a second session on 2027-01-05") })
        #expect(file.remarks.contains { $0.contains("2027-01-05 is before today") })
        // The same, for the athlete's screen to word in their language.
        #expect(file.notices == [
            .leftOut(field: "surface"), .leftOut(field: "surface"),
            .beforeToday(session: "Easy 1", day: "2027-01-05"),
            .beforeToday(session: "Easy 2", day: "2027-01-05"),
            .secondSession(session: "Easy 2", day: "2027-01-05"),
        ])
    }

    @Test("A name longer than the watch shows is worth a look")
    func longName() throws {
        let text = PlanFileFixtures.plan().replacingOccurrences(of: "Easy 1", with: "Long run with a fast finish")
        let file = try taken(read(text))
        #expect(file.notices == [.longName(session: "Long run with a fast finish", characters: 27)])
    }

    // MARK: - Refused

    @Test("Copied while the assistant was still writing: it says so, and that is not the assistant's to put right")
    func cutOff() {
        let found = problems(String(PlanFileFixtures.fromAPhone.prefix(7205)))
        #expect(found.map(\.kind) == [.cutOff])
        #expect(found.allSatisfy { !$0.isForCoach })
    }

    @Test("Text without a plan in it")
    func noPlan() {
        #expect(problems("Sure! Which race are you training for?").map(\.kind) == [.notAPlan])
    }

    @Test("JSON that doesn't read")
    func broken() {
        let text = PlanFileFixtures.plan().replacingOccurrences(of: "\"workout_count\":1}", with: "\"workout_count\" 1}")
        #expect(text != PlanFileFixtures.plan())
        #expect(problems(text).map(\.kind) == [.unreadable])
    }

    @Test("Another kind of file, and a format from a later version")
    func header() {
        #expect(problems(#"{"format":"training-plan","plan":{}}"#).map(\.kind) == [.header])
        let later = problems(PlanFileFixtures.plan(version: 2))
        #expect(later.map(\.kind) == [.header])
        #expect(later.first?.text.contains("version 2") == true)
    }

    @Test("A count that doesn't match the sessions: one may have been lost")
    func count() {
        #expect(problems(PlanFileFixtures.plan(days: ["2027-01-05", "2027-01-07"], count: 3)).map(\.kind) == [.count])
    }

    @Test("Another activity than running")
    func activity() {
        #expect(problems(PlanFileFixtures.plan(activity: "cycling")).map(\.kind) == [.value])
    }

    @Test("A day that doesn't exist, one that isn't a day, and one outside the plan")
    func days() {
        #expect(problems(PlanFileFixtures.plan(days: ["2027-02-30"])).map(\.kind) == [.date])
        #expect(problems(PlanFileFixtures.plan(days: ["5 January"])).map(\.kind) == [.date])
        #expect(problems(PlanFileFixtures.plan(days: ["2027-02-01"])).map(\.kind) == [.date])
    }

    @Test("What the watch would run wrong is refused, by the session's name", arguments: [
        // The watch would run "5 km" as 5 metres.
        (#"{"purpose":"work","goal":{"type":"distance","value":5,"unit":"km"}}"#, #"not "km""#),
        (#"{"purpose":"work","goal":{"type":"distance","value":5}}"#, #""unit" has to be"#),
        (#"{"purpose":"work","goal":{"type":"pace","value":5,"unit":"kilometers"}}"#, #"not "pace""#),
        (#"{"purpose":"work","goal":{"type":"energy","value":300,"unit":"kilocalories"}}"#, #"not "energy""#),
        (#"{"purpose":"work","goal":{"type":"distance","value":"5","unit":"kilometers"}}"#, "has to be a number"),
        (#"{"purpose":"work","goal":{"type":"distance","value":600,"unit":"kilometers"}}"#, "600 kilometers"),
        (#"{"purpose":"work","goal":{"type":"time","value":5,"unit":"seconds"}}"#, "5 seconds"),
        (#"{"purpose":"rest","goal":{"type":"open"}}"#, #"not "rest""#),
        (#"{"goal":{"type":"open"}}"#, #""purpose" has to be"#),
        (#"{"purpose":"work","goal":{"type":"open"},"alert":{"type":"heartRateZone","zone":6}}"#, "from 1 to 5, not 6"),
        (#"{"purpose":"work","goal":{"type":"open"},"alert":{"type":"speed","min":3.4,"max":3.2,"unit":"metersPerSecond"}}"#, "min not above max"),
        (#"{"purpose":"work","goal":{"type":"open"},"alert":{"type":"speed","min":10,"max":12,"unit":"metersPerSecond"}}"#, "10-12 metersPerSecond"),
        (#"{"purpose":"work","goal":{"type":"open"},"alert":{"type":"speed","min":3.2,"max":3.4,"unit":"m/s"}}"#, #"not "m/s""#),
        (#"{"purpose":"work","goal":{"type":"open"},"alert":{"type":"heartRate","min":30,"max":60}}"#, "30-60"),
        (#"{"purpose":"work","goal":{"type":"open"},"alert":{"type":"pace","min":"5:00","max":"5:20"}}"#, #"not "pace""#),
    ])
    func refused(step: String, says: String) {
        let found = problems(PlanFileFixtures.plan(step: step))
        #expect(found.count == 1)
        #expect(found.first?.kind == .value)
        #expect(found.first?.text.hasPrefix(#"workouts[0] "Easy 1" blocks[0].steps[0]: "#) == true)
        #expect(found.first?.text.contains(says) == true, "\(found.first?.text ?? "")")
    }

    @Test("Every fault is named at once, and the list is what goes back to the assistant")
    func allAtOnce() {
        let step = #"{"purpose":"work","goal":{"type":"distance","value":5,"unit":"km"}}"#
        let found = problems(PlanFileFixtures.plan(days: ["2027-01-05", "2027-03-01"], step: step, count: 5))
        // The count, the unit twice, and the second session's day.
        #expect(found.map(\.kind).sorted { "\($0)" < "\($1)" } == [.count, .date, .value, .value])

        let reply = PlanFile.reply(to: found)
        #expect(reply.hasPrefix("Loopback couldn't read this plan. Please fix these and send the whole file again.\n- "))
        #expect(reply.components(separatedBy: "\n- ").count == 5)
    }
}
