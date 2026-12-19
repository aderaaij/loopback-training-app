import UIKit
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate {
    /// Opens the check-in for a run. Set once the app's stores exist; a tap
    /// on a notification that launched the app arrives before that and
    /// waits in `waitingRunCheckIn`.
    var openRunCheckIn: ((UUID) -> Void)? {
        didSet {
            guard let openRunCheckIn, let workoutId = waitingRunCheckIn else { return }
            waitingRunCheckIn = nil
            openRunCheckIn(workoutId)
        }
    }
    private var waitingRunCheckIn: UUID?

    /// Opens a workout's screen, for the reminder to ask the coach about it.
    /// Waits in `waitingWorkout` like the check-in.
    var openWorkout: ((UUID) -> Void)? {
        didSet {
            guard let openWorkout, let workoutId = waitingWorkout else { return }
            waitingWorkout = nil
            openWorkout(workoutId)
        }
    }
    private var waitingWorkout: UUID?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        LBAppearance.apply()
        // Before launch finishes, or the tap that launched the app is lost.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    private func runCheckInTapped(_ workoutId: UUID) {
        if let openRunCheckIn {
            openRunCheckIn(workoutId)
        } else {
            waitingRunCheckIn = workoutId
        }
    }

    private func workoutTapped(_ workoutId: UUID) {
        if let openWorkout {
            openWorkout(workoutId)
        } else {
            waitingWorkout = workoutId
        }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// A notification was tapped. The run check-in opens its question and
    /// the reminder to ask for an analysis opens its run; the others just
    /// open the app, as they did before there was a delegate.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let raw = userInfo[RunCheckInStore.notificationWorkoutKey] as? String,
           let workoutId = UUID(uuidString: raw) {
            Task { @MainActor in self.runCheckInTapped(workoutId) }
        } else if let raw = userInfo[AnalysisNudge.notificationWorkoutKey] as? String,
                  let workoutId = UUID(uuidString: raw) {
            Task { @MainActor in self.workoutTapped(workoutId) }
        }
        completionHandler()
    }
}
