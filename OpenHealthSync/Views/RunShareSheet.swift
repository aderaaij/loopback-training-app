//
//  RunShareSheet.swift
//  OpenHealthSync
//
//  Share a finished run as a picture: the sheet that shows the card, the two
//  switches for what is on it, and the button to the system share sheet.
//  What is shown is the picture itself, not a view that looks like it.
//
//  The picture is made on the phone from what the run's screen has loaded.
//  Nothing is uploaded and nothing is asked of Apple Health or the server.
//
//  A photo to go behind the figures is picked in the system's own picker,
//  which hands over that one photo and no access to the others. It is kept
//  only as long as the sheet is open.
//

import CoreTransferable
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Sheet

struct RunShareSheet: View {
    let summary: WorkoutSummary
    /// What the run's screen read from Apple Health, if that worked.
    let detailed: DetailedWorkout?
    /// The planned session the run counts for, if any.
    let sessionTitle: String?

    @Environment(\.dismiss) private var dismiss
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @AppStorage(RunSharePreferences.formatKey) private var format: RunShareFormat = .story
    /// On: the route is why a run makes a picture, and what is drawn is a
    /// shape with both ends left off, shown here before anything is shared.
    @AppStorage(RunSharePreferences.showRouteKey) private var showRoute = true
    /// Off: heart rate is health data, and says more about a person than
    /// about a run.
    @AppStorage(RunSharePreferences.showHeartRateKey) private var showHeartRate = false

    @State private var run: RunShareRun?
    /// The newest picture and what it was drawn from. It stays up while the
    /// next one is drawn, so a flipped switch doesn't blink.
    @State private var drawn: (request: Request, picture: RunSharePicture)?

    /// What the photo picker hands back: a claim on one photo, not the photo.
    @State private var picked: PhotosPickerItem?
    /// The photo behind the figures. Never stored: gone when the sheet is.
    @State private var photo: RunSharePhoto?
    @State private var photoLoading = false
    @State private var photoFailed = false

    private var content: RunShareCardContent? {
        run.map {
            RunShareCardContent(
                run: $0, showRoute: showRoute, showHeartRate: showHeartRate, overPhoto: photo != nil, units: units
            )
        }
    }

    /// What a picture is drawn from. A change to any of it draws a new one.
    private struct Request: Equatable {
        let content: RunShareCardContent?
        let format: RunShareFormat
        let photo: RunSharePhoto?
    }

    private var request: Request { Request(content: content, format: format, photo: photo) }

    /// The picture on show, once it is the one the switches ask for. Only
    /// that one can be shared.
    private var current: RunSharePicture? {
        drawn.flatMap { $0.request == request ? $0.picture : nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                LBSection(bare: true, gap: LB.Space.lg) {
                    preview
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }

                LBSection {
                    Picker(selection: $format) {
                        ForEach(RunShareFormat.allCases) { format in
                            Text(format.label).tag(format)
                        }
                    } label: {
                        Text("Format", comment: "Name of a choice between two shapes of a picture to share: tall for a story, or less tall for a post.")
                    }
                    .pickerStyle(.segmented)

                    photoRows
                } footer: {
                    if photoFailed {
                        Text("That photo couldn't be loaded. Try another one.")
                    }
                }

                if run?.route != nil || run?.averageHeartRate != nil {
                    LBSection {
                        if run?.route != nil {
                            Toggle("Show route", isOn: $showRoute)
                        }
                        if run?.averageHeartRate != nil {
                            Toggle("Show heart rate", isOn: $showHeartRate)
                        }
                    } footer: {
                        if run?.route != nil {
                            Text("The route is drawn as a line, without a map, place names or coordinates. The first and last stretch are left off, so the line doesn't start or end at your door.")
                        }
                    }
                }

                LBSection(bare: true) {
                    shareButton
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("The picture is made on this phone. Nothing is uploaded.")
                }
            }
            .lbList()
            .navigationTitle("Share run")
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
        .task {
            run = await RunShareRun.prepared(summary: summary, detailed: detailed, sessionTitle: sessionTitle)
        }
        .task(id: request) {
            let request = request
            guard let content = request.content,
                  let picture = await RunSharePicture.make(of: content, format: request.format, photo: request.photo)
            else { return }
            // A switch flipped meanwhile has its own picture on the way.
            guard !Task.isCancelled else { return }
            drawn = (request, picture)
        }
        .task(id: picked) {
            guard let picked else { return }
            photoFailed = false
            photoLoading = true
            // A photo kept in iCloud is fetched first, which can take a while.
            let data = try? await picked.loadTransferable(type: Data.self)
            var loaded: RunSharePhoto?
            if let data {
                loaded = await RunSharePhoto.loaded(from: data)
            }
            // Another photo picked meanwhile is being read in its own turn.
            guard !Task.isCancelled else { return }
            photoLoading = false
            if let loaded {
                photo = loaded
            } else {
                photoFailed = true
            }
        }
    }

    // MARK: Photo

