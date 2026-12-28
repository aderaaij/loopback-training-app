//
//  TrendsView.swift
//  OpenHealthSync
//
//  Long-range training trends from the server's workout aggregates
//  (GET /api/workouts/summary). The phone's HealthKit queries only cover the
//  last 6 months; the server keeps every synced workout, so this is the first
//  server-only screen — no local fallback, plain retry on failure, no cache.
//

import SwiftUI

struct TrendsView: View {
    let apiClient: WorkoutAPIClient
    var missedWorkoutDetector: MissedWorkoutDetector
    let healthMetricsSyncer: HealthMetricsSyncer

    private enum LoadState {
        case loading, loaded, failed
    }

    private enum Segment {
        case mileage, recovery, nutrition, missed
    }

    @State private var rows: [ServerWorkoutSummaryRow] = []
    @State private var loadState: LoadState = .loading
    @State private var segment: Segment = .mileage
    /// Nil until the server has answered, and while recovery isn't shared.
    @State private var recovery: RecoveryTrends?

    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @Environment(\.hasServer) private var hasServer

    /// Intent gates the surface. An athlete who doesn't share nutrition has no
    /// Fuel tab at all — rather than one that's permanently empty and keeps
    /// asking them to turn something on.
    private var showsFuel: Bool {
        hasServer && DataDomains(rawValue: domainsRaw).contains(.nutrition)
    }

    private var sharesRecovery: Bool {
        DataDomains(rawValue: domainsRaw).contains(.recovery)
    }

    /// Intent gates this one too, and so does the server: an older one has
    /// nothing to fill it with, and then there is no tab.
    private var showsRecovery: Bool {
        sharesRecovery && recovery?.isOffered == true
    }

