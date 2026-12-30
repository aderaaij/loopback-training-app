//
//  WithoutServerViews.swift
//  OpenHealthSync
//
//  The screens of the mode: the first screen, which offers its way in beside
//  a server's, its card on the Training tab, its page in Settings, the
//  briefing for the coach, the page that takes the plan that comes back, and
//  the card that hands a run to the coach. The texts for the coach
//  themselves are English
//  (`PlanBriefing`, `RunBriefing`, `PlanFile`'s sentences); what the athlete
//  reads around them is in the catalog.
//

import SwiftUI

// MARK: - The way in

/// The first screen of a phone that is signed in nowhere: with a server, or
/// without one. The sign-in screen is a step in from here, and a phone that
/// knows a server already opens on it, with this screen a step back.
struct WaysIn: View {
    var session: SessionStore
    /// A sign-in link the system opened the app with. The sign-in screen
    /// takes it over; this screen only steps aside for it.
    @Binding var incomingLink: PairingLink?

    enum Step: Hashable { case signIn }

    @State private var path: [Step]
    @State private var isWorking = false
    @State private var failure: String?

    init(session: SessionStore, incomingLink: Binding<PairingLink?>) {
        self.session = session
        self._incomingLink = incomingLink
        let atSignIn = Self.startsAtSignIn(
            serverURL: session.serverURL,
            hasLink: incomingLink.wrappedValue != nil
        )
        _path = State(initialValue: atSignIn ? [.signIn] : [])
    }

    /// Whether the phone opens on the sign-in screen: it was signed in to a
    /// server before, whose address waits in the form, or a sign-in link
    /// opened the app. The phone's own address is no server to return to.
    nonisolated static func startsAtSignIn(serverURL: String, hasLink: Bool) -> Bool {
        hasLink || (!serverURL.isEmpty && !WithoutServer.isAddress(serverURL))
    }

    var body: some View {
        NavigationStack(path: $path) {
            // Laid out over the screen where it fits, the two ways in at
            // its foot; a page to scroll where it doesn't, as with large
            // text.
            ViewThatFits(in: .vertical) {
                VStack(spacing: LB.Space.xl) {
                    Spacer(minLength: 0)
                    header
                    Spacer(minLength: 0)
                    ways
                    links
                }
                .lbScreenEdge()
                .padding(.vertical, LB.Space.xl)

                LBScrollPage {
                    VStack(spacing: LB.Space.xl) {
                        header
                        ways
                        links
                    }
                    .lbScreenEdge()
                    .padding(.vertical, LB.Space.xl)
                }
            }
            .lbScreen()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Step.self) { _ in
                LoginView(session: session, incomingLink: $incomingLink)
            }
        }
        // A link that arrives while this screen is up is for the sign-in
        // screen, which asks before it connects.
        .onChange(of: incomingLink) { _, link in
            if link != nil, path.isEmpty { path = [.signIn] }
        }
    }

    private var header: some View {
        VStack(spacing: LB.Space.md) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .foregroundStyle(LB.accent)
                .frame(width: 108)
            Text(verbatim: "Loopback")
                .font(.lbDisplay(.headline, .semibold))
                .tracking(-0.4)
                .foregroundStyle(LB.textPrimary)
            Text("Training plans from your AI assistant, on your Apple Watch.")
                .font(.lbBody(.body))
                .multilineTextAlignment(.center)
                .foregroundStyle(LB.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.xl)
    }

    private var ways: some View {
        VStack(spacing: LB.Space.md) {
            way(
                "Set Up with a Server",
                words: "Your plan and your runs are kept on a Loopback Server that you host yourself. Your assistant reads your runs there and writes the plan, with nothing to copy and paste.",
                isRecommended: true
            ) {
                path = [.signIn]
            }

            way(
                "Try Without a Server",
                words: "Your plan is kept on this iPhone. You take your running to Claude, ChatGPT or another assistant yourself and bring the plan back, by copy and paste. You can connect a server later.",
                isWorking: isWorking
            ) {
                Task { await begin() }
            }

            if let failure {
                Text(verbatim: failure)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The guide to setting up a server, for whoever wants to see what the
    /// recommended way takes before choosing it. And the privacy policy,
    /// within reach before anything is read or shared: the way without a
    /// server never passes the sign-in screen, which has both too.
    private var links: some View {
        VStack(spacing: LB.Space.md) {
            SetupGuideLink()
            Link(destination: SiteLinks.privacy) {
                Text("Privacy Policy")
                    .font(.lbBody(.secondary))
            }
            .tint(LB.textSecondary)
        }
    }

    /// One of the two ways in: a card to tap. The mark of the recommended
    /// one has a line to itself, since beside the title it has no room in
    /// every language and text size.
    private func way(
        _ title: LocalizedStringKey,
        words: LocalizedStringKey,
        isRecommended: Bool = false,
        isWorking: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: LB.Space.sm) {
                if isRecommended {
                    LBStatusChip(text: "Recommended", color: LB.accent)
                }
                HStack(alignment: .firstTextBaseline, spacing: LB.Space.sm) {
                    Text(title)
                        .font(.lbDisplay(.subheadline, .semibold))
                        .foregroundStyle(LB.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                            .tint(LB.accent)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.lbBody(.secondary, .semibold))
                            .foregroundStyle(LB.textTertiary)
                            .accessibilityHidden(true)
                    }
                }
                Text(words)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LB.Space.lg)
            .lbCard(border: isRecommended ? LB.accent.opacity(0.3) : LB.line)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(self.isWorking)
    }

    private func begin() async {
        isWorking = true
        failure = nil
        defer { isWorking = false }
        do {
            try await session.applyManualToken(serverURL: WithoutServer.address, token: WithoutServer.token)
        } catch {
            failure = error.localizedDescription
        }
    }
}

