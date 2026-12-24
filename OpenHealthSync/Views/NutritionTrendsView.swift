//
//  NutritionTrendsView.swift
//  OpenHealthSync
//
//  Read-only view of what the athlete has been eating, from the server's
//  daily nutrition rows (GET /api/nutrition). Embedded as the "Fuel" segment
//  of the Trends tab, which owns the navigation chrome.
//
//  Read-only on purpose: food logging happens in the athlete's food app,
//  which writes to Apple Health; Loopback reads from there and must not become
//  a second place to enter it. There is deliberately no energy-balance number —
//  intake and training energy stay separate (a "net" needs a BMR the app
//  doesn't have, and self-reported intake runs 10–30% low).
//

import SwiftUI

struct NutritionTrendsView: View {
    let apiClient: WorkoutAPIClient
    let healthMetricsSyncer: HealthMetricsSyncer

    /// How much history the screen pulls. Four weeks covers the coverage
    /// figure and the two-week chart with room for retroactive edits.
    private static let windowDays = 28
    /// The averaging and coverage window, in days ending today.
    private static let recentDays = 7
    /// Bars in the daily-energy chart.
    private static let chartDays = 14

    private enum LoadState {
        case loading, loaded, failed
    }

    @State private var days: [DailyNutrition] = []
    /// The day `days` was read on: its last bar is a day that wasn't over.
    @State private var loadedOn: Date?
    @State private var bodyMassKg: Double?
    @State private var loadState: LoadState = .loading
    @State private var isSyncing = false

    var body: some View {
        Group {
            switch loadState {
            case .loading:
                ProgressView()
                    .tint(LB.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                errorCard
            case .loaded:
                if loggedDays.isEmpty {
                    emptyState
                } else {
                    content
                }
            }
        }
        .task { await load() }
    }

    /// Runs again each time the tab comes back on screen. What it showed
    /// stays there meanwhile, and for the rest of the day also when the server
    /// can't be reached. Later, half a day would pass for a whole one.
    private func load() async {
        if days.isEmpty { loadState = .loading }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .day, value: -(Self.windowDays - 1), to: today) else {
            loadState = .failed
            return
        }

        do {
            days = try await apiClient.fetchNutrition(
                startDate: Self.wireFormatter.string(from: start),
                endDate: Self.wireFormatter.string(from: today)
            )
            // Local read — the protein-per-kg figure needs body mass, and the
            // app already holds that authorization.
            bodyMassKg = await healthMetricsSyncer.latestBodyMassKg()
            loadedOn = today
            loadState = .loaded
        } catch {
            if days.isEmpty || loadedOn != today { loadState = .failed }
        }
    }

    /// Re-requests HealthKit authorization (idempotent for types already
    /// decided, and the only way newly-added dietary types get granted) and
    /// runs a sync, then reloads. Backs the empty state's one action.
    ///
    /// This screen only renders when nutrition is shared — Trends drops the
    /// Fuel segment otherwise — so the request covers the athlete's current
    /// domains rather than nutrition alone, picking up anything a previous
    /// build hadn't asked for yet.
    private func syncNow() async {
        isSyncing = true
        await healthMetricsSyncer.requestAuthorization(for: DataConsent.current)
        try? await healthMetricsSyncer.syncMetrics()
        isSyncing = false
        await load()
    }

    // MARK: - Derived data

    /// Rows keyed by local day. The server only stores days that had something
    /// logged, so a missing key means "not tracked" — never zero.
    private var byDay: [Date: DailyNutrition] {
        let calendar = Calendar.current
        return days.reduce(into: [:]) { acc, row in
            guard let day = row.day else { return }
            acc[calendar.startOfDay(for: day)] = row
        }
    }

    /// Days in the fetched window that carry an intake figure.
    private var loggedDays: [DailyNutrition] {
        days.filter { $0.energyKcal != nil }
    }

    /// The last `recentDays` days, oldest first.
    private var recentDates: [Date] {
        Self.dates(back: Self.recentDays)
    }

    /// Rows inside the recent window that are safe to average: partial days are
    /// excluded exactly as the server excludes them — today's total is real but
    /// unfinished, and folding it in would drag every average down.
    private var averagedRows: [DailyNutrition] {
        let window = Set(recentDates)
        return days.filter { row in
            guard let day = row.day else { return false }
            return window.contains(Calendar.current.startOfDay(for: day))
                && !row.isPartial
                && row.energyKcal != nil
        }
    }

    /// Days in the recent window with anything logged, partial included —
    /// coverage is about logging adherence, so today counts.
    private var recentLoggedCount: Int {
        let rows = byDay
        return recentDates.filter { rows[$0]?.energyKcal != nil }.count
    }

