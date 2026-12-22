//
//  TreadmillRun.swift
//  OpenHealthSync
//
//  A planned run the athlete does on a treadmill. Where a session is run is
//  part of the session on the server (`location`), so the choice is kept
//  there: a reinstalled app gets the session back as an indoor run, and the
//  coach reads it. This holds what goes with that: the server's row as it is
//  changed, and the sessions this phone was told are on a treadmill. The
//  coach edits a session by sending a whole new one, nearly always marked
//  outdoor, and that note is what tells the athlete's choice from it.
//

import Foundation

nonisolated extension QueuedWorkoutComposition {
    static let indoor = "indoor"
    static let outdoor = "outdoor"

    var isRun: Bool { activityType == "running" }
    var isIndoor: Bool { location == Self.indoor }

    /// The session as the athlete is going to run it.
    func asRun(onTreadmill sessions: Set<UUID>) -> QueuedWorkoutComposition {
        guard isRun, sessions.contains(id) else { return self }
        var session = self
        session.location = Self.indoor
        return session
    }
}

/// The sessions the athlete said will be on a treadmill, on this phone.
nonisolated struct TreadmillSessions {
    private static let key = "treadmillSessions"
    private let defaults: UserDefaults
    private(set) var ids: Set<UUID>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = Set((defaults.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    mutating func set(_ id: UUID, _ onTreadmill: Bool) {
        if onTreadmill { ids.insert(id) } else { ids.remove(id) }
        save()
    }

    /// Forgets the sessions that are done, skipped or past.
    mutating func keep(only expected: Set<UUID>) {
        guard !ids.isSubset(of: expected) else { return }
        ids.formIntersection(expected)
        save()
    }

    mutating func removeAll() {
        ids = []
        save()
    }

    private func save() {
        defaults.set(ids.map(\.uuidString).sorted(), forKey: Self.key)
    }
}

// MARK: - The server's row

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
