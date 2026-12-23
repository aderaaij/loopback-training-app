//
//  NextRunInk.swift
//  LoopbackWidgets
//
//  The colours the widgets are drawn in.
//
//  This file is compiled into the watch app's widget extension too
//  (`LoopbackWatchWidgets`).
//

import SwiftUI
import WidgetKit

/// The widget's colours. In full colour they are the app's. Tinted, clear
/// and on the Lock Screen iOS draws every view in one colour and keeps only
/// how opaque it is, and so does a tinted watch face, so there the steps are
/// the system's own.
struct NextRunInk {
    let primary: Color
    let bright: Color
    let secondary: Color
    let accent: Color
    let line: Color

    init(_ mode: WidgetRenderingMode) {
        if mode == .fullColor {
            primary = LB.textPrimary
            bright = LB.textBright
            secondary = LB.textSecondary
            accent = LB.accent
            line = LB.lineStrong
        } else {
            primary = .primary
            bright = .primary
            secondary = .secondary
            accent = .primary
            line = .secondary
        }
    }
}
