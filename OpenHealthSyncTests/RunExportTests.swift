//
//  RunExportTests.swift
//  OpenHealthSyncTests
//
//  A run as a GPX file: what is in it, how it is written, and that a file
//  without the start and the finish does not give them away.
//

import Foundation
import Testing
@testable import OpenHealthSync

/// Runs on made-up ground: along the meridian at 20° east, from 10° north.
private enum Made {
    static let start = Date(timeIntervalSince1970: 1_780_000_000)
    static let metersPerDegree = 111_320.0
    static let shift = RunTrack.Shift(direction: 1, meters: 80)

    /// Meters north of where the run began, one for each second.
    static func route(_ meters: [Double], eastward: Double = 0, longitude: Double = 20, verticalAccuracy: Double = 5) -> [RoutePoint] {
        meters.enumerated().map { second, north in
            RoutePoint(timestamp: start.addingTimeInterval(Double(second)),
                       latitude: 10 + north / metersPerDegree, longitude: longitude + eastward * Double(second),
                       altitude: 12.34, speed: 3, course: 0,
                       horizontalAccuracy: 5, verticalAccuracy: verticalAccuracy)
        }
    }

    static func meters(_ point: RunTrack.Point) -> Double { (point.latitude - 10) * metersPerDegree }

    static func reading(_ from: TimeInterval, _ to: TimeInterval, _ value: Double) -> RunTrack.Reading {
        RunTrack.Reading(start: start.addingTimeInterval(from), end: start.addingTimeInterval(to), value: value)
    }

    static func pause(_ from: TimeInterval, _ to: TimeInterval) -> DateInterval {
        DateInterval(start: start.addingTimeInterval(from), end: start.addingTimeInterval(to))
    }

    static func track(_ route: [RoutePoint], heartRate: [RunTrack.Reading] = [], steps: [RunTrack.Reading] = [],
                      pauses: [DateInterval] = []) throws -> RunTrack {
        try #require(RunTrack(route: route, heartRate: heartRate, stepsPerMinute: steps, pauses: pauses))
    }

    /// Out 2 km at 4 m/s and back.
    static let outAndBack: [Double] = (0...500).map { Double($0) * 4 } + (0..<500).reversed().map { Double($0) * 4 }
}

/// Reads a file back the way another app would.
private final class GPXReader: NSObject, XMLParserDelegate {
    private(set) var path: [String] = []
    private(set) var elements: [(path: String, attributes: [String: String], text: String)] = []
    private var open: [Int] = []

    init(_ data: Data) throws {
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else { throw parser.parserError ?? CocoaError(.fileReadCorruptFile) }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        path.append(name)
        open.append(elements.count)
        elements.append((path.joined(separator: "/"), attributes, ""))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if let last = open.last { elements[last].text += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        path.removeLast()
        open.removeLast()
    }

    func texts(_ path: String) -> [String] { elements.filter { $0.path == path }.map(\.text) }
}

@Suite struct RunTracks {
    @Test func aPauseStartsANewSegment() throws {
        let track = try Made.track(Made.route((0...100).map { Double($0) * 3 }), pauses: [Made.pause(20.5, 60.5), Made.pause(80, 80.5)])
        #expect(track.segments.map(\.count) == [21, 20, 20])
        #expect(track.segments[0].last?.time == Made.start.addingTimeInterval(20))
        #expect(track.segments[1].first?.time == Made.start.addingTimeInterval(61))
    }

    @Test func aPauseAtEitherEndLeavesNoEmptySegment() throws {
        let track = try Made.track(Made.route((0...100).map { Double($0) }), pauses: [Made.pause(-5, 10), Made.pause(90, 100)])
        #expect(track.segments.count == 1)
        // Where the run began is still where it began.
        #expect(track.start.latitude == 10)
    }

    @Test func eachPointHasTheReadingOfItsMoment() throws {
        let track = try Made.track(
            Made.route((0...60).map { Double($0) }),
            heartRate: [Made.reading(5, 5, 140), Made.reading(10, 10, 150.4), Made.reading(12, 12, 0)],
            steps: [Made.reading(0, 30, 172)]
        )
        let points = track.segments[0]
        #expect(points[4].heartRate == nil)
        #expect(points[9].heartRate == 140)
        #expect(points[20].heartRate == 150)
        #expect(points[21].heartRate == nil)
        #expect(points[40].stepsPerMinute == 172)
        #expect(points[41].stepsPerMinute == nil)
    }

