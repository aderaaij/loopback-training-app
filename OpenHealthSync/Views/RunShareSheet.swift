//
//  RunShareSheet.swift
//  OpenHealthSync
//
//  Share a finished run as a picture: the sheet that shows the card, the
//  switches for what is on it, and the button to the system share sheet.
//  What is shown is the picture itself, not a view that looks like it.
//
//  The picture is made on the phone from what the run's screen has loaded.
//  Nothing is uploaded and nothing is asked of Apple Health or the server.
//  With the map switched on, the phone asks Apple Maps for the area of the
//  run, as the run's own screen does; the sheet says so where it is chosen.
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
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @AppStorage(RunSharePreferences.formatKey) private var format: RunShareFormat = .story
    /// On: the route is why a run makes a picture, and what is drawn is a
    /// shape with both ends left off, shown here before anything is shared.
    @AppStorage(RunSharePreferences.showRouteKey) private var showRoute = true
    /// Off: a map says where someone runs, which the line alone does not.
    @AppStorage(RunSharePreferences.showMapKey) private var showMap = false
    /// Off: heart rate is health data, and says more about a person than
    /// about a run.
    @AppStorage(RunSharePreferences.showHeartRateKey) private var showHeartRate = false

    @State private var run: RunShareRun?
    /// The newest picture and what it was drawn from. It stays up while the
    /// next one is drawn, so a flipped switch doesn't blink.
    @State private var drawn: (request: Request, picture: RunSharePicture)?
    /// The last map fetched, so that a switch which leaves the map as it was
    /// doesn't ask Apple for it again.
    @State private var map: RunShareMap?

    /// What the photo picker hands back: a claim on one photo, not the photo.
    @State private var picked: PhotosPickerItem?
    /// The photo behind the figures. Never stored: gone when the sheet is.
    @State private var photo: RunSharePhoto?
    @State private var photoLoading = false
    @State private var photoFailed = false

    @State private var previewHeight: CGFloat = 380

    private var content: RunShareCardContent? {
        run.map {
            RunShareCardContent(
                run: $0, showRoute: showRoute, showMap: showMap, showHeartRate: showHeartRate,
                overPhoto: photo != nil, units: units
            )
        }
    }

    /// The card asked for has a map on it.
    private var wantsMap: Bool {
        if case .map = content?.graphic { true } else { false }
    }

    /// What a picture is drawn from. A change to any of it draws a new one.
    private struct Request: Equatable {
        let content: RunShareCardContent?
        let format: RunShareFormat
        let photo: RunSharePhoto?
        /// The card looks as the app does: its theme, light or dark.
        let theme: LBTheme
        let isDark: Bool
    }

    private var request: Request {
        Request(
            content: content, format: format, photo: photo,
            theme: LBThemeStore.shared.look.theme, isDark: colorScheme == .dark
        )
    }

    /// The picture on show, once it is the one the switches ask for. Only
    /// that one can be shared.
    private var current: RunSharePicture? {
        drawn.flatMap { $0.request == request ? $0.picture : nil }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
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
                                // Over a photo the route is a small line, and
                                // there is no room for a map.
                                if showRoute, photo == nil {
                                    Toggle(isOn: $showMap) {
                                        Text("Show map", comment: "Switch on the screen that shares a picture of a run: puts a map behind the line of the route.")
                                    }
                                }
                            }
                            if run?.averageHeartRate != nil {
                                Toggle("Show heart rate", isOn: $showHeartRate)
                            }
                        } footer: {
                            if run?.route != nil {
                                routeNote
                                .id(Self.routeNoteRow)
                            }
                        }
                    }

                    LBSection(bare: true, gap: LB.Space.md) {
                    } footer: {
                        if wantsMap {
                            Text("The picture is made on this phone. For the map, the phone asks Apple Maps for the area of your run. The run itself is not sent anywhere.")
                        } else {
                            Text("The picture is made on this phone. Nothing is uploaded.")
                        }
                    }
                }
                .lbList()
                // What a map gives away is said under the switches, where the
                // Share button can cover it: it comes into view with the map.
                .onChange(of: showMap) { _, isOn in
                    guard isOn else { return }
                    withAnimation { page.scrollTo(Self.routeNoteRow, anchor: .bottom) }
                }
                // The room between the title and the Share button.
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    previewHeight = Self.previewHeight(inRoomOf: height)
                }
                // Stays on screen while the picture and its options scroll behind.
                .safeAreaBar(edge: .bottom) {
                    shareButton
                        .padding(.horizontal, LB.Space.lg)
                        .padding(.vertical, LB.Space.sm)
                }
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
        }
        .presentationBackground(LB.bg)
        .presentationDragIndicator(.visible)
        // Again when the server's name for the session comes in late: the
        // sheet can be opened before that.
        .task(id: sessionTitle) {
            run = await RunShareRun.prepared(summary: summary, detailed: detailed, sessionTitle: sessionTitle)
        }
        .task(id: request) {
            let request = request
            guard let content = request.content,
                  let picture = await RunSharePicture.make(
                    of: content, format: request.format, isDark: request.isDark, photo: request.photo, reusing: map
                  )
            else { return }
            // A switch flipped meanwhile has its own picture on the way.
            guard !Task.isCancelled else { return }
            if let fetched = picture.map { map = fetched }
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

    /// What the route on the picture gives away, under the switches that
    /// decide it.
    @ViewBuilder
    private var routeNote: some View {
        if !wantsMap {
            Text("The route is drawn as a line, without a map, place names or coordinates. The first and last stretch are left off, so the line doesn't start or end at your door.")
        } else if current?.mapMissing == true {
            Text("The map couldn't be loaded, so this picture shows the route as a line. The first and last stretch are left off.")
        } else {
            Text("The map shows the area you ran in, with its street and place names: anyone who sees the picture can tell where you run. The first and last stretch of the route are still left off.")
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
        // A map takes a moment to come. Any other picture is there at once.
        .overlay {
            if wantsMap, drawn != nil, current == nil {
                ProgressView().tint(LB.accent)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous))
        // The card is the colour of the sheet behind it: the border is
        // where the picture ends.
        .overlay(
            RoundedRectangle(cornerRadius: LB.Radius.card, style: .continuous)
                .strokeBorder(LB.lineStrong, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, maxHeight: previewHeight)
    }

    /// Tall enough to judge the card, short enough to leave the switches on
    /// screen with it, also on a small phone. On its side a phone has no
    /// room for both, and the picture goes first.
    private static func previewHeight(inRoomOf height: CGFloat) -> CGFloat {
        min(380, max(240, (height * 0.6).rounded()))
    }

    private static let routeNoteRow = "routeNote"

    // MARK: Share

    @ViewBuilder
    private var shareButton: some View {
        if let picture = current {
            ShareLink(
                item: picture,
                preview: SharePreview(picture.title, image: Image(uiImage: picture.image))
            ) {
                RunShareLabel(enabled: true)
            }
            .buttonStyle(.plain)
        } else {
            RunShareLabel(enabled: false)
                .accessibilityHidden(true)
        }
    }
}

/// The button at the foot of a sheet that opens the system share sheet.
struct RunShareLabel: View {
    let enabled: Bool

    var body: some View {
        HStack(spacing: LB.Space.sm) {
            Image(systemName: "square.and.arrow.up")
            Text("Share", comment: "Button, a verb: opens the system share sheet.")
        }
        .font(.lbBody(.body, .semibold))
        .foregroundStyle(enabled ? LB.onAccent : LB.textTertiary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, LB.Space.md)
        .background(
            RoundedRectangle(cornerRadius: LB.Radius.inner, style: .continuous)
                .fill(enabled ? LB.accent : LB.surfaceTile)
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
    /// 8 bits a channel, sRGB, no transparency. Beside the picture the file
    /// says nothing but its own size and colour space: no place, no phone,
    /// no time.
    let png: Data
    /// The map the picture was drawn with, if it has one.
    let map: RunShareMap?
    /// A map was asked for and could not be had: the route is a line.
    let mapMissing: Bool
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
    /// - Parameters:
    ///   - isDark: Whether the card and its map are dark or light.
    ///   - photo: A photo to draw the card over. Only its pixels end up in
    ///     the picture: the bitmap and the file are made here.
    ///   - kept: A map fetched earlier, used again if it is the one this
    ///     card needs.
    @MainActor
    static func make(
        of content: RunShareCardContent, format: RunShareFormat, isDark: Bool,
        photo: RunSharePhoto? = nil, reusing kept: RunShareMap? = nil
    ) async -> RunSharePicture? {
        var content = content
        var map: RunShareMap?
        var mapMissing = false
        if case .map(let route) = content.graphic {
            let size = mapSize(on: content, format: format)
            if let kept, kept.fits(route, size: size, isDark: isDark) {
                map = kept
            } else {
                map = await RunShareMap.make(of: route, size: size, isDark: isDark)
            }
            // No map, no reason to keep anyone from sharing: the line.
            if map == nil {
                content = content.withoutMap
                mapMissing = true
            }
        }

        guard let bitmap = draw(content, format: format, isDark: isDark, photo: photo?.image, map: map),
              let png = await encoded(bitmap)
        else { return nil }
        // The day of the run, as on the card.
        let day = content.date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return RunSharePicture(
            format: format,
            image: UIImage(cgImage: bitmap, scale: RunShareFormat.pixelsPerPoint, orientation: .up),
            png: png,
            map: map,
            mapMissing: mapMissing,
            title: content.title,
            spokenDescription: content.spokenDescription,
            fileName: "Loopback \(day)"
        )
    }

    /// The card in a bitmap of this file's own making, so the pixel size and
    /// the colour space are what is written here, not what the screen of
    /// the phone at hand happens to have.
    @MainActor
    private static func draw(
        _ content: RunShareCardContent, format: RunShareFormat, isDark: Bool, photo: UIImage?, map: RunShareMap?
    ) -> CGImage? {
        let renderer = ImageRenderer(
            content: RunShareCard(content: content, format: format, isDark: isDark, photo: photo, map: map)
        )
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

    /// How large the map on this card is, found by laying the card out once
    /// with the map's place empty. Its size hangs on the rest of the card:
    /// a name of two lines or a second row of figures leaves it less room.
    @MainActor
    private static func mapSize(on content: RunShareCardContent, format: RunShareFormat) -> CGSize {
        let measure = RunShareMapMeasure()
        let renderer = ImageRenderer(
            // Light or dark, the measures are the same.
            content: RunShareCard(content: content, format: format, isDark: true, measure: measure)
        )
        renderer.proposedSize = ProposedViewSize(format.canvas)
        _ = renderer.cgImage
        return measure.size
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
