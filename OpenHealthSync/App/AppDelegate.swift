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
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// A notification was tapped. Only the run check-in leads anywhere in
    /// particular; the others just open the app, as they did before there
    /// was a delegate.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let raw = userInfo[RunCheckInStore.notificationWorkoutKey] as? String,
           let workoutId = UUID(uuidString: raw) {
            Task { @MainActor in self.runCheckInTapped(workoutId) }
        }
        completionHandler()
    }
}
