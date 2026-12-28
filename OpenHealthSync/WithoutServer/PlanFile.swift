//
//  PlanFile.swift
//  OpenHealthSync
//
//  A plan as an assistant writes it from a briefing, and whether the app can
//  take it. Everything is checked before anything is kept, and every fault is
//  named at once: the list goes back to the assistant, which then sends the
//  whole file again.
//
//  Strict on purpose. What builds a session for the watch reads an unknown
//  length unit as metres and an unknown time unit as seconds
//  (`WorkoutCompositionBuilder`), so "5 km" would be run as 5 metres.
//
//  The sentences are for the assistant, in English like the format itself:
//  they go back into the chat. What the athlete reads of them is worded by
//  the page that takes a plan, from `Notice` and a problem's kind.
//

import Foundation

nonisolated struct PlanFile: Sendable {
    static let format = "loopback-plan"
    static let version = 1
    /// The hour of a session that came with its day alone.
    static let hour = 7

    let plan: PhoneStore.Plan
    let sessions: [PhoneStore.Session]
    /// Taken as it is, and worth a look before it is imported: in the
    /// file's own terms, for whoever wrote it.
    let remarks: [String]
    /// The same, for the athlete's screen to say in their language.
    let notices: [Notice]

    enum Notice: Equatable, Sendable {
        /// A session on a day ("yyyy-MM-dd") that has passed.
        case beforeToday(session: String, day: String)
        case secondSession(session: String, day: String)
        /// More characters than the watch shows of a name.
        case longName(session: String, characters: Int)
        /// A field the format doesn't have, which was left out.
        case leftOut(field: String)
    }

    enum Reading: Sendable {
        case plan(PlanFile)
        case refused([Problem])
    }

    struct Problem: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// No JSON object in the text.
            case notAPlan
            /// The text stops before the object does: copied while the
            /// assistant was still writing, or cut on the way.
            case cutOff
            case unreadable
            case header
            case missing
            case value
            case date
            case count
        }

        let kind: Kind
        let text: String

        /// Something the assistant can put right. The others are about the
        /// copying, which is the athlete's.
        var isForCoach: Bool { kind != .notAPlan && kind != .cutOff }
    }

    /// What goes back to the assistant when the file was refused.
    static func reply(to problems: [Problem]) -> String {
        (["Loopback couldn't read this plan. Please fix these and send the whole file again."]
            + problems.filter(\.isForCoach).map { "- " + $0.text }).joined(separator: "\n")
    }

    static func read(_ text: String, today: Date = Date(), calendar: Calendar = .current) -> Reading {
        let value: JSONValue
        switch object(in: text) {
        case .none(let problem): return .refused([problem])
        case .object(let found): value = found
        }
        var check = Check(calendar: calendar, today: today)
        guard let file = check.file(value), check.problems.isEmpty else { return .refused(check.problems) }
        return .plan(file)
    }

    private enum Found {
        case object(JSONValue)
        case none(Problem)
    }

    /// The JSON object in a pasted answer. What stands before its first brace
    /// (a code fence, a line the chat app put there) and after its last is
    /// left out without a word.
    private static func object(in text: String) -> Found {
        let anchor = text.range(of: "\"format\"")?.lowerBound ?? text.endIndex
        guard let open = text[..<anchor].lastIndex(of: "{") ?? text.firstIndex(of: "{") else {
            return .none(Problem(kind: .notAPlan, text: "There is no plan in this text. Copy the plan your coach wrote, all of it."))
        }
        let bytes = Array(text[open...].utf8)
        var depth = 0, inString = false, escaped = false
        var end: Int?
        scan: for (index, byte) in bytes.enumerated() {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: "{"): depth += 1
            case UInt8(ascii: "}"):
                depth -= 1
                if depth == 0 {
                    end = index
                    break scan
                }
            default: break
            }
        }
        guard let end else {
            return .none(Problem(kind: .cutOff, text: "The plan stops halfway. Wait until your coach has finished writing, then copy it again."))
        }
        do {
            return .object(try JSONDecoder().decode(JSONValue.self, from: Data(bytes[...end])))
        } catch {
            var why = ""
            if case DecodingError.dataCorrupted(let context) = error,
               let said = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String {
                why = ": " + said.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            }
            return .none(Problem(kind: .unreadable, text: "The file is not valid JSON\(why)."))
        }
    }
}

