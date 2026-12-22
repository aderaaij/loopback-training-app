//
//  PlanReturn.swift
//  OpenHealthSync
//
//  Going on with a plan after an illness or injury (server 0.1.54+). A plan's
//  weeks count from its start date and pass while the athlete is out, so once
//  they have recovered they choose: go on from the week they fell ill in, a
//  week earlier still, or keep the dates. The server works out what each does
//  and carries it out; here is what it sends, and the words around it.
//

import Foundation

nonisolated enum PlanReturnChoice: String, Sendable, Identifiable {
    case continueWhereLeft = "continue"
    case stepBack = "step_back"
    case keepDates = "keep"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .continueWhereLeft:
            return String(localized: "Pick up where I left off", comment: "A way to go on with the training plan after an illness or injury: the week it began in comes again.")
        case .stepBack:
            return String(localized: "Go back one more week", comment: "A way to go on with the training plan after an illness or injury: the week before it began comes again too.")
        case .keepDates:
            return String(localized: "Keep the original dates", comment: "A way to go on with the training plan after an illness or injury: nothing moves.")
        }
    }
}

/// A race still ahead. It can't move, so the plan isn't moved either.
nonisolated struct PlanReturnRace: Decodable, Sendable, Hashable {
    let name: String?
    let date: String

    var day: SetbackDay { SetbackDay(text: date) }
}

/// What one choice does to the plan. Weeks count from 1.
nonisolated struct PlanReturnOption: Decodable, Sendable, Hashable, Identifiable {
    let choiceText: String
    /// The week that comes again; nil when the dates are kept.
    let fromWeek: Int?
    /// The day it starts again; nil when the plan doesn't move.
    let resumesOn: String?
    /// Whole weeks before that day, left free for easy running.
    let easyWeeks: Int
    let weeksMoved: Int
    let endDate: String?

    var id: String { choiceText }
    /// Nil for a choice a newer server adds.
    var choice: PlanReturnChoice? { PlanReturnChoice(rawValue: choiceText) }
    var resumeDay: SetbackDay? { resumesOn.map(SetbackDay.init(text:)) }
    var endDay: SetbackDay? { endDate.map(SetbackDay.init(text:)) }

    private enum CodingKeys: String, CodingKey {
        case choiceText = "choice"
        case fromWeek, resumesOn, easyWeeks, weeksMoved, endDate
    }
}

nonisolated struct PlanReturnOptions: Decodable, Sendable, Hashable {
    let planName: String?
    let suggested: String?
    let race: PlanReturnRace?
    private let options: [PlanReturnOption]

    /// The choices this build has words for.
    var choices: [PlanReturnOption] { options.filter { $0.choice != nil } }

    /// Chosen to begin with: the server's suggestion, or the first.
    var initial: PlanReturnOption? {
        choices.first { $0.choiceText == suggested } ?? choices.first
    }
}

/// The message that asks the coach for what the app can't do: the easy days
/// before the plan goes on, and fitting it to a race. The app cannot ask the
/// coach itself. It says nothing about the illness or injury; the coach reads
/// that on the server, if the athlete shares it.
nonisolated enum PlanReturnAsk {
    static func sentence(for option: PlanReturnOption, race: PlanReturnRace?, locale: Locale = .current) -> String {
        if let week = option.fromWeek {
            if let resumes = option.resumeDay, option.weeksMoved > 0 {
                return String(
                    localized: "I've recovered, and my plan has moved: week \(week) starts again on \(day(resumes, locale)). Plan easy runs for me until then, and check that the first weeks back aren't too much.",
                    comment: "A message the athlete copies and sends to their AI coach after an illness or injury. The first placeholder is a week of the training plan, the second a day ('Monday 4 January'). Written as the athlete speaking to the coach."
                )
            }
            if let race {
                return String(
                    localized: "I've recovered and want to go on from week \(week) of my plan, but my race on \(day(race.day, locale)) can't move. Go through the weeks until then with me and fit the plan to them.",
                    comment: "A message the athlete copies and sends to their AI coach after an illness or injury. The first placeholder is a week of the training plan, the second the day of the race ('Sunday 7 February'). Written as the athlete speaking to the coach."
                )
            }
        }
        return String(
            localized: "I've recovered and I'm keeping my plan's dates. Go through the coming days with me and ease me back in.",
            comment: "A message the athlete copies and sends to their AI coach after an illness or injury. Written as the athlete speaking to the coach."
        )
    }

    static func day(_ day: SetbackDay, _ locale: Locale = .current) -> String {
        day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
    }
}
