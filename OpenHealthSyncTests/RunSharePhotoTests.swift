//
//  RunSharePhotoTests.swift
//  OpenHealthSyncTests
//
//  A photo of the athlete's own behind the figures on the picture of a run
//  (Views/RunSharePhoto, Models/RunShareModels): how a picked photo is read,
//  what a card over a photo leaves off, and that nothing the photo's file
//  says about place and time reaches the picture that is shared.
//

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import OpenHealthSync

@MainActor
@Suite("A photo behind the picture of a run")
struct RunSharePhotoTests {
    // MARK: Made-up photos

    /// A JPEG of one colour, with whatever its file is to say about itself.
    private func jpeg(width: Int, height: Int, saying properties: [CFString: Any] = [:]) throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func properties(of data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    // MARK: A made-up run

    /// Two kilometers east, then two north, a reading every twenty meters.
    private func route() throws -> RunShareRoute {
        let metersPerDegree = 111_320.0
        let eastScale = metersPerDegree * cos(45.0 * .pi / 180)
        let steps = stride(from: 0.0, through: 2000, by: 20)
        func fix(_ latitude: Double, _ longitude: Double) -> RoutePoint {
            RoutePoint(
                timestamp: Date(timeIntervalSince1970: 0), latitude: latitude, longitude: longitude,
                altitude: 0, speed: 3, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5
            )
        }
        let east = steps.map { fix(45, 7 + $0 / eastScale) }
        let north = steps.dropFirst().map { fix(45 + $0 / metersPerDegree, 7 + 2000 / eastScale) }
        return try #require(RunShareRoute(route: east + north))
    }

    private func run(route: RunShareRoute?, splits: [Double] = []) -> RunShareRun {
        RunShareRun(
            title: "Easy run", date: Date(timeIntervalSince1970: 0), distance: 4000, duration: 1500,
            averageHeartRate: 140, elevationGain: nil, effort: nil, splitPaces: splits, route: route
        )
    }

    // MARK: Reading a photo

    @Test func aLargePhotoIsBroughtDownAndTurnedUpright() throws {
        // Held on its side in the file, as a phone held upright saves it.
        let data = try jpeg(width: 3200, height: 1600, saying: [kCGImagePropertyOrientation: 6])
        let photo = try #require(RunSharePhoto(data: data))
        let pixels = try #require(photo.image.cgImage)

        #expect(pixels.height == RunSharePhoto.longestSide)
        #expect(pixels.width == RunSharePhoto.longestSide / 2)
    }

    @Test func aSmallPhotoIsLeftItsSize() throws {
        let photo = try #require(RunSharePhoto(data: try jpeg(width: 400, height: 300)))
        let pixels = try #require(photo.image.cgImage)

        #expect(pixels.width == 400)
        #expect(pixels.height == 300)
    }

    @Test func whatIsNotAPictureIsNoPhoto() {
        #expect(RunSharePhoto(data: Data("not a picture".utf8)) == nil)
        #expect(RunSharePhoto(data: Data()) == nil)
    }

    @Test func theSamePhotoPickedTwiceIsTwoPhotos() throws {
        let data = try jpeg(width: 40, height: 30)
        let first = try #require(RunSharePhoto(data: data))
        let second = try #require(RunSharePhoto(data: data))

        #expect(first == first)
        #expect(first != second)
    }

    // MARK: The card over a photo

    @Test func theSplitsStayOffAPhoto() throws {
        let run = run(route: nil, splits: [300, 310, 305])
        let plain = RunShareCardContent(run: run, showRoute: true, showHeartRate: false, units: .metric)
        let overPhoto = RunShareCardContent(
            run: run, showRoute: true, showHeartRate: false, overPhoto: true, units: .metric
        )

        #expect(plain.graphic == .splits([300, 310, 305]))
        #expect(overPhoto.graphic == RunShareGraphic.none)
    }

    @Test func theRouteStaysOnAPhotoUntilItIsSwitchedOff() throws {
        let run = run(route: try route(), splits: [300, 310])
        let shown = RunShareCardContent(
            run: run, showRoute: true, showHeartRate: false, overPhoto: true, units: .metric
        )
        let hidden = RunShareCardContent(
            run: run, showRoute: false, showHeartRate: false, overPhoto: true, units: .metric
        )

        #expect(shown.graphic == .route(try route()))
        #expect(hidden.graphic == RunShareGraphic.none)
    }

    @Test func thePictureInWordsSaysThereIsAPhoto() throws {
        let run = run(route: try route())
        let plain = RunShareCardContent(run: run, showRoute: true, showHeartRate: false, units: .metric)
        let overPhoto = RunShareCardContent(
            run: run, showRoute: true, showHeartRate: false, overPhoto: true, units: .metric
        )

        #expect(overPhoto.spokenDescription.hasPrefix(plain.spokenDescription))
        #expect(overPhoto.spokenDescription.count > plain.spokenDescription.count)
    }

    // MARK: Where the small route sits

    @Test func theRouteCanSitInACornerOfItsRoom() throws {
        let route = try route()
        // Wider than the route is, so there is room left to sit in.
        let room = CGRect(x: 10, y: 20, width: 300, height: 100)

        let centered = route.points(in: room)
        let cornered = route.points(in: room, anchor: CGPoint(x: 0, y: 1))

        let left = try #require(cornered.map(\.x).min())
        let bottom = try #require(cornered.map(\.y).max())
        #expect(abs(left - room.minX) < 0.001)
        #expect(abs(bottom - room.maxY) < 0.001)

        let centeredLeft = try #require(centered.map(\.x).min())
        let centeredRight = try #require(centered.map(\.x).max())
        #expect(abs((centeredLeft + centeredRight) / 2 - room.midX) < 0.001)
        // The same drawing, only moved.
        #expect(abs((centeredRight - centeredLeft) - ((cornered.map(\.x).max() ?? 0) - left)) < 0.001)
    }

    // MARK: What the shared file says

    @Test func thePictureCarriesNothingThePhotoFileSaid() async throws {
        let told: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 10.0, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 20.0, kCGImagePropertyGPSLongitudeRef: "E",
            ] as [CFString: Any],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:01:01 10:00:00",
            ] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "A camera", kCGImagePropertyTIFFModel: "A model",
            ] as [CFString: Any],
        ]
        let data = try jpeg(width: 600, height: 800, saying: told)
        // The made-up photo does say where and when: otherwise this proves
        // nothing.
        #expect(try properties(of: data)[kCGImagePropertyGPSDictionary] != nil)

        let photo = try #require(RunSharePhoto(data: data))
        let content = RunShareCardContent(
            run: run(route: try route()), showRoute: true, showHeartRate: false, overPhoto: true, units: .metric
        )
        let picture = try #require(await RunSharePicture.make(of: content, format: .story, isDark: true, photo: photo))

        let said = try properties(of: picture.png)
        #expect(said[kCGImagePropertyGPSDictionary] == nil)
        #expect(said[kCGImagePropertyTIFFDictionary] == nil)
        let exif = said[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(said[kCGImagePropertyPixelWidth] as? Int == 1080)
        #expect(said[kCGImagePropertyPixelHeight] as? Int == 1920)
    }
}
