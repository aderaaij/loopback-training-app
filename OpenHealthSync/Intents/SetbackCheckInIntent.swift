//
//  SetbackCheckInIntent.swift
//  OpenHealthSync
//
//  "I'm feeling better": today's check-in on an illness or injury that is
//  still going on, the one the Training tab's card files with its four
//  buttons. It never closes the setback; saying "fine" only points at the
//  button that does.
//

import AppIntents
import Foundation

extension SetbackStatus: AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "How You Feel")

    static let caseDisplayRepresentations: [SetbackStatus: DisplayRepresentation] = [
        .worse: "Worse",
        .same: "Same",
        .better: "Better",
        .fine: "Fine",
    ]
}

struct SetbackCheckInIntent: AppIntent {
    static let title: LocalizedStringResource = "Setback Check-In"
    static let description = IntentDescription(
        "Records how you feel today while you're sick or injured, so your coach can follow along."
    )
    /// The answer names what you have, so not from a locked phone.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "How You Feel", requestValueDialog: "How are you today?")
    var status: SetbackStatus

    static var parameterSummary: some ParameterSummary {
        Summary("Check in as \(\.$status)")
    }

    @Dependency private var session: SessionStore
    @Dependency private var setbackStore: SetbackStore

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard session.isAuthenticated else { throw LoopbackIntentError.notSignedIn }
        guard StandInServer.hasServer else { throw LoopbackIntentError.needsServer }

        // Which setbacks are open is the server's to say, so there is no
        // answering this one offline.
        _ = try? await withTimeLimit(8) { await setbackStore.load() }
        guard setbackStore.loadState == .loaded else { throw LoopbackIntentError.serverUnreachable }

        let open = setbackStore.active
        let setback: Setback
        switch open.count {
        case 0:
            return .result(dialog: "You have no illness or injury on record.")
        case 1:
            setback = open[0]
        default:
            // An illness and an injury, or two injuries, can be open at once.
            let options = open.map { IntentChoiceOption(title: "\($0.title)") }
            let choice = try await requestChoice(between: options + [.cancel], dialog: "Which one?")
            guard let index = options.firstIndex(of: choice) else {
                return .result(dialog: "Nothing noted.")
            }
            setback = open[index]
        }

        do {
            try await withTimeLimit(10) { try await setbackStore.checkIn(setback, status: status) }
        } catch {
            throw LoopbackIntentError.serverUnreachable
        }

        let noted = Self.noted(status, for: Self.subject(of: setback))
        guard status == .fine else { return .result(dialog: "\(noted)") }
        let recovered = String(localized: "If you're over it, mark yourself recovered in Loopback.")
        return .result(dialog: "\(noted) \(recovered)")
    }

    /// "your illness", "your injury", or "your left calf" for an injury that
    /// names where: what the check-in is about, as the sentence below takes it.
    private static func subject(of setback: Setback) -> String {
        if setback.kind == .injury, let bodyPart = setback.bodyPart, !bodyPart.isEmpty {
            return String(
                localized: "your \(bodyPart.localizedLowercase)",
                comment: "Inside Siri's sentence 'Noted for your left calf: better today.' The placeholder is the part of the body the athlete typed for an injury."
            )
        }
        switch setback.kind {
        case .illness:
            return String(
                localized: "your illness",
                comment: "Inside Siri's sentence 'Noted for your illness: better today.'"
            )
        case .injury:
            return String(
                localized: "your injury",
                comment: "Inside Siri's sentence 'Noted for your injury: better today.'"
            )
        }
    }

    /// One whole sentence per answer, so none is built from a lowercased label.
    private static func noted(_ status: SetbackStatus, for subject: String) -> String {
        switch status {
        case .worse:
            return String(
                localized: "Noted for \(subject): worse today.",
                comment: "Siri, after a check-in on an illness or injury. The placeholder is 'your illness', 'your injury' or 'your left calf'."
            )
        case .same:
            return String(
                localized: "Noted for \(subject): same today.",
                comment: "Siri, after a check-in on an illness or injury. The placeholder is 'your illness', 'your injury' or 'your left calf'."
            )
        case .better:
            return String(
                localized: "Noted for \(subject): better today.",
                comment: "Siri, after a check-in on an illness or injury. The placeholder is 'your illness', 'your injury' or 'your left calf'."
            )
        case .fine:
            return String(
                localized: "Noted for \(subject): fine today.",
                comment: "Siri, after a check-in on an illness or injury. The placeholder is 'your illness', 'your injury' or 'your left calf'."
            )
        }
    }
}
