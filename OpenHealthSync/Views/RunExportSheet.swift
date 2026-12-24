//
//  RunExportSheet.swift
//  OpenHealthSync
//
//  Export a finished run as a GPX file: the sheet that says what the file
//  gives away, the switch that takes the start and the finish out of it, and
//  the button to the system share sheet.
//
//  The file is made on the phone from Apple Health and goes where the athlete
//  sends it. It is on disk only while it is handed over: gone when the sheet
//  closes, or when the app starts again.
//

import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

struct RunExportSheet: View {
    let summary: WorkoutSummary
    /// The planned session the run counts for, if any.
    let sessionTitle: String?
    let workoutManager: WorkoutManager

    @Environment(\.dismiss) private var dismiss
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    /// On each time the sheet opens, and not remembered: switched off once
    /// for a file of one's own, it must not be off for the next one.
    @State private var hidesEnds = true
    @State private var track: RunTrack?
    @State private var readFailed = false
    /// The newest file and the switch it was made for. No file: hiding the
    /// ends left nothing.
    @State private var made: (hidesEnds: Bool, file: RunFile?)?

    private struct Request: Equatable {
        let hidesEnds: Bool
        let hasTrack: Bool
        let sessionTitle: String?
    }

    /// Only the file the switch asks for can be shared.
    private var file: RunFile? {
        made.flatMap { $0.hidesEnds == hidesEnds ? $0.file : nil }
    }

    private var nothingLeft: Bool {
        made.map { $0.hidesEnds == hidesEnds && $0.file == nil } ?? false
    }

    var body: some View {
        NavigationStack {
            Form {
                LBSection(bare: true, gap: LB.Space.lg) {
                    Text("The file has your route, with the time and height at every point, and your heart rate and cadence if the run has them. It's for Files, a route planner or another training app.", comment: "On the screen that exports a run as a GPX file: what is in the file.")
                        .font(.lbBody(.body))
                        .foregroundStyle(LB.textSecondary)
                        // Off the edge of the list, which cuts a corner off
                        // the first letter.
                        .padding(.top, LB.Space.md)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }

                LBSection {
                    Toggle(isOn: $hidesEnds) {
                        Text("Hide start and finish", comment: "Switch on the screen that exports a run as a file: takes the places where the run began and ended out of it.")
                    }
                } footer: {
                    note
                }

                LBSection(bare: true) {
                    shareButton
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    if readFailed {
                        Text("Couldn't read the route from Health. Unlock your iPhone and try again.")
                    } else {
                        Text("The file is made on this phone and goes only where you send it.", comment: "On the screen that exports a run as a GPX file.")
                    }
                }
            }
            .lbList()
            .navigationTitle(Text("GPX file", comment: "A run as a file in the GPX format, which other apps read. A choice in a menu, and the title of the screen it opens."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Label {
                            Text("Close", comment: "Button that closes a sheet.")
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                    .tint(LB.textPrimary)
                }
            }
        }
        .presentationBackground(LB.bg)
        .presentationDragIndicator(.visible)
        .task { await read() }
        .onDisappear { RunFile.removeAll() }
        .task(id: Request(hidesEnds: hidesEnds, hasTrack: track != nil, sessionTitle: sessionTitle)) {
            guard let track else { return }
            let hidesEnds = hidesEnds
            let file = await RunFile.make(
                from: track, kind: summary.activityName, sessionTitle: sessionTitle,
                hiddenBy: hidesEnds ? .kept() : nil
            )
            guard !Task.isCancelled else { return }
            made = (hidesEnds, file)
        }
    }

    private func read() async {
        readFailed = false
        track = await workoutManager.getRunTrack(for: summary.id)
        readFailed = track == nil
    }

    // MARK: What it gives away

    @ViewBuilder
    private var note: some View {
        if !hidesEnds {
            Text("The file shows exactly where you started and finished. If you run from home, anyone who has the file can see where you live.", comment: "On the screen that exports a run as a GPX file, while the start and the finish are in it.")
        } else if nothingLeft {
            Text("This run never gets far enough from its start and finish to hide them. Switch this off to export all of it.", comment: "On the screen that exports a run as a GPX file: with the start and the finish hidden, nothing is left of the run.")
        } else {
            Text("Everything within at least \(hiddenDistance) of where you started and finished is left out, also where you pass there halfway. The rest still shows exactly where and when you ran.", comment: "On the screen that exports a run as a GPX file, while the start and the finish are left out. The placeholder is a distance with its unit, as in 200 m.")
        }
    }

    /// Rounded down in feet, so that "at least" stays true.
    private var hiddenDistance: String {
        units == .imperial ? "650 ft" : "\(Int(RunTrack.hiddenAtLeast)) m"
    }

    // MARK: Share

    @ViewBuilder
    private var shareButton: some View {
        if let file {
            ShareLink(
                item: file,
                preview: SharePreview(file.fileName)
            ) {
                RunShareLabel(enabled: true)
            }
            .buttonStyle(.plain)
        } else if readFailed {
            Button("Try Again") {
                Task { await read() }
            }
            .buttonStyle(.borderless)
            .tint(LB.accent)
            .frame(maxWidth: .infinity)
        } else if nothingLeft {
            RunShareLabel(enabled: false)
                .accessibilityHidden(true)
        } else {
            // A long route takes Health a moment.
            ProgressView()
                .tint(LB.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, LB.Space.md)
        }
    }
}

// MARK: - The way in

/// The share button on a run's page: straight to the picture, or with a route
/// a choice between the picture and the file.
struct RunShareButton: View {
    let hasRoute: Bool
    @Binding var sharing: Bool
    @Binding var exporting: Bool

    var body: some View {
        if hasRoute {
            Menu {
                Button {
                    sharing = true
                } label: {
                    Label {
                        Text("Picture", comment: "A choice in the menu that shares a run: as a picture, beside as a file.")
                    } icon: {
                        Image(systemName: "photo")
                    }
                }
                Button {
                    exporting = true
                } label: {
                    Label {
                        Text("GPX file", comment: "A run as a file in the GPX format, which other apps read. A choice in a menu, and the title of the screen it opens.")
                    } icon: {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                }
            } label: {
                label
            }
        } else {
            Button {
                sharing = true
            } label: {
                label
            }
        }
    }

    private var label: some View {
        Label {
            Text("Share run")
        } icon: {
            Image(systemName: "square.and.arrow.up")
        }
    }
}

// MARK: - Handing it over

nonisolated extension UTType {
    /// Not a type iOS knows by itself: Info.plist brings the declaration.
    static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
}

nonisolated extension RunFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .gpx) { SentTransferredFile(try $0.written()) }
    }
}
