//
//  RunSharePhoto.swift
//  OpenHealthSync
//
//  A photo of the athlete's own to go behind the figures on the picture of a
//  run. It comes from the system's photo picker, which runs outside the app:
//  Loopback is handed the one photo that was picked and can see none of the
//  others, so no permission is asked. The photo is held while the share
//  sheet is open and nowhere after.
//
//  Only its pixels are used. What its file says about where and when it was
//  taken never reaches the picture, which is a new image of this app's own
//  making (see RunSharePicture).
//

import ImageIO
import UIKit

nonisolated struct RunSharePhoto: Sendable, Equatable {
    /// A new one for every photo picked: the same photo picked twice is two.
    let id = UUID()
    /// Upright, and no larger than the picture can use.
    let image: UIImage

    static func == (one: RunSharePhoto, other: RunSharePhoto) -> Bool {
        one.id == other.id
    }

    /// The longer side a photo is brought down to, in pixels. A photo wider
    /// than it is tall has to fill a picture 1920 pixels high, so it needs
    /// more than that across.
    static let longestSide = 2880

    /// Off the main thread: a photo from a phone is tens of megapixels.
    @concurrent
    static func loaded(from data: Data) async -> RunSharePhoto? {
        RunSharePhoto(data: data)
    }

    /// Nil when the data is not a picture ImageIO can read.
    init?(data: Data) {
        let reading: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, reading as CFDictionary) else {
            return nil
        }
        let smaller: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Turned the way it was taken: the file may hold it on its side.
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.longestSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, smaller as CFDictionary) else {
            return nil
        }
        image = UIImage(cgImage: pixels)
    }
}