// MARK: - What the screens share

/// The weeks in a text for the coach are the ones the athlete sees in the
/// app's calendar: the day chosen under Settings → Training, which is not
/// always the day the phone's region starts a week on.
private enum BriefingWeeks {
    static let storageKey = "weekStartsOnMonday"

    static func calendar(mondayFirst: Bool) -> Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = mondayFirst ? 2 : 1
        return calendar
    }
}

extension WithoutServer {
    /// What the athlete needs from their coach now. Nil when the phone's
    /// file can't be read.
    @MainActor
    static func need(calendar: Calendar, now: Date = Date()) async -> PlanBriefing.Need? {
        guard let kept = try? await store.read() else { return nil }
        return PlanBriefing(id: "", today: now, workouts: [], kept: kept, since: nil, calendar: calendar)
            .need(calendar: calendar)
    }
}

/// A text for the coach, folded until the athlete wants to read it: what
/// goes out is theirs to see first.
private struct BriefingText: View {
    let text: String
    /// The lines shown before it is opened.
    let linesShown: Int

    @State private var showsAll = false

    /// Folded, the text fades out where it is cut. Its first lines can end
    /// on a whole paragraph, which then reads as all there is.
    private var fades: Bool {
        !showsAll && text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count > linesShown
    }

    var body: some View {
        Text(verbatim: text)
            .font(.lbMono(.caption))
            .foregroundStyle(LB.textPrimary)
            .lineLimit(showsAll ? nil : linesShown)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: fades ? 0.55 : 1),
                        .init(color: fades ? .clear : .black, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .padding(LB.Space.md)
            .lbCard(fill: LB.surfaceSunken, radius: LB.Radius.inner)
            .textSelection(.enabled)

        Button {
            showsAll.toggle()
        } label: {
            Group {
                if showsAll {
                    Text("Show Less", comment: "Button under a long text that was opened: folds it again.")
                } else {
                    Text("Read It All", comment: "Button under a long text of which only the first lines show: opens all of it.")
                }
            }
            .font(.lbBody(.secondary, .semibold))
            .foregroundStyle(LB.accent)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - On the Training tab

/// On the Training tab while the phone is its own server: what the athlete
/// needs from their coach now, and the two steps of getting it.
struct CoachCard: View {
    @Environment(WorkoutScheduleManager.self) private var scheduleManager: WorkoutScheduleManager?
    @AppStorage(BriefingWeeks.storageKey) private var weekStartsOnMonday = true

    @State private var need: PlanBriefing.Need?
    @State private var showing: Page?

    private enum Page: String, Identifiable {
        case briefing, paste
        var id: String { rawValue }
    }

    /// A plan to ask for, or sessions that run out: the card asks for
    /// something. Otherwise it only stands by.
    private var asks: Bool {
        switch need {
        case .plan, .nextWeeks: true
        default: false
        }
    }

    private var title: String {
        switch need {
        case .plan:
            String(localized: "Get a plan for your watch")
        case .nextWeeks:
            String(localized: "Time for your next weeks")
        default:
            String(localized: "Your coach", comment: "Title of a card: the AI assistant the athlete takes their training to.")
        }
    }

    private var words: String {
        switch need {
        case .plan:
            String(localized: "Take what Loopback knows of your running to your assistant, and bring back the plan it writes.")
        case .nextWeeks(let last?):
            String(localized: "Your sessions run out on \(Self.day(last)). Update your coach to get the next ones.")
        case .nextWeeks(nil):
            String(localized: "You have no sessions left. Update your coach to get the next ones.")
        case .nothing(let last?):
            String(localized: "You have sessions until \(Self.day(last)). Update your coach whenever something changes.")
        default:
            String(localized: "Update your coach whenever something changes.")
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LB.Space.md) {
            VStack(alignment: .leading, spacing: LB.Space.xs) {
                Text(verbatim: title)
                    .font(.lbDisplay(.subheadline, .semibold))
                    .foregroundStyle(LB.textPrimary)
                Text(verbatim: words)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Two buttons don't fit beside each other in every language or
            // text size.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: asks ? LB.Space.sm : LB.Space.xl) { buttons }
                VStack(alignment: .leading, spacing: LB.Space.sm) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(LB.Space.lg)
        .lbCard(border: asks ? LB.accent.opacity(0.3) : LB.line)
        .task(id: scheduleManager?.activePlan?.id) { await load() }
        .sheet(item: $showing, onDismiss: { Task { await load() } }) { page in
            NavigationStack {
                Group {
                    switch page {
                    case .briefing: PlanBriefingView()
                    case .paste: PlanImportView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showing = nil }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button {
            showing = .briefing
        } label: {
            label(systemImage: "text.bubble") {
                if case .plan = need { Text("Ask for a Plan") } else { Text("Update Your Coach") }
            }
        }
        .buttonStyle(.plain)

        Button {
            showing = .paste
        } label: {
            label(systemImage: "doc.on.clipboard") { Text("Paste a Plan") }
        }
        .buttonStyle(.plain)
    }

    /// A button to press while the card asks for something, and a line to
    /// tap while it only stands by: it is on the Training tab every day.
    @ViewBuilder
    private func label(systemImage: String, @ViewBuilder text: () -> some View) -> some View {
        let words = HStack(spacing: LB.Space.sm) {
            Image(systemName: systemImage)
            text()
                .lineLimit(1)
        }
        .foregroundStyle(LB.accent)
        if asks {
            words
                .font(.lbBody(.body, .semibold))
                .padding(.horizontal, LB.Space.lg)
                .padding(.vertical, LB.Space.sm)
                .background(
                    RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                        .fill(LB.accentTint())
                )
        } else {
            words
                .font(.lbBody(.secondary, .semibold))
                .padding(.vertical, LB.Space.xs)
                .contentShape(Rectangle())
        }
    }

    private func load() async {
        need = await WithoutServer.need(calendar: BriefingWeeks.calendar(mondayFirst: weekStartsOnMonday))
    }
}

// MARK: - In Settings

/// In Settings, where Account and Sync are with a server.
struct WithoutServerSettingsRow: View {
    let onSignOut: () -> Void

    var body: some View {
        NavigationLink {
            WithoutServerSettingsView(onSignOut: onSignOut)
        } label: {
            PreferenceRow(
                systemImage: "iphone",
                tint: LB.accent,
                title: "Without a Server",
                subtitle: String(localized: "Your coach, your plan & signing out")
            )
        }
    }
}

struct WithoutServerSettingsView: View {
    let onSignOut: () -> Void

    @AppStorage(BriefingWeeks.storageKey) private var weekStartsOnMonday = true
    @State private var need: PlanBriefing.Need?
    @State private var confirming = false

    var body: some View {
        Form {
            LBSection {
                NavigationLink {
                    PlanBriefingView()
                } label: {
                    if case .plan = need { Text("Ask for a Plan") } else { Text("Update Your Coach") }
                }
                NavigationLink {
                    PlanImportView()
                } label: {
                    Text("Paste a Plan")
                }
            } header: {
                Text("Your coach", comment: "Header in Settings: the AI assistant the athlete takes their training to.")
            } footer: {
                Text("Loopback has no coach of its own. You take a briefing to Claude, ChatGPT or another assistant, and paste the plan it writes back in here. Which app that is, you choose under Training.")
            }

            LBSection {
                Button("Sign Out", role: .destructive) {
                    confirming = true
                }
                .confirmationDialog(
                    "Sign out and delete your plan?",
                    isPresented: $confirming,
                    titleVisibility: .visible
                ) {
                    Button("Sign Out and Delete", role: .destructive) { onSignOut() }
                } message: {
                    Text("Your plan and what you told Loopback are deleted from this iPhone. Your runs stay in Apple Health.")
                }
            } header: {
                Text("On this iPhone")
            } footer: {
                Text("Your plan, what you told Loopback and what became of your sessions are kept on this iPhone and nowhere else.")
            }

            LBSection {
                SiteLinkRow.setupGuide
            } header: {
                Text(verbatim: "Loopback Server")
            } footer: {
                Text("To move to a Loopback Server, sign out here and sign in there: your runs reach it from Apple Health, your plan does not.")
            }
        }
        .lbList()
        .navigationTitle("Without a Server")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            need = await WithoutServer.need(calendar: BriefingWeeks.calendar(mondayFirst: weekStartsOnMonday))
        }
    }
}

// MARK: - A briefing for the coach

/// What the athlete takes to their assistant to get a plan, or to go on
/// with the one they have (`PlanBriefing`). The plan that comes back goes in
/// by Paste a Plan.
struct PlanBriefingView: View {
    @Environment(WorkoutManager.self) private var workoutManager: WorkoutManager?
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @AppStorage(BriefingWeeks.storageKey) private var weekStartsOnMonday = true

    /// One for as long as the page is open: what is read is what is copied.
    @State private var id = PlanBriefing.newID()
    @State private var kept: PhoneStore.Contents?
    /// The heart rate and the effort of the runs that are listed one by one.
    @State private var figures: [UUID: RunFigures] = [:]
    @State private var failure: String?

    private var briefing: PlanBriefing? {
        guard let kept else { return nil }
        return PlanBriefing(
            id: id, today: Date(), workouts: workoutManager?.allWorkouts ?? [], kept: kept, figures: figures,
            since: WorkoutHistoryWindow.current.startDate(), calendar: calendar
        )
    }

    private var calendar: Calendar { BriefingWeeks.calendar(mondayFirst: weekStartsOnMonday) }

    var body: some View {
        let briefing = briefing
        let isUpdate = briefing?.isUpdate(calendar: calendar) ?? false
        let text = briefing?.text(
            miles: units == .imperial, calendar: calendar,
            // The athlete's own language, also when the app has no
            // translation for it.
            language: RunBriefing.language(of: Locale(identifier: Locale.preferredLanguages.first ?? "en"))
        )
        LBScrollPage {
            VStack(alignment: .leading, spacing: LB.Space.md) {
                if let text {
                    LBDetailSection(
                        title: "For Your Coach",
                        trailing: String(localized: "\(text.count) characters", comment: "How long a text is, beside its heading. The placeholder is a number in the thousands.")
                    ) {
                        VStack(alignment: .leading, spacing: LB.Space.md) {
                            Group {
                                if isUpdate {
                                    Text("Your plan as it stands, what became of its sessions and your running from Apple Health. Paste it into a chat with your assistant: the one that wrote the plan, or a new one. If it sends a plan, copy that and bring it back with Paste a Plan. Your plan then goes on with the new sessions.")
                                } else {
                                    Text("What you told Loopback and your running from Apple Health, with the format of the plan to send back. Paste it into a chat with your assistant and answer its questions. Then copy the plan it writes, and bring it back with Paste a Plan.")
                                }
                            }
                            .font(.lbBody(.body))
                            .foregroundStyle(LB.textBright)
                            .lineSpacing(LB.Space.xs)
                            .fixedSize(horizontal: false, vertical: true)

                            BriefingText(text: text, linesShown: 12)

                            CoachHandOver(text: text, canShare: true)

                            Text("It is in English, which your assistant reads best, and asks to be answered in your language. Nothing leaves this iPhone until you copy or share it. What you paste goes to the company behind your assistant, under its terms.")
                                .font(.lbBody(.secondary))
                                .foregroundStyle(LB.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if let failure {
                    Text(verbatim: failure)
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textBright)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ProgressView()
                        .tint(LB.accent)
                        .frame(maxWidth: .infinity)
                        .padding(LB.Space.xl)
                }
            }
            .padding(LB.Space.lg)
        }
        .background(LB.bg)
        .navigationTitle(isUpdate ? Text("Update Your Coach") : Text("Ask for a Plan"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        // The Training tab reads them as it opens; this page can come first.
        if let workoutManager, workoutManager.allWorkouts.isEmpty { workoutManager.fetchAllRecentWorkouts() }
        // Before the text shows, which waits for the file: what is read is
        // what is copied. A week more than the weeks that are listed, since
        // those are counted from the start of a week.
        let listed = Calendar.current.date(byAdding: .weekOfYear, value: -(PlanBriefing.weeksOfRuns + 1), to: Date())
        figures = await RunFigures.read(since: listed ?? .distantPast, with: workoutManager?.extractor ?? WorkoutExtractor())
        do {
            kept = try await WithoutServer.store.read()
        } catch {
            failure = error.localizedDescription
        }
    }
}

// MARK: - The plan that comes back

struct PlanImportView: View {
    @Environment(WorkoutScheduleManager.self) private var scheduleManager: WorkoutScheduleManager?

    @State private var reading: PlanFile.Reading?
    /// What taking the plan that was read would do to the one the phone has.
    @State private var taking: PhoneStore.Taking?
    @State private var hasPasted = false
    @State private var isImporting = false
    @State private var imported = false
    @State private var failure: String?
    @State private var copied = false

    var body: some View {
        Form {
            LBSection {
                // Apple's own button: the phone doesn't ask whether Loopback
                // may read the clipboard, and nothing is read before the tap.
                PasteButton(payloadType: String.self) { texts in
                    read(texts.first ?? "")
                }
            } footer: {
                Text("Copy the plan your coach wrote, then paste it here. Nothing is kept until you import it.")
            }

            switch reading {
            case .plan(let file): accepted(file)
            case .refused(let problems): refused(problems)
            case nil: EmptyView()
            }
        }
        .lbList()
        .navigationTitle("Paste a Plan")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func read(_ text: String) {
        hasPasted = true
        imported = false
        copied = false
        failure = nil
        taking = nil
        reading = PlanFile.read(text)
        if case .plan(let file) = reading {
            Task { taking = try? await WithoutServer.taking(file) }
        }
    }

    // MARK: A plan the app can take

    @ViewBuilder
    private func accepted(_ file: PlanFile) -> some View {
        LBSection {
            row(Text("Plan", comment: "Label beside a training plan's name."), file.plan.name)
            row(Text("First day", comment: "Label beside the date a training plan starts."), Self.day(file.plan.start))
            if let end = file.plan.end {
                row(Text("Last day", comment: "Label beside the date a training plan ends."), Self.day(end))
            }
            if let taking {
                if taking.goesOn {
                    row(Text("New sessions"), String(taking.added))
                } else {
                    row(Text("Sessions"), String(taking.added))
                }
                if taking.replaced > 0 {
                    row(Text("In place of sessions to come", comment: "Label beside a number: how many planned sessions a new plan replaces."), String(taking.replaced))
                }
                if taking.leftOut > 0 {
                    row(Text("Left out, from before tomorrow", comment: "Label beside a number: sessions in a pasted plan that lie in the past and are not taken."), String(taking.leftOut))
                }
            }
        } header: {
            if taking?.goesOn == true {
                Text("Your plan goes on")
            } else {
                Text("A new plan")
            }
        } footer: {
            if let taking {
                if taking.goesOn {
                    Text("What you ran, skipped or missed stays as it is. The new sessions start tomorrow at the earliest.")
                } else if taking.replaced > 0 {
                    Text("It takes the place of the plan you have. What you ran of that one stays with it.")
                }
            }
        }

        LBSection {
            ForEach(file.sessions, id: \.id) { session in
                row(Text(verbatim: session.composition.displayName), session.date.formatted(date: .abbreviated, time: .shortened))
            }
        } header: {
            Text("Sessions")
        }

        if !file.notices.isEmpty {
            LBSection {
                ForEach(Array(file.notices.enumerated()), id: \.offset) { _, notice in
                    Text(verbatim: Self.words(for: notice))
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)
                }
            } header: {
                Text("Worth a look", comment: "Header above remarks about a pasted plan that was accepted: things the athlete may want to check.")
            }
        }

        LBSection {
            Button {
                Task { await take(file) }
            } label: {
                if isImporting {
                    Text("Importing…")
                } else if imported {
                    Text("Imported")
                } else {
                    Text("Import This Plan")
                }
            }
            .disabled(isImporting || imported)

            if let failure {
                Text(verbatim: failure)
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
            }
        } footer: {
            if imported {
                Text("The sessions go on your watch now.")
            } else {
                Text("Nothing changes until you import it.")
            }
        }
    }

    private func take(_ file: PlanFile) async {
        isImporting = true
        defer { isImporting = false }
        do {
            try await WithoutServer.take(file)
            imported = true
            Haptics.done()
            await scheduleManager?.refreshFromServer()
            await scheduleManager?.loadActivePlan()
            await scheduleManager?.loadAllPlans()
        } catch {
            failure = error.localizedDescription
        }
    }

    /// A day as a plan file writes it, as the phone writes one.
    private static func day(_ text: String) -> String {
        ScheduleDay.date(from: text)?.formatted(date: .abbreviated, time: .omitted) ?? text
    }

    static func words(for notice: PlanFile.Notice) -> String {
        switch notice {
        case .beforeToday(let session, let on):
            String(localized: "“\(session)” is on \(day(on)), which has passed.")
        case .secondSession(let session, let on):
            String(localized: "“\(session)” is a second session on \(day(on)).")
        case .longName(let session, _):
            String(localized: "“\(session)” is a long name: the watch shows about 24 characters of it.")
        case .leftOut(let field):
            String(localized: "The plan has something Loopback doesn't know, “\(field)”. It was left out.")
        }
    }

    // MARK: One it can't

    @ViewBuilder
    private func refused(_ problems: [PlanFile.Problem]) -> some View {
        let forCoach = problems.filter(\.isForCoach)
        LBSection {
            ForEach(Array(problems.filter { !$0.isForCoach }.enumerated()), id: \.offset) { _, problem in
                // The copying went wrong, which is the athlete's to do again.
                if problem.kind == .cutOff {
                    Text("The plan stops halfway. Wait until your coach has finished writing, then copy it again.")
                } else {
                    Text("There is no plan in what you pasted. Copy the plan your coach wrote, all of it, and paste again.")
                }
            }
            if !forCoach.isEmpty {
                Text("Loopback couldn't read this plan. Your coach can put it right: copy the list below into the same chat, and it sends the whole plan again.")
            }
        } header: {
            Text("Not imported")
        } footer: {
            Text("Nothing was kept.")
        }

        if !forCoach.isEmpty {
            LBSection {
                ForEach(Array(forCoach.enumerated()), id: \.offset) { _, problem in
                    Text(verbatim: problem.text)
                        .font(.lbMono(.caption))
                        .foregroundStyle(LB.textSecondary)
                }
                Button {
                    UIPasteboard.general.string = PlanFile.reply(to: problems)
                    Haptics.done()
                    copied = true
                } label: {
                    if copied {
                        Text("Copied", comment: "On a button, for a moment after it copied a text to the clipboard.")
                    } else {
                        Text("Copy for Your Coach")
                    }
                }
            } header: {
                Text("For your coach", comment: "Header above a list of faults in a plan, written for the AI assistant that made it.")
            } footer: {
                Text("In English, as your coach reads it.")
            }
        }
    }

    private func row(_ name: Text, _ value: String) -> some View {
        HStack {
            name
            Spacer()
            Text(verbatim: value)
                .foregroundStyle(LB.textSecondary)
        }
    }
}

// MARK: - A run for the coach

/// On a run's page while the phone is its own server, where the coach's
/// analysis is with one. No coach can look the run up here, so the athlete
/// takes it along as a text (`RunBriefing`), and the answer stays in that
/// chat.
struct RunBriefingCard: View {
    let summary: WorkoutSummary
    let detailed: DetailedWorkout?
    let heartRate: HeartRateProfile?
    let intervals: IntervalResults?
    let context: WorkoutContext?
    var workoutManager: WorkoutManager

    @Environment(\.hasServer) private var hasServer
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @AppStorage(BriefingWeeks.storageKey) private var weekStartsOnMonday = true

    private var text: String {
        let miles = units == .imperial
        let calendar = BriefingWeeks.calendar(mondayFirst: weekStartsOnMonday)
        return RunBriefing(
            summary: summary, detailed: detailed, heartRate: heartRate, intervals: intervals,
            context: context, workouts: workoutManager.allWorkouts, miles: miles, calendar: calendar
        ).text(
            miles: miles, calendar: calendar,
            // The athlete's own language, also when the app has no
            // translation for it.
            language: RunBriefing.language(of: Locale(identifier: Locale.preferredLanguages.first ?? "en"))
        )
    }

    var body: some View {
        if !hasServer, summary.activityType == "running" {
            let text = text
            LBDetailSection(
                title: "Ask Your Coach",
                trailing: String(localized: "\(text.count) characters", comment: "How long a text is, beside its heading. The placeholder is a number in the thousands.")
            ) {
                VStack(alignment: .leading, spacing: LB.Space.md) {
                    Text("Your coach can't look this run up, so the question takes it along: its figures, its splits and the session it was. In English, which your assistant reads best. Nothing leaves this iPhone until you copy or share it.")
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textBright)
                        .lineSpacing(LB.Space.xs)
                        .fixedSize(horizontal: false, vertical: true)

                    // Past the run's totals, so that the list under them shows.
                    BriefingText(text: text, linesShown: 8)

                    CoachHandOver(text: text, canShare: true)
                }
            }
        }
    }
}