    /// A photo of your own behind the figures: pick one, pick another, or
    /// take it off again. With the shape of the picture, since both are
    /// about how it looks and not about what it tells.
    @ViewBuilder
    private var photoRows: some View {
        Group {
            PhotosPicker(selection: $picked, matching: .images) {
                HStack(spacing: LB.Space.sm) {
                    Label {
                        if photo == nil {
                            Text("Add photo", comment: "Button on the screen that shares a picture of a run: opens the photo library to pick a photo to go behind the run's figures.")
                        } else {
                            Text("Change photo", comment: "Button on the screen that shares a picture of a run: opens the photo library to pick another photo in place of the one behind the run's figures.")
                        }
                    } icon: {
                        Image(systemName: "photo")
                    }
                    Spacer(minLength: 0)
                    if photoLoading {
                        ProgressView()
                    }
                }
            }
            .tint(LB.accent)

            if photo != nil {
                Button(role: .destructive) {
                    picked = nil
                    photo = nil
                    photoFailed = false
                } label: {
                    Text("Remove photo", comment: "Button on the screen that shares a picture of a run: takes the photo behind the run's figures off again.")
                }
            }
        }
    }

    // MARK: Preview

    /// The picture, as large as fits beside the controls. While the first
    /// one is drawn, its place is held in the same shape.
    private var preview: some View {
        ZStack {
            if let picture = drawn?.picture {
                Image(uiImage: picture.image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(Text("Picture to share", comment: "VoiceOver name of the preview of a picture of a run. Its description follows."))
                    .accessibilityValue(picture.spokenDescription)
            } else {
                LB.surfaceSunken
                    .aspectRatio(format.canvas.width / format.canvas.height, contentMode: .fit)
                    .overlay { ProgressView().tint(LB.accent) }
                    .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous))
        // The card is the colour of the sheet behind it: the border is
        // where the picture ends.
        .overlay(
            RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous)
                .strokeBorder(LB.lineStrong, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, maxHeight: Self.previewHeight)
    }

    /// Tall enough to judge the card, short enough to leave the switches on
    /// screen with it.
    private static let previewHeight: CGFloat = 380

    // MARK: Share

    @ViewBuilder
    private var shareButton: some View {
        if let picture = current {
            ShareLink(
                item: picture,
                preview: SharePreview(picture.title, image: Image(uiImage: picture.image))
            ) {
                shareLabel(enabled: true)
            }
            .buttonStyle(.plain)
        } else {
            shareLabel(enabled: false)
                .accessibilityHidden(true)
        }
    }

    private func shareLabel(enabled: Bool) -> some View {
        HStack(spacing: LB.Space.sm) {
            Image(systemName: "square.and.arrow.up")
            Text("Share", comment: "Button, a verb: opens the system share sheet.")
        }
        .font(.lbBody(.body, .semibold))
        .foregroundStyle(LB.bg)
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.md)
        .background(
            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                .fill(enabled ? LB.accent : LB.accent.opacity(0.4))
        )
    }
}

// MARK: - Picture

/// A drawn card: the image as the sheet shows it and the PNG file the share
/// sheet hands on. Receivers get a real picture, so Save Image, Messages and
/// the rest treat it as one.
nonisolated struct RunSharePicture: Transferable, Sendable {
    let format: RunShareFormat
    let image: UIImage
    /// 8 bits a channel, sRGB, no transparency. The file says nothing but
    /// its own size and colour space: no place, no phone, no time.
    let png: Data
    /// The run's name, for the share sheet's own header.
    let title: String
    let spokenDescription: String
    /// "Loopback 2026-12-10": no place in a file name either.
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName { $0.fileName }
    }

    /// Draws the card off screen and encodes it. Drawing has to happen on
    /// the main actor; the encoding, which is the slow half, does not.
    ///
    /// - Parameter photo: A photo to draw the card over. Only its pixels end
    ///   up in the picture: the bitmap and the file are made here.
    @MainActor
    static func make(
        of content: RunShareCardContent, format: RunShareFormat, photo: RunSharePhoto? = nil
    ) async -> RunSharePicture? {
        guard let bitmap = draw(content, format: format, photo: photo?.image),
              let png = await encoded(bitmap)
        else { return nil }
        // The day of the run, as on the card.
        let day = content.date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return RunSharePicture(
            format: format,
            image: UIImage(cgImage: bitmap, scale: RunShareFormat.pixelsPerPoint, orientation: .up),
            png: png,
            title: content.title,
            spokenDescription: content.spokenDescription,
            fileName: "Loopback \(day)"
        )
    }

    /// The card in a bitmap of this file's own making, so the pixel size and
    /// the colour space are what is written here, not what the screen of
    /// the phone at hand happens to have.
    @MainActor
    private static func draw(_ content: RunShareCardContent, format: RunShareFormat, photo: UIImage?) -> CGImage? {
        let renderer = ImageRenderer(content: RunShareCard(content: content, format: format, photo: photo))
        renderer.proposedSize = ProposedViewSize(format.canvas)
        let scale = RunShareFormat.pixelsPerPoint
        var bitmap: CGImage?
        renderer.render(rasterizationScale: scale) { size, draw in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: nil,
                    width: Int((size.width * scale).rounded()),
                    height: Int((size.height * scale).rounded()),
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                  )
            else { return }
            context.scaleBy(x: scale, y: scale)
            draw(context)
            bitmap = context.makeImage()
        }
        return bitmap
    }

    @concurrent
    private static func encoded(_ bitmap: CGImage) async -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, bitmap, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
