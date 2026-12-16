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
        case .run(let run, _):
            // The system puts the date before it, so the line is short: the
            // day in its short form leaves the run's name the room.
            let day = NextRunWording.shortDay(of: run, now: entry.date, calendar: calendar, locale: locale)
            Label {
                Text(verbatim: "\(day) · \(run.title)")
            } icon: {
                Image(systemName: "figure.run")
            }
        case .nothingPlanned:
            Label("No runs planned", systemImage: "figure.run")
        case .unknown:
            Label("Open Loopback", systemImage: "figure.run")
        }
    }
}