    private func average(_ field: (DailyNutrition) -> Double?) -> Double? {
        let values = averagedRows.compactMap(field)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private var avgEnergy: Double? { average(\.energyKcal) }
    private var avgCarbs: Double? { average(\.carbsG) }
    private var avgProtein: Double? { average(\.proteinG) }
    private var avgFat: Double? { average(\.fatG) }
    private var avgFiber: Double? { average(\.fiberG) }

    private var proteinPerKg: Double? {
        guard let avgProtein, let bodyMassKg, bodyMassKg > 0 else { return nil }
        return avgProtein / bodyMassKg
    }

    /// Every app that wrote a dietary entry in the window. Worth showing: it
    /// names the writer when two food apps disagree.
    private var sources: [String] {
        Set(days.flatMap { $0.sources ?? [] }).sorted()
    }

    private var avgEntriesPerLoggedDay: Double? {
        let counts = loggedDays.compactMap(\.entryCount)
        guard !counts.isEmpty else { return nil }
        return Double(counts.reduce(0, +)) / Double(counts.count)
    }

    private static func dates(back count: Int) -> [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<count).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }

    // MARK: - Content

    private var content: some View {
        ScrollView {
            VStack(spacing: LB.Space.md) {
                averagesTiles
                macroCard
                energyCard
                loggingCard
                Text("Intake comes from whichever app writes food to Apple Health, and self-reported logging typically runs low. Today is excluded from averages until the day is complete.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, LB.Space.xs)
            }
            .padding(.horizontal, LB.Space.lg)
            .padding(.vertical, LB.Space.md)
        }
    }

    // MARK: - Averages

    private var averagesTiles: some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            LBSectionHeader(title: "Last \(Self.recentDays) days")
            LBTileRow {
                LBTrendTile(value: avgEnergy.map { formatInt($0) } ?? "—", label: "kcal/day")
                LBTrendTile(value: avgProtein.map { formatInt($0) } ?? "—", label: "g protein")
                LBTrendTile(
                    value: proteinPerKg.map { $0.formatted(decimals: 1) } ?? "—",
                    // The same in every language, so not a catalog key.
                    label: "g/kg" as String
                )
            }
            if proteinPerKg == nil, avgProtein != nil {
                Text("Protein per kilo needs a recent weight in Apple Health.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
                    .padding(.horizontal, LB.Space.xs)
            }
        }
    }

    // MARK: - Macro split

