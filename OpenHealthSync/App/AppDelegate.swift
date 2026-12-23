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

    /// Opens a planned run's screen, for the reminder of it. Waits in
    /// `waitingPlannedRun` like the others.
    var openPlannedRun: ((UUID) -> Void)? {
        didSet {
            guard let openPlannedRun, let runId = waitingPlannedRun else { return }
            waitingPlannedRun = nil
            openPlannedRun(runId)
        }
    }
    private var waitingPlannedRun: UUID?

    /// Handles a button on the notification about a missed workout. Set by
    /// `LoopbackApp.init` and not once a screen shows, like the others: for
    /// a reason iOS starts the app in the background, where there is none.
    static var missedWorkoutAnswers: MissedWorkoutAnswers?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        LBAppearance.apply()
        // Left behind when the app ended with the export of a run open.
        RunFile.removeAll()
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

    private func plannedRunTapped(_ runId: UUID) {
        if let openPlannedRun {
            openPlannedRun(runId)
        } else {
            waitingPlannedRun = runId
        }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// With the app open iOS shows nothing by itself. The reminder of a
    /// planned session has one moment, so it is shown all the same, and so
    /// is what follows a reason for a missed workout just given; the others are about what the app already has on screen.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let id = notification.request.identifier
        completionHandler(RunReminder.presentation(of: id).union(MissedWorkoutReply.presentation(of: id)))
    }

    /// A notification was tapped, or a button on it. The one about a missed
    /// workout is answered from here. The run check-in opens its question and
    /// the reminder to ask for an analysis opens its run, and so does the
    /// reminder of a planned one; the others just open the app, as they did
    /// before there was a delegate.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        let userInfo = content.userInfo
        if MissedWorkoutReply.categories.contains(content.categoryIdentifier) {
            let button = MissedWorkoutReply.Button(identifier: response.actionIdentifier)
            let notice = MissedWorkoutReply.Notice(userInfo: userInfo)
            // In the background iOS may stop the app once it is told the
            // app is done, so not before the answer is safe. An app that
            // comes to the front shouldn't be held up.
            nonisolated(unsafe) let done = completionHandler
            Task { @MainActor in
                if button.opensApp { done() }
                await Self.missedWorkoutAnswers?.take(button, on: notice)
                if !button.opensApp { done() }
            }
            return
        }
        if let raw = userInfo[RunCheckInStore.notificationWorkoutKey] as? String,
           let workoutId = UUID(uuidString: raw) {
            Task { @MainActor in self.runCheckInTapped(workoutId) }
        } else if let raw = userInfo[AnalysisNudge.notificationWorkoutKey] as? String,
                  let workoutId = UUID(uuidString: raw) {
            Task { @MainActor in self.workoutTapped(workoutId) }
        } else if let raw = userInfo[RunReminder.linkKey] as? String,
                  let runId = URL(string: raw).flatMap(SessionLink.runId(from:)) {
            Task { @MainActor in self.plannedRunTapped(runId) }
        }
        completionHandler()
    }
}
