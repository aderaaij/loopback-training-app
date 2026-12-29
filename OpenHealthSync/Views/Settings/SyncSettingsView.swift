//
//  SyncSettingsView.swift
//  OpenHealthSync
//
//  What the athlete shares with their coach, per domain, plus the history
//  re-upload and the fallback server route.
//
//  Each domain row carries two independent things: the toggle is *intent*, and
//  the caption under it is *evidence* — whether that domain has actually
//  produced a sample. They're separate because iOS won't tell us whether read
//  access was granted (see DataDomains), so an empty domain can mean withheld
//  permission or simply nothing recorded. The row suggests looking, and never
//  asserts which one it is.
//

import SwiftUI

struct SyncSettingsView: View {
    var session: SessionStore
    let healthMetricsSyncer: HealthMetricsSyncer

    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue
    @AppStorage("trainingAPIAlternativeURL") private var alternativeURLText: String = ""
    /// The fallback address while it is being typed. It takes effect once the
    /// athlete is done with the field.
    @State private var alternativeURLDraft = ""
    @FocusState private var isEditingAlternativeURL: Bool
    @AppStorage(WorkoutHistoryWindow.storageKey) private var workoutHistory: WorkoutHistoryWindow = .standard
    /// Has the count of the workouts sent, which moves while they go.
    @Environment(WorkoutManager.self) private var workoutManager

    private var domains: DataDomains { DataDomains(rawValue: domainsRaw).union(.required) }

    /// Newest sample per domain. Absent key = nothing found.
    @State private var lastSeen: [DataDomains: Date] = [:]
    /// Until the first probe returns, "no data" is indistinguishable from "not
    /// looked yet", and only the latter is worth staying quiet about.
    @State private var evidenceLoaded = false
    /// The domains of which Apple Health shares only the recent part.
    @State private var historyNotices: [DataDomains: HealthHistoryLimits.Notice] = [:]
    /// How the sleep upload has been going. Read from the syncer, which
    /// rewrites it on every sync, in the background as well.
    @State private var sleepStatus = SleepSyncStatus()

    private enum BackfillState: Equatable {
        case idle
        case running
        /// `nutritionDays` is nil when the nutrition leg failed while sleep and
        /// metrics landed — reported rather than hidden, since the two halves
        /// succeed independently.
        case done(stored: Int, nutritionDays: Int?)
        case failed
    }

    @State private var backfillState: BackfillState = .idle
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize

    /// Whether the server can say what has been arriving. The row that opens
    /// that page is there once it can, and never with an older server.
    private enum Coverage {
        case unknown, unavailable
        case loaded(DataCoverage)
        case failed
    }

    @State private var coverage: Coverage = .unknown

    private var sharesAnyHealthData: Bool {
        !domains.intersection([.recovery, .body, .activity, .nutrition]).isEmpty
    }