    private var macroCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            LBSectionHeader(title: "Macros per day")
            if let carbs = avgCarbs, let protein = avgProtein, let fat = avgFat {
                // Shares are computed from grams via 4/4/9 kcal, not from
                // energy_kcal — that column also carries alcohol and rounding
                // from the logging app, so the two don't reconcile exactly.
                let kcal = [carbs * 4, protein * 4, fat * 9]
                let total = kcal.reduce(0, +)
                macroBar(shares: total > 0 ? kcal.map { $0 / total } : [0, 0, 0])
                    // The rows under it say the same in words.
                    .accessibilityHidden(true)
                VStack(spacing: LB.Space.sm) {
                    macroRow(label: String(localized: "Carbs", comment: "Carbohydrates in food, kept short."),
                             grams: carbs, share: total > 0 ? kcal[0] / total : nil, color: LB.amber)
                    macroRow(label: String(localized: "Protein"),
                             grams: protein, share: total > 0 ? kcal[1] / total : nil, color: LB.blue)
                    macroRow(label: String(localized: "Fat", comment: "Fat in food, one of the macronutrients."),
                             grams: fat, share: total > 0 ? kcal[2] / total : nil, color: LB.violet)
                    if let avgFiber {
                        macroRow(label: String(localized: "Fiber", comment: "Dietary fiber in food."),
                                 grams: avgFiber, share: nil, color: LB.green)
                    }
                }
            } else {
                Text("No macro breakdown in the last \(Self.recentDays) complete days.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    private func macroBar(shares: [Double]) -> some View {
        let colors = [LB.amber, LB.blue, LB.violet]
        return GeometryReader { geo in
            HStack(spacing: LB.Space.xxs) {
                ForEach(Array(shares.enumerated()), id: \.offset) { index, share in
                    Capsule(style: .continuous)
                        .fill(colors[index])
                        .frame(width: max(0, geo.size.width * share - 2))
                }
            }
        }
        .frame(height: 10)
    }

    private func macroRow(label: String, grams: Double, share: Double?, color: Color) -> some View {
        HStack(spacing: LB.Space.sm) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
            Spacer()
            if let share {
                Text(share.formatted(.percent.precision(.fractionLength(0))))
                    .font(.lbMono(.value))
                    .foregroundStyle(LB.textTertiary)
            }
            Text(verbatim: "\(formatInt(grams)) g")
                .font(.lbMono(.value, .semibold))
                .foregroundStyle(LB.textPrimary)
                .frame(minWidth: 58, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Daily energy chart

    private var energyCard: some View {
        let rows = byDay
        let series = Self.dates(back: Self.chartDays).map { date in
            (date: date, row: rows[date])
        }
        let values = series.compactMap { $0.row?.energyKcal }
        let maxKcal = values.max() ?? 0

        return VStack(alignment: .leading, spacing: LB.Space.md) {
            HStack {
                LBSectionHeader(title: String(localized: "Daily energy", comment: "Title over a chart of the calories eaten each day."))
                Text("\(Self.chartDays) days")
                    .font(.lbMono(.caption))
                    .foregroundStyle(LB.textTertiary)
            }
            HStack(alignment: .bottom, spacing: LB.Space.xs) {
                ForEach(series, id: \.date) { entry in
                    energyBar(date: entry.date, row: entry.row, maxKcal: maxKcal)
                }
            }
            .lbCompactText()
            if let peak = values.max() {
                Text("Peak \(formatInt(peak)) kcal. Gaps are days with nothing logged — not days with nothing eaten.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
            }
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lbCard()
    }

    private func energyBar(date: Date, row: DailyNutrition?, maxKcal: Double) -> some View {
        let maxBarHeight: CGFloat = 96
        let kcal = row?.energyKcal
        // A partial day is drawn dimmed rather than hidden: the value is real,
        // it just isn't final.
        let fill: Color = kcal == nil
            ? LB.trackEmpty
            : (row?.isPartial == true ? LB.accentTint(0.45) : LB.accent)

        return VStack(spacing: LB.Space.xs) {
            UnevenRoundedRectangle(topLeadingRadius: LB.Radius.bar, topTrailingRadius: LB.Radius.bar)
                .fill(fill)
                .frame(height: kcal.map { value in
                    max(6, maxBarHeight * CGFloat(value) / CGFloat(max(maxKcal, 1)))
                } ?? 3)
            // Single-letter weekday labels under the bars.
            Text(date.formatted(.dateTime.weekday(.narrow)))
                .textCase(.uppercase)
                .font(.lbMono(.caption))
                .foregroundStyle(LB.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: date.formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(kcal.map { Text(verbatim: "\(formatInt($0)) kcal") }
            ?? Text("Nothing logged", comment: "Read aloud for a day in the chart of calories eaten: the food diary has nothing on it."))
    }

    // MARK: - Logging adherence

    private var loggingCard: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            LBSectionHeader(title: String(localized: "Logging", comment: "Title over figures on how regularly the athlete writes down what they eat."))
            LBTileRow {
                LBTrendTile(
                    value: "\(recentLoggedCount)/\(Self.recentDays)",
                    label: "Days logged",
                    valueColor: recentLoggedCount == Self.recentDays ? LB.green : LB.textPrimary
                )
                LBTrendTile(value: "\(loggedDays.count)/\(Self.windowDays)", label: "Last 4 wks")
                LBTrendTile(
                    value: avgEntriesPerLoggedDay.map { $0.formatted(decimals: 1) } ?? "—",
                    label: String(localized: "Entries/day", comment: "Label under a number: food diary entries per day, on average.")
                )
            }
            if !sources.isEmpty {
                Text("Logged in \(sources.formatted(.list(type: .and))).",
                     comment: "Which apps the food entries were written in. The placeholder is a list of app names.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textTertiary)
                    .padding(.horizontal, LB.Space.xs)
            }
        }
    }

    // MARK: - Empty & error states
    //
    // An empty result must never be phrased as a fact about the athlete's
    // eating: HealthKit returns nothing at all for a *denied* dietary read, so
    // "no data" and "permission not granted" look identical from here.

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No intake synced yet", systemImage: "fork.knife")
        } description: {
            Text("Loopback reads food from Apple Health — log meals in your usual app. If you already do, check that Health is sharing Nutrition with Loopback: a denied permission looks exactly like an empty diary from here.")
        } actions: {
            Button {
                Task { await syncNow() }
            } label: {
                HStack(spacing: LB.Space.sm) {
                    if isSyncing {
                        ProgressView().tint(LB.accent)
                    }
                    Text(isSyncing ? "Syncing…" : "Check access & sync")
                        .font(.lbBody(.body, .semibold))
                        .foregroundStyle(LB.accent)
                }
                .padding(.horizontal, LB.Space.xl)
                .padding(.vertical, LB.Space.sm)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .fill(LB.accentTint())
                )
            }
            .buttonStyle(.plain)
            .disabled(isSyncing)
        }
    }

    private var errorCard: some View {
        VStack(spacing: LB.Space.md) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28))
                .foregroundStyle(LB.textTertiary)
            Text("Couldn't load intake")
                .font(.lbDisplay(.subheadline, .semibold))
                .foregroundStyle(LB.textPrimary)
            Text("Check your connection to the training server and try again.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await load() }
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

    // MARK: - Formatting

    private func formatInt(_ value: Double) -> String {
        String(Int(value.rounded()))
    }

    /// "yyyy-MM-dd" for the query bounds, fixed-locale so a non-Gregorian
    /// device calendar can't reshape the string the server parses.
    private static let wireFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
