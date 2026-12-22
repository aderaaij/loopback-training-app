//
//  LoopbackWatchWidgets.swift
//  LoopbackWatchWidgets
//
//  The Next Run complication: the next planned run on a watch face and in
//  the Smart Stack. It is drawn by a process of its own, which shows what
//  the watch app keeps in the App Group folder on the watch (`NextRunStore`)
//  and nothing else: the runs the iPhone handed over. It makes no request
//  and reads no Health data.
//
//  The timeline and the one line of text are the iPhone widget's
//  (`NextRunTimeline.swift`, `NextRunInline.swift`). The circle, the corner
//  and the three lines are the watch's own, in `NextRunComplication.swift`.
//

import SwiftUI
import WidgetKit

@main
struct LoopbackWatchWidgets: WidgetBundle {
    init() {
        // The same faces as the watch app, from this bundle's own copies.
        LBFonts.register()
    }

    var body: some Widget {
        NextRunComplication()
    }
}

struct NextRunComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextRunStore.widgetKind, provider: NextRunProvider()) { entry in
            let _ = LBThemeStore.shared.use(entry.look)
            NextRunComplicationView(entry: entry)
        }
        .configurationDisplayName("Next Run")
        .description("Your next planned run: its day, how long it is and the shoes you planned for it. Planned strength sessions show too.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
