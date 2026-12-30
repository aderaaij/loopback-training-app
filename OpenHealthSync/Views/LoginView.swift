//
//  LoginView.swift
//  OpenHealthSync
//
//  Pre-auth screen. Two ways in: scanning the QR code from the server's
//  dashboard (`PairingLink`), which takes no typing, or username + password
//  against the Training API's /api/auth/login. An Advanced disclosure keeps
//  the legacy "paste a token" path for admins / self-hosters.
//

import SwiftUI
import UIKit

struct LoginView: View {
    var session: SessionStore
    /// A link the system opened the app with (the Camera app, or a tap in
    /// the dashboard on this phone). The app root sets it; this screen takes
    /// it over and clears it.
    @Binding var incomingLink: PairingLink?

    init(session: SessionStore, incomingLink: Binding<PairingLink?> = .constant(nil)) {
        self.session = session
        self._incomingLink = incomingLink
    }

    /// Dev convenience only: prefill the maintainer's server in Debug builds.
    /// Release builds must not bake in a personal hostname. Loopback Dev has
    /// none either: it is there to keep away from that server, so it doesn't
    /// offer it first.
    #if DEBUG && !LOOPBACK_DEV
    private static let defaultServerURL = "https://ardencore.tail38e03e.ts.net:8443"
    #else
    private static let defaultServerURL = ""
    #endif

    // Self-hosted servers are typically plain HTTP on a LAN/tailnet, so http
    // is the friendlier default for a blank form; a stored URL overrides it.
    @State private var serverScheme: ServerScheme = .http
    @State private var serverHost = ""
    @State private var username = ""
    @State private var password = ""

    @State private var showAdvanced = false
    @State private var manualToken = ""
    @State private var manualTokenVisible = false

    @State private var status: FormStatus = .idle
    @State private var handshake: Handshake = .idle
    /// The address the last handshake actually reached: https when the server
    /// redirected an http:// address. Sign-in goes there, so the password is
    /// never posted to the plain-http side of that redirect.
    @State private var verifiedURL: String?

    // Connecting with a QR code.
    @State private var showScanner = false
    /// What the scanner read, held until its sheet has gone: an alert asked
    /// for while a sheet is still closing is not shown.
    @State private var scannedLink: PairingLink?
    /// A link waiting for the athlete to confirm the address in it.
    @State private var pendingLink: PairingLink?
    @State private var pairing: PairingStatus = .idle

    enum PairingStatus: Equatable {
        case idle
        case working
        /// `retry` is the link to offer again: set when the code was never
        /// handed in, so it is still good until it runs out.
        case failed(String, retry: PairingLink?)
    }

    enum FormStatus: Equatable {
        case idle
        case working
        case failed(String)
    }

    /// Result of the `/api/health` handshake, surfaced under the Server field.
    /// A `.warning` flips Sign In to "Sign In Anyway" — the version gate never
    /// hard-blocks (doc §2).
    enum Handshake: Equatable {
        case idle
        case verified(String)
        case warning(ServerCompatibility)
    }