    var body: some View {
        Group {
            switch segment {
            case .mileage:
                mileageContent
            case .recovery:
                if let recovery {
                    RecoveryTrendsView(
                        trends: recovery,
                        shared: DataDomains(rawValue: domainsRaw),
                        onRetry: { await loadRecovery() }
                    )
                }
            case .nutrition:
                NutritionTrendsView(
                    apiClient: apiClient,
                    healthMetricsSyncer: healthMetricsSyncer
                )
            case .missed:
                MissedDayStatsView(detector: missedWorkoutDetector)
            }
        }
        .lbScreen()
        .navigationTitle("Trends")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Section", selection: $segment) {
                    Text("Mileage", comment: "Tab on the Trends screen: distance run per year and per month.")
                        .tag(Segment.mileage)
                    if showsRecovery {
                        // Its own key: four tabs leave little room, and
                        // the word for the kind of data is too long in some
                        // languages.
                        Text(String(localized: "trends.recovery", defaultValue: "Recovery",
                                    comment: "Tab on the Trends screen: resting heart rate, HRV, sleep and the like. There is room for about nine letters."))
                            .tag(Segment.recovery)
                    }
                    if showsFuel {
                        Text("Fuel", comment: "Tab on the Trends screen, a noun: what the athlete has been eating.")
                            .tag(Segment.nutrition)
                    }
                    // Its own key: a heading for the missed workouts as a
                    // group, where "Missed" elsewhere describes one session.
                    Text(String(localized: "trends.missed", defaultValue: "Missed",
                                comment: "Tab on the Trends screen: the workouts that were missed, as a group, and the reasons given."))
                        .tag(Segment.missed)
                }
                .pickerStyle(.segmented)
                .frame(width: pickerWidth)
            }
        }
        .task { await load() }
        // Again when recovery is switched on or off in Settings.
        .task(id: sharesRecovery) { await loadRecovery() }
        // Nutrition turned off while Fuel was open: fall back rather than
        // leaving a selection the picker no longer offers.
        .onChange(of: showsFuel) { _, shows in
            if !shows, segment == .nutrition { segment = .mileage }
        }
        .onChange(of: showsRecovery) { _, shows in
            if !shows, segment == .recovery { segment = .mileage }
        }
    }

    private var pickerWidth: CGFloat {
        switch (showsRecovery, showsFuel) {
        case (true, true): 340
        case (false, false): 180
        default: 260
        }
    }

    private var mileageContent: some View {
        Group {
            switch loadState {
            case .loading:
                ProgressView()
                    .tint(LB.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                TrendsErrorCard { await load() }
            case .loaded:
                if rows.isEmpty {
                    ContentUnavailableView(
                        "No Trends Yet",
                        systemImage: "chart.line.uptrend.xyaxis",
                        description: hasServer
                            ? Text("Once your runs sync to the server, long-range mileage trends show up here.")
                            : Text("Once Loopback has read your runs from Apple Health, long-range mileage trends show up here.")
                    )
                } else {
                    content
                }
            }
        }
    }

    /// Runs again each time the tab comes back on screen. What it showed
    /// stays there meanwhile, and also when the server can't be reached.
    private func load() async {
        if rows.isEmpty { loadState = .loading }
        do {
            rows = try await apiClient.fetchWorkoutSummary(period: "month", activityType: "running")
            loadState = .loaded
        } catch {
            if rows.isEmpty { loadState = .failed }
        }
    }

    /// Asked for only while recovery is shared. What is on screen stays there
    /// while it is asked for again.
    private func loadRecovery() async {
        guard sharesRecovery else {
            recovery = nil
            return
        }
        let client = apiClient
        async let usual = TrendsPart.load { try await client.fetchMetricsUsual() }
        async let sleep = TrendsPart.load { try await client.fetchSleepNights() }
        let answer = await RecoveryTrends(usual: usual, sleep: sleep)
        // Leaving the tab stops the requests; that is not a failure to show.
        guard !Task.isCancelled else { return }
        recovery = answer
    }

    // MARK: - Derived data

    /// Total distance (m), run count, and duration (s) for a calendar year.
    private func totals(forYear year: Int) -> (distance: Double, runs: Int, duration: Double) {
        let calendar = Calendar.current
        return rows.reduce(into: (0.0, 0, 0.0)) { acc, row in
            guard let start = row.periodStart,
                  calendar.component(.year, from: start) == year else { return }
            acc.0 += row.totalDistance ?? 0
            acc.1 += row.count
            acc.2 += row.totalDuration ?? 0
        }
    }

    /// Distance per month for the last 12 months, oldest first. Months with
    /// no synced runs are absent from the response, so gaps are filled with
    /// zero here.
    private var monthlyDistances: [(month: Date, distance: Double)] {
        let calendar = Calendar.current
        let byMonth: [Date: Double] = rows.reduce(into: [:]) { acc, row in
            guard let start = row.periodStart else { return }
            let month = calendar.date(from: calendar.dateComponents([.year, .month], from: start)) ?? start
            acc[month, default: 0] += units.distanceValue(meters: row.totalDistance ?? 0)
        }
        guard let currentMonth = calendar.date(
            from: calendar.dateComponents([.year, .month], from: Date())
        ) else { return [] }
        return (0..<12).reversed().compactMap { offset in
            guard let month = calendar.date(byAdding: .month, value: -offset, to: currentMonth) else {
                return nil
            }
            return (month, byMonth[month] ?? 0)
        }
    }

    // MARK: - Content

    private var content: some View {
        let thisYear = Calendar.current.component(.year, from: Date())
        let current = totals(forYear: thisYear)
        let previous = totals(forYear: thisYear - 1)

        return ScrollView {
            VStack(spacing: LB.Space.md) {
                yearTiles(title: "\(thisYear)", totals: current)
                if previous.runs > 0 {
                    yearTiles(title: "\(thisYear - 1)", totals: previous)
                }
                monthlyCard
                // Without a server nothing is uploaded: the phone counts the
                // runs it reads from Health.
                if hasServer {
                    Text("Trends cover synced workouts only — runs from before the app existed were never uploaded.")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LB.Space.xs)
                }
            }
            .padding(.horizontal, LB.Space.lg)
            .padding(.vertical, LB.Space.md)
        }
    }

    // MARK: - Year tiles

    private func yearTiles(title: String, totals: (distance: Double, runs: Int, duration: Double)) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            LBSectionHeader(title: title)
            LBTileRow {
                LBTrendTile(value: formatDistance(units.distanceValue(meters: totals.distance)), label: units.distanceUnit)
                LBTrendTile(value: "\(totals.runs)",
                            label: String(localized: "Runs", comment: "Label under a number, a noun: how many runs were done in a year or in a plan."))
                LBTrendTile(value: formatHours(totals.duration),
                            label: String(localized: "Time", comment: "A length of time, not a time of day: time spent running, or the time a distance takes."))
            }
        }
    }

    // MARK: - Monthly bars

    private var monthlyCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            HStack(spacing: LB.Space.sm) {
                LBSectionHeader(title: "Monthly distance")
                // The figures over the bars have no room for their unit.
                Text(verbatim: units.distanceUnit)
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            monthlyBars
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    private var monthlyBars: some View {
        let months = monthlyDistances
        let maxDistance = months.map(\.distance).max() ?? 0
        let maxBarHeight: CGFloat = 96

        return HStack(alignment: .bottom, spacing: LB.Space.xs) {
            ForEach(months, id: \.month) { entry in
                VStack(spacing: LB.Space.xs) {
                    Text(verbatim: entry.distance > 0 ? "\(Int(entry.distance.rounded()))" : " ")
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    UnevenRoundedRectangle(topLeadingRadius: LB.Radius.bar, topTrailingRadius: LB.Radius.bar)
                        .fill(entry.distance > 0 ? LB.accent : LB.trackEmpty)
                        .frame(height: entry.distance > 0
                               ? max(6, maxBarHeight * CGFloat(entry.distance) / CGFloat(max(maxDistance, 1)))
                               : 3)
                    // Single-letter month labels under the bars ("J F M A …").
                    Text(entry.month.formatted(.dateTime.month(.narrow)))
                        .textCase(.uppercase)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textTertiary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(entry.month.formatted(.dateTime.month(.wide).year())), \(Int(entry.distance.rounded())) \(units.distanceUnit)"))
            }
        }
        .lbCompactText()
    }

    // MARK: - Formatting

    private func formatDistance(_ value: Double) -> String {
        value >= 100 ? value.formatted(decimals: 0) : value.formatted(decimals: 1)
    }

    private func formatHours(_ seconds: Double) -> String {
        DurationText.wholeHours(seconds)
    }
}

// MARK: - Error state

struct TrendsErrorCard: View {
    let onRetry: () async -> Void

    var body: some View {
        VStack(spacing: LB.Space.md) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28))
                .foregroundStyle(LB.textTertiary)
            Text("Couldn't load trends")
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text("Check your connection to the training server and try again.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await onRetry() }
            } label: {
                Text("Retry")
                    .font(.lbBody(.body, .semibold))
                    .foregroundStyle(LB.accent)
                    .padding(.horizontal, LB.Space.xl)
                    .padding(.vertical, LB.Space.sm)
                    .background(
                        RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                            .fill(LB.accentTint())
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(LB.Space.xl)
        .lbCard()
        .padding(.horizontal, LB.Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
