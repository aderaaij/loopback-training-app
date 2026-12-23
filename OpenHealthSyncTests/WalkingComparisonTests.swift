//
//  WalkingComparisonTests.swift
//  OpenHealthSyncTests
//
//  How the athlete walks during an injury (Models/WalkingComparison.swift):
//  which injury the card is about, which days are compared, and what is left
//  out when there are too few readings. All figures are made up.
//

import Foundation
import HealthKit
import Testing
@testable import OpenHealthSync

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
    return calendar
}()

/// The start of a day in 2027, and the hours into it.
private func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
}

private func days(
    from start: Date, others: [(start: Date, end: Date?)] = [], today: Date
) -> WalkingDays {
    WalkingDays(start: start, others: others, today: today, calendar: calendar)
}

private func values(_ days: [Date], _ value: (Int) -> Double) -> [Date: Double] {
    Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, value($0)) })
}

@Suite("Walking: which days are compared")
struct WalkingDaysTests {
    @Test func theLastWeekTheFirstWeekAndFourWeeksBefore() {
        let days = days(from: day(3, 10), today: day(3, 24, hour: 18))
        #expect(days.recent == (18...24).map { day(3, $0) })
        #expect(days.firstWeek == (10...16).map { day(3, $0) })
        // 3 to 9 March, the week right before, is in neither.
        #expect(days.usual.count == 28)
        #expect(days.usual.first == day(2, 3))
        #expect(days.usual.last == day(3, 2))
        #expect(days.first == day(2, 3))
    }

    @Test func aYoungInjuryHasNoDayFromBeforeItInTheLastWeek() {
        let days = days(from: day(3, 10), today: day(3, 12, hour: 9))
        #expect(days.recent == [day(3, 10), day(3, 11), day(3, 12)])
        #expect(days.firstWeek.isEmpty)
    }

    @Test(arguments: [(16, true), (22, true), (23, false)])
    func theFirstWeekIsShownOnceItIsNoPartOfTheLastOne(today: Int, isEmpty: Bool) {
        #expect(days(from: day(3, 10), today: day(3, today)).firstWeek.isEmpty == isEmpty)
    }

    @Test func daysOfAnotherSetbackAreNobodysUsual() {
        let others: [(start: Date, end: Date?)] = [(day(2, 20), day(2, 28))]
        let usual = days(from: day(3, 10), others: others, today: day(3, 24)).usual
        #expect(usual.count == 28)
        #expect(!usual.contains { (day(2, 20)...day(2, 28)).contains($0) })
        #expect(usual.contains(day(2, 19)))
        #expect(usual.first == day(1, 25))
    }

    @Test func anInjuryThatStartedEarlierAndGoesOnTakesTheDaysSince() {
        let usual = days(from: day(3, 10), others: [(day(2, 1), nil)], today: day(3, 24)).usual
        #expect(usual.last == day(1, 31))
    }

    @Test func thereIsAnEndToLookingBack() {
        let days = days(from: day(6, 10), others: [(day(1, 1), nil)], today: day(6, 24))
        #expect(days.usual.isEmpty)
        #expect(days.first == day(6, 10))
    }

    @Test func everyDayIsTheStartOfOneAcrossAClockChange() {
        // The clocks go forward on 28 March 2027.
        let days = days(from: day(4, 6), today: day(4, 20, hour: 23))
        #expect((days.usual + days.recent + days.firstWeek).allSatisfy { calendar.startOfDay(for: $0) == $0 })
        #expect(Set(days.usual).count == 28)
    }
}

@Suite("Walking: the comparison")
@MainActor
struct WalkingComparisonTests {
    private let period = days(from: day(3, 10), today: day(3, 24))

    @Test func thisWeekNextToTheWeeksBefore() throws {
        var asymmetry = values(period.usual) { 0.01 + Double($0 % 3) * 0.005 }
        asymmetry.merge(values(period.firstWeek) { _ in 0.09 }) { $1 }
        asymmetry.merge(values(period.recent) { _ in 0.04 }) { $1 }
        // The week that is left out doesn't show anywhere.
        asymmetry.merge(values((3...9).map { day(3, $0) }) { _ in 0.5 }) { $1 }
        let found = WalkingComparison(asymmetry: asymmetry, speed: [:], days: period)

        #expect(abs(try #require(found.asymmetry.figures.recent.mean) - 0.04) < 1e-9)
        #expect(abs(try #require(found.asymmetry.firstWeek) - 0.09) < 1e-9)
        #expect(found.asymmetry.figures.recent.readings == 7)
        #expect(found.asymmetry.figures.usual.readings == 28)
        #expect(abs(try #require(found.asymmetry.figures.usual.low) - 0.01) < 1e-9)
        #expect(abs(try #require(found.asymmetry.figures.usual.high) - 0.02) < 1e-9)
        #expect(!found.speed.hasRecent)
        #expect(!found.hasNoFigures)
        #expect(!found.isEmpty)
    }

    @Test(arguments: [(2, false), (3, true)])
    func aFigureOfTheWeekTakesThreeDays(readings: Int, isShown: Bool) {
        let speed = values(Array(period.recent.suffix(readings))) { _ in 1.3 }
        let found = WalkingComparison(asymmetry: [:], speed: speed, days: period)
        #expect(found.speed.hasRecent == isShown)
        #expect(found.hasNoFigures == !isShown)
        #expect(found.recentReadings == readings)
    }

    @Test(arguments: [(6, false), (7, true)])
    func aUsualTakesSevenDays(readings: Int, isShown: Bool) {
        let speed = values(Array(period.usual.prefix(readings))) { _ in 1.3 }
        let found = WalkingComparison(asymmetry: [:], speed: speed, days: period)
        #expect(found.speed.hasUsual == isShown)
        #expect(!found.isEmpty)
    }