    @Test func noRouteNoTrack() {
        #expect(RunTrack(route: [], heartRate: [], stepsPerMinute: [], pauses: []) == nil)
        #expect(RunTrack(route: Made.route([0]), heartRate: [], stepsPerMinute: [], pauses: []) == nil)
    }
}

@Suite struct HidingTheEnds {
    /// Whichever way the middle was moved, nothing is left within 200 m.
    @Test(arguments: [0, 0.8, 1.6, 2.4, 3.1, 4, 4.7, 5.5])
    func nothingIsLeftNearTheDoor(direction: Double) throws {
        let hidden = try #require(try Made.track(Made.route(Made.outAndBack)).hidingEnds(
            shift: .init(direction: direction, meters: 100)
        ))
        let left = hidden.segments.joined().map(Made.meters)
        #expect(try #require(left.min()) >= 200)
        // Nor is more taken out than has to be.
        #expect(try #require(left.min()) <= 405)
        #expect(abs(try #require(left.max()) - 2000) < 0.01)
    }

    @Test func passingTheDoorHalfwayIsLeftOutToo() throws {
        // Two laps past the start, with a pause at the door between them.
        let twice = Made.outAndBack + Made.outAndBack
        let track = try Made.track(Made.route(twice), pauses: [Made.pause(990, 1010)])
        let hidden = try #require(track.hidingEnds(shift: Made.shift))
        #expect(hidden.segments.count == 2)
        #expect(hidden.segments.joined().allSatisfy { Made.meters($0) > 200 })
    }

    /// The run ends elsewhere, after passing the place where it began.
    @Test func theStartIsHiddenAtTheOtherEndAsWell() throws {
        let track = try Made.track(Made.route((0...500).map { Double($0) * 4 } + (0...750).map { 2000 - Double($0) * 4 }))
        let hidden = try #require(track.hidingEnds(shift: Made.shift))
        let left = hidden.segments.joined().map(Made.meters)
        #expect(left.allSatisfy { abs($0) > 200 && abs($0 + 1000) > 200 })
        #expect(left.contains { $0 < -200 && $0 > -800 })
    }

    @Test func aRunThatStaysCloseHasNothingLeft() throws {
        let track = try Made.track(Made.route((0...60).map { Double($0) * 3 }))
        #expect(track.hidingEnds(shift: Made.shift) == nil)
    }

    @Test func theDateLineDoesNotShowTheDoor() throws {
        let points = (0...600).map { second -> RoutePoint in
            var longitude = 179.99 + Double(second) * 0.00004
            if longitude > 180 { longitude -= 360 }
            return Made.route([0], longitude: longitude)[0].at(Double(second))
        }
        let hidden = try #require(try Made.track(points).hidingEnds(shift: Made.shift))
        #expect(hidden.segments.count == 1)
        // About 4.3 m a second, so 200 m is at least 45 seconds from either end.
        #expect(hidden.segments[0].first!.time >= Made.start.addingTimeInterval(45))
        #expect(hidden.segments[0].last!.time <= Made.start.addingTimeInterval(555))
    }

    /// One place for all files: several of them don't lead to the door.
    @Test func theShiftStaysTheSame() throws {
        let name = "RunExportTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = RunTrack.Shift.kept(in: defaults)
        #expect(RunTrack.Shift.kept(in: defaults) == first)
        #expect((49.9...100.1).contains(hypot(first.north, first.east)))
    }
}

private extension RoutePoint {
    func at(_ second: TimeInterval) -> RoutePoint {
        RoutePoint(timestamp: Made.start.addingTimeInterval(second), latitude: latitude, longitude: longitude,
                   altitude: altitude, speed: speed, course: course,
                   horizontalAccuracy: horizontalAccuracy, verticalAccuracy: verticalAccuracy)
    }
}

@Suite struct GPXFiles {
    private static let utc = TimeZone(identifier: "UTC")!

