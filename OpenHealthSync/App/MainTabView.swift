import SwiftUI

struct MainTabView: View {
    var workoutManager: WorkoutManager
    var scheduleManager: WorkoutScheduleManager
    var missedWorkoutDetector: MissedWorkoutDetector
    var session: SessionStore
    let healthMetricsSyncer: HealthMetricsSyncer
    /// The app's root is saying that this phone is signed in already, to a
    /// sign-in link that opened it.
    let saysAlreadySignedIn: Bool
    let onReconnect: (String, String) async throws -> Void

    @State private var showingSettings = false
    @State private var selectedTab = AppTab.training
    @Environment(RunCheckInStore.self) private var runCheckIns

    enum AppTab: Hashable {
        case training, plans, trends
    }

    var body: some View {
        @Bindable var runCheckIns = runCheckIns
        @Bindable var missedWorkoutDetector = missedWorkoutDetector

        TabView(selection: $selectedTab) {
            Tab("Training", systemImage: "figure.run", value: AppTab.training) {
                NavigationStack {
                    TrainingTabView(
                        scheduleManager: scheduleManager,
                        workoutManager: workoutManager,
                        missedWorkoutDetector: missedWorkoutDetector
                    )
                    .lbNavigationBarMargins()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showingSettings = true
                            } label: {
                                Image(systemName: "gearshape")
                                    .accessibilityLabel("Settings")
                            }
                        }
                    }
                }
            }

            Tab("Plans", systemImage: "calendar.badge.clock", value: AppTab.plans) {
                NavigationStack {
                    PlansListView(scheduleManager: scheduleManager)
                        .lbNavigationBarMargins()
                }
            }

            Tab("Trends", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.trends) {
                NavigationStack {
                    TrendsView(
                        apiClient: workoutManager.apiClient,
                        missedWorkoutDetector: missedWorkoutDetector,
                        healthMetricsSyncer: healthMetricsSyncer
                    )
                    .lbNavigationBarMargins()
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // A link to a run (the widget, a Calendar event) is answered on the
        // Training tab, which pushes the run's screen; Settings would be in
        // front of it. `initial`, because the link may be what launched the
        // app.
        .onChange(of: scheduleManager.requestedRunId, initial: true) { _, runId in
            guard runId != nil else { return }
            selectedTab = .training
            showingSettings = false
        }
        // So is a workout a notification opens: the reminder to ask the
        // coach about a run.
        .onChange(of: workoutManager.requestedWorkoutId, initial: true) { _, workoutId in
            guard workoutId != nil else { return }
            selectedTab = .training
            showingSettings = false
        }
        // A tap on the notification that asks why a run differed from its
        // session opens the question itself, whatever tab is showing.
        .sheet(item: $runCheckIns.presented) { checkIn in
            RunCheckInSheet(checkIn: checkIn)
        }
        // So does the one that asks why a workout was missed. Settings would
        // be in front of it.
        .onChange(of: missedWorkoutDetector.asking?.id, initial: true) { _, id in
            if id != nil { showingSettings = false }
        }
        .sheet(item: $missedWorkoutDetector.asking) { question in
            MissedWorkoutFeedbackFlow(
                missedWorkouts: question.workouts, detector: missedWorkoutDetector, pickingDay: question.pickingDay
            )
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(
                session: session,
                healthMetricsSyncer: healthMetricsSyncer,
                onReconnect: onReconnect,
                onSignOut: { session.signOut() },
                onRemoveAllWorkouts: {
                    await scheduleManager.removeAll()
                }
            )
        }
        // What an update brought, once, when nothing else wants the screen.
        .modifier(WhatsNewAfterUpdate(givesWay: somethingElseHasTheScreen))
    }

    /// A question, Settings, a run that a link or a notification asked for,
    /// the answer to a sign-in link, a plan to close: the news of an update
    /// gives way to each of them.
    private var somethingElseHasTheScreen: Bool {
        showingSettings || runCheckIns.presented != nil || missedWorkoutDetector.asking != nil
            || scheduleManager.requestedRunId != nil || workoutManager.requestedWorkoutId != nil
            || scheduleManager.celebrationPlan != nil || saysAlreadySignedIn
    }
}
