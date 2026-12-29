//
//  PhoneRoutes.swift
//  OpenHealthSync
//
//  The server's routes that have an answer on the phone. Any other is a 404,
//  which the app already takes for a server that doesn't have the route: what
//  is added to the app later is off here until somebody lists it.
//

import Foundation

nonisolated struct PhoneRoutes: Sendable {
    let store: PhoneStore
    /// The phone's own, unless a test hands in others.
    var now: @Sendable () -> Date = { Date() }
    var timeZone: TimeZone = .current

    func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let (status, body) = try await route(
            request.httpMethod ?? "GET",
            url.pathComponents.filter { $0 != "/" && $0 != "api" },
            Dictionary(query.map { ($0.name, $0.value ?? "") }) { $1 },
            request.httpBody ?? Data()
        )
        let data = try JSONSerialization.data(withJSONObject: body, options: [.fragmentsAllowed])
        return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func route(_ method: String, _ path: [String], _ query: [String: String], _ body: Data) async throws -> (Int, Any) {
        let id = path.lazy.compactMap(UUID.init(uuidString:)).first
        let shape = ([method] + path.map { UUID(uuidString: $0) == nil ? $0 : "*" }).joined(separator: " ")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        switch shape {
        // The version the app asks for: there is nothing here to update.
        case "GET health":
            return (200, ["service": "training-api", "version": ServerCompatibility.requiredServerVersion.description, "database": "ok"])
        case "GET auth me":
            let account = try await store.read().account
            return (200, ["user": ["id": account.uuidString, "username": "on-this-phone", "displayName": "", "role": "athlete"]])

        // MARK: The plan

        case "GET plans":
            let all = try await store.read()
            return (200, all.plans.filter { query["status"] == nil || query["status"] == $0.status }.map { plan($0, all) })
        case "GET plans * workouts":
            return (200, try await store.read().sessions.filter { $0.plan == id && $0.leavesWatch == nil }.map(row))
        case "GET schedule calendar":
            return (200, calendar(try await store.read(), from: query["from"] ?? "", to: query["to"] ?? "9999"))
        // The plan is over and the athlete closes it. What they said about
        // it is kept as a note, which the next briefing takes along.
        case "POST plans * complete":
            let told = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            let said = (told?["feedback"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rating = told?["rating"] as? Int
            let at = now()
            let closed = try await store.change { all -> (status: Int, after: Contents?) in
                guard let i = all.plans.firstIndex(where: { $0.id == id }) else { return (404, nil) }
                // Closed already, as a server answers one that another device closed.
                guard all.plans[i].status == "active" else { return (400, nil) }
                all.plans[i].status = "completed"
                if rating != nil || !(said ?? "").isEmpty {
                    let rated = rating.map { ", rated \($0) of 5" } ?? ""
                    all.notes = (all.notes ?? []) + [PhoneStore.Note(
                        kind: "observation", summary: String("Finished the plan \"\(all.plans[i].name)\"\(rated)".prefix(280)),
                        body: (said ?? "").isEmpty ? nil : said, importance: 3,
                        conversation: "plan-feedback:\(all.plans[i].id.uuidString)",
                        // Until the next plan has been asked for and is well under way.
                        expires: at.addingTimeInterval(180 * 86_400), written: at
                    )]
                }
                return (200, all)
            }
            guard let after = closed.after, let finished = after.plans.first(where: { $0.id == id }) else {
                return (closed.status, NSNull())
            }
            return (200, ["plan": plan(finished, after), "next_plan": NSNull()])

        // MARK: To the watch

        case "GET workouts queue":
            return (200, try await store.read().sessions.filter { $0.status == "pending" }.map(composition))
        case "GET workouts queue scheduled":
            let from = (try? Date(query["from"] ?? "", strategy: .iso8601)) ?? .distantPast
            return (200, try await store.read().sessions
                .filter { $0.status == "synced" && $0.leavesWatch == nil && $0.date >= from }.map(composition))
        case "PATCH workouts queue *":
            try await session(id) { if $0.status == "pending" { $0.status = "synced" } }
            return (204, NSNull())
        // Where a session is run: read with an empty change, as the app
        // does first, and written with the whole session.
        case "PATCH queue *":
            let change = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            var wanted: QueuedWorkoutComposition?
            if var session = change?["workoutData"] as? [String: Any] {
                session["id"] = id?.uuidString
                wanted = try WorkoutAPIClient.decoder.decode(
                    QueuedWorkoutComposition.self, from: JSONSerialization.data(withJSONObject: session)
                )
            }
            let found = try await store.change { [wanted] all -> PhoneStore.Session? in
                guard let i = all.sessions.firstIndex(where: { $0.id == id }) else { return nil }
                if let wanted { all.sessions[i].composition = wanted }
                return all.sessions[i]
            }
            guard let found else { return (404, NSNull()) }
            return (200, ["id": found.id.uuidString, "status": found.status, "workout_data": composition(found),
                          "scheduled_date": stamp(found.date)])
        case "PATCH queue * status":
            let at = now()
            guard try await session(id, { $0.status = "completed"; $0.completedAt = $0.completedAt ?? at }) else {
                return (404, NSNull())
            }
            return (200, NSNull())
        case "GET workouts actions":
            return (200, try await store.read().sessions.compactMap { s in
                s.leavesWatch.map { ["id": $0.uuidString, "workoutId": s.id.uuidString, "action": "delete"] }
            })
        case "DELETE workouts actions *":
            try await store.change { all in all.sessions.removeAll { $0.leavesWatch == id } }
            return (200, NSNull())
        case "PUT workouts inventory":
            return (200, NSNull())

        // MARK: Skipped and moved

        case "POST workouts feedback":
            let given = try decoder.decode(WorkoutFeedbackPayload.self, from: body)
            try await store.change { all in
                all.feedback.removeAll { $0.workoutId == given.workoutId }
                all.feedback.append(given)
                guard !given.dismissed, let i = all.sessions.firstIndex(where: { $0.id == given.workoutId }),
                      !["completed", "skipped"].contains(all.sessions[i].status) else { return }
                if given.action == "skip" { all.sessions[i].status = "skipped" }
                if given.action == "move", let day = given.newDate { all.sessions[i].date = day }
            }
            return (201, NSNull())
        case "GET workouts feedback":
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            return (200, try JSONSerialization.jsonObject(with: encoder.encode(await store.read().feedback)))

        // MARK: Runs

        case "POST workouts":
            // The samples and the route are read past, and never written down.
            let sent = try decoder.decode(Upload.self, from: body)
            let run = try await store.change { all -> PhoneStore.Run in
                let known = all.runs.first { $0.id == sent.id }
                let manual = known?.manual ?? false
                // A run goes again whenever Health has more of it: what was
                // said about it stays.
                let run = PhoneStore.Run(
                    id: sent.id, session: manual ? known?.session : sent.planWorkoutId, manual: manual,
                    activityType: sent.activityType, start: sent.startDate, end: sent.endDate, duration: sent.duration,
                    distance: sent.totalDistance, effort: sent.effortScore, splits: sent.splits,
                    deviation: known?.deviation
                )
                all.runs.removeAll { $0.id == sent.id }
                all.runs.append(run)
                return run
            }
            return (201, link(run))
        case "GET workouts":
            return (200, try await store.read().runs.sorted { $0.start > $1.start }.prefix(200).map(link))
        case "GET workouts summary":
            return (200, totals(try await store.read().runs, per: query["period"] ?? "month", of: query["activity_type"] ?? ""))
        case "GET workouts *":
            guard let run = try await store.read().runs.first(where: { $0.id == id }) else { return (404, NSNull()) }
            return (200, link(run))
        case "GET workouts * context":
            guard let answer = context(id, try await store.read()) else { return (404, NSNull()) }
            return (200, answer)
        case "PUT workouts * plan-link":
            let wanted = ((try JSONSerialization.jsonObject(with: body) as? [String: Any])?["planWorkoutId"] as? String)
                .flatMap(UUID.init)
            let answer = try await store.change { all -> Contents? in
                guard let i = all.runs.firstIndex(where: { $0.id == id }) else { return nil }
                let left = all.runs[i].session
                for j in all.runs.indices where j != i && wanted != nil && all.runs[j].session == wanted {
                    all.runs[j].session = nil
                    all.runs[j].manual = true
                }
                all.runs[i].session = wanted
                all.runs[i].manual = true
                for j in all.sessions.indices {
                    if all.sessions[j].id == wanted {
                        all.sessions[j].status = "completed"
                        all.sessions[j].completedAt = all.runs[i].end
                    }
                    if all.sessions[j].id == left, left != wanted {
                        let skipped = all.feedback.contains { $0.workoutId == left && $0.action == "skip" && !$0.dismissed }
                        all.sessions[j].status = skipped ? "skipped" : "synced"
                        all.sessions[j].completedAt = nil
                    }
                }
                return all
            }
            guard let answer, let context = context(id, answer) else { return (404, NSNull()) }
            return (200, context)

        // MARK: A run that differed from its session

        // The app compares the two and asks the athlete why. The answer
        // waits here for the next update that goes to the coach.
        case "PUT workouts * plan-deviation":
            let told = try decoder.decode(PhoneStore.Deviation.self, from: body)
            let kept = try await store.change { all -> (status: Int, record: PhoneStore.Deviation?) in
                guard let i = all.runs.firstIndex(where: { $0.id == id }) else { return (404, nil) }
                guard all.runs[i].session != nil else { return (409, nil) }
                // The comparison comes after every upload, without the
                // answer: that one stays, unless what differed is something
                // else now, as on a server.
                var record = told
                let before = all.runs[i].deviation
                if told.reason == nil, before?.kind == told.kind, before?.difference == told.difference {
                    record.reason = before?.reason
                    record.note = before?.note
                }
                if record.reason == nil { record.note = nil }
                all.runs[i].deviation = record
                return (200, record)
            }
            return (kept.status, kept.record.map(deviation) ?? NSNull())
        case "DELETE workouts * plan-deviation":
            try await store.change { all in
                if let i = all.runs.firstIndex(where: { $0.id == id }) { all.runs[i].deviation = nil }
            }
            return (204, NSNull())

        // MARK: What the athlete told

        // The answers of the first questions and time away. A server gives
        // them to the coach; here they are kept for whoever writes the plan.
        case "GET plan-notes":
            let at = now()
            let kind = query["kind"].flatMap { $0.isEmpty ? nil : $0 }
            let conversation = query["conversation_id"].flatMap { $0.isEmpty ? nil : $0 }
            // The weightiest first, as a server lists them.
            let listed = (try await store.read().notes ?? [])
                .filter { (kind == nil || $0.kind == kind) && (conversation == nil || $0.conversation == conversation) }
                .filter { $0.expires.map { $0 > at } ?? true }
                .sorted { ($0.importance, $0.written) > ($1.importance, $1.written) }
            return (200, listed.prefix(Int(query["limit"] ?? "") ?? 50).map(note))
        case "POST plan-notes":
            let told = try decoder.decode(NoteBody.self, from: body)
            guard let kind = told.kind, let summary = told.summary else { return (422, NSNull()) }
            let kept = PhoneStore.Note(
                kind: kind, summary: summary, body: told.body, importance: told.importance ?? 2,
                conversation: told.conversationId, expires: told.expiresAt, written: now()
            )
            try await store.change { $0.notes = ($0.notes ?? []) + [kept] }
            return (201, note(kept))
        case "PATCH plan-notes *":
            let told = try decoder.decode(NoteBody.self, from: body)
            let changed = try await store.change { all -> PhoneStore.Note? in
                guard let i = all.notes?.firstIndex(where: { $0.id == id }) else { return nil }
                // What isn't named stays, as on a server.
                if let summary = told.summary { all.notes?[i].summary = summary }
                if let text = told.body { all.notes?[i].body = text }
                return all.notes?[i]
            }
            guard let changed else { return (404, NSNull()) }
            return (200, note(changed))
        case "DELETE plan-notes *":
            let had = try await store.change { all -> Bool in
                guard let i = all.notes?.firstIndex(where: { $0.id == id }) else { return false }
                all.notes?.remove(at: i)
                return true
            }
            return (had ? 204 : 404, NSNull())

        // MARK: Health data

        // Taken and not kept: nothing here has a use for it yet, so none of
        // it is written down.
        case "POST health metrics", "POST nutrition":
            return (200, ["upserted": 0])
        case "POST health sleep samples":
            return (200, ["stored": 0, "days_updated": [String](), "deleted": 0])

        // MARK: What is shared

        case "GET me data-consent":
            guard let domains = try await store.read().consent else {
                return (200, ["domains": ["workouts"], "reportedAt": NSNull()])
            }
            return (200, ["domains": domains, "reportedAt": "2027-01-01T00:00:00Z"])
        case "PUT me data-consent":
            let domains = (try JSONSerialization.jsonObject(with: body) as? [String: Any])?["domains"] as? [String]
            try await store.change { $0.consent = domains }
            return (200, NSNull())

        default:
            return (404, ["detail": "Not available without a server"])
        }
    }

    private typealias Contents = PhoneStore.Contents

    /// The fields of an upload that are kept (`DetailedWorkout`).
    private struct Upload: Decodable {
        let id: UUID
        let planWorkoutId: UUID?
        let activityType: String
        let startDate: Date
        let endDate: Date
        let duration: Double
        let totalDistance: Double?
        let effortScore: Double?
        let splits: [Split]?
    }

    /// A note as the app writes one, or the part of it that it changes.
    private struct NoteBody: Decodable {
        let kind: String?
        let summary: String?
        let body: String?
        let importance: Int?
        let conversationId: String?
        let expiresAt: Date?
    }

    @discardableResult
    private func session(_ id: UUID?, _ work: @Sendable (inout PhoneStore.Session) -> Void) async throws -> Bool {
        try await store.change { all in
            guard let i = all.sessions.firstIndex(where: { $0.id == id }) else { return false }
            work(&all.sessions[i])
            return true
        }
    }

    // MARK: - The shapes the app decodes

    private func stamp(_ date: Date) -> String { date.formatted(.iso8601) }
    private func day(_ date: Date) -> String { ScheduleDay.formatter(timeZone: timeZone).string(from: date) }
    private func or(_ value: Any?) -> Any { value ?? NSNull() }
    private func json(_ value: some Encodable) -> Any {
        (try? JSONEncoder().encode(value))
            .flatMap { try? JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) } ?? NSNull()
    }

    private func composition(_ s: PhoneStore.Session) -> [String: Any] {
        var wire = json(s.composition) as? [String: Any] ?? [:]
        wire["id"] = s.id.uuidString
        wire["scheduledDate"] = stamp(s.date)
        return wire
    }

    private func row(_ s: PhoneStore.Session) -> [String: Any] {
        ["id": s.id.uuidString, "activity_type": s.composition.activityType, "title": s.composition.displayName,
         "description": or(s.note), "status": s.status, "plan_id": s.plan.uuidString, "scheduled_date": stamp(s.date),
         "completed_at": or(s.completedAt.map(stamp))]
    }

    private func plan(_ p: PhoneStore.Plan, _ all: Contents) -> [String: Any] {
        let own = all.sessions.filter { $0.plan == p.id && $0.leavesWatch == nil }
        func count(_ status: String) -> Int { own.count { $0.status == status } }
        let left = own.count - count("completed") - count("skipped")
        let today = day(now())
        let over = p.end.map { $0 < today } ?? false
        let later = p.end.map { $0 > today } ?? false
        let done = !own.isEmpty && left == 0 && count("completed") > 0
        return ["id": p.id.uuidString, "name": p.name, "activity_type": p.activity, "status": p.status,
                "start_date": p.start, "end_date": or(p.end), "description": or(p.description),
                "metadata": p.metadata.map(json) ?? [String: Any](),
                // As a server lists them: the app reads a plan's races here and nowhere else.
                "races": PhoneRaces.wire(PhoneRaces.races(in: p.metadata)),
                "progress": ["runs_total": own.count, "runs_completed": count("completed"),
                             "runs_skipped": count("skipped"), "runs_remaining": left],
                "finishable": p.status == "active" && p.start <= today && (over || (done && !later))]
    }

    private func calendar(_ all: Contents, from: String, to: String) -> [String: Any] {
        let entries: [[String: Any]] = all.sessions.filter { $0.leavesWatch == nil }.sorted { $0.date < $1.date }.compactMap { s in
            let on = day(s.date)
            guard on >= from, on <= to else { return nil }
            return ["date": on, "kind": "run", "title": s.composition.displayName, "activityType": s.composition.activityType,
                    "status": s.status, "planId": s.plan.uuidString, "planName": or(all.plans.first { $0.id == s.plan }?.name),
                    "queueId": s.id.uuidString, "completed": s.status == "completed", "conflict": false]
        }
        return ["from": from, "to": to, "entries": entries]
    }

    private func note(_ n: PhoneStore.Note) -> [String: Any] {
        ["id": n.id.uuidString, "kind": n.kind, "summary": n.summary, "body": or(n.body), "importance": n.importance,
         "conversationId": or(n.conversation)]
    }

    private func link(_ run: PhoneStore.Run) -> [String: Any] {
        ["id": run.id.uuidString, "plan_workout_id": or(run.session?.uuidString), "plan_link_manual": run.manual,
         "effort_score": or(run.effort)]
    }

    /// The runs counted per week, month or year, newest first, for Trends.
    /// From what was kept of each run, so without the energy. A week starts
    /// on Monday, as a server counts it, and a run falls on its day here.
    private func totals(_ runs: [PhoneStore.Run], per period: String, of activity: String) -> [[String: Any]] {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let unit: Calendar.Component = period == "week" ? .weekOfYear : period == "year" ? .year : .month
        func tenth(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        let groups = Dictionary(grouping: runs.filter { activity.isEmpty || $0.activityType == activity }) { run in
            [day(calendar.dateInterval(of: unit, for: run.start)?.start ?? run.start), run.activityType]
        }
        return groups.sorted { $0.key[0] == $1.key[0] ? $0.key[1] < $1.key[1] : $0.key[0] > $1.key[0] }.map { key, runs in
            let lengths = runs.compactMap(\.distance)
            let time = runs.reduce(0) { $0 + $1.duration }
            return ["period": "\(key[0]) 00:00:00+00:00", "activity_type": key[1], "count": runs.count,
                    "total_distance": lengths.isEmpty ? NSNull() : tenth(lengths.reduce(0, +)),
                    "total_duration": tenth(time),
                    "avg_distance": lengths.isEmpty ? NSNull() : tenth(lengths.reduce(0, +) / Double(lengths.count)),
                    "avg_duration": tenth(time / Double(runs.count)), "total_energy_burned": NSNull()]
        }
    }

    /// Without the `analysis` key: the app then offers none, as for a
    /// server from before analyses.
    private func context(_ id: UUID?, _ all: Contents) -> [String: Any]? {
        guard let run = all.runs.first(where: { $0.id == id }) else { return nil }
        let session = all.sessions.first { $0.id == run.session }
        let plan = all.plans.first { $0.id == session?.plan }
        // What the athlete answered about the session: skipped, moved, why.
        let answer = all.feedback.last { $0.workoutId == run.session }
        return ["workout_id": run.id.uuidString, "plan_workout_id": or(run.session?.uuidString), "plan_link_manual": run.manual,
                "queue_item": or(session.map(row)),
                "plan": or(plan.map { ["id": $0.id.uuidString, "name": $0.name, "activity_type": $0.activity, "status": $0.status] }),
                "plan_deviation": or(session == nil ? nil : run.deviation.map(deviation)),
                "feedback": or(answer.map {
                    ["reason": $0.reason, "reason_note": or($0.reasonNote), "action": $0.action, "new_date": or($0.newDate.map(stamp)),
                     "scheduled_date": stamp($0.scheduledDate), "dismissed": $0.dismissed,
                     "created_at": stamp($0.acknowledgedAt ?? $0.detectedAt)]
                })]
    }

    private func deviation(_ d: PhoneStore.Deviation) -> [String: Any] {
        ["kind": d.kind, "difference": or(d.difference), "measure": d.measure, "planned": d.planned, "actual": d.actual,
         "estimated": or(d.estimated), "steps_planned": or(d.stepsPlanned), "steps_completed": or(d.stepsCompleted),
         "session_name": or(d.sessionName), "reason": or(d.reason), "note": or(d.note)]
    }
}