    var body: some View {
        Form {
            LBSection(bare: true) {
                header
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            LBSection {
                Button { showScanner = true } label: {
                    HStack(spacing: LB.Space.sm) {
                        if pairing == .working {
                            ProgressView()
                                .controlSize(.small)
                                .tint(LB.accent)
                            Text("Connecting…")
                        } else {
                            Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                        }
                    }
                }
                .disabled(busy)

                pairingStatusRows
            } footer: {
                Text("The quick way in. Open your server's dashboard on a computer, go to Settings and choose Connect the iPhone app. Or sign in below.")
            }

            LBSection("Server") {
                ServerURLInput(scheme: $serverScheme, host: $serverHost)
                handshakeRow
            }

            LBSection("Sign in") {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("Password", text: $password)
                    .textContentType(.password)

                Button { logIn() } label: {
                    actionLabel(warningAcknowledged ? "Sign In Anyway" : "Sign In")
                }
                .disabled(loginDisabled)

                statusRow
            }

            LBSection {
                DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                    Text("Paste a token instead of signing in. A token works exactly like a signed-in session.")
                        .font(.lbBody(.secondary))
                        .foregroundStyle(LB.textSecondary)

                    HStack {
                        if manualTokenVisible {
                            TextField("API Token", text: $manualToken)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("API Token", text: $manualToken)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            manualTokenVisible.toggle()
                        } label: {
                            Image(systemName: manualTokenVisible ? "eye.slash" : "eye")
                                .foregroundStyle(LB.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button { applyToken() } label: { actionLabel("Save Token") }
                        .disabled(tokenDisabled)
                }
            }

            // Within reach before anything is shared: signing in is what
            // starts the sync.
            LBSection(bare: true) {
                Link(destination: SiteLinks.privacy) {
                    Text("Privacy Policy")
                        .font(.lbBody(.secondary))
                        .frame(maxWidth: .infinity)
                }
                .tint(LB.textSecondary)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .lbList()
        .navigationTitle("Sign In")
        .onAppear {
            let before = Self.remembered(serverURL: session.serverURL, username: session.username)
            if serverHost.isEmpty {
                let stored = before.serverURL.isEmpty ? Self.defaultServerURL : before.serverURL
                if !stored.isEmpty {
                    (serverScheme, serverHost) = ServerScheme.split(stored)
                }
            }
            if username.isEmpty { username = before.username }
        }
        .onChange(of: serverScheme) { _, _ in resetHandshake() }
        .onChange(of: serverHost) { _, _ in resetHandshake() }
        .onChange(of: username) { _, _ in resetStatus() }
        .onChange(of: password) { _, _ in resetStatus() }
        .onChange(of: manualToken) { _, _ in resetStatus() }
        .sheet(isPresented: $showScanner, onDismiss: {
            if let link = scannedLink {
                scannedLink = nil
                pendingLink = link
            }
        }) {
            PairingScannerSheet { link in
                scannedLink = link
                showScanner = false
            }
        }
        .onChange(of: incomingLink, initial: true) { _, link in
            guard let link else { return }
            incomingLink = nil
            if showScanner {
                // Goes the way of a scanned one, once the sheet has closed.
                scannedLink = link
                showScanner = false
            } else {
                pendingLink = link
            }
        }
        // The address and the account came out of a QR code or a link, so
        // the athlete has not seen either yet, and everything Health shares
        // will be sent there. Nothing is sent before this is answered.
        .alert(
            "Connect this phone?",
            isPresented: Binding(get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } }),
            presenting: pendingLink
        ) { link in
            Button { connect(link) } label: {
                Text("Connect", comment: "Button under “Connect this phone?”: sign this phone in to the server and account named there.")
            }
            Button("Cancel", role: .cancel) {}
        } message: { link in
            Text("Account: \(link.username)\nServer: \(link.displayAddress)\n\nLoopback signs in to this account and syncs your training and health data to it. Only continue if the server and the account are yours.")
        }
    }

    /// What the form starts with: the server and the name this phone was
    /// signed in with before. After a try without a server those are the
    /// phone's own, which are nothing to sign in to.
    nonisolated static func remembered(serverURL: String, username: String) -> (serverURL: String, username: String) {
        StandInServer.isAddress(serverURL) ? ("", "") : (serverURL, username)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: LB.Space.md) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .foregroundStyle(LB.accent)
                .frame(width: 108)
            Text(verbatim: "Loopback")
                .font(.lbDisplay(.headline, .semibold))
                .tracking(-0.4)
                .foregroundStyle(LB.textPrimary)
            Text("Sign in to your training server to sync workouts, plans, and health metrics.")
                .font(.lbBody(.body))
                .multilineTextAlignment(.center)
                .foregroundStyle(LB.textSecondary)
                // As many lines as it takes. In a list row it was held to
                // the two lines the English needs, and a longer translation
                // was cut off at the end.
                .fixedSize(horizontal: false, vertical: true)
            // For whoever comes this far without a server: where it says
            // how to get one. Borderless, so that only the link answers a
            // tap and not the whole row it is in.
            VStack(spacing: LB.Space.xs) {
                Text("No server yet?")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(LB.textSecondary)
                SetupGuideLink()
                    .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.xl)
    }

    // MARK: - Actions

    private var trimmedURL: String { ServerScheme.compose(serverScheme, serverHost) }

    /// One sign-in at a time, whichever way it was started.
    private var busy: Bool { status == .working || pairing == .working }

    private var loginDisabled: Bool {
        trimmedURL.isEmpty
            || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || password.isEmpty
            || busy
    }

    private var tokenDisabled: Bool {
        trimmedURL.isEmpty
            || manualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || busy
    }

    /// Whether a compatibility warning is already on screen — the next Sign In
    /// tap is the explicit "anyway" and skips a repeat handshake.
    private var warningAcknowledged: Bool {
        if case .warning = handshake { return true }
        return false
    }

    private func logIn() {
        let url = trimmedURL
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let device = UIDevice.current.name
        let acknowledged = warningAcknowledged
        status = .working
        Task { @MainActor in
            do {
                // "Sign In Anyway" skips the handshake, so it reuses the
                // address the first one reached.
                var target = acknowledged ? (verifiedURL ?? url) : url
                // Handshake before the first sign-in attempt (doc §1–2). A
                // wrong-server / DB-down probe throws and is shown below; a
                // version warning pauses for an explicit "Sign In Anyway".
                if !acknowledged {
                    let (compat, reached) = try await session.probeServerHealth(serverURL: url)
                    target = reached.absoluteString
                    verifiedURL = target
                    if compat.isWarning {
                        handshake = .warning(compat)
                        status = .idle
                        return
                    }
                    // Only the words are for the translator; the version
                    // number is joined on.
                    let verified = String(
                        localized: "Loopback server",
                        comment: "Shown under the server address on the sign-in screen once a Loopback server has answered there, followed by its version number."
                    )
                    handshake = session.serverVersion.map { .verified("\(verified) · v\($0)") } ?? .idle
                }
                try await session.login(
                    serverURL: target,
                    username: user,
                    password: password,
                    deviceName: device
                )
                // isAuthenticated flips → the app root swaps this view for the app.
            } catch {
                status = .failed(message(for: error))
            }
        }
    }

    private func applyToken() {
        status = .working
        let token = manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            do {
                try await session.applyManualToken(serverURL: trimmedURL, token: token)
            } catch {
                status = .failed(message(for: error))
            }
        }
    }

    /// Signs in with a link from the dashboard's QR code, once the athlete
    /// has confirmed the address in it.
    private func connect(_ link: PairingLink) {
        guard !busy else { return }
        let device = UIDevice.current.name
        pairing = .working
        Task { @MainActor in
            do {
                try await session.connect(with: link, deviceName: device)
                // isAuthenticated flips → the app root swaps this view for the app.
            } catch {
                pairing = pairingFailure(for: error, link: link)
            }
        }
    }

    /// What went wrong with a QR code, and whether the same code is worth
    /// another try: it is unless the server has already turned it down.
    private func pairingFailure(for error: Error, link: PairingLink) -> PairingStatus {
        if let apiError = error as? WorkoutAPIError {
            switch apiError {
            case .pairingCodeRejected, .pairingUnsupported, .pairingAccountMismatch:
                return .failed(apiError.errorDescription ?? String(localized: "That code didn't work."), retry: nil)
            case .serverError(let code) where code >= 500:
                // The status code goes in as text: as a number, a region
                // could write it its own way.
                return .failed(String(
                    localized: "\(link.displayAddress) answered with an error (\(String(code))). It may be restarting: try again in a moment.",
                    comment: "First placeholder: the server's address. Second: the status code the server answered with, as in 502."
                ), retry: link)
            case .rateLimited:
                return .failed(String(localized: "Too many attempts. Wait a minute and try again."), retry: link)
            case .notLoopbackServer:
                return .failed(String(
                    localized: "\(link.displayAddress) isn't a Loopback server. Check the address in the dashboard and scan a new code.",
                    comment: "The placeholder is the address from the QR code."
                ), retry: nil)
            case .databaseUnavailable:
                return .failed(String(localized: "Server reached, but its database is down. Try again shortly."), retry: link)
            case .redirected(let target):
                return .failed(String(
                    localized: "\(link.displayAddress) redirects to \(WorkoutAPIClient.displayString(target)). Enter that address in the dashboard and scan a new code.",
                    comment: "First placeholder: the address from the QR code. Second: the address it forwards to."
                ), retry: nil)
            default:
                break
            }
        }
        // Nothing answered. On a tailnet that is Tailscale being off here, or
        // the tailnet not letting this phone through, which look the same.
        if error is URLError, let advice = ServerReach.tailnetAdvice(for: link.serverURL) {
            return .failed(String(
                localized: "Couldn't reach \(link.displayAddress) from this phone. \(advice)",
                comment: "First placeholder: the server's address. Second: a few sentences of advice about Tailscale, already in the reader's language."
            ), retry: link)
        }
        // The first request to a server on the home network also ends here
        // while iOS is still asking to allow local network access, which is
        // what Try Again is for.
        return .failed(String(
            localized: "Couldn't reach \(link.displayAddress) from this phone. Check that the phone is on the same network as the server, or that your VPN is on.",
            comment: "The placeholder is the server's address."
        ), retry: link)
    }

    private func resetStatus() {
        if status != .working { status = .idle }
    }

    /// A changed server address invalidates the last handshake — re-verify on
    /// the next Sign In.
    private func resetHandshake() {
        handshake = .idle
        verifiedURL = nil
        resetStatus()
    }

    /// Maps errors to the copy the handoff doc specifies (§1–2).
    private func message(for error: Error) -> String {
        if let apiError = error as? WorkoutAPIError {
            switch apiError {
            case .invalidCredentials: return String(localized: "Incorrect username or password.")
            case .rateLimited: return String(localized: "Too many attempts. Wait a minute and try again.")
            case .notLoopbackServer: return String(localized: "That address isn't a Loopback server.")
            case .databaseUnavailable: return String(localized: "Server reached, but its database is down. Try again shortly.")
            case .redirected: return apiError.errorDescription ?? String(localized: "This address redirects to another one.")
            case .accountUnknown: return apiError.localizedDescription
            case .serverError(let code) where code == 401 || code == 403:
                return String(localized: "Incorrect username or password.")
            case .serverError:
                // It was reached: "check the address" would send them looking
                // in the wrong place.
                return apiError.errorDescription ?? String(localized: "Invalid response from server")
            default: break
            }
        }
        if error is URLError, let url = URL(string: trimmedURL), let advice = ServerReach.tailnetAdvice(for: url) {
            return String(
                localized: "Couldn't reach the server. \(advice)",
                comment: "The placeholder is a few sentences of advice about Tailscale, already in the reader's language."
            )
        }
        return String(localized: "Couldn't reach the server. Check the address.")
    }

    // MARK: - UI helpers

    @ViewBuilder
    private func actionLabel(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: LB.Space.sm) {
            if status == .working {
                ProgressView()
                    .controlSize(.small)
                    .tint(LB.accent)
            }
            Text(status == .working ? "Connecting…" : title)
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if case .failed(let message) = status {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.red)
        }
    }

    /// A failed QR code sign-in, with another go at the same code when that
    /// can still work.
    @ViewBuilder
    private var pairingStatusRows: some View {
        if case .failed(let message, let retry) = pairing {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.red)
            if let retry {
                Button("Try Again") { connect(retry) }
            }
        }
    }

    /// Server-identity + version readout under the URL field: a green tick when
    /// the handshake succeeds, an amber/muted warning when the version is out
    /// of range (sign-in still available via "Sign In Anyway").
    @ViewBuilder
    private var handshakeRow: some View {
        switch handshake {
        case .idle:
            EmptyView()
        case .verified(let text):
            Label(text, systemImage: "checkmark.seal.fill")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.green)
        case .warning(let compatibility):
            if let message = compatibility.message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.lbBody(.secondary))
                    .foregroundStyle(compatibility.isSevere ? LB.amber : LB.textSecondary)
            }
        }
    }
}

#Preview {
    NavigationStack {
        LoginView(session: SessionStore(
            apiClient: WorkoutAPIClient(),
            workoutManager: WorkoutManager()
        ))
    }
    .preferredColorScheme(.dark)
}