    @Test func nothingReadAtAll() {
        let found = WalkingComparison(asymmetry: [:], speed: [:], days: period)
        #expect(found.isEmpty)
        #expect(found.hasNoFigures)
    }

    @Test func aDayFarOffDoesNotStretchTheUsualRange() {
        let range = WalkingComparison.middle(of: [0, 0, 0, 0.01, 0.01, 0.01, 0.02, 0.02, 0.02, 0.6])
        #expect(range.low >= 0)
        #expect(range.high <= 0.02 + 1e-9)
    }

    @Test func figuresAreWrittenInTheAthletesUnits() {
        let english = Locale(identifier: "en_US")
        let dutch = Locale(identifier: "nl_NL")
        #expect(WalkingMeasure.asymmetry.number(0.034, units: .metric, locale: english) == "3.4%")
        #expect(WalkingMeasure.asymmetry.unit(.imperial) == nil)
        #expect(WalkingMeasure.speed.number(1.25, units: .metric, locale: dutch) == "4,5")
        #expect(WalkingMeasure.speed.number(1.25, units: .imperial, locale: english) == "2.8")
        #expect(WalkingMeasure.speed.range(1.25, 1.5, units: .metric, locale: english) == "4.5 – 5.4 \(DisplayUnits.metric.speedUnit)")
    }
}

@Suite("Walking: which injury the card is about")
struct WalkingCardRuleTests {
    private static let calf = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")!
    private static let shoulder = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2")!

    private func setback(_ id: UUID, kind: String = "injury", start: String, end: String? = nil) throws -> Setback {
        let end = end.map { #""\#($0)""# } ?? "null"
        let json = #"{"id":"\#(id)","kind":"\#(kind)","severity":"moderate","startDate":"\#(start)","endDate":\#(end),"bodyPart":"Calf","note":null,"checkins":[]}"#
        return try WorkoutAPIClient.decoder.decode(Setback.self, from: Data(json.utf8))
    }

    /// The setbacks' days are read in the phone's own calendar.
    private func injury(_ setbacks: [Setback], _ choices: [UUID: WalkingChoice] = [:], today: String) -> UUID? {
        WalkingCardRule.injury(in: setbacks, choices: choices, today: SetbackDay(text: today).date, calendar: .current)?.id
    }

    @Test func anInjuryThatGoesOnAndNotAnIllness() throws {
        #expect(injury([try setback(Self.calf, start: "2027-03-10")], today: "2027-03-12") == Self.calf)
        #expect(injury([try setback(Self.calf, kind: "illness", start: "2027-03-10")], today: "2027-03-12") == nil)
        // A kind only a newer server knows.
        #expect(injury([try setback(Self.calf, kind: "surgery", start: "2027-03-10")], today: "2027-03-12") == nil)
    }

    @Test func itStaysTwoWeeksAfterOnlyWhenItWasChosen() throws {
        let over = try setback(Self.calf, start: "2027-03-10", end: "2027-03-20")
        #expect(injury([over], [Self.calf: .shown], today: "2027-04-03") == Self.calf)
        #expect(injury([over], [Self.calf: .shown], today: "2027-04-04") == nil)
        #expect(injury([over], today: "2027-03-21") == nil)
    }

    @Test func aNoCountsForThatInjuryOnly() throws {
        let both = [try setback(Self.calf, start: "2027-03-01"), try setback(Self.shoulder, start: "2027-03-10")]
        #expect(injury(both, today: "2027-03-12") == Self.shoulder)
        #expect(injury(both, [Self.shoulder: .hidden], today: "2027-03-12") == Self.calf)
        #expect(injury(both, [Self.calf: .shown], today: "2027-03-12") == Self.calf)
        #expect(injury(both, [Self.calf: .hidden, Self.shoulder: .hidden], today: "2027-03-12") == nil)
    }

    @Test func oneThatGoesOnComesBeforeOneThatIsOver() throws {
        let both = [
            try setback(Self.calf, start: "2027-03-01", end: "2027-03-08"),
            try setback(Self.shoulder, start: "2027-03-10"),
        ]
        #expect(injury(both, [Self.calf: .shown], today: "2027-03-12") == Self.shoulder)
        #expect(injury(both, [Self.calf: .shown, Self.shoulder: .hidden], today: "2027-03-12") == Self.calf)
    }

    /// What is in the domains' own read types is asked of every athlete at
    /// launch, and what is synced goes by them.
    @Test func theReadingsStayOutOfWhatIsAskedAtLaunchAndSynced() {
        let walking = Set(DataDomains.walkingReadTypes.map(\.identifier))
        #expect(walking.count == 2)
        #expect(walking.isDisjoint(with: DataDomains.all.healthKitReadTypes.map(\.identifier)))
        #expect(walking.isDisjoint(with: DataDomains.ordered.flatMap(\.observedTypes).map(\.type.identifier)))
    }
}

@Suite("Walking: the athlete's choice is kept")
@MainActor
struct WalkingStoreTests {
    @Test func keptBetweenLaunchesAndGoneWithTheAccount() throws {
        let name = "walking-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let json = #"{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","kind":"injury","severity":"mild","startDate":"2027-03-10"}"#
        let injury = try WorkoutAPIClient.decoder.decode(Setback.self, from: Data(json.utf8))

        let store = WalkingStore(defaults: defaults)
        #expect(store.phase(for: injury) == .offer)
        store.hide(for: injury)
        #expect(WalkingStore(defaults: defaults).choices == [injury.id: .hidden])
        store.reset()
        #expect(WalkingStore(defaults: defaults).choices.isEmpty)
    }
}
