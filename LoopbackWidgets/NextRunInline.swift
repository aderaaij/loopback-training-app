//
//  NextRunInline.swift
//  LoopbackWidgets
//
//  The Next Run widget as one line of text: above the clock on the iPhone's
//  Lock Screen, and where a watch face has a line of text.
//
//  This file is compiled into the watch app's widget extension too
//  (`LoopbackWatchWidgets`).
//

import SwiftUI
import WidgetKit

struct NextRunInline: View {
    let entry: NextRunEntry
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        switch entry.content {
        case .next(let session, _):
            // The system puts the date before it, so the line is short: the
            // day in its short form leaves the session's name the room.
            let day = NextRunWording.shortDay(of: session, now: entry.date, calendar: calendar, locale: locale)
            Label {
                Text(verbatim: "\(day) · \(session.title)")
            } icon: {
                Image(systemName: session.symbol)
            }
        case .nothingPlanned:
            Label("No runs planned", systemImage: "figure.run")
        case .unknown:
            Label("Open Loopback", systemImage: "figure.run")
        }
    }
}
