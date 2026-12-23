//
//  GPXDocument.swift
//  OpenHealthSync
//
//  Writes a run as a GPX 1.1 file, which route planners and other training
//  apps read. Heart rate and cadence go in Garmin's TrackPointExtension v1,
//  the form those apps look for.
//
//  A wire format: numbers and dates are written the same way whatever the
//  phone's language. The file says nothing beyond its name and its points: no
//  distance, no duration and no start of the run, which would tell how much
//  was left out of it.
//

import Foundation

nonisolated enum GPXDocument {
    /// - Parameter name: What an app calls the run after reading the file.
    static func data(for track: RunTrack, name: String) -> Data {
        let time = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)
        var text = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="Loopback – Running Coach" \
            xmlns="http://www.topografix.com/GPX/1/1" \
            xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1" \
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
            xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd \
            http://www.garmin.com/xmlschemas/TrackPointExtension/v1 http://www.garmin.com/xmlschemas/TrackPointExtensionv1.xsd">

            """
        // The time of the first point in the file, not that of the run.
        if let first = track.segments.first?.first {
            text += "<metadata><time>\(first.time.formatted(time))</time></metadata>\n"
        }
        text += "<trk><name>\(escaped(name))</name><type>running</type>\n"
        for segment in track.segments {
            text += "<trkseg>\n"
            for point in segment {
                text += "<trkpt lat=\"\(degrees(point.latitude))\" lon=\"\(longitude(point.longitude))\">"
                if let elevation = point.elevation, elevation.isFinite {
                    text += "<ele>\(String(format: "%.1f", elevation))</ele>"
                }
                text += "<time>\(point.time.formatted(time))</time>"
                text += extensions(of: point)
                text += "</trkpt>\n"
            }
            text += "</trkseg>\n"
        }
        text += "</trk>\n</gpx>\n"
        return Data(text.utf8)
    }

    /// The extension's `cad` follows a bicycle's crank: turns per minute,
    /// which on foot is the steps of one foot. Apps double it for a run.
    private static func extensions(of point: RunTrack.Point) -> String {
        var fields = ""
        // The ranges are the extension's own.
        if let beats = point.heartRate, (1...255).contains(beats) {
            fields += "<gpxtpx:hr>\(beats)</gpxtpx:hr>"
        }
        if let steps = point.stepsPerMinute {
            let oneFoot = (steps / 2).rounded()
            if (1...254).contains(oneFoot) {
                fields += "<gpxtpx:cad>\(Int(oneFoot))</gpxtpx:cad>"
            }
        }
        guard !fields.isEmpty else { return "" }
        return "<extensions><gpxtpx:TrackPointExtension>\(fields)</gpxtpx:TrackPointExtension></extensions>"
    }

    /// Seven decimals is about a centimeter.
    private static func degrees(_ value: Double) -> String {
        String(format: "%.7f", value)
    }

    /// GPX counts from -180 up to but not including 180.
    private static func longitude(_ value: Double) -> String {
        let written = degrees(value)
        return written == "180.0000000" ? "-180.0000000" : written
    }

    /// Safe between tags and in an attribute. A character XML has no place
    /// for, such as a control character, is left out: it can't be escaped.
    static func escaped(_ text: String) -> String {
        var safe = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": safe += "&amp;"
            case "<": safe += "&lt;"
            case ">": safe += "&gt;"
            case "\"": safe += "&quot;"
            case "'": safe += "&apos;"
            case "\t", "\n", "\r": safe += " "
            default:
                switch scalar.value {
                case 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: safe.unicodeScalars.append(scalar)
                default: break
                }
            }
        }
        return safe
    }
}

// MARK: - The file

/// A run's file, ready to share: what is in it and what it is called.
nonisolated struct RunFile: Sendable, Equatable {
    let data: Data
    /// "Loopback 2026-12-10.gpx".
    let fileName: String

    /// Off the main thread: three hours are more than ten thousand points.
    ///
    /// Nil when hiding the start and the finish leaves nothing.
    ///
    /// - Parameters:
    ///   - kind: What the run is called without a session: "Run".
    ///   - sessionTitle: The planned session the run counts for. Only in a
    ///     whole file: "Easy run 8 km" beside a shorter line tells how much
    ///     is missing.
    ///   - hiddenBy: Nil keeps the start and the finish in the file.
    @concurrent
    static func make(
        from track: RunTrack, kind: String, sessionTitle: String?, hiddenBy shift: RunTrack.Shift?,
        timeZone: TimeZone = .current
    ) async -> RunFile? {
        var track = track
        var name = kind
        if let shift {
            guard let hidden = track.hidingEnds(shift: shift) else { return nil }
            track = hidden
        } else if let title = sessionTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            name = title
        }
        guard let first = track.segments.first?.first else { return nil }
        let day = first.time.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
        return RunFile(data: GPXDocument.data(for: track, name: name), fileName: "Loopback \(day).gpx")
    }

    // MARK: On disk

    /// Everything written to be handed over, in a place of its own.
    static let folder = FileManager.default.temporaryDirectory.appending(path: "run-files", directoryHint: .isDirectory)

    /// Written only when an app takes the file: the share sheet offers a
    /// file to apps that open GPX, and bare data not. In a folder of its own,
    /// so that two runs of one day keep their name.
    func written(in folder: URL = RunFile.folder) throws -> URL {
        let own = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        let url = own.appending(path: fileName)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func removeAll(in folder: URL = RunFile.folder) {
        try? FileManager.default.removeItem(at: folder)
    }
}
