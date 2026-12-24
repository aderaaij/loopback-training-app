//
//  AskCoachAboutLastRunIntent.swift
//  OpenHealthSync
//
//  "Ask Coach About Last Run": what the button under the message on a run's
//  Analysis card does, for the latest run, from Siri, Spotlight or the Action
//  button. It copies the message and opens the assistant app the athlete
//  chose in Settings, so all that is left is to paste it. Without a chosen
//  app it copies and says so.
//
//  The message is put together in the background, so an athlete who can't
//  have one hears why without the app opening. Then Loopback comes to the
//  front: copying is done by an app on screen, and only an app on screen may
//  open another app. The system's own `OpenURLIntent` is no way around that,
//  since it takes universal links and an assistant is opened by its scheme.
//

import AppIntents
import UIKit

struct AskCoachAboutLastRunIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Coach About Last Run"
    static let description = IntentDescription(
        "Copies the message that asks your AI coach to go through your latest run, and opens your coach app if you chose one."
    )
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    /// It reads the latest run from Health, which a locked phone can't.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var session: SessionStore
    @Dependency private var workoutManager: WorkoutManager

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = try await workoutManager.messageAboutLatestRun(signedIn: session.isAuthenticated)

        // Run while the app is on screen, it is there already.
        let mode = systemContext.currentMode
        if mode == .background {
            // A shortcut can have opening the app switched off.
            guard mode.canContinueInForeground else { throw LoopbackIntentError.appMustOpen }
            try await continueInForeground(alwaysConfirm: false)
        }
        UIPasteboard.general.string = sentence

        let coachApp = UserDefaults.standard.string(forKey: CoachAppLink.storageKey) ?? ""
        var opened = false
        if let link = CoachAppLink.url(from: coachApp) {
            opened = await UIApplication.shared.open(link)
        }
        let outcome = CoachAppLink.copiedMessage(for: coachApp, opened: opened)
        return .result(dialog: IntentDialog(stringLiteral: outcome))
    }
}