    var body: some View {
        Form {
            LBSection {
                ForEach(DataDomains.ordered, id: \.rawValue) { domain in
                    domainRow(domain)
                }
            } header: {
                Text("Shared with your coach")
            } footer: {
                Text("Your coach can only see — and only reason about — the data you share here. Turning something off stops it syncing and removes its tools from the coach; what's already on your server stays until you delete it there.")
            }

            if !historyNotices.isEmpty {
                LBSection {
                    Text(HealthHistoryNotice.howToShareAll)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("Older data", comment: "Header above a text on how to share data from further back in Apple Health than the app can read now.")
                }
            }

            dataReceivedSection

            LBSection {
                Picker("Workout history", selection: $workoutHistory) {
                    ForEach(WorkoutHistoryWindow.allCases) { window in
                        Text(window.label).tag(window)
                    }
                }
                uploadCountRow
            } header: {
                Text("Workouts")
            } footer: {
                Text("How far back Loopback reads your workouts from Apple Health, for the list in the app and for your server. Choosing a longer period uploads the older workouts once; with years of runs that takes a while and is best done on Wi-Fi. Choosing a shorter one removes nothing from your server.")
            }

            if sharesAnyHealthData {
                historySection
            }

            LBSection {
                TextField("Fallback URL (optional)", text: $alternativeURLDraft)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($isEditingAlternativeURL)
                    .onSubmit { applyAlternativeURL() }
                    .onChange(of: isEditingAlternativeURL) { _, isEditing in
                        if !isEditing { applyAlternativeURL() }
                    }
                if hasIncompleteAlternativeURL {
                    Text("This isn't a complete address, so it isn't used.", comment: "Under the field for the fallback server's address, once the athlete is done typing.")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.amber)
                }
            } header: {
                Text("Fallback Server")
            } footer: {
                Text("Second route to the same server — e.g. its LAN address when the primary URL goes through Tailscale. When the primary can't be reached, requests retry here automatically. Include the scheme, like http://192.168.1.20:8000.")
            }
        }
        .lbList()
        .navigationTitle(Text("Sync", comment: "Title of the settings page about what is synced, and its row in Settings. A noun, not a command."))
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadEvidence() }
        // The limit is changed in another app, so it is read again on the way back.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await loadHistoryNotices()
        }
        .task { await loadCoverage() }
        .task { sleepStatus = await healthMetricsSyncer.sleepSyncStatus() }
        // A sync started when the app came to the front may still be running
        // when this screen opens, so the line follows it rather than showing
        // what was true a moment ago.
        .onReceive(NotificationCenter.default.publisher(for: .sleepSyncStatusChanged)) { _ in
            Task { sleepStatus = await healthMetricsSyncer.sleepSyncStatus() }
        }
        // Also when the address was changed elsewhere, to its https one.
        .onChange(of: alternativeURLText, initial: true) { _, text in
            if !isEditingAlternativeURL { alternativeURLDraft = text }
        }
        .onDisappear { applyAlternativeURL() }
    }

    // MARK: - Fallback server

    private var hasIncompleteAlternativeURL: Bool {
        !isEditingAlternativeURL
            && !alternativeURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && SessionStore.fallbackURL(from: alternativeURLText) == nil
    }

    /// Keeps what was typed, as typed, and hands it to the live clients.
    /// `SessionStore` leaves out an address that isn't complete.
    private func applyAlternativeURL() {
        guard alternativeURLDraft != alternativeURLText else { return }
        alternativeURLText = alternativeURLDraft
        Task { await session.applyAlternativeURL() }
    }

    // MARK: - Workouts sent

    /// How many of the workouts in the period chosen above have gone. It is
    /// what this phone wrote down as it sent them, and the sentence says so:
    /// the server isn't asked, and after a reinstall the count starts over.
    /// Nothing while the workouts haven't been read, or there are none to go.
    @ViewBuilder
    private var uploadCountRow: some View {
        if let count = workoutManager.uploadCount, count.total > 0 {
            Text("This phone has sent \(count.sent) of \(count.total) workouts to your server.",
                 comment: "Under Settings → Sync, below the choice of how far back workouts are read. First placeholder: how many workouts this phone has sent so far. Second: how many there are to send in the chosen period; the plural goes by this one.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.numericText(value: Double(count.sent)))
                .animation(LB.Motion.settle, value: count)
        }
    }

    // MARK: - Data received

    @ViewBuilder
    private var dataReceivedSection: some View {
        switch coverage {
        case .unknown, .unavailable:
            EmptyView()
        case .loaded(let answer):
            dataReceivedRow(DataReceivedView(coverage: answer, load: session.dataCoverage))
        case .failed:
            dataReceivedRow(DataReceivedView(coverage: nil, failed: true, load: session.dataCoverage))
        }
    }

    private func dataReceivedRow(_ page: DataReceivedView) -> some View {
        LBSection {
            NavigationLink {
                page
            } label: {
                Text("Data received")
            }
        } footer: {
            Text("Which data has reached your server, and until when.")
        }
    }

    private func loadCoverage() async {
        do {
            coverage = try await session.dataCoverage().map(Coverage.loaded) ?? .unavailable
        } catch {
            guard !Task.isCancelled else { return }
            // An answer from a moment ago is better than none.
            if case .loaded = coverage { return }
            coverage = .failed
        }
    }

    // MARK: - Domain rows

    @ViewBuilder
    private func domainRow(_ domain: DataDomains) -> some View {
        VStack(alignment: .leading, spacing: LB.Space.sm) {
            HStack(spacing: LB.Space.md) {
                // The largest sizes need its room: beside it and the switch the
                // name of a kind of data broke in the middle of the word.
                if !textSize.isAccessibilitySize {
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .fill(domain.tint.opacity(0.16))
                        .frame(width: 36, height: 36)
                        .overlay(
                            Image(systemName: domain.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(domain.tint)
                        )
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: LB.Space.xs) {
                    Text(domain.title)
                        .font(.lbDisplay(.subheadline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                    Text(domain.subtitle)
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if domain.isRequired {
                    // No toggle: without workouts there is no training history,
                    // which is the whole app. Saying so is more honest than
                    // offering a switch that can't be flipped.
                    Text("Always", comment: "Shown in place of a switch on the one kind of data that is always shared with the coach.")
                        .font(.lbMono(.caption))
                        .tracking(0.8)
                        .foregroundStyle(LB.textTertiary)
                } else {
                    // No label: an empty title would be an empty entry in
                    // the string catalog.
                    Toggle(isOn: binding(for: domain)) { EmptyView() }
                        .labelsHidden()
                        .tint(domain.tint)
                }
            }

            if let note = evidenceNote(for: domain) {
                Text(note.text)
                    .font(.lbBody(.caption))
                    .foregroundStyle(note.isWarning ? LB.amber : LB.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                if note.isWarning {
                    Button("Open Apple Health") { openHealthApp() }
                        .font(.lbBody(.caption, .semibold))
                        .foregroundStyle(domain.tint)
                        .buttonStyle(.plain)
                }
            }

            // Not a warning: sharing only the recent part is a choice Apple
            // Health offers.
            if domains.contains(domain), let notice = historyNotices[domain] {
                Text(HealthHistoryNotice.text(notice))
                    .font(.lbBody(.caption))
                    .foregroundStyle(LB.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Sleep is the one recovery reading with its own upload, and the
            // one whose failures used to go unseen.
            if domain == .recovery, domains.contains(.recovery) {
                ForEach(sleepSyncNotes, id: \.text) { note in
                    Text(note.text)
                        .font(.lbBody(.caption))
                        .foregroundStyle(note.isWarning ? LB.amber : LB.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, LB.Space.xs)
    }

    /// When sleep last reached the server, and what went wrong if the newest
    /// attempt did not. Empty until the first sync has run.
    private var sleepSyncNotes: [EvidenceNote] {
        var notes: [EvidenceNote] = []
        if let synced = sleepStatus.lastSuccess {
            notes.append(EvidenceNote(
                text: String(
                    localized: "Sleep last synced \(synced.formatted(.relative(presentation: .named))).",
                    comment: "The placeholder is a time written out, as in “2 hours ago” or “yesterday”."
                ),
                isWarning: false
            ))
        }
        if let failure = sleepStatus.recentFailure {
            notes.append(EvidenceNote(
                text: String(
                    localized: "Sleep sync failed \(failure.date.formatted(.relative(presentation: .named))): \(Self.sentence(failure.message))",
                    comment: "First placeholder: a time written out, as in “2 hours ago”. Second: the error's own message, a whole sentence with its full stop."
                ),
                isWarning: true
            ))
        } else if let failure = sleepStatus.lateFailure {
            // Recent nights are arriving; only the catch-up for readings that
            // came in days late is stuck, and the re-upload restarts it.
            notes.append(EvidenceNote(
                text: String(
                    localized: "Uploading older sleep readings failed \(failure.date.formatted(.relative(presentation: .named))): \(Self.sentence(failure.message)) Re-upload health history below to start that over.",
                    comment: "First placeholder: a time written out, as in “2 hours ago”. Second: the error's own message, a whole sentence with its full stop. “Re-upload health history” is the button further down the page."
                ),
                isWarning: true
            ))
        }
        return notes
    }

    /// An error's description with exactly one full stop at the end, since
    /// system messages come both ways.
    private static func sentence(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return "" }
        return ".!?".contains(last) ? trimmed : trimmed + "."
    }

    private func binding(for domain: DataDomains) -> Binding<Bool> {
        Binding(
            get: { domains.contains(domain) },
            set: { isOn in
                var next = domains
                if isOn { next.insert(domain) } else { next.remove(domain) }
                // The app root observes this key: it re-requests authorization
                // for anything newly shared, rebuilds the background observers,
                // and pushes the new set to the server.
                // Through `set`, which also notes that the athlete has
                // answered: switched on and off again is a choice too.
                DataConsent.set(next)
                if isOn {
                    // A domain just switched on has no evidence yet by
                    // definition; re-probe once HealthKit has been asked.
                    Task {
                        await loadEvidence()
                        await loadHistoryNotices()
                    }
                }
            }
        )
    }

    private struct EvidenceNote {
        let text: String
        let isWarning: Bool
    }

    /// The evidence line, or nil when there's nothing useful to say — a domain
    /// that isn't shared, or one we haven't probed yet.
    private func evidenceNote(for domain: DataDomains) -> EvidenceNote? {
        guard domains.contains(domain), evidenceLoaded else { return nil }

        if let date = lastSeen[domain] {
            return EvidenceNote(
                text: String(
                    localized: "Last reading \(date.formatted(.relative(presentation: .named))).",
                    comment: "Under a kind of health data: when its newest reading was taken. The placeholder is a time written out, as in “2 hours ago” or “yesterday”."
                ),
                isWarning: false
            )
        }

        // Deliberately hedged. HealthKit reports nothing for a withheld read
        // permission and nothing for a domain the athlete simply doesn't
        // record, and it will not tell us which this is.
        return EvidenceNote(
            text: String(
                localized: "No readings found. If you expected some, check Loopback under Apple Health → Sharing → Apps.",
                comment: "“Sharing” and “Apps” are screens in Apple's Health app: use the names it shows in your language."
            ),
            isWarning: true
        )
    }

    private func loadEvidence() async {
        let found = await healthMetricsSyncer.lastSampleDates(for: domains)
        lastSeen = found
        evidenceLoaded = true
    }

    private func loadHistoryNotices() async {
        historyNotices = await healthMetricsSyncer.historyNotices(for: domains)
    }

    private func openHealthApp() {
        // iOS offers no deep link into one app's health permissions, so this
        // lands on the Health app and the caption above says where to go.
        guard let url = URL(string: "x-apple-health://") else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - History

    private var historySection: some View {
        LBSection {
            Button {
                runBackfill()
            } label: {
                HStack {
                    Text(backfillState == .running ? "Uploading health history…" : "Re-upload health history")
                    Spacer()
                    if backfillState == .running {
                        ProgressView()
                    }
                }
            }
            .disabled(backfillState == .running)

            switch backfillState {
            case .done(let stored, let nutritionDays):
                Text(stored > 0
                     ? "Done — \(stored) new sleep samples stored and daily totals rebuilt."
                     : "Done — daily totals rebuilt; the server already had every sleep sample.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                // Only meaningful when nutrition is shared: with it off the
                // backfill skips that leg entirely, and nil means "not
                // attempted" rather than "failed".
                if domains.contains(.nutrition) {
                    if let nutritionDays {
                        Text(nutritionDays > 0
                             ? "Uploaded \(nutritionDays) days of logged food."
                             : "No food logged in Apple Health over that period — or Nutrition isn't shared with Loopback.")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.textSecondary)
                    } else {
                        Text("Nutrition couldn't be uploaded; everything else landed. Try again later.")
                            .font(.lbBody(.secondary))
                            .foregroundStyle(LB.amber)
                    }
                }
            case .failed:
                Text("Upload failed. Check the server connection and try again.")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.red)
            default:
                EmptyView()
            }
        } header: {
            Text("History")
        } footer: {
            Text("Re-reads the last 12 months of everything you share above and uploads it to your server, which rebuilds its records. Run this after switching a domain on to backfill its history. Safe to run repeatedly.")
        }
    }

    private func runBackfill() {
        backfillState = .running
        let domains = self.domains
        Task {
            do {
                let result = try await healthMetricsSyncer.backfillHealthHistory(domains: domains)
                backfillState = .done(
                    stored: result.sleepSamplesStored,
                    nutritionDays: result.nutritionDays
                )
                await loadEvidence()
            } catch {
                backfillState = .failed
            }
            sleepStatus = await healthMetricsSyncer.sleepSyncStatus()
        }
    }
}
