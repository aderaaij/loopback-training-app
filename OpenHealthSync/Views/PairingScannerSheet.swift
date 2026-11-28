//
//  PairingScannerSheet.swift
//  OpenHealthSync
//
//  The camera on the sign-in screen: reads the QR code from the server's
//  dashboard (Settings → Connect the iPhone app) and hands back the link in
//  it. Any other QR code is named as such and scanning goes on.
//

import AVFoundation
import SwiftUI
import UIKit
import Vision
import VisionKit

struct PairingScannerSheet: View {
    /// Called once, with the first Loopback link read. The caller closes the
    /// sheet.
    let onLink: (PairingLink) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var camera: CameraState = .checking
    /// Set when the last code read wasn't one of ours.
    @State private var sawOtherCode = false
    @State private var found = false

    private enum CameraState {
        case checking
        case ready
        /// The athlete said no, or the phone's restrictions do.
        case denied
        /// No camera this can scan with (the simulator, for one).
        case unsupported
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LB.bg)
                .navigationTitle("Scan QR Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
        .task { await checkCamera() }
    }

    @ViewBuilder
    private var content: some View {
        switch camera {
        case .checking:
            ProgressView().tint(LB.accent)
        case .ready:
            ScannerView(onRead: read, onEmpty: { sawOtherCode = false })
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) { hint }
        case .denied:
            ContentUnavailableView {
                Label("Camera access is off", systemImage: "camera.fill")
            } description: {
                Text("Loopback needs the camera to read the QR code. Allow it in Settings, or go back and sign in with your username and password.")
            } actions: {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        case .unsupported:
            ContentUnavailableView(
                "Scanning isn't available here",
                systemImage: "qrcode.viewfinder",
                description: Text("This device has no camera Loopback can scan with. Go back and sign in with your username and password.")
            )
        }
    }

    private var hint: some View {
        VStack(spacing: LB.Space.xs) {
            Text(sawOtherCode ? "That isn't a Loopback code" : "Point the camera at the code")
                .font(.lbBody(.body, .semibold))
                .foregroundStyle(sawOtherCode ? LB.amber : LB.textPrimary)
            Text("In your server's dashboard: Settings, then Connect the iPhone app.")
                .font(.lbBody(.secondary))
                .foregroundStyle(LB.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(LB.Space.lg)
        .frame(maxWidth: .infinity)
        .background(LB.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous))
        .padding(LB.Space.lg)
    }

    private func read(_ text: String) {
        guard !found else { return }
        guard let link = PairingLink(text) else {
            sawOtherCode = true
            return
        }
        found = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onLink(link)
    }

    private func checkCamera() async {
        guard DataScannerViewController.isSupported else {
            camera = .unsupported
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            camera = .ready
        case .notDetermined:
            camera = await AVCaptureDevice.requestAccess(for: .video) ? .ready : .denied
        default:
            camera = .denied
        }
    }
}

/// VisionKit's live scanner, limited to QR codes.
private struct ScannerView: UIViewControllerRepresentable {
    let onRead: (String) -> Void
    /// No code is in the picture any more.
    let onEmpty: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onRead: onRead, onEmpty: onEmpty)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onRead = onRead
        context.coordinator.onEmpty = onEmpty
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onRead: (String) -> Void
        var onEmpty: () -> Void

        init(onRead: @escaping (String) -> Void, onEmpty: @escaping () -> Void) {
            self.onRead = onRead
            self.onEmpty = onEmpty
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for case .barcode(let barcode) in addedItems {
                if let text = barcode.payloadStringValue {
                    onRead(text)
                }
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didRemove removedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            if allItems.isEmpty {
                onEmpty()
            }
        }
    }
}
