//
//  WatchLink.swift
//  OpenHealthSync
//
//  Hands the Next Run snapshot to the watch app, so the watch can show the
//  next runs, and open one in the Workout app, with no token, no server and
//  no Health data of its own. It goes from this phone to the Apple Watch
//  paired with it, over Apple's Watch Connectivity, and nowhere else.
//
//  The watch keeps the last one it was given. The phone sends one each time
//  the app starts, and after that when what the widget shows has changed,
//  when the account signs out, and when a watch app turns up. Once per start
//  whatever was sent before: a watch app that was installed since holds
//  nothing, and the phone can't tell.
//

import Foundation
import os
import WatchConnectivity

final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    /// What was sent last since the app started. Nil before the first time.
    private var lastSent: WatchPayload.Update?

    private override init() {
        super.init()
    }

    /// Called once, when the app starts. On a phone without a paired watch
    /// the session still activates; there is then nobody to send to.
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends what the store holds now: the snapshot, or the word that there
    /// is none.
    /// - Parameter always: send even when it equals what was sent last, for
    ///   a watch app that may not have it.
    func send(always: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard session.isPaired, session.isWatchAppInstalled else {
            AppLog.watch.debug("Nothing handed over: paired \(session.isPaired, privacy: .public), watch app installed \(session.isWatchAppInstalled, privacy: .public)")
            return
        }

        let snapshot = NextRunStore.read()
        let update = WatchPayload.update(for: snapshot)
        if !always, update == lastSent { return }
        do {
            try session.updateApplicationContext(WatchPayload.context(for: snapshot, sentAt: Date()))
            lastSent = update
            AppLog.watch.info("Handed the watch \(snapshot.map { String($0.runs.count) } ?? "no", privacy: .public) runs")
        } catch WCError.payloadTooLarge {
            // The sessions themselves are most of it. Without them the
            // watch still shows the runs and their steps, and has no Start
            // button until a delivery that fits.
            handOverWithoutWorkouts(snapshot, update, to: session)
        } catch {
            AppLog.watch.error("Couldn't hand the next runs to the watch: \(String(describing: error), privacy: .public)")
        }
    }

    private func handOverWithoutWorkouts(_ snapshot: NextRunSnapshot?, _ update: WatchPayload.Update, to session: WCSession) {
        do {
            try session.updateApplicationContext(WatchPayload.context(for: snapshot?.withoutWorkouts, sentAt: Date()))
            lastSent = update
            AppLog.watch.info("Handed the watch \(snapshot.map { String($0.runs.count) } ?? "no", privacy: .public) runs, too large with their workouts")
        } catch {
            AppLog.watch.error("Couldn't hand the next runs to the watch: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: WCSessionDelegate

    // Watch Connectivity calls these on a queue of its own.

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else {
            AppLog.watch.error("The link to the watch didn't start: \(String(describing: error), privacy: .public)")
            return
        }
        // Once per start, and once more for another watch that became the
        // active one: whatever was sent before, this watch app may not have it.
        Task { @MainActor in self.send(always: true) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Another watch became the active one: the session starts over for it.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// A watch was paired, or the watch app was installed or removed.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.send(always: true) }
    }
}