// MARK: - The checks

private nonisolated struct Check {
    /// The format's days are the Gregorian calendar's, whatever the phone's is.
    let calendar: Calendar
    let today: Date
    var problems: [PlanFile.Problem] = []
    var remarks: [String] = []
    var notices: [PlanFile.Notice] = []

    init(calendar: Calendar, today: Date) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        self.calendar = gregorian
        self.today = today
    }

    private mutating func fault(_ kind: PlanFile.Problem.Kind, _ text: String) {
        problems.append(PlanFile.Problem(kind: kind, text: text))
    }

    // MARK: The file

    mutating func file(_ value: JSONValue) -> PlanFile? {
        guard let top = value.object, top["format"]?.text == PlanFile.format else {
            fault(.header, "This is not a Loopback plan: \"format\" has to be \"\(PlanFile.format)\".")
            return nil
        }
        switch top["format_version"]?.whole {
        case PlanFile.version?:
            break
        case let newer? where newer > PlanFile.version:
            fault(.header, "The file is in format version \(newer), which this version of Loopback doesn't know. Write it in version \(PlanFile.version).")
            return nil
        default:
            fault(.header, "\"format_version\" has to be \(PlanFile.version)\(got(top["format_version"])).")
            return nil
        }
        known(top, ["format", "format_version", "briefing_id", "plan", "workouts", "workout_count"], at: "The file")

        let plan = plan(top["plan"])

        let listed = top["workouts"]?.array ?? []
        if listed.isEmpty {
            fault(.missing, "\"workouts\" is missing or empty: the file has no sessions.")
        } else if top["workout_count"]?.whole != listed.count {
            let said = top["workout_count"].map(show) ?? "missing"
            fault(.count, "\"workout_count\" is \(said) and the file has \(listed.count) workouts. Count them again: one may be missing.")
        }

        var found: [(session: PhoneStore.Session, day: String, at: String)] = []
        let planId = plan?.id ?? UUID()
        for (index, one) in listed.enumerated() {
            if let session = session(one, index, plan: planId, from: plan?.start, through: plan?.end) {
                found.append(session)
            }
        }
        found.sort { $0.session.date < $1.session.date }

        let startOfToday = calendar.startOfDay(for: today)
        var days: Set<String> = []
        for one in found {
            let name = one.session.composition.displayName
            if one.session.date < startOfToday {
                remarks.append("\(one.at): \(one.day) is before today.")
                notices.append(.beforeToday(session: name, day: one.day))
            }
            if !days.insert(one.day).inserted {
                remarks.append("\(one.at): a second session on \(one.day).")
                notices.append(.secondSession(session: name, day: one.day))
            }
            if name.count > 24 {
                remarks.append("\(one.at): the name has \(name.count) characters, and the watch shows about 24.")
                notices.append(.longName(session: name, characters: name.count))
            }
        }

        guard let plan else { return nil }
        return PlanFile(plan: plan, sessions: found.map(\.session), remarks: remarks, notices: notices)
    }

    private mutating func plan(_ value: JSONValue?) -> PhoneStore.Plan? {
        guard let given = value?.object else {
            fault(.missing, "\"plan\" is missing.")
            return nil
        }
        known(given, ["name", "activity_type", "start_date", "end_date", "description", "metadata"], at: "plan")
        let name = given["name"]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty { fault(.missing, "plan: \"name\" is missing.") }
        if given["activity_type"]?.text != "running" {
            fault(.value, "plan: \"activity_type\" has to be \"running\"\(got(given["activity_type"])).")
        }
        let start = planDay(given["start_date"], "start_date")
        let end = planDay(given["end_date"], "end_date")
        if let start, let end, end < start {
            fault(.date, "plan: it ends on \(end), before it starts on \(start).")
        }

        var metadata: JSONValue?
        switch given["metadata"] {
        case nil, .null?:
            break
        case .object(let fields)?:
            let kept: Set = ["goals", "guardrails", "phases", "weeks"]
            known(fields, kept, at: "plan.metadata")
            metadata = .object(fields.filter { kept.contains($0.key) })
        default:
            fault(.value, "plan: \"metadata\" has to be an object.")
        }

        guard !name.isEmpty, let start, let end else { return nil }
        return PhoneStore.Plan(name: name, start: start, end: end, description: given["description"]?.text, metadata: metadata)
    }

    private mutating func planDay(_ value: JSONValue?, _ name: String) -> String? {
        guard let text = value?.text, day(text) != nil else {
            fault(.date, "plan: \"\(name)\"\(got(value, lead: " is ")) has to be a day that exists, written like 2027-01-05.")
            return nil
        }
        return text
    }

    // MARK: A session

    private mutating func session(
        _ value: JSONValue, _ index: Int, plan: UUID, from start: String?, through end: String?
    ) -> (session: PhoneStore.Session, day: String, at: String)? {
        guard let given = value.object else {
            fault(.value, "workouts[\(index)] is not an object.")
            return nil
        }
        let name = given["display_name"]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let at = name.isEmpty ? "workouts[\(index)]" : "workouts[\(index)] \"\(name)\""
        let before = problems.count
        known(given, ["activity_type", "display_name", "location", "scheduled_date", "description", "warmup", "blocks", "cooldown"], at: at)

        if name.isEmpty { fault(.missing, "\(at): \"display_name\" is missing.") }
        if given["activity_type"]?.text != "running" {
            fault(.value, "\(at): \"activity_type\" has to be \"running\"\(got(given["activity_type"])).")
        }
        let location = given["location"]?.text ?? ""
        if !["outdoor", "indoor"].contains(location) {
            fault(.value, "\(at): \"location\" has to be \"outdoor\" or \"indoor\"\(got(given["location"])).")
        }

        var when: (date: Date, day: String)?
        if let text = given["scheduled_date"]?.text, let found = moment(text) {
            when = found
            if let start, let end, found.day < start || found.day > end {
                fault(.date, "\(at): \(found.day) is outside the plan, which runs from \(start) to \(end).")
            }
        } else {
            fault(.date, "\(at): \"scheduled_date\"\(got(given["scheduled_date"], lead: " is ")) has to be a day that exists, written like 2027-01-05.")
        }

        var warmup: Step?, cooldown: Step?
        if let given = given["warmup"], given != .null { warmup = step(given, at: "\(at) warmup", inBlock: false) }
        if let given = given["cooldown"], given != .null { cooldown = step(given, at: "\(at) cooldown", inBlock: false) }

        var blocks: [CompositionBlock] = []
        let listed = given["blocks"]?.array ?? []
        if listed.isEmpty { fault(.missing, "\(at): \"blocks\" is missing or empty.") }
        for (number, block) in listed.enumerated() {
            let here = "\(at) blocks[\(number)]"
            guard let fields = block.object else {
                fault(.value, "\(here) is not an object.")
                continue
            }
            known(fields, ["iterations", "steps"], at: here)
            let times = fields["iterations"]?.whole ?? 0
            if times < 1 {
                fault(.value, "\(here): \"iterations\" has to be a whole number of 1 or more\(got(fields["iterations"])).")
            }
            let given = fields["steps"]?.array ?? []
            if given.isEmpty { fault(.missing, "\(here): \"steps\" is missing or empty.") }
            var steps: [CompositionIntervalStep] = []
            for (position, one) in given.enumerated() {
                if let step = step(one, at: "\(here).steps[\(position)]", inBlock: true) {
                    steps.append(CompositionIntervalStep(purpose: step.purpose, goal: step.goal, alert: step.alert))
                }
            }
            blocks.append(CompositionBlock(iterations: times, steps: steps))
        }

        guard problems.count == before, let when else { return nil }
        let id = UUID()
        let composition = QueuedWorkoutComposition(
            id: id, displayName: name, activityType: "running", location: location, scheduledDate: when.date,
            warmup: warmup.map { CompositionStep(goal: $0.goal, alert: $0.alert) }, blocks: blocks,
            cooldown: cooldown.map { CompositionStep(goal: $0.goal, alert: $0.alert) }
        )
        let session = PhoneStore.Session(
            id: id, plan: plan, note: given["description"]?.text, composition: composition, date: when.date
        )
        return (session, when.day, at)
    }

    private struct Step {
        var purpose = "work"
        var goal: CompositionGoal
        var alert: CompositionAlert?
    }

    private mutating func step(_ value: JSONValue, at place: String, inBlock: Bool) -> Step? {
        guard let fields = value.object else {
            fault(.value, "\(place) is not an object.")
            return nil
        }
        let before = problems.count
        known(fields, ["goal", "alert", "purpose"], at: place)
        var purpose = "work"
        if inBlock {
            purpose = fields["purpose"]?.text ?? ""
            if !["work", "recovery"].contains(purpose) {
                fault(.value, "\(place): \"purpose\" has to be \"work\" or \"recovery\"\(got(fields["purpose"])).")
            }
        }
        let goal = goal(fields["goal"], at: place)
        let alert = alert(fields["alert"], at: place)
        guard problems.count == before, let goal else { return nil }
        return Step(purpose: purpose, goal: goal, alert: alert)
    }

    private mutating func goal(_ value: JSONValue?, at place: String) -> CompositionGoal? {
        guard let fields = value?.object else {
            fault(.missing, "\(place): \"goal\" is missing.")
            return nil
        }
        known(fields, ["type", "value", "unit"], at: "\(place) goal")
        let type = fields["type"]?.text ?? ""
        let units: [(name: String, inBase: Double)]
        switch type {
        case "open":
            return CompositionGoal(type: type, value: nil, unit: nil)
        case "distance":
            units = [("meters", 1), ("kilometers", 1000), ("miles", 1609.344)]
        case "time":
            units = [("seconds", 1), ("minutes", 60)]
        default:
            fault(.value, "\(place): the goal's \"type\" has to be \"distance\", \"time\" or \"open\"\(got(fields["type"])).")
            return nil
        }
        guard let amount = fields["value"]?.double, amount > 0 else {
            fault(.value, "\(place): the goal's \"value\" has to be a number above 0\(got(fields["value"])).")
            return nil
        }
        guard let unit = units.first(where: { $0.name == fields["unit"]?.text }) else {
            fault(.value, "\(place): the goal's \"unit\" has to be \(list(units.map(\.name)))\(got(fields["unit"])).")
            return nil
        }
        // Metres or seconds no run has: 50 m to 45 km, 10 seconds to 5 hours.
        let base = amount * unit.inBase
        guard type == "distance" ? (50...45_000).contains(base) : (10...18_000).contains(base) else {
            fault(.value, "\(place): a \(type) of \(show(.number(amount))) \(unit.name) is not one a run has.")
            return nil
        }
        return CompositionGoal(type: type, value: amount, unit: unit.name)
    }

    private mutating func alert(_ value: JSONValue?, at place: String) -> CompositionAlert? {
        guard let value, value != .null else { return nil }
        guard let fields = value.object else {
            fault(.value, "\(place): \"alert\" is not an object.")
            return nil
        }
        let type = fields["type"]?.text ?? ""
        switch type {
        case "heartRateZone":
            known(fields, ["type", "zone"], at: "\(place) alert")
            guard let zone = fields["zone"]?.whole, (1...5).contains(zone) else {
                fault(.value, "\(place): the alert's \"zone\" has to be a whole number from 1 to 5\(got(fields["zone"])).")
                return nil
            }
            return CompositionAlert(type: type, min: nil, max: nil, zone: zone, unit: nil)
        case "heartRate", "speed":
            known(fields, type == "speed" ? ["type", "min", "max", "unit"] : ["type", "min", "max"], at: "\(place) alert")
            guard let low = fields["min"]?.double, let high = fields["max"]?.double, low > 0, high >= low else {
                fault(.value, "\(place): the alert needs \"min\" and \"max\" as numbers above 0, with min not above max.")
                return nil
            }
            let range = "\(show(.number(low)))-\(show(.number(high)))"
            if type == "heartRate" {
                guard low >= 80, high <= 220 else {
                    fault(.value, "\(place): a heart rate of \(range) is not one a run has.")
                    return nil
                }
                return CompositionAlert(type: type, min: low, max: high, zone: nil, unit: nil)
            }
            let units: [(name: String, inBase: Double)] = [("metersPerSecond", 1), ("kilometersPerHour", 1 / 3.6)]
            guard let unit = units.first(where: { $0.name == fields["unit"]?.text }) else {
                fault(.value, "\(place): the alert's \"unit\" has to be \(list(units.map(\.name)))\(got(fields["unit"])).")
                return nil
            }
            // From a slow walk to faster than anyone runs.
            guard low * unit.inBase >= 1.4, high * unit.inBase <= 7 else {
                fault(.value, "\(place): a speed of \(range) \(unit.name) is not one a run has. 5:00/km is 3.33 metersPerSecond.")
                return nil
            }
            return CompositionAlert(type: type, min: low, max: high, zone: nil, unit: unit.name)
        default:
            fault(.value, "\(place): the alert's \"type\" has to be \"heartRateZone\", \"heartRate\" or \"speed\"\(got(fields["type"])).")
            return nil
        }
    }

    // MARK: Days

    private func digits(_ text: Substring) -> Int? {
        text.utf8.allSatisfy { (48...57).contains($0) } ? Int(text) : nil
    }

    /// "2027-01-05", when that day exists.
    private func day(_ text: String) -> DateComponents? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = digits(parts[0]), let month = digits(parts[1]), let day = digits(parts[2]) else { return nil }
        let found = DateComponents(calendar: calendar, timeZone: calendar.timeZone, year: year, month: month, day: day)
        return found.isValidDate ? found : nil
    }

    /// When a session is: its day at the usual hour, the time beside it read
    /// as the phone's own ("2027-01-05T18:30"), or the moment a time with an
    /// offset names. An assistant has no clock to get an offset right by, so
    /// none is asked for.
    private func moment(_ text: String) -> (date: Date, day: String)? {
        let pieces = text.split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = pieces.first, var parts = day(String(first)) else { return nil }
        parts.hour = PlanFile.hour
        parts.minute = 0
        if pieces.count == 2 {
            let time = pieces[1].split(separator: ":", omittingEmptySubsequences: false)
            if (2...3).contains(time.count), time.allSatisfy({ $0.count == 2 }),
               let hour = digits(time[0]), let minute = digits(time[1]), hour < 24, minute < 60,
               time.count == 2 || digits(time[2]) != nil {
                parts.hour = hour
                parts.minute = minute
            } else {
                guard let date = try? Date(text, strategy: .iso8601) else { return nil }
                let on = calendar.dateComponents([.year, .month, .day], from: date)
                return (date, String(format: "%04d-%02d-%02d", on.year ?? 0, on.month ?? 0, on.day ?? 0))
            }
        }
        guard let date = calendar.date(from: parts) else { return nil }
        return (date, String(first))
    }

    // MARK: Words

    /// A field the format doesn't have is left out, and said so.
    private mutating func known(_ fields: [String: JSONValue], _ names: Set<String>, at place: String) {
        for name in fields.keys.sorted() where !names.contains(name) {
            remarks.append("\(place): \"\(name)\" is not in the format and was left out.")
            notices.append(.leftOut(field: name))
        }
    }

    private func got(_ value: JSONValue?, lead: String = ", not ") -> String {
        value.map { lead + show($0) } ?? ""
    }

    private func show(_ value: JSONValue) -> String {
        switch value {
        case .null: "null"
        case .bool(let flag): String(flag)
        case .integer(let number): String(number)
        case .number(let number): number == number.rounded() ? String(Int(number)) : String(number)
        case .string(let text): "\"\(text.prefix(40))\""
        case .array: "a list"
        case .object: "an object"
        }
    }

    private func list(_ names: [String]) -> String {
        let quoted = names.map { "\"\($0)\"" }
        return quoted.dropLast().joined(separator: ", ") + " or " + (quoted.last ?? "")
    }
}

private nonisolated extension JSONValue {
    var object: [String: JSONValue]? {
        if case .object(let fields) = self { fields } else { nil }
    }

    var array: [JSONValue]? {
        if case .array(let items) = self { items } else { nil }
    }

    var text: String? {
        if case .string(let text) = self { text } else { nil }
    }

    var double: Double? {
        switch self {
        case .integer(let number): Double(number)
        case .number(let number): number
        default: nil
        }
    }

    var whole: Int? {
        switch self {
        case .integer(let number): number
        case .number(let number) where number == number.rounded() && abs(number) < 1e9: Int(number)
        default: nil
        }
    }
}
