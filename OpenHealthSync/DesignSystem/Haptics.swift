//
//  Haptics.swift
//  OpenHealthSync
//
//  The one tap in the hand the app gives: what the athlete asked for is
//  done. For a change they waited for or that closes the screen it was made
//  on, not for every button, and not when only part of it went through.
//  UIKit's generator and not `sensoryFeedback`, which goes with its view:
//  most of these screens close the moment the change is saved.
//

import UIKit

enum Haptics {
    static func done() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
