//
//  WalkingCard.swift
//  OpenHealthSync
//
//  Under the card of an injury on the Training tab: how even the athlete's
//  walking is, and how fast, this week next to the weeks before the injury.
//  First an offer, because Health has to be asked for it, then the figures.
//  What is compared is in `Models/WalkingComparison.swift`.
//
//  It describes and does not judge: no green or red, no word for better or
//  worse, and it says itself that an even walk doesn't mean the injury has
//  healed.
//

import SwiftUI

struct WalkingCard: View {
    let injury: Setback

    @Environment(WalkingStore.self) private var walking
    @Environment(SetbackStore.self) private var setbacks
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @State private var isAsking = false
    @State private var askFailed = false
    @State private var showsAbout = false

    var body: some View {
        let phase = walking.phase(for: injury)
        VStack(alignment: .leading, spacing: LB.Space.md) {
            heading(canHide: phase != .offer)
            switch phase {
            case .idle:
                ProgressView().frame(maxWidth: .infinity)
            case .offer:
                offer
            case .failed:
                note(Text("Couldn't read this from Apple Health. Open the app again to try once more.",
                          comment: "On the card about how the athlete walks during an injury."))
            case .loaded(let comparison, let notice):
                figures(comparison, notice)
            }
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        // Again when the app is opened, on a new day, and when the days of
        // an injury change: those decide what is compared.
        .task(id: Reading(
            injury: injury.id, choice: walking.choices[injury.id], active: scenePhase == .active,
            today: .today, days: setbacks.setbacks.map { [$0.start, $0.end] }
        )) {
            guard scenePhase == .active else { return }
            await walking.load(for: injury, among: setbacks.setbacks)
        }
    }

    private struct Reading: Equatable {
        let injury: UUID
        let choice: WalkingChoice?
        let active: Bool
        let today: SetbackDay
        let days: [[SetbackDay?]]
    }

    // MARK: - Heading

    private func heading(canHide: Bool) -> some View {
        HStack(alignment: .top, spacing: LB.Space.md) {
            Image(systemName: "figure.walk")
                .font(.system(size: 22))
                .foregroundStyle(LB.violet)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text("How you walk", comment: "Title of a card shown during an injury: how even the athlete's walking is, and how fast.")
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: "\(injury.title) · \(dates)")
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            Spacer(minLength: 0)
            if canHide {
                Menu {
                    Button {
                        withAnimation(LB.Motion.settle) { walking.hide(for: injury) }
                    } label: {
                        Label {
                            Text("Hide for this injury", comment: "In the menu of the card about how the athlete walks during an injury: takes the card away.")
                        } icon: {
                            Image(systemName: "eye.slash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.textTertiary)
                        .lbTapTarget(LB.Space.xl)
                }
                .accessibilityLabel(Text("More"))
            }
        }
    }

    /// "Since 7 Dec 2026", or "7 – 20 Dec 2026" once it is over.
    private var dates: String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        guard let end = injury.end else {
            return String(
                localized: "Since \(injury.start.date.formatted(style))",
                comment: "In a list, under an illness or injury that is still going on. The placeholder is its first day, as '7 Dec 2026'."
            )
        }
        return Self.span(injury.start.date, end.date)
    }

    private static func span(_ first: Date, _ last: Date) -> String {
        guard first < last else { return last.formatted(.dateTime.day().month(.abbreviated).year()) }
        return (first..<last).formatted(.interval.day().month(.abbreviated).year())
    }

    // MARK: - The offer

    @ViewBuilder
    private var offer: some View {
        note(Text("Carried near your waist, your iPhone measures how even your steps are and how fast you walk. Loopback can show the last week next to the weeks before your injury. For that it asks Apple Health for two more readings: walking asymmetry and walking speed.",
                  comment: "On a card during an injury, above the button that asks for permission. Name the two readings as Apple's Health app does in your language."))
        staysHere
        if askFailed {
            Text("Couldn't ask Apple Health. Try again.", comment: "On a card during an injury, after the question for permission could not be shown.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.amber)
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: LB.Space.sm) { answers(wraps: false) }
            VStack(spacing: LB.Space.sm) { answers(wraps: true) }
        }
        .disabled(isAsking)
    }

    @ViewBuilder
    private func answers(wraps: Bool) -> some View {
        answer(Text("Not for this injury", comment: "Button on a card during an injury: the athlete doesn't want to see how they walk, for example with a sore shoulder."), wraps: wraps) {
            withAnimation(LB.Motion.settle) { walking.hide(for: injury) }
        }
        answer(Text("Show how I walk", comment: "Button on a card during an injury: asks Apple Health for the readings and shows them."), isMain: true, wraps: wraps) {
            isAsking = true
            askFailed = false
            Task {
                // Read from here too: where the choice was there and only the
                // permission was missing, nothing else changes.
                if await walking.show(for: injury) {
                    await walking.load(for: injury, among: setbacks.setbacks)
                } else {
                    askFailed = true
                }
                isAsking = false
            }
        }
    }

    private func answer(_ label: Text, isMain: Bool = false, wraps: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.lbBody(.secondary, .semibold))
                .foregroundStyle(isMain ? LB.onAccent : LB.textBright)
                .multilineTextAlignment(.center)
                .lineLimit(wraps ? nil : 1)
                .padding(.horizontal, LB.Space.sm)
                .padding(.vertical, LB.Space.md)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .fill(isMain ? LB.accent : LB.optionOff)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .strokeBorder(isMain ? Color.clear : LB.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - The figures

    @ViewBuilder
    private func figures(_ comparison: WalkingComparison, _ notice: HealthHistoryLimits.Notice?) -> some View {
        if comparison.isEmpty {
            note(Text("No readings found. If you expected some, check Loopback under Apple Health → Sharing → Apps.",
                      comment: "“Sharing” and “Apps” are screens in Apple's Health app: use the names it shows in your language."))
            carryIt
        } else if comparison.days.recent.count < WalkingComparison.fewestRecent {
            note(Text("The injury has only just begun. There is a figure here once \(WalkingComparison.fewestRecent) days of it have readings.",
                      comment: "On the card about how the athlete walks, on the first days of an injury. The placeholder is always 3."))
            carryIt
        } else if comparison.hasNoFigures {
            note(Text("Too few readings for a figure: there are some on \(comparison.recentReadings) of the last \(comparison.days.recent.count) days, and it takes \(WalkingComparison.fewestRecent).",
                      comment: "On the card about how the athlete walks. Numbers of days: those with readings, the days looked at (3 to 7), and the days with readings that are needed (always 3)."))
            carryIt
        } else {
            VStack(alignment: .leading, spacing: LB.Space.lg) {
                ForEach(WalkingMeasure.allCases, id: \.self) { measure in
                    row(measure, comparison)
                }
            }
            if let notice {
                note(Text(verbatim: HealthHistoryNotice.text(notice)))
            }
            Text("An even walk doesn't mean the injury has healed. These figures describe how you walk, and don't say whether you can run.",
                 comment: "Under how even the athlete's walking is during an injury. Not medical advice: keep it as plain as it is.")
                .font(.lbBody(.secondary, .semibold))
                .foregroundStyle(LB.textBright)
                .fixedSize(horizontal: false, vertical: true)
            about(comparison)
        }
    }

    private func row(_ measure: WalkingMeasure, _ comparison: WalkingComparison) -> some View {
        let found = measure.measure(in: comparison)
        let recent = found.figures.recent
        return VStack(alignment: .leading, spacing: LB.Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                Text(measure.title)
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: LB.Space.xs) {
                    Text(verbatim: recent.mean.map { measure.number($0, units: units) } ?? "—")
                        .font(.lbDisplay(.headline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    if recent.mean != nil, let unit = measure.unit(units) {
                        Text(verbatim: unit)
                            .font(.lbMono(.caption))
                            .foregroundStyle(LB.textTertiary)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            }
            if recent.mean != nil, let track = UsualTrack(found.figures) {
                UsualBar(track: track)
            }
            VStack(alignment: .leading, spacing: LB.Space.xxs) {
                if let low = found.figures.usual.low, let high = found.figures.usual.high {
                    Text("Before the injury: \(measure.range(low, high, units: units))",
                         comment: "Under a measurement of how the athlete walks. The placeholder is their usual range from before the injury, as in “4.6 – 5.1 km/h”.")
                } else if recent.mean != nil {
                    Text("Not enough readings from before the injury to compare with",
                         comment: "Under a measurement of how the athlete walks during an injury.")
                }
                if recent.mean != nil, let first = found.firstWeek {
                    Text("First week of the injury: \(measure.text(first, units: units))",
                         comment: "Under a measurement of how the athlete walks. The placeholder is an average, as in “4.1 km/h”.")
                }
                Group {
                    if recent.mean != nil {
                        Text("Average of the last \(comparison.days.recent.count) days, with readings on \(recent.readings)",
                             comment: "Under a measurement of how the athlete walks: what the figure is. Numbers of days: first the days looked at, then how many of those have readings. Both are 3 to 7.")
                    } else {
                        Text("Readings on \(recent.readings) of the last \(comparison.days.recent.count) days",
                             comment: "Under a measurement of how the athlete walks that has too few readings for a figure. The first number is 0 to 2; the second is 3 to 7.")
                    }
                }
                .foregroundStyle(LB.textTertiary)
            }
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - What it is

    private func about(_ comparison: WalkingComparison) -> some View {
        DisclosureGroup(isExpanded: $showsAbout) {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                note(Text("Walking asymmetry is the share of your walking in which one foot moves faster or slower than the other. The lower it is, the more even your steps.",
                          comment: "Explains a measurement. Name it as Apple's Health app does in your language."))
                carryIt
                if comparison.asymmetry.hasUsual || comparison.speed.hasUsual,
                   let first = comparison.days.usual.first, let last = comparison.days.usual.last {
                    note(Text("The shaded band is your own usual range: where about two in three of your days lay (\(Self.span(first, last))).",
                              comment: "Explains the bar under a measurement of how the athlete walks. The placeholder is a period, as in “2 – 29 Nov 2026”."))
                }
                note(Text("The week right before the first day is left out, because an injury is often there before it is logged, and so are days with another illness or injury. If this one began earlier, change its first day.",
                          comment: "Explains which days the usual range of the athlete's walking comes from. The first day is that of the injury, which the athlete can change on its own screen."))
                if !injury.isActive {
                    note(Text("This card disappears two weeks after the last day of the injury.",
                              comment: "On the card about how the athlete walks, once the injury is over."))
                }
                staysHere
            }
            .padding(.top, LB.Space.sm)
        } label: {
            Text("About these figures", comment: "Opens the explanation of the measurements on a card.")
                .font(.lbBody(.secondary, .semibold))
                .foregroundStyle(LB.accent)
        }
        .tint(LB.accent)
    }

    private var carryIt: some View {
        note(Text("Your iPhone measures this by itself on days when you walk with it near your waist, in a trouser pocket for example.",
                  comment: "About how even the athlete's steps are and how fast they walk."))
    }

    private var staysHere: some View {
        note(Text("This stays on your iPhone. It isn't sent to your server, and your coach doesn't see it.",
                  comment: "About how even the athlete's steps are and how fast they walk, read from Apple Health."))
    }

    private func note(_ text: Text) -> some View {
        text
            .font(.lbBody(.secondary))
            .foregroundStyle(LB.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - On the injury's own screen

/// Brings the card back after a "no", or up for an injury that is already
/// over. Nothing when the card is there.
struct WalkingCardSection: View {
    let setback: Setback

    @Environment(WalkingStore.self) private var walking
    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue
    @State private var isAsking = false

    var body: some View {
        if walking.canBeAdded(for: setback, sharing: DataDomains(rawValue: domainsRaw)) {
            LBSection {
                Button {
                    isAsking = true
                    Task {
                        _ = await walking.show(for: setback)
                        isAsking = false
                    }
                } label: {
                    Text("Show how I walk", comment: "Button on a card during an injury: asks Apple Health for the readings and shows them.")
                }
                .disabled(isAsking)
            } footer: {
                Text("Adds a card to the Training tab with your walking asymmetry and walking speed next to the weeks before the injury. It stays on your iPhone.",
                     comment: "Under a button on the screen of an injury. Name the two readings as Apple's Health app does in your language.")
            }
        }
    }
}
