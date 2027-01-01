//
//  OpenHealthSyncApp.swift
//  OpenHealthSync
//
//  Created by Arden de Raaij on 13/03/2026.
//

import AppIntents
import SwiftUI
import SwiftData
import WorkoutKit
import os

@main
struct LoopbackApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var workoutManager: WorkoutManager
    @State private var scheduleManager: WorkoutScheduleManager
    @State private var shoeStore: ShoeStore
    @State private var setbackStore: SetbackStore
    @State private var walkingStore: WalkingStore
    @State private var timeAwayStore: TimeAwayStore
    @State private var missedDayStore: MissedDayStore
    @State private var fuelStore: FuelStore
    @State private var runCheckIns: RunCheckInStore
    @State private var analysisNudger: AnalysisNudger
    @State private var missedWorkoutDetector: MissedWorkoutDetector
    @State private var refreshRun = SharedRun()
    /// `startHealthPipeline` has synced Health once since the app started.
    @State private var didStartHealthPipeline = false
    /// One report of what is shared at a time, so that an older one can't
    /// arrive after a newer one.
    @State private var consentReports = SyncTurns()
    @State private var notificationManager: NotificationManager
    @State private var backgroundSyncManager: BackgroundSyncManager
    @State private var nextRunWidget: NextRunWidgetWriter
    @State private var runReminders: RunReminderScheduler
    @State private var session: SessionStore
    /// A QR-code link the system opened the app with while signed out, on
    /// its way to the sign-in screen.
    @State private var incomingPairingLink: PairingLink?
    @State private var showAlreadySignedIn = false

    @AppStorage("preferredRunTime") private var preferredRunTime: String = PreferredRunTime.morning.rawValue
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @AppStorage(WorkoutHistoryWindow.storageKey) private var workoutHistory: WorkoutHistoryWindow = .standard
    /// The athlete's intent. `migrateIfNeeded()` in `init` guarantees the key
    /// exists, so the default here is only a formality.
    @AppStorage(DataConsent.appStorageKey) private var domainsRaw: Int = DataDomains.required.rawValue

    /// Empty until the athlete picks or the account's choice is adopted.
    @AppStorage(DisplayUnits.storageKey) private var unitsRaw: String = ""

    @Environment(\.scenePhase) private var scenePhase

    private let apiClient: WorkoutAPIClient
    private let healthMetricsSyncer: HealthMetricsSyncer

    init() {
        // Establish data-sharing intent before anything can read it: on an
        // upgrade this carries the old single sync switch across, and on a
        // fresh install it sets the floor for onboarding to build on.
        DataConsent.migrateIfNeeded()

        // The colours have to be there before the first screen is drawn.
        LBThemeStore.shared.use(AppLook.stored())

        // Without a server, where that is offered. Before the credentials,
        // since a phone signed in there asks as it starts.
        if WithoutServer.isOffered { WithoutServer.register() }

        // Resolve the current credentials (migrating any legacy API key into the
        // Keychain) so the live clients are configured synchronously at launch.
        let creds = SessionStore.resolveCredentials()
        let alternativeURL = SessionStore.storedAlternativeURL?.absoluteString

        let client = WorkoutAPIClient(
            baseURL: creds.serverURL,
            alternativeURL: alternativeURL,
            apiKey: creds.token
        )
        self.apiClient = client

        let syncer = HealthMetricsSyncer(apiClient: client)
        self.healthMetricsSyncer = syncer

        // With its address from the start: a workout Health hands over as the
        // app comes up must not find a client that knows no server yet.
        let wm = WorkoutManager(apiClient: WorkoutAPIClient(
            baseURL: creds.serverURL,
            alternativeURL: alternativeURL,
            apiKey: creds.token
        ))
        let sm = WorkoutScheduleManager(apiClient: client)
        wm.scheduleManager = sm
        sm.workoutManager = wm
        let nm = NotificationManager()
        sm.notificationManager = nm
        _workoutManager = State(initialValue: wm)
        _scheduleManager = State(initialValue: sm)
        let shoes = ShoeStore(apiClient: client)
        _shoeStore = State(initialValue: shoes)
        let setbacks = SetbackStore(apiClient: client)
        _setbackStore = State(initialValue: setbacks)
        let walking = WalkingStore()
        _walkingStore = State(initialValue: walking)
        let timeAway = TimeAwayStore(apiClient: client)
        _timeAwayStore = State(initialValue: timeAway)
        let missedDays = MissedDayStore(apiClient: client)
        _missedDayStore = State(initialValue: missedDays)
        let fuel = FuelStore(apiClient: client)
        _fuelStore = State(initialValue: fuel)
        let checkIns = RunCheckInStore(apiClient: client)
        checkIns.scheduleManager = sm
        checkIns.workoutManager = wm
        checkIns.notificationManager = nm
        wm.runCheckIns = checkIns
        sm.runCheckIns = checkIns
        _runCheckIns = State(initialValue: checkIns)
        let nudger = AnalysisNudger(apiClient: client)
        nudger.notificationManager = nm
        wm.analysisNudger = nudger
        _analysisNudger = State(initialValue: nudger)
        _notificationManager = State(initialValue: nm)
        let backgroundSync = BackgroundSyncManager(
            workoutManager: wm,
            healthMetricsSyncer: syncer
        )
        _backgroundSyncManager = State(initialValue: backgroundSync)
        let store = SessionStore(apiClient: client, workoutManager: wm)
        _session = State(initialValue: store)
        // Here and not once a screen shows: iOS starts the app in the
        // background for a finished run, and then there is no screen.
        if store.isAuthenticated {
            backgroundSync.setUp(domains: DataConsent.current)
        }
        // Signed in to another account than the one before.
        store.onAccountChange = {
            wm.forgetAccount()
            // First: until the new account's plans are read, the widgets
            // and the run reminders go by what is written here.
            NextRunStore.clear()
            SameRouteStore.shared.clear()
            await sm.forgetAccount()
            shoes.reset()
            setbacks.reset()
            walking.reset()
            timeAway.reset()
            missedDays.reset()
            fuel.reset()
            checkIns.reset()
            nm.clearAll()
            sm.missedWorkouts?.missedWorkouts = []
            sm.missedWorkouts?.asking = nil
            WorkoutFeedback.deleteAll()
            // The nudge to ask for a first plan is about the goal the
            // previous account gave.
            UserDefaults.standard.removeObject(forKey: "onboardingSeededGoal")
            UserDefaults.standard.removeObject(forKey: "onboardingNudgeDismissed")
        }

        // The Home Screen widget shows what the schedule manager and the
        // shoe store know, so it is told when either has read anew.
        let widget = NextRunWidgetWriter()
        widget.scheduleManager = sm
        widget.shoeStore = shoes
        widget.isSignedIn = { [weak store] in store?.isAuthenticated ?? false }
        sm.nextRunWidget = widget
        _nextRunWidget = State(initialValue: widget)
        let reminders = RunReminderScheduler()
        reminders.scheduleManager = sm
        reminders.isSignedIn = { [weak store] in store?.isAuthenticated ?? false }
        sm.runReminders = reminders
        _runReminders = State(initialValue: reminders)
        let missed = MissedWorkoutDetector()
        missed.scheduleManager = sm
        missed.isSignedIn = { [weak store] in store?.isAuthenticated ?? false }
        missed.badge = .shared
        sm.missedWorkouts = missed
        nm.registerCategories()
        AppDelegate.missedWorkoutAnswers = MissedWorkoutAnswers(
            scheduleManager: sm, detector: missed, notifications: nm,
            isSignedIn: { [weak store] in store?.isAuthenticated ?? false }
        )
        _missedWorkoutDetector = State(initialValue: missed)
        // The watch app is handed the same snapshot.
        WatchLink.shared.start()

        // Siri and Shortcuts actions (Intents/) run outside any view, so the
        // environment can't hand them these: they ask for them by type.
        let dependencies = AppDependencyManager.shared
        dependencies.add(dependency: sm)
        dependencies.add(dependency: wm)
        dependencies.add(dependency: store)
        dependencies.add(dependency: setbacks)
        dependencies.add(dependency: fuel)
        dependencies.add(dependency: shoes)
    }

    var body: some Scene {
        WindowGroup {
            appRoot
                .environment(\.hasServer, !StandInServer.isAddress(session.serverURL))
                // The theme, and light or dark. The widgets and the watch
                // wear it too.
                .modifier(ThemedRoot { nextRunWidget.refreshLook() })
                // Links that open the app. Calendar events use the app's
                // URL scheme, which needs nothing beyond the app coming to
                // the front. The QR code in the server's dashboard is a link
                // on the app's site (`PairingLink`). Anyone can write such a
                // link, so one never replaces a session that exists: that
                // would point the phone, and what it syncs, at whatever
                // server the link names.
                .onOpenURL { url in
                    // A tap on the widget, or on the link of one of the
                    // app's Calendar events: it names a run, and can do no
                    // more than open that run's screen.
                    if let runId = SessionLink.runId(from: url) {
                        if session.isAuthenticated { scheduleManager.requestedRunId = runId }
                        return
                    }
                    guard let link = PairingLink(url: url) else { return }
                    if session.isAuthenticated {
                        showAlreadySignedIn = true
                    } else {
                        incomingPairingLink = link
                    }
                }
                // What the screens show of the session goes with it. What
                // the phone keeps for the account, unsent check-ins among
                // it, waits for its return and only goes when another
                // account signs in (`onAccountChange`).
                .onChange(of: session.isAuthenticated) { _, isAuthenticated in
                    refreshRun.reset()
                    if !isAuthenticated {
                        // Health data goes to the account it was agreed
                        // for, and to nobody after it.
                        backgroundSyncManager.tearDown()
                        runCheckIns.presented = nil
                        missedWorkoutDetector.asking = nil
                        notificationManager.clearAll()
                        workoutManager.requestedWorkoutId = nil
                    }
                    // At both ends: a sync cut off by the sign-out can still
                    // have left its failure behind.
                    scheduleManager.reset()
                    missedWorkoutDetector.missedWorkouts = []
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    // Whether this phone is new to the app, for the news of
                    // an update. Asked here and not as the app starts: it
                    // can be started unseen before the phone's first unlock,
                    // when its settings read as empty, and on a new install
                    // nobody has signed in before it is on screen.
                    WhatsNew.noteStart(usedBefore: SessionStore.hasSignedInBefore())
                    Task {
                        await session.restoreAfterUnlock()
                        // The server may have been updated since the app
                        // last asked, and the note on the Training tab goes
                        // by its answer. An update of the app needs no
                        // answer: the version kept from last time is held
                        // against the new build as it starts.
                        await session.refreshServerHealth()
                    }
                }
                .alert("Already signed in", isPresented: $showAlreadySignedIn) {
                    Button("OK", role: .cancel) {}
                } message: {
                    // Two whole sentences, so that no stand-in for a missing
                    // name has to fit after "signed in as" in every language.
                    if let name = session.accountName {
                        Text("This phone is signed in as \(name). To connect it to another server or account, sign out first, then scan the code again.")
                    } else {
                        Text("This phone is already signed in. To connect it to another server or account, sign out first, then scan the code again.")
                    }
                }
        }
        .modelContainer(for: WorkoutFeedback.self)
    }

    @ViewBuilder
    private var appRoot: some View {
        if !session.isAuthenticated {
            if WithoutServer.isOffered {
                // With a server or without one: the first screen offers
                // both, and the sign-in screen is a step in from it.
                WaysIn(session: session, incomingLink: $incomingPairingLink)
            } else {
                NavigationStack {
                    LoginView(session: session, incomingLink: $incomingPairingLink)
                }
            }
        } else if !hasCompletedOnboarding || session.asksWhatToShare {
            // First run after login: seed the coach's memory. Skippable, and
            // it owns the HealthKit prompt so the system sheet never covers
            // the intro (the post-login `.task` HK block is gated below).
            // An account that has a plan, or got past the questions before,
            // sees only the one about what to share, if it never chose.
            OnboardingView(
                apiClient: apiClient,
                healthMetricsSyncer: healthMetricsSyncer,
                sharingOnly: hasCompletedOnboarding,
                onFinished: { session.finishOnboarding() },
                startHealthPipeline: {
                    await startHealthPipeline()
                    // Workouts wait while what to share is not known.
                    await workoutManager.finishInterruptedUploads()
                }
            )
            .id(hasCompletedOnboarding)
            .onReceive(NotificationCenter.default.publisher(for: .trainingAPIUnauthorized)) { _ in
                session.handleUnauthorized()
            }
        } else {
            MainTabView(
                workoutManager: workoutManager,
                scheduleManager: scheduleManager,
                missedWorkoutDetector: missedWorkoutDetector,
                session: session,
                healthMetricsSyncer: healthMetricsSyncer,
                saysAlreadySignedIn: showAlreadySignedIn,
                onReconnect: { baseURL, token in
                    // Advanced: swap in a manually pasted token, then refresh.
                    try await session.applyManualToken(serverURL: baseURL, token: token)
                    await reloadAll()
                }
            )
            .modifier(EarlierDataQuestion(account: session.username) {
                Task {
                    await workoutManager.extractNewWorkouts()
                    try? await healthMetricsSyncer.syncMetrics()
                }
            })
            .environment(scheduleManager)
            .environment(workoutManager)
            .environment(shoeStore)
            .environment(setbackStore)
            .environment(walkingStore)
            .environment(timeAwayStore)
            .environment(missedDayStore)
            .environment(fuelStore)
            .environment(runCheckIns)
            .environment(session)
            // A session that just got a workout is no longer missed, and one
            // that lost its workout may be again.
            .onChange(of: scheduleManager.sessionLinks) { _, _ in
                Task { await detectAndNotify() }
            }
            // Checking in or dismissing takes a session off the list; the
            // notification that would ask about it goes with it.
            .onChange(of: missedWorkoutDetector.missedWorkouts) { _, _ in
                Task { await updateMissedWorkoutReminder() }
            }
            // Shown anew after every sign-in: whatever the store still holds
            // belongs to the previous account.
            .onAppear {
                shoeStore.reset()
                setbackStore.reset()
                timeAwayStore.reset()
                missedDayStore.reset()
                fuelStore.reset()
                // A tap on "why was this run shorter?" lands here, also
                // when it was what launched the app.
                let store = runCheckIns
                appDelegate.openRunCheckIn = { store.open(workoutId: $0) }
                // A tap on the reminder to ask the coach about a run opens
                // the run, which goes to the server again first if its late
                // figures may still be missing there.
                let workouts = workoutManager
                appDelegate.openWorkout = { workoutId in
                    workouts.requestedWorkoutId = workoutId
                    Task { await workouts.sendAgainForLateFigures(workoutId) }
                }
                // A tap on the reminder of a planned run opens that run, as
                // its link does.
                let schedule = scheduleManager
                appDelegate.openPlannedRun = { schedule.requestedRunId = $0 }
            }
            .onChange(of: workoutHistory) { _, _ in
                // A longer window brings older workouts into view: list
                // them and upload the ones the server hasn't had.
                workoutManager.fetchAllRecentWorkouts()
                Task { await workoutManager.extractNewWorkouts() }
            }
            // A run that just reached the server got its pair there; read it
            // back so a run needing a look is flagged without a relaunch.
            // Once the uploads are through, not after each.
            .onChange(of: workoutManager.extractionStatuses.values.sentOnceSettled) { _, sent in
                guard let sent, sent > 0 else { return }
                Task { await shoeStore.load() }
            }
            // "Log Maurten Gel 100 on my last run" works by Siri knowing the
            // saved products' names, which it reads when told they changed.
            .onChange(of: fuelStore.products) { _, _ in
                LoopbackShortcuts.updateAppShortcutParameters()
            }
            // The widget names the pair planned for the next run, so it
            // follows a pair that was renamed or has only now been loaded.
            .onChange(of: shoeStore.shoes) { _, _ in
                nextRunWidget.refresh()
            }
            // Any /api call returning 401 signals a dead session → sign out.
            .onReceive(NotificationCenter.default.publisher(for: .trainingAPIUnauthorized)) { _ in
                session.handleUnauthorized()
            }
            .onAppear {
                Task {
                    // Only prompt once the user is actually signed in.
                    guard session.isAuthenticated else { return }
                    await notificationManager.requestPermission()
                }
            }
            .task {
                // MainTabView only renders when authenticated, but an in-flight
                // task can outlive a sign-out (e.g. a 401 mid-session); guard so
                // permission prompts never fire on the way to the login screen.
                guard session.isAuthenticated else { return }

                // Has Siri read the saved fuel products once per launch; the
                // read is the products' own query, which loads them.
                LoopbackShortcuts.updateAppShortcutParameters()

                // The refresh that began when the app came to the front may
                // have passed the watch while iOS was still asking.
                if await scheduleManager.requestAuthorization() {
                    await refreshRun.runAgain { await refresh() }
                } else {
                    await refreshRun.run { await refresh() }
                }

                // HealthKit auth + first sync + background observers. During
                // onboarding the flow owns this (so the system sheet doesn't
                // cover the intro) and calls startHealthPipeline() itself on
                // completion; here it only runs for already-onboarded users.
                if hasCompletedOnboarding {
                    await startHealthPipeline()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                refreshRun.sceneEntered(phase)
                guard phase == .active else { return }
                Task {
                    // On a fresh launch the `.task` above asks for the same
                    // refresh, and the two share one.
                    await refreshRun.run { await refresh() }

                    // A run that couldn't be sent when it came in.
                    await workoutManager.finishInterruptedUploads()

                    // Sync health metrics on foreground; on a fresh launch
                    // `startHealthPipeline` does. No consent check here —
                    // `syncMetrics` reads the athlete's domains and returns
                    // early when there's nothing shared.
                    if didStartHealthPipeline {
                        try? await healthMetricsSyncer.syncMetrics()
                    }
                }
            }
            // Consent changed in Settings: ask for any newly shared domains,
            // rebuild the observer set, and tell the server — which is what
            // narrows the coach's tools.
            .onChange(of: domainsRaw) { _, _ in
                Task { await startHealthPipeline() }
                // The fuel products are only offered to Siri while Nutrition
                // is shared.
                LoopbackShortcuts.updateAppShortcutParameters()
            }
            // Units changed, in Settings or by adopting the account's choice.
            // The second case sends the server its own value back, which it
            // ignores; telling the two apart isn't worth the state.
            .onChange(of: unitsRaw) { _, raw in
                // The widget writes distances in the same unit, and so do
                // the reminders.
                nextRunWidget.refresh()
                runReminders.refresh()
                guard session.isAuthenticated, let units = DisplayUnits(rawValue: raw) else { return }
                Task { await UnitsSync.push(units, with: apiClient) }
            }
        }
    }

    /// HealthKit authorization + first metrics sync + background-observer
    /// registration, all scoped to the domains the athlete shares. Called from
    /// the post-login `.task` for onboarded users, from `OnboardingView` on
    /// completion (the `.task` HK block is gated off during onboarding), and
    /// again whenever consent changes.
    ///
    /// Idempotent: HealthKit only sheets for types it hasn't asked about, and
    /// `setUp(domains:)` changes nothing when the domain set is unchanged. The
    /// observers are running since launch; they start anew here when the
    /// athlete had something to answer.
    private func startHealthPipeline() async {
        await session.settleWhatIsShared()
        // The question comes before iOS asks for anything; its answer leads
        // back here.
        guard !DataConsent.isQuestionDue() else { return }
        let domains = DataConsent.current
        // First, and beside the rest: the sync can take minutes, and the
        // coach is not to read what was just switched off for as long.
        async let report: Void = reportWhatIsShared()
        let asks = await healthMetricsSyncer.wouldAskPermission(for: domains)
        await healthMetricsSyncer.requestAuthorization(for: domains)
        try? await healthMetricsSyncer.syncMetrics()
        // Signed out while that ran: nothing left to watch for.
        guard session.isAuthenticated else { return }
        didStartHealthPipeline = true
        // The domains may have changed too, and a newer call dealt with it.
        backgroundSyncManager.setUp(domains: DataConsent.current, restart: asks)
        await report
    }

    /// Best-effort: a server that predates the endpoint 404s, and the app
    /// stays fully usable — the coach just sees the tools it saw before.
    private func reportWhatIsShared() async {
        await consentReports.run {
            // Nobody has been asked yet: the floor would take the place of
            // the choice the server may have.
            guard !DataConsent.isUnasked() else { return }
            do {
                try await apiClient.sendDataConsent(DataConsentPayload(DataConsent.current))
            } catch {
                AppLog.health.error("Data-consent push failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// What the app reads again whenever it is opened. Run through
    /// `refreshRun`, so that opening it does this once.
    private func refresh() async {
        guard session.isAuthenticated else { return }
        async let settings: Void = reconcileSettings()
        async let shoes: Void = shoeStore.load()
        async let setbacks: Void = setbackStore.load()
        async let timeAway: Void = timeAwayStore.load()
        // Check-in answers given while the server was away.
        async let checkIns: Void = runCheckIns.sendUnsent()
        async let account: Void = session.rememberAccountId()

        await scheduleManager.loadScheduledWorkouts()
        await scheduleManager.autoSync(modelContext: try? feedbackContext())
        await keepNextFuelPlan()
        // Loads the active plan and the agenda, and offers the wrap-up
        // celebration if the server says a plan is finishable. That is
        // recomputed on every read, so a plan whose window quietly lapsed
        // gets picked up here.
        await scheduleManager.checkForFinishablePlan()
        await detectAndNotify()

        _ = await (settings, shoes, setbacks, timeAway, checkIns, account)
    }

    private func reconcileSettings() async {
        await UnitsSync.reconcile(with: apiClient)
        await StrengthAppSync.reconcile(with: apiClient)
        // A choice that couldn't be read at the sign-in. Taking it over
        // changes `domainsRaw`, which starts the rest.
        await session.settleWhatIsShared()
    }

    /// Refreshes everything after a credential change so it takes effect
    /// immediately instead of only after the next app launch.
    private func reloadAll() async {
        // The refresh under way can be the last account's, and the shoes and
        // setbacks went with it.
        refreshRun.reset()
        await refreshRun.run { await refresh() }
        try? await healthMetricsSyncer.syncMetrics()
    }

    /// Fetches the next run's fuelling plan, which saves a copy on the phone.
    /// The "Next Run Fuel Plan" action reads that copy when the server can't
    /// be reached, as it may not be mid-run; without this the copy would
    /// exist only for a run whose screen had been opened. Only for athletes
    /// who share Nutrition, like the plan itself.
    private func keepNextFuelPlan() async {
        guard session.isAuthenticated, DataConsent.current.contains(.nutrition),
              let next = scheduleManager.upcomingWorkouts.lazy.compactMap({ PlannedRunEntity($0) }).first
        else { return }
        _ = await fuelStore.sessionFuel(sessionId: next.id)
    }

    private func detectAndNotify() async {
        missedWorkoutDetector.refresh()
        await updateMissedWorkoutReminder()
    }

    private func updateMissedWorkoutReminder() async {
        if !missedWorkoutDetector.missedWorkouts.isEmpty {
            let runTime = PreferredRunTime(rawValue: preferredRunTime) ?? .morning
            await notificationManager.scheduleMissedWorkoutNotification(
                workouts: missedWorkoutDetector.missedWorkouts,
                preferredRunTime: runTime
            )
        } else {
            notificationManager.clearMissedWorkoutNotification()
        }
        let detector = missedWorkoutDetector
        await notificationManager.clearWhatNext { detector.awaitsDecision($0) }
    }
}
