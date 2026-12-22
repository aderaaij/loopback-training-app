//
//  EarlierDataQuestion.swift
//  OpenHealthSync
//
//  Asked once after signing in to another account on the same server: should
//  what this phone recorded before go there too? The app can't know whether
//  the account is somebody else's.
//

import SwiftUI

struct EarlierDataQuestion: ViewModifier {
    /// The name the account signs in with, which only it has on its server.
    let account: String
    /// Sends everything, now that it may go.
    let onSend: () -> Void
    @AppStorage(SyncPositions.questionKey) private var isOpen = false

    func body(content: Content) -> some View {
        content.alert(
            Text("Send earlier data too?", comment: "Title of a question after signing in to another account. Earlier data: workouts and health data from before the sign-in."),
            isPresented: $isOpen
        ) {
            Button {
                SyncPositions.sendEverything()
                onSend()
            } label: {
                Text("Send Earlier Data", comment: "Button: sends the workouts and health data from before the sign-in to the account as well.")
            }
            Button(role: .cancel) {} label: {
                Text("Leave It Out", comment: "Button beside “Send Earlier Data”: the data from before the sign-in is not sent.")
            }
        } message: {
            Text("From now on, this phone sends its workouts and health data to the account \(account). Should what it recorded before you signed in go there too? That replaces the daily values the account already has for those days.", comment: "Message of the question “Send earlier data too?”. The placeholder is the account's user name. Daily values: steps, resting heart rate and so on, one figure for each day.")
        }
    }
}
