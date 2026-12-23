//
//  TreadmillRun.swift
//  OpenHealthSync
//
//  A planned run the athlete does on a treadmill. Where a session is run is
//  part of the session on the server (`location`), so the choice is kept
//  there: a reinstalled app gets the session back as an indoor run, and the
//  coach reads it. This holds what goes with that: the server's row as it is
//  changed, and what the athlete chose on this phone. The coach edits a
//  session by sending a whole new one, nearly always marked outdoor, and
//  that note is what tells the athlete's choice from it.
//

import Foundation

nonisolated extension QueuedWorkoutComposition {
    static let indoor = "indoor"
    static let outdoor = "outdoor"

    var isRun: Bool { activityType == "running" }
    var isIndoor: Bool { location == Self.indoor }

    /// The session as the athlete is going to run it.
    func asRun(_ choices: [UUID: Bool]) -> QueuedWorkoutComposition {
        guard isRun, let onTreadmill = choices[id], onTreadmill != isIndoor else { return self }
        var session = self
        session.location = onTreadmill ? Self.indoor : Self.outdoor
        return session
    }
}

/// Which sessions the athlete said will be on a treadmill, and which not
/// after all, on this phone. The second is kept too: an edit the coach wrote
/// while the session was indoors says indoors.
nonisolated struct TreadmillSessions {
    private static let key = "treadmillChoices"
    private let defaults: UserDefaults
    private(set) var choices: [UUID: Bool]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.dictionary(forKey: Self.key) as? [String: Bool] ?? [:]
        choices = stored.reduce(into: [:]) { choices, pair in
            if let id = UUID(uuidString: pair.key) { choices[id] = pair.value }
        }
    }

    mutating func set(_ id: UUID, _ onTreadmill: Bool) {
        choices[id] = onTreadmill
        save()
    }

    /// Leaves it to the server where the session is run.
    mutating func forget(_ id: UUID) {
        choices[id] = nil
        save()
    }

    /// Forgets the sessions that are done, skipped or past.
    mutating func keep(only expected: Set<UUID>) {
        guard !expected.isSuperset(of: choices.keys) else { return }
        choices = choices.filter { expected.contains($0.key) }
        save()
    }

    mutating func removeAll() {
        choices = [:]
        save()
    }

    private func save() {
        defaults.set(
            Dictionary(uniqueKeysWithValues: choices.map { ($0.key.uuidString, $0.value) }), forKey: Self.key
        )
    }
}

// MARK: - The server's row

/// The server didn't answer whether it saved where a session is run, and
/// couldn't be asked again.
nonisolated struct SessionLocationUnclear: Error {}

/// A session's row in the server's queue. The session in it is written back
/// whole, so it is read as it stands, with whatever this app doesn't know.
nonisolated struct QueueRow: Decodable, Sendable {
    let id: UUID
    let status: String
    let workoutData: [String: JSONValue]?
    /// As the server wrote it: it goes back unchanged.
    let scheduledDate: String?

    private enum CodingKeys: String, CodingKey {
        case id, status
        case workoutData = "workout_data"
        case scheduledDate = "scheduled_date"
    }

    /// Neither done nor skipped.
    var isStillToDo: Bool { !["completed", "skipped"].contains(status) }

    func isLocated(_ location: String) -> Bool { workoutData?["location"] == .string(location) }

    /// What to send so that only where the session is run changes. The date
    /// goes along because the server otherwise takes the one written in the
    /// session, and its own is the one that counts.
    func change(location: String) -> QueueRowChange? {
        guard var session = workoutData else { return nil }
        session["location"] = .string(location)
        return QueueRowChange(workoutData: session, scheduledDate: scheduledDate)
    }
}

nonisolated struct QueueRowChange: Encodable, Sendable {
    let workoutData: [String: JSONValue]
    let scheduledDate: String?

    /// The session as the app reads one from the queue: under the row's id,
    /// which can differ from the one written in it.
    func composition(id: UUID) throws -> QueuedWorkoutComposition {
        var session = workoutData
        session["id"] = .string(id.uuidString)
        return try WorkoutAPIClient.decoder.decode(
            QueuedWorkoutComposition.self, from: JSONEncoder().encode(session)
        )
    }
}

/// Any JSON, to hand back what the app has no type for.
nonisolated enum JSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case integer(Int)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
