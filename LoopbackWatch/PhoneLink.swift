//
//  PhoneLink.swift
//  LoopbackWatch
//
//  Receives the Next Run snapshot from the phone app and keeps it in the App
//  Group folder on the watch (`NextRunStore`), where the complication reads
//  it too. It only listens: the watch app sends nothing back.
//

import Foundation
import os
import WatchConnectivity
import WidgetKit

final class PhoneLink: NSObject, WCSessionDelegate {
    static let shared = PhoneLink()

    private nonisolated static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "dev.ardenlab.loopback.watchkitapp", category: "phone"
    )

    private override init() {
        super.init()
    }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The system woke the app because the phone sent something. It may put
    /// the app back to sleep when this returns, so this waits until what was
    /// sent has been handed over, and no longer than a few seconds.
    func receivePending() async {
        let session = WCSession.default
        var waited = 0
        while session.activationState != .activated || session.hasContentPending, waited < 80 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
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
            Self.log.error("The link to the phone didn't start: \(String(describing: error), privacy: .public)")
            return
        }
        // What arrived while the app wasn't running.
        take(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        take(applicationContext)
    }

    private nonisolated func take(_ context: [String: Any]) {
        guard let update = WatchPayload.update(from: context),
              update != WatchPayload.update(for: NextRunStore.read()) else { return }
        switch update {
        case .runs(let snapshot):
            NextRunStore.write(snapshot)
            Self.log.info("The phone handed over \(snapshot.runs.count, privacy: .public) runs")
        case .nothing:
            NextRunStore.clear()
            Self.log.info("The phone has no runs to hand over")
        }
        // The complication on the watch face draws from the same file.
        WidgetCenter.shared.reloadTimelines(ofKind: NextRunStore.widgetKind)
        // And the Smart Stack goes by the times of the runs in it.
        WidgetCenter.shared.invalidateRelevance(ofKind: NextRunStore.widgetKind)
        Task { @MainActor in NextRuns.shared.reload() }
    }
}
