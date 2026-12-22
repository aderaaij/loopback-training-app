//
//  RunShareMapTests.swift
//  OpenHealthSyncTests
//
//  The map behind the route on the picture of a run (Models/RunShareModels,
//  Views/RunShareMap): where the drawn line is put on earth, that the two
//  ends of a route stay off a card with a map as they do off one without,
//  and when a card has a map at all. Asking Apple for the map itself needs a
//  network, so that is not tested here.
//

import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import OpenHealthSync

@MainActor
@Suite("The map on the picture of a run")
struct RunShareMapTests {
    // A made-up route: two kilometers east, then two north, a reading every
    // twenty meters.
    private static let startLatitude = 45.0
    private static let startLongitude = 7.0
    private static let metersPerDegree = 111_320.0
    private static let eastScale = metersPerDegree * cos(startLatitude * .pi / 180)
    private static let leg = 2000.0

    private static var turnLongitude: Double { startLongitude + leg / eastScale }
    private static var endLatitude: Double { startLatitude + leg / metersPerDegree }

    private static func fix(_ latitude: Double, _ longitude: Double) -> RoutePoint {
        RoutePoint(
            timestamp: Date(timeIntervalSince1970: 0), latitude: latitude, longitude: longitude,
            altitude: 0, speed: 3, course: 0, horizontalAccuracy: 5, verticalAccuracy: 5
        )
    }

    private static var fixes: [RoutePoint] {
        let steps = stride(from: 0.0, through: leg, by: 20)
        return steps.map { fix(startLatitude, startLongitude + $0 / eastScale) }
            + steps.dropFirst().map { fix(startLatitude + $0 / metersPerDegree, turnLongitude) }
    }

    /// Meters between two places, flat, which is what the route itself uses.
    private static func meters(
        _ place: (latitude: Double, longitude: Double), fromLatitude latitude: Double, longitude: Double
    ) -> Double {
        hypot((place.longitude - longitude) * eastScale, (place.latitude - latitude) * metersPerDegree)
    }

    private func route() throws -> RunShareRoute {
        try #require(RunShareRoute(route: Self.fixes))
    }

    private func run(route: RunShareRoute?, splits: [Double] = []) -> RunShareRun {
        RunShareRun(
            title: "Easy run", date: Date(timeIntervalSince1970: 0), distance: 4000, duration: 1500,
            averageHeartRate: 140, elevationGain: nil, effort: nil, splitPaces: splits, route: route
        )
    }

    // MARK: Light or dark

    @Test(arguments: [true, false])
    func thePictureIsLightOrDarkAsTheAppIs(isDark: Bool) async throws {
        let content = RunShareCardContent(
            run: run(route: try route()), showRoute: true, showHeartRate: false, units: .metric
        )
        let picture = try #require(await RunSharePicture.make(of: content, format: .story, isDark: isDark))
        let image = try #require(picture.image.cgImage)

        // The first pixel is the card's ground: red, green, blue.
        let bytes = try #require(image.dataProvider?.data as Data?)
        let ground = LBThemeStore.shared.look.theme.palette(dark: isDark).bg
        for (index, shift) in [16, 8, 0].enumerated() {
            #expect(abs(Int(bytes[index]) - Int((ground >> UInt(shift)) & 0xFF)) <= 1)
        }
    }

    // MARK: Where the line is

    @Test func everyDrawnPointIsPutBackOnTheRoute() throws {
        let route = try route()
        let slack = 1e-6
        for point in route.points {
            let place = route.ground.coordinate(of: point)
            let onTheWayEast = abs(place.latitude - Self.startLatitude) < slack
                && place.longitude > Self.startLongitude - slack && place.longitude < Self.turnLongitude + slack
            let onTheWayNorth = abs(place.longitude - Self.turnLongitude) < slack
                && place.latitude > Self.startLatitude - slack && place.latitude < Self.endLatitude + slack
            #expect(onTheWayEast || onTheWayNorth, "\(place) is not on the route")
        }
    }

