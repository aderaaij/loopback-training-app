//
//  PaceCalculatorView.swift
//  OpenHealthSync
//
//  Distance, time and pace for planning a race: fill in two, read the third,
//  and see the clock at every kilometer or mile on the way. Works offline and
//  touches nothing on the server; the arithmetic is in `PaceCalculator`.
//

import SwiftUI

struct PaceCalculatorView: View {
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault

    @State private var unknown: PaceCalculator.Unknown = .pace
    /// The preset behind the distance field, kept so a half marathon is
    /// 21 097.5 m rather than whatever "21.1" reads back as.
    @State private var race: RaceDistance?
    @State private var distanceText = ""
    @State private var hoursText = ""
    @State private var minutesText = ""
    @State private var secondsText = ""
    @State private var paceMinutesText = ""
    @State private var paceSecondsText = ""
    @FocusState private var focus: Field?
    @ScaledMetric(relativeTo: .subheadline) private var partWidth: CGFloat = 36

    private enum Field: Hashable {
        case distance, hours, minutes, seconds, paceMinutes, paceSeconds
    }

    var body: some View {
        Form {
            LBSection(bare: true) {
                Picker("Work out", selection: $unknown) {
                    ForEach(PaceCalculator.Unknown.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("Work out", comment: "Heading over the choice of which number to calculate: pace, time or distance. A verb, as in working out an answer; not a workout.")
            }

            LBSection("Distance") {
                if unknown == .distance {
                    answerRow(result.map { units.distanceNumber(meters: $0.meters) }, unit: units.distanceUnit)
                } else {
                    raceChips
                    HStack {
                        Text("Distance")
                        Spacer()
                        TextField("0" as String, text: $distanceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                            .focused($focus, equals: .distance)
                        Text(units.distanceUnit)
                            .foregroundStyle(LB.textTertiary)
                    }
                }
            }

            LBSection("Time") {
                if unknown == .time {
                    answerRow(result.map { PaceCalculator.clock($0.seconds) }, unit: nil)
                } else {
                    HStack(spacing: LB.Space.md) {
                        Text("Time")
                        Spacer()
                        part($hoursText, UnitLabel.hours, .hours)
                        part($minutesText, UnitLabel.minutes, .minutes)
                        part($secondsText, UnitLabel.seconds, .seconds)
                    }
                    // Three fields on one line.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            }

            LBSection("Pace") {
                if unknown == .pace {
                    answerRow(
                        result.map { PaceCalculator.clock($0.secondsPerKm * unitMeters / 1000) },
                        unit: units.paceUnit
                    )
                } else {
                    HStack(spacing: LB.Space.md) {
                        Text("Pace")
                        Spacer()
                        part($paceMinutesText, UnitLabel.minutes, .paceMinutes)
                        part($paceSecondsText, UnitLabel.seconds, .paceSeconds)
                        Text(units.paceUnit)
                            .foregroundStyle(LB.textTertiary)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            }

            if let result {
                LBSection {
                    ForEach(PaceCalculator.splits(for: result, unitMeters: unitMeters)) { split in
                        splitRow(split)
                    }
                } header: {
                    Text("Splits", comment: "Section title, a noun: the time on the clock at each kilometer or mile of a race.")
                } footer: {
                    Text("The time on the clock at each mark, at an even pace from start to finish.")
                }
            }
        }
        .lbList()
        .navigationTitle("Pace Calculator")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            // The number pads have no return key.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .onChange(of: distanceText) { _, text in
            // Typing over a preset's number lets go of the preset.
            if let race, text != presetText(race) { self.race = nil }
        }
        .onChange(of: unknown) { old, _ in
            carryOver(from: old)
        }
    }

    // MARK: - Rows

    private var raceChips: some View {
        HStack(spacing: LB.Space.sm) {
            ForEach(RaceDistance.allCases) { option in
                let on = race == option
                Button {
                    race = option
                    distanceText = presetText(option)
                } label: {
                    Text(option.label)
                        .font(.lbBody(.secondary, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(on ? LB.accent : LB.textBright)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, LB.Space.sm)
                        .background(
                            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                                .fill(on ? LB.accentTint() : LB.surfaceTile)
                        )
                }
                // Without a style of their own, every button in a list row
                // fires when the row is tapped.
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// The worked-out value, or what is still needed for it.
    @ViewBuilder
    private func answerRow(_ value: String?, unit: String?) -> some View {
        if let value {
            HStack(alignment: .firstTextBaseline, spacing: LB.Space.xs) {
                Text(value)
                    .font(.lbMono(.metric, .semibold))
                    .foregroundStyle(LB.accent)
                if let unit {
                    Text(unit)
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textTertiary)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(hint)
                .foregroundStyle(LB.textMuted)
        }
    }

    private var hint: String {
        switch unknown {
        case .pace: String(localized: "Enter a distance and a time.")
        case .time: String(localized: "Enter a distance and a pace.")
        case .distance: String(localized: "Enter a time and a pace.")
        }
    }

    private func part(_ text: Binding<String>, _ suffix: String, _ field: Field) -> some View {
        HStack(spacing: LB.Space.xs) {
            TextField("0" as String, text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: min(partWidth, 48))
                .focused($focus, equals: field)
            Text(suffix)
                .fixedSize()
                .foregroundStyle(LB.textTertiary)
        }
    }

    private func splitRow(_ split: PaceCalculator.Split) -> some View {
        // A whole km or mile is named by its number and tagged when it is
        // also a checkpoint or the finish; a mark between two of them is
        // named for what it is and shows where it lies.
        let title: String
        var tag: String?
        var detail: String?
        let finish = String(localized: "Finish", comment: "The end of a race, a noun: the last row of a table of split times.")
        if let count = split.unitCount {
            title = "\(count) \(units.distanceUnit)"
            tag = split.isFinish ? finish : split.checkpoint
        } else if split.isFinish {
            title = finish
        } else {
            title = split.checkpoint ?? ""
            detail = units.distance(meters: split.meters)
        }
        let marked = split.isFinish || split.checkpoint != nil

        return HStack(spacing: LB.Space.sm) {
            Text(title)
                .font(.lbBody(.body, marked ? .semibold : .regular))
                .foregroundStyle(marked ? LB.textPrimary : LB.textBright)
            if let tag {
                LBStatusChip(text: tag, color: LB.accent)
            }
            if let detail {
                Text(detail)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            Spacer()
            Text(PaceCalculator.clock(split.seconds))
                .font(.lbMono(.value, marked ? .semibold : .medium))
                .foregroundStyle(split.isFinish ? LB.accent : LB.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Input

    /// Meters in one of the athlete's units: 1000 or 1609.344.
    private var unitMeters: Double { units.meters(fromDistanceValue: 1) }

    private var enteredMeters: Double? {
        if let race { return race.meters }
        return Self.number(distanceText).map { units.meters(fromDistanceValue: $0) }
    }

    private var enteredSeconds: Double? {
        Self.duration(hoursText, minutesText, secondsText)
    }

    private var enteredSecondsPerKm: Double? {
        Self.duration("", paceMinutesText, paceSecondsText).map { $0 / (unitMeters / 1000) }
    }

    private var result: PaceCalculator.Result? {
        PaceCalculator.solve(
            for: unknown,
            meters: enteredMeters,
            seconds: enteredSeconds,
            secondsPerKm: enteredSecondsPerKm
        )
    }

    /// The value that was being worked out becomes an input when the choice
    /// moves on, so fill its field with the answer it had. Without this,
    /// going from Pace to Time would ask for a pace the screen just showed.
    private func carryOver(from old: PaceCalculator.Unknown) {
        guard let last = PaceCalculator.solve(
            for: old,
            meters: enteredMeters,
            seconds: enteredSeconds,
            secondsPerKm: enteredSecondsPerKm
        ) else { return }
        switch old {
        case .distance:
            race = nil
            distanceText = Self.text(units.distanceValue(meters: last.meters), decimals: 2)
        case .time:
            let total = Int(last.seconds.rounded())
            hoursText = total >= 3600 ? String(total / 3600) : ""
            minutesText = String(total % 3600 / 60)
            secondsText = String(format: "%02d", total % 60)
        case .pace:
            let perUnit = Int((last.secondsPerKm * unitMeters / 1000).rounded())
            paceMinutesText = String(perUnit / 60)
            paceSecondsText = String(format: "%02d", perUnit % 60)
        }
    }

    /// A preset's distance the way it is said: 21.1 km, 13.11 mi.
    private func presetText(_ race: RaceDistance) -> String {
        Self.text(units.distanceValue(meters: race.meters), decimals: units == .imperial ? 2 : 1)
    }

    /// Accepts a decimal comma as well as a point.
    private static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    /// Hours, minutes and seconds as typed, in seconds. An empty part counts
    /// as zero; nil when nothing is filled in or a part is not a number.
    private static func duration(_ hours: String, _ minutes: String, _ seconds: String) -> Double? {
        var total = 0
        for (text, weight) in [(hours, 3600), (minutes, 60), (seconds, 1)] {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            guard let value = Int(trimmed), (0...100_000).contains(value) else { return nil }
            total += value * weight
        }
        return total > 0 ? Double(total) : nil
    }

    /// At most `decimals` places, without trailing zeros: "10", "21.1", or
    /// "21,1" where the region writes a decimal comma. `number` reads both.
    private static func text(_ value: Double, decimals: Int) -> String {
        value.formatted(upTo: decimals)
    }
}

#Preview {
    NavigationStack {
        PaceCalculatorView()
    }
    .preferredColorScheme(.dark)
}
