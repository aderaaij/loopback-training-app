//
//  LoopbackWatchApp.swift
//  LoopbackWatch
//
//  Loopback on the Apple Watch: the next planned runs, at a glance. The watch
//  app can't sign in to the server and can't read the schedule the phone
//  made, so it shows what the phone app last handed it (`PhoneLink`).
//
//  The Workout app records the runs: the phone app puts them on its list,
//  and on the day of a run this app can open that session there, ready to
//  start.
//

import SwiftUI

@main
struct LoopbackWatchApp: App {
    init() {
        // The same faces as the phone app, from this bundle's own copies.
        LBFonts.register()
        // Here and not in a view: the system also starts the app with no
        // screen at all, only to hand it what the phone sent.
        PhoneLink.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            WatchRoot()
        }
        .backgroundTask(.watchConnectivity) {
            await PhoneLink.shared.receivePending()
        }
    }
}

/// A view of its own, so that it is drawn again when the phone sends another
/// theme.
private struct WatchRoot: View {
    var body: some View {
        NextRunsView(runs: .shared)
            .tint(LB.accent)
    }
}