    /// The parts of a point in the order the schema asks for, numbers with a
    /// point and time in UTC.
    @Test func aPointIsWrittenAsTheSchemaAsks() throws {
        let track = try Made.track(
            Made.route([0, 3]), heartRate: [Made.reading(0, 0, 151)], steps: [Made.reading(0, 5, 173)]
        )
        let text = String(decoding: GPXDocument.data(for: track, name: "Run"), as: UTF8.self)
        #expect(text.contains(#"""
            <trkpt lat="10.0000000" lon="20.0000000"><ele>12.3</ele><time>2026-05-28T20:26:40.000Z</time>\#
            <extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>151</gpxtpx:hr><gpxtpx:cad>87</gpxtpx:cad>\#
            </gpxtpx:TrackPointExtension></extensions></trkpt>
            """#))
    }

    @Test func whatTheRunDoesNotHaveIsNotThere() throws {
        let track = try Made.track(Made.route([0, 3], verticalAccuracy: -1))
        let text = String(decoding: GPXDocument.data(for: track, name: "Run"), as: UTF8.self)
        #expect(!text.contains("<ele>"))
        #expect(!text.contains("extensions"))
    }

    @Test func segmentsAndPointsComeBack() throws {
        let track = try Made.track(Made.route((0...100).map { Double($0) * 3 }), pauses: [Made.pause(20.5, 60.5)])
        let file = try GPXReader(GPXDocument.data(for: track, name: "Run"))
        #expect(file.elements.count { $0.path == "gpx/trk/trkseg" } == 2)
        let points = file.elements.filter { $0.path == "gpx/trk/trkseg/trkpt" }
        #expect(points.count == 61)
        let last = try #require(points.last?.attributes["lat"].flatMap(Double.init))
        #expect(abs(last - (10 + 300 / Made.metersPerDegree)) < 0.000_000_1)
    }

    @Test func aNameCannotBreakTheFile() throws {
        let name = "5 × 1 km <fast> & \"easy\" 'n \u{0}\u{1F}ok 🏃"
        let track = try Made.track(Made.route([0, 3]))
        let file = try GPXReader(GPXDocument.data(for: track, name: name))
        #expect(file.texts("gpx/trk/name") == ["5 × 1 km <fast> & \"easy\" 'n ok 🏃"])
    }

    @Test func theLongitudeStaysInRange() throws {
        let track = try Made.track(Made.route([0, 3], longitude: 180))
        let text = String(decoding: GPXDocument.data(for: track, name: "Run"), as: UTF8.self)
        #expect(text.contains("lon=\"-180.0000000\""))
    }

    @Test func aFileWithoutTheEndsSaysNothingOfThem() async throws {
        let track = try Made.track(Made.route(Made.outAndBack))
        let made = await RunFile.make(from: track, kind: "Run", sessionTitle: "Easy run 4 km", hiddenBy: Made.shift, timeZone: Self.utc)
        let file = try #require(made)
        #expect(file.fileName == "Loopback 2026-05-28.gpx")
        let read = try GPXReader(file.data)
        #expect(read.texts("gpx/trk/name") == ["Run"])
        #expect(Set(read.elements.map(\.path)) == [
            "gpx", "gpx/metadata", "gpx/metadata/time", "gpx/trk", "gpx/trk/name", "gpx/trk/type",
            "gpx/trk/trkseg", "gpx/trk/trkseg/trkpt", "gpx/trk/trkseg/trkpt/ele", "gpx/trk/trkseg/trkpt/time",
        ])
        // Every time in the file is that of a point in it: none of the run's.
        let times = read.texts("gpx/trk/trkseg/trkpt/time")
        #expect(read.texts("gpx/metadata/time") == [times[0]])
        #expect(times[0] > "2026-05-28T20:27:30")
    }

    @Test func aWholeFileHasTheSessionsName() async throws {
        let track = try Made.track(Made.route(Made.outAndBack))
        let whole = await RunFile.make(from: track, kind: "Run", sessionTitle: " Easy & long ", hiddenBy: nil, timeZone: Self.utc)
        let read = try GPXReader(try #require(whole).data)
        #expect(read.texts("gpx/trk/name") == ["Easy & long"])
        #expect(read.texts("gpx/trk/trkseg/trkpt/time").count == Made.outAndBack.count)
        let unplanned = await RunFile.make(from: track, kind: "Run", sessionTitle: "  ", hiddenBy: nil, timeZone: Self.utc)
        #expect(try GPXReader(try #require(unplanned).data).texts("gpx/trk/name") == ["Run"])
    }

    @Test func theFileOnDiskIsRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = RunFile(data: Data("x".utf8), fileName: "Loopback 2026-05-28.gpx")
        let urls = [try file.written(in: folder), try file.written(in: folder)]
        #expect(urls.map(\.lastPathComponent) == [file.fileName, file.fileName])
        #expect(try Data(contentsOf: urls[1]) == file.data)
        RunFile.removeAll(in: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path()))
    }

    @Test func nothingLeftIsNoFile() async throws {
        let track = try Made.track(Made.route([0, 3, 6]))
        #expect(await RunFile.make(from: track, kind: "Run", sessionTitle: nil, hiddenBy: Made.shift) == nil)
    }
}
