//
//  RatingAskOnClose.swift
//  OpenHealthSync
//
//  The one place the app asks for a rating by itself: as the athlete goes
//  back from the page of a workout that counted for a planned session
//  (Models/RatingAsk.swift says when).
//

import StoreKit
import SwiftUI
import UIKit

extension View {
    /// For the page of a workout. A workout that counts for a planned
    /// session is counted, and when the athlete goes back from such a page
    /// the App Store's question for a rating is asked, if it is time for it.
    func asksForRating(afterWorkout workout: UUID, countsForSession: Bool) -> some View {
        modifier(RatingAskOnClose(workout: workout, countsForSession: countsForSession))
    }
}

private struct RatingAskOnClose: ViewModifier {
    let workout: UUID
    let countsForSession: Bool

    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content
            // The session comes in with the server's answer, after the page.
            .onChange(of: countsForSession, initial: true) { _, counts in
                if counts { RatingAsk.count(workout) }
            }
            .background {
                WentBackProbe {
                    guard countsForSession, RatingAsk.takeTurn() else { return }
                    let ask = requestReview
                    Task {
                        // Once the page behind this one has come to rest.
                        try? await Task.sleep(for: .milliseconds(600))
                        ask()
                    }
                }
                .accessibilityHidden(true)
            }
    }
}

/// Tells when the page it sits on has been taken off its navigation stack:
/// the athlete went back. A page pushed on top, a sheet over it and another
/// tab all make a page disappear too, and the environment's `isPresented`
/// turns false for a page that is only covered (seen in the iOS 27.3
/// simulator), so this asks the navigation controller itself. A page that
/// was never on a stack never tells, and the app doesn't ask.
private struct WentBackProbe: UIViewControllerRepresentable {
    let wentBack: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.wentBack = wentBack
    }

    final class Controller: UIViewController {
        var wentBack: (() -> Void)?
        /// The page was on a navigation stack when it was last on screen.
        private var wasOnStack = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            wasOnStack = isOnStack
        }

        /// Not `viewWillDisappear`: a swipe back that is let go of halfway
        /// announces a leave that doesn't happen.
        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            // A page that is only covered is still on its stack. SwiftUI
            // takes one off without UIKit's `isMovingFromParent` ever being
            // true, so the stack is what tells.
            guard wasOnStack, !isOnStack else { return }
            wasOnStack = false
            wentBack?()
        }

        /// Whether the page this sits on is among the pages of a navigation
        /// controller. A page that was gone back from has no navigation
        /// controller above it any more.
        private var isOnStack: Bool {
            var page: UIViewController = self
            while let parent = page.parent {
                if let navigation = parent as? UINavigationController {
                    return navigation.viewControllers.contains(page)
                }
                page = parent
            }
            return false
        }
    }
}
