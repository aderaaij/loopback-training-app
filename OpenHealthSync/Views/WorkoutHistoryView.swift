//
//  WorkoutHistoryView.swift
//  OpenHealthSync
//
//  Every workout in the history window (Settings → Sync), grouped by month,
//  with filters for activity and year. The Training tab's list shows only the
//  latest few and links here; with years of history, paging through that list
//  ten at a time never reaches the old ones.
//

import SwiftUI

struct WorkoutHistoryView: View {
    var workoutManager: WorkoutManager

    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    /// `WorkoutSummary.activityType` to show; nil = every activity.
    @State private var activity: String?
    /// Calendar year to show; nil = every year.
    @State private var year: Int?

    private struct ActivityOption: Identifiable {
        let key: String
        let name: String
        let count: Int
        var id: String { key }
    }

    private struct Month: Identifiable {
        let start: Date
        var workouts: [WorkoutSummary]
        var id: Date { start }
    }

    var body: some View {
        let all = workoutManager.allWorkouts.sorted { $0.startDate > $1.startDate }
        let inYear = all.filter { year == nil || Self.year(of: $0.startDate) == year }
        let shown = inYear.filter { activity == nil || $0.activityType == activity }
        let months = Self.months(from: shown)

        List {
            LBSection(bare: true) {
                activityChips(Self.activityOptions(from: inYear), total: inYear.count)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                Text(Self.totalsLine(for: shown, units: units))
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }

            if shown.isEmpty {
                LBSection {
                    Text("No workouts match these filters.")
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textSecondary)
                }
            }

            ForEach(months) { month in
                LBSection {
                    ForEach(month.workouts) { summary in
                        NavigationLink {
                            WorkoutDetailView(summary: summary, workoutManager: workoutManager)
                        } label: {
                            WorkoutRow(
                                summary: summary,
                                status: workoutManager.extractionStatuses[summary.id]
                            )
                        }
                    }
                } header: {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: LB.Space.sm) { monthHeader(month) }
                        VStack(alignment: .leading, spacing: LB.Space.xs) { monthHeader(month) }
                    }
                }
            }
        }
        .lbList()
        .navigationTitle("All Workouts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Year", selection: $year) {
                        Text("All years").tag(Int?.none)
                        ForEach(Self.years(in: all), id: \.self) { value in
                            Text(String(value)).tag(Int?.some(value))
                        }
                    }
                } label: {
                    // Text, not an icon: the chosen year has to be readable
                    // at a glance, since it changes what the list covers.
                    Text(year.map(String.init) ?? String(localized: "All years"))
                        .font(.lbBody(.body, .semibold))
                }
            }
        }
        .onAppear {
            if workoutManager.allWorkouts.isEmpty { workoutManager.fetchAllRecentWorkouts() }
        }
    }

    @ViewBuilder
    private func monthHeader(_ month: Month) -> some View {
        LBSectionHeader(title: month.start.formatted(.dateTime.month(.wide).year()))
        Text(verbatim: Self.totalsLine(for: month.workouts, units: units))
            .textCase(nil)
            .font(.lbMono(.caption))
            .foregroundStyle(LB.textTertiary)
    }

    // MARK: - Activity chips

    private func activityChips(_ options: [ActivityOption], total: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: LB.Space.sm) {
                chip(String(localized: "All", comment: "Filter choice in a list of workouts: every kind of activity."),
                     count: total, isOn: activity == nil) { activity = nil }
                ForEach(options) { option in
                    chip(option.name, count: option.count, isOn: activity == option.key) {
                        activity = option.key
                    }
                }
            }
            .padding(.horizontal, LB.Space.xxs)
            .padding(.vertical, LB.Space.xs)
        }
    }

    private func chip(_ title: String, count: Int, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: LB.Space.sm) {
                Text(title)
                    .font(.lbBody(.secondary, .semibold))
                Text(String(count))
                    .font(.lbMono(.caption))
                    .opacity(0.7)
            }
            .foregroundStyle(isOn ? LB.accent : LB.textSecondary)
            .padding(.horizontal, LB.Space.md)
            .padding(.vertical, LB.Space.sm)
            .background(
                Capsule().fill(isOn ? LB.accentTint() : LB.surface)
            )
            .overlay(
                Capsule().strokeBorder(isOn ? LB.accent.opacity(0.5) : LB.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(title), \(count) workouts",
                                 comment: "Read aloud for a filter button: the kind of activity, then how many workouts of it there are."))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Derivations

    private static func year(of date: Date) -> Int {
        Calendar.current.component(.year, from: date)
    }

    private static func years(in workouts: [WorkoutSummary]) -> [Int] {
        Array(Set(workouts.map { year(of: $0.startDate) })).sorted(by: >)
    }

    /// The activities present, most frequent first.
    private static func activityOptions(from workouts: [WorkoutSummary]) -> [ActivityOption] {
        var counts: [String: (name: String, count: Int)] = [:]
        for workout in workouts {
            counts[workout.activityType, default: (workout.activityName, 0)].count += 1
        }
        return counts
            .map { ActivityOption(key: $0.key, name: $0.value.name, count: $0.value.count) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }

    /// Groups workouts, already newest first, into calendar months.
    private static func months(from workouts: [WorkoutSummary]) -> [Month] {
        let calendar = Calendar.current
        var months: [Month] = []
        for workout in workouts {
            let parts = calendar.dateComponents([.year, .month], from: workout.startDate)
            let start = calendar.date(from: parts) ?? workout.startDate
            if months.last?.start == start {
                months[months.count - 1].workouts.append(workout)
            } else {
                months.append(Month(start: start, workouts: [workout]))
            }
        }
        return months
    }

    /// "12 workouts · 84 km"; the distance part only when something has one.
    private static func totalsLine(for workouts: [WorkoutSummary], units: DisplayUnits) -> String {
        let count = String(localized: "\(workouts.count) workouts")
        let meters = workouts.compactMap(\.distance).reduce(0, +)
        guard meters > 0 else { return count }
        return "\(count) · \(Int(units.distanceValue(meters: meters).rounded())) \(units.distanceUnit)"
    }
}