    @Test func theCornersOfTheDrawingAreTheCornersOnTheGround() throws {
        let route = try route()
        let places = route.points.map { route.ground.coordinate(of: $0) }
        let topLeft = route.ground.coordinate(of: .zero)
        let bottomRight = route.ground.coordinate(of: CGPoint(x: route.size.width, y: route.size.height))
        let slack = 1e-9

        #expect(abs(topLeft.latitude - (places.map(\.latitude).max() ?? 0)) < slack)
        #expect(abs(topLeft.longitude - (places.map(\.longitude).min() ?? 0)) < slack)
        #expect(abs(bottomRight.latitude - (places.map(\.latitude).min() ?? 0)) < slack)
        #expect(abs(bottomRight.longitude - (places.map(\.longitude).max() ?? 0)) < slack)
    }

    @Test func theEndsOfTheRouteStayOffTheMap() throws {
        let route = try route()
        // The line begins and ends on the circles, so a meter of slack.
        let nearest = RunShareRoute.hiddenRadius - 1
        for point in route.points {
            let place = route.ground.coordinate(of: point)
            #expect(Self.meters(place, fromLatitude: Self.startLatitude, longitude: Self.startLongitude) >= nearest)
            #expect(Self.meters(place, fromLatitude: Self.endLatitude, longitude: Self.turnLongitude) >= nearest)
        }
    }

    @Test func aPlaceAcrossTheDateLineIsStillAPlace() {
        let ground = RunShareRoute.Ground(north: -17, west: 179.9, latitudeSpan: 0.01, longitudeSpan: 0.2)
        let place = ground.coordinate(of: CGPoint(x: 1, y: 0))
        #expect(abs(place.longitude - (-179.9)) < 1e-9)
    }

    // MARK: When a card has a map

    @Test func aMapIsOnlyDrawnWhenAskedFor() throws {
        let run = run(route: try route())
        let plain = RunShareCardContent(run: run, showRoute: true, showHeartRate: false, units: .metric)
        let mapped = RunShareCardContent(run: run, showRoute: true, showMap: true, showHeartRate: false, units: .metric)

        #expect(plain.graphic == .route(try route()))
        #expect(mapped.graphic == .map(try route()))
        #expect(plain.spokenDescription != mapped.spokenDescription)
    }

    @Test func noRouteNoMap() throws {
        let hidden = RunShareCardContent(
            run: run(route: try route(), splits: [300, 310]),
            showRoute: false, showMap: true, showHeartRate: false, units: .metric
        )
        #expect(hidden.graphic == .splits([300, 310]))

        let indoors = RunShareCardContent(
            run: run(route: nil), showRoute: true, showMap: true, showHeartRate: false, units: .metric
        )
        #expect(indoors.graphic == RunShareGraphic.none)
    }

    @Test func overAPhotoThereIsNoMap() throws {
        // The photo has the middle of the card: the route is a small line
        // on it, whatever the map switch was left at.
        let card = RunShareCardContent(
            run: run(route: try route()), showRoute: true, showMap: true, showHeartRate: false,
            overPhoto: true, units: .metric
        )
        #expect(card.graphic == .route(try route()))
        #expect(card.withoutMap == card)
    }

    @Test func withoutItsMapACardIsTheCardWithTheLine() throws {
        let run = run(route: try route())
        let plain = RunShareCardContent(run: run, showRoute: true, showHeartRate: false, units: .metric)
        let mapped = RunShareCardContent(run: run, showRoute: true, showMap: true, showHeartRate: false, units: .metric)

        #expect(mapped.withoutMap == plain)
        #expect(mapped.withoutMap.spokenDescription == plain.spokenDescription)
        #expect(plain.withoutMap == plain)
    }

    @Test func noRoomNoMap() async throws {
        // A card that could not say how large its map is gets none, and
        // Apple is not asked.
        #expect(await RunShareMap.make(of: try route(), size: .zero, isDark: true) == nil)
    }
}
