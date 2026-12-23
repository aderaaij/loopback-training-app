//
//  HealthHistoryNotice.swift
//  OpenHealthSync
//
//  What the athlete reads when Apple Health shares only the recent part of
//  its data, in Settings → Sync and at the end of onboarding. It says from
//  which day, as Health tells it, and nothing about data without a limit:
//  that can be shared in full or not at all.
//

import Foundation

enum HealthHistoryNotice {
    /// Under one of the domains.
    static func text(_ notice: HealthHistoryLimits.Notice) -> String {
        notice.isAll
            ? String(
                localized: "Apple Health shares this from \(day(notice)) on, nothing older.",
                comment: "Under a kind of health data. The placeholder is a date written out, as in “23 November 2026”."
            )
            : String(
                localized: "Apple Health shares some of this only from \(day(notice)) on.",
                comment: "Under a kind of health data that is made up of several readings, some of which can only be read from that day on. The placeholder is a date written out, as in “23 November 2026”."
            )
    }

    /// Where no domain is named.
    static func general(_ notice: HealthHistoryLimits.Notice) -> String {
        String(
            localized: "Apple Health shares some of your data only from \(day(notice)) on.",
            comment: "At the end of onboarding, before “To share older data as well…”. The placeholder is a date written out, as in “23 November 2026”."
        )
    }

    static var howToShareAll: String {
        String(
            localized: "To share older data as well, open the Settings app, go to Privacy & Security → Health → Loopback, tap Manage Access, and choose All Recorded Data and Future Data. Loopback then sends the older data by itself.",
            comment: "“Privacy & Security”, “Health”, “Manage Access” and “All Recorded Data and Future Data” are in Apple's Settings app: use the names it shows in your language."
        )
    }

    private static func day(_ notice: HealthHistoryLimits.Notice) -> String {
        notice.from.formatted(date: .long, time: .omitted)
    }
}
