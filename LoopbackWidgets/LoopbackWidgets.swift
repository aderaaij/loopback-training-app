//
//  LoopbackWidgets.swift
//  LoopbackWidgets
//
//  The app's widgets, for the Home Screen and the Lock Screen. They run in a
//  process of their own that can't sign in to the server or read the watch's
//  schedule: each one shows what the app left for it in the App Group folder
//  (`NextRunStore`).
//

import SwiftUI
import WidgetKit

@main
struct LoopbackWidgets: WidgetBundle {
    init() {
        // The same three faces as the app, from this bundle's own copies.
        LBFonts.register()
    }

    var body: some Widget {
        NextRunWidget()
        RaceCountdownWidget()
    }
}
