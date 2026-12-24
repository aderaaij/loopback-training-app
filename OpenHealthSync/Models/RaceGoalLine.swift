//
//  RaceGoalLine.swift
//  OpenHealthSync
//
//  The line under a race among a plan's goals: the day of the race and the
//  time it aims for. Both come from the races the server lists with the plan
//  (`TrainingPlan.races`), not from the goal as the coach wrote it.
//

import Foundation

nonisolated extension TrainingPlan {
    /// The race a goal of this plan stands for. The server doesn't say which
    /// goal a race came from, but it takes the race's name from the goal, so
    /// the name ties the two. Nil when that leaves a doubt: a goal the server
    /// has no race for (it names no day), or a name that is there twice.
    /// Without a name, only the plan's one race and one race goal go together.
    func race(for goal: PlanGoal) -> PlanRace? {
        guard goal.isRace else { return nil }
        let raceGoals = (metadata?.goals ?? []).filter(\.isRace)
        if goal.raceName == nil, raceGoals.count != 1 || races.count != 1 { return nil }

        let named = races.filter { $0.name == goal.raceName }
        guard named.count == 1, raceGoals.filter({ $0.raceName == goal.raceName }).count == 1 else { return nil }
        return named.first
    }
}

nonisolated struct RaceGoalLine: Equatable {
    /// "7 Feb 2027 · Goal time: 1:55:00". Nil when there is nothing to
    /// add to the goal's own words.
    let text: String?
    /// The same for VoiceOver, with the goal's words first: "Harbour Half,
    /// 7 February 2027, Goal time: 1 hour, 55 minutes".
    let spoken: String

    /// `title` is the goal as the row words it. A day or a time the coach
    /// wrote in it already isn't said again.
    init(_ race: PlanRace, title: String, calendar: Calendar, locale: Locale) {
        var shown: [String] = []
        var spoken = [title]

        let day = DateComponents(year: race.year, month: race.month, day: race.day)
        if let date = calendar.gregorian.date(from: day), !Self.names(title, date, race, calendar, locale) {
            func written(_ style: Date.FormatStyle.DateStyle) -> String {
                date.formatted(Date.FormatStyle(
                    date: style, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone
                ))
            }
            shown.append(written(.abbreviated))
            spoken.append(written(.long))
        }
        if let time = race.targetTime, !Self.names(title, time) {
            shown.append(Self.goalTime(DurationText.stopwatch(time)))
            spoken.append(Self.goalTime(
                Duration.seconds(time.rounded(.down))
                    .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
            ))
        }
        text = shown.isEmpty ? nil : shown.joined(separator: " · ")
        self.spoken = spoken.joined(separator: ", ")
    }

    private static func goalTime(_ time: String) -> String {
        String(
            localized: "Goal time: \(time)",
            comment: "Under a race among a plan's goals, after its date: the finish time to aim for, as in 1:55:00. Read aloud the time is in words, as in 1 hour, 55 minutes."
        )
    }

    /// Whether the day is in the title, as the reader's language writes it
    /// or as `2027-02-07`. Followed by another number it may be a day in
    /// another year.
    private static func names(
        _ title: String, _ date: Date, _ race: PlanRace, _ calendar: Calendar, _ locale: Locale
    ) -> Bool {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day()
        let written = [style.month(.abbreviated), style.month(.wide)].flatMap {
            [date.formatted($0), date.formatted($0.year())]
        }
        let iso = String(format: "%04d-%02d-%02d", race.year, race.month, race.day)
        return (written + [iso]).contains { contains(title, $0, notBefore: #",?\s*\d"#) }
    }

    /// Whether the time is in the title: "1:55:00", or "1:55" for a whole
    /// minute from an hour up, which before a slash is a pace.
    private static func names(_ title: String, _ time: TimeInterval) -> Bool {
        let full = DurationText.stopwatch(time)
        var written = [full]
        if time >= 3600, full.hasSuffix(":00") { written.append(String(full.dropLast(3))) }
        return written.contains { contains(title, $0, notBefore: #"[\d:]|\s*/"#) }
    }

    private static func contains(_ title: String, _ part: String, notBefore next: String) -> Bool {
        let pattern = #"(?<![\d:])"# + NSRegularExpression.escapedPattern(for: part) + "(?!\(next))"
        return title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
