import SwiftUI

struct MainTabView: View {
    var workoutManager: WorkoutManager
    var scheduleManager: WorkoutScheduleManager
    var missedWorkoutDetector: MissedWorkoutDetector
    var session: SessionStore
    let healthMetricsSyncer: HealthMetricsSyncer
    let onReconnect: (String, String) async throws -> Void

    @State private var showingSettings = false
    @Environment(RunCheckInStore.self) private var runCheckIns

    var body: some View {
        @Bindable var runCheckIns = runCheckIns

        TabView {
            Tab("Training", systemImage: "figure.run") {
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
                            }
                        }
                    }
                }
            }

            Tab("Plans", systemImage: "calendar.badge.clock") {
                NavigationStack {
                    PlansListView(scheduleManager: scheduleManager)
                        .lbNavigationBarMargins()
                }
            }

            Tab("Trends", systemImage: "chart.line.uptrend.xyaxis") {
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
        // A tap on the notification that asks why a run differed from its
        // session opens the question itself, whatever tab is showing.
        .sheet(item: $runCheckIns.presented) { checkIn in
            RunCheckInSheet(checkIn: checkIn)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(
                session: session,
                healthMetricsSyncer: healthMetricsSyncer,
                onReconnect: onReconnect,
                onSignOut: {
                    Task { await session.signOut() }
                },
                onRemoveAllWorkouts: {
                    await scheduleManager.removeAll()
                }
            )
        }
    }
}
