//
//  IntentSupport.swift
//  OpenHealthSync
//
//  What the Siri and Shortcuts actions in this folder share. An action runs
//  outside the app's screens, often in a process the system started just for
//  it, so nothing has been loaded on its behalf and nobody is watching a
//  spinner: it reads what it needs itself, and gives up on a server that
//  doesn't answer rather than keep Siri waiting.
//
//  The actions get the app's long-lived objects from `AppDependencyManager`,
//  where `LoopbackApp.init` registers them.
//

import AppIntents
import Foundation
import SwiftData
import WorkoutKit

// MARK: - Errors

/// What an action says when it can't do its work.
nonisolated enum LoopbackIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notSignedIn
    /// The phone hasn't been allowed to read the watch's schedule yet, which
    /// only the app itself can ask for.
    case scheduleNotAllowed
    case serverUnreachable
    case healthUnreadable
    case runNotFound
    /// The named run is already due today or earlier.
    case notLater(String)
    /// The day asked for is outside the two weeks a run can move within, or
    /// is the day the run already sits on.
    case dayNotAvailable(String)
    /// Fuelling goes to the coach under Nutrition, which isn't shared.
    case fuellingNotShared
    /// The run is in Health but isn't on the server, and sending it from the
    /// action didn't work either, so there is nothing to hang a log on.
    case runNotOnServer
    /// The pair is no longer in use, or was deleted.
    case shoeNotFound
    /// The session picked already has a run, or is gone.
    case sessionNotOpen
    /// The server answered a link with "not found": it doesn't hold the run
    /// or the session, or predates linking.
    case linkRefused
    case productNotFound
    /// A drink saved without a serving size.
    case noServingSize(String)
    /// The server didn't answer and the phone has no copy of this plan.
    case fuelPlanUnavailable
    /// Health holds no run at all.
    case noRunsInHealth
    /// The latest run is older than the Analysis card still offers a message for.
    case analysisRunTooOld
    /// The coach has already written about the latest run.
    case analysisAlreadyThere
    /// The server holds the run but doesn't keep analyses (an older server).
    case analysesNotKept
    /// Copying takes the app on screen, and the shortcut keeps it from opening.
    case appMustOpen
    /// Shoes, fuelling and the log of illness and injury are a server's, and
    /// the phone is used without one.
    case needsServer
    /// Without a server no coach can look the run up: the text that takes it
    /// along is on the run's page.
    case runTextInApp

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSignedIn:
            "Sign in to Loopback first."
        case .scheduleNotAllowed:
            "Open Loopback once so it can read your planned runs."
        case .serverUnreachable:
            "Couldn't reach your server, so nothing changed. Try again once you're connected."
        case .healthUnreadable:
            "Couldn't read your runs from Health. Unlock your iPhone and try again."
        case .runNotFound:
            "That run is no longer planned."
        case .notLater(let name):
            "\(name) is already planned for today."
        case .dayNotAvailable(let name):
            "\(name) can move to any other day in the next two weeks."
        case .fuellingNotShared:
            "Fuelling is logged under Nutrition, which you're not sharing. Switch it on in Loopback's settings first."
        case .runNotOnServer:
            "Your last run hasn't reached your server yet. Open Loopback to sync it, then try again."
        case .shoeNotFound:
            "Those shoes are no longer in use."
        case .sessionNotOpen:
            "That session already has a run, or is no longer planned."
        case .linkRefused:
            "Couldn't link these. The workout may not have synced yet, or your server needs an update."
        case .productNotFound:
            "That product is no longer saved."
        case .noServingSize(let name):
            "\(name) has no serving size saved, so its amount isn't known. Log it in Loopback."
        case .fuelPlanUnavailable:
            "Couldn't reach your server, and this plan isn't saved on your iPhone yet. Open Loopback once while you're connected."
        case .noRunsInHealth:
            "There are no runs in Health yet."
        case .analysisRunTooOld:
            "Your last run is more than two weeks old, so there's no message to copy for it."
        case .analysisAlreadyThere:
            "Your coach has already written an analysis of your last run."
        case .analysesNotKept:
            "Your server doesn't keep analyses. Update it to use this."
        case .appMustOpen:
            "Loopback has to open to copy the message. Allow that in the shortcut, then try again."
        case .needsServer:
            "That needs a Loopback Server, and this iPhone is used without one."
        case .runTextInApp:
            "Without a server your coach can't look your run up. Open the run in Loopback: the text to take to your coach is on its page."
        }
    }
}

// MARK: - Answering

extension AppIntent {
    /// A sentence Siri says and a shortcut can pass on: the action's value and
    /// its dialog are the same text, so "Speak Text" and "Show Result" have
    /// something to read, and Siri says nothing different.
    func answer(_ sentence: String) -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        .result(value: sentence, dialog: IntentDialog(stringLiteral: sentence))
    }
}

// MARK: - Time limit

/// Runs `work` and cancels it once `seconds` have gone by. A request to a
/// server that can't be reached waits a minute by default, and twice that
/// when it falls back to the other address; an answer can't.
@MainActor
func withTimeLimit<T: Sendable>(
    _ seconds: Double,
    _ work: @escaping @MainActor () async throws -> T
) async throws -> T {
    let task = Task { try await work() }
    let timer = Task {
        try? await Task.sleep(for: .seconds(seconds))
        task.cancel()
    }
    defer { timer.cancel() }
    return try await withTaskCancellationHandler {
        try await task.value
    } onCancel: {
        task.cancel()
    }
}

// MARK: - The latest run, on the server

extension WorkoutManager {
    /// What an action that hangs something on the latest run starts with:
    /// the server has to hold the run. It nearly always does, since the app
    /// sends a run when Health reports it. An action run soon after the run
    /// can come first, and then the run is sent from here, so a shortcut
    /// doesn't stop to say "open Loopback first". Only when that fails is
    /// the athlete told.
    func requireOnServer(_ run: WorkoutSummary) async throws {
        guard !hasSentWorkout(run.id) else { return }
        let sent = try? await withTimeLimit(20) { await self.sendNow(run.id) }
        guard sent == true else { throw LoopbackIntentError.runNotOnServer }
    }
}

// MARK: - Schedule

extension WorkoutScheduleManager {
    /// Reads the schedule for an action. The links that say which sessions
    /// a workout already counts for come from the last answer the server
    /// gave, kept on disk; this launch's are worth a couple of seconds, no
    /// more. A reachable server answers well inside that.
    func loadScheduleForAction() async throws {
        guard await watchScheduleIsReadable() else {
            throw LoopbackIntentError.scheduleNotAllowed
        }
        _ = try? await withTimeLimit(2.5) { await self.ensureSessionLinks() }
        await loadScheduledWorkouts()
    }
}

extension WorkoutScheduleManager {
    /// What every change of plans made by an action ends with: the check-in
    /// is saved, and the coach's view of the watch and the plan card's counts
    /// are brought up to date. Worth waiting a little for, since the process
    /// may be put to sleep once the action returns.
    func settleChangeFromAction(saving context: ModelContext) async {
        try? context.save()
        _ = try? await withTimeLimit(8) { await self.refreshAfterPlanChange() }
    }
}

/// Whether the phone may read the watch's schedule. Asked here, off any
/// actor, because the state itself isn't Sendable and only the answer needs
/// to travel.
@concurrent nonisolated func watchScheduleIsReadable() async -> Bool {
    await WorkoutScheduler.shared.authorizationState == .authorized
}

extension MissedWorkoutInfo {
    /// Nil for a session without a readable date, which nothing can be done
    /// with.
    init?(_ scheduled: ScheduledWorkoutPlan) {
        guard let date = Calendar.current.date(from: scheduled.date) else { return nil }
        self.init(id: scheduled.plan.id, displayName: scheduled.plan.displayTitle, scheduledDate: date)
    }
}

// MARK: - Moving onto a day that has a run

extension AppIntent {
    /// A run is moving onto `day`, which may already have one: skip that to
    /// make room, or keep both, as the app asks. Returns the runs to skip,
    /// or nil when the athlete called the move off.
    @MainActor
    func runsToSkip(
        on day: Date,
        for workout: MissedWorkoutInfo,
        in scheduleManager: WorkoutScheduleManager
    ) async throws -> [MissedWorkoutInfo]? {
        let inTheWay = scheduleManager.openSessions(on: day, otherThan: workout.id)
        guard !inTheWay.isEmpty else { return [] }

        let names = inTheWay.map(\.displayName).formatted(.list(type: .and))
        let skip = IntentChoiceOption(title: "Move & skip \(names)")
        let keep = IntentChoiceOption(title: "Keep both")
        let already = String(
            localized: "You already have \(names) \(IntentPhrasing.day(day)).",
            comment: "Siri, when a run is moved onto a day that has one. First placeholder: the name of the run or runs already there. Second: the day, as 'today', 'tomorrow' or 'on Sunday'."
        )
        let choice = try await requestChoice(between: [skip, keep, .cancel], dialog: "\(already)")
        if choice == skip { return inTheWay }
        if choice == keep { return [] }
        return nil
    }
}

// MARK: - Check-ins

/// A context on the store the app's screens keep check-ins in, for an action
/// that files one. Save it when done: nothing autosaves it before the process
/// is put to sleep again.
@MainActor
func feedbackContext() throws -> ModelContext {
    ModelContext(try ModelContainer(for: WorkoutFeedback.self))
}

// MARK: - Wording

/// Days and times as an answer says them. Every phrase is one whole entry in
/// the string catalog, so a translation can order and inflect it its own way:
/// nothing here is put together from "on", a day and "at".
nonisolated enum IntentPhrasing {
    /// "today at 18:00", "tomorrow", "on Sunday at 08:00", "on Sunday 13
    /// December". A time of midnight is how "no time" arrives, so it is left
    /// out.
    static func when(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: date)
        guard (time.hour ?? 0) != 0 || (time.minute ?? 0) != 0 else { return day(date, now: now) }
        let clock = date.formatted(date: .omitted, time: .shortened)

        if calendar.isDate(date, inSameDayAs: now) {
            return String(
                localized: "today at \(clock)",
                comment: "Inside a sentence, lowercase: when a run is planned. The placeholder is a time of day, as in 'Your next run is Tempo, today at 18:00.'"
            )
        }
        if isTomorrow(date, now: now) {
            return String(
                localized: "tomorrow at \(clock)",
                comment: "Inside a sentence, lowercase: when a run is planned. The placeholder is a time of day."
            )
        }
        return String(
            localized: "on \(laterDayName(date, now: now)) at \(clock)",
            comment: "Inside a sentence, lowercase: when a run is planned. First placeholder: a weekday, or a weekday with day and month ('Sunday', 'Sunday 13 December'). Second: a time of day."
        )
    }

    /// "today", "tomorrow", "on Sunday", "on Sunday 13 December": the day
    /// alone, whatever the time.
    static func day(_ date: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return today }
        if isTomorrow(date, now: now) { return tomorrow }
        return on(laterDayName(date, now: now))
    }

    /// "today", "tomorrow", "Sunday", "Sunday 13 December": the day as a
    /// name, for "from Sunday to today".
    static func dayName(_ date: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return today }
        if isTomorrow(date, now: now) { return tomorrow }
        return laterDayName(date, now: now)
    }

    /// "today", "yesterday", "on Thursday", "on Thursday 12 November": a day
    /// that has been, so without the time.
    static func whenPast(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return String(
                localized: "yesterday",
                comment: "Inside a sentence, lowercase, as in 'Your last run was yesterday: 8 km in 44:10.'"
            )
        }
        return on(laterDayName(date, now: now))
    }

    /// The phrase with a capital first letter, for where it stands on its
    /// own: "Today at 18:00" under a run's name.
    static func standalone(_ phrase: String) -> String {
        DayWording.standalone(phrase)
    }

    // Kept with the widget's wording, which says the same two words.
    private static var today: String { DayWording.today }
    private static var tomorrow: String { DayWording.tomorrow }

    private static func on(_ dayName: String) -> String {
        String(
            localized: "on \(dayName)",
            comment: "Inside a sentence, lowercase: the day of a run. The placeholder is a weekday, or a weekday with day and month ('Sunday', 'Sunday 13 December')."
        )
    }

    private static func isTomorrow(_ date: Date, now: Date) -> Bool {
        let calendar = Calendar.current
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return false }
        return calendar.isDate(date, inSameDayAs: tomorrow)
    }

    /// "Sunday" within a week either way, where the weekday alone says which
    /// day; "Sunday 13 December" further off.
    private static func laterDayName(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        if abs(days) < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// "44:10", or "1h 23m" from an hour up: as the run's own screen has it.
    static func duration(_ seconds: TimeInterval) -> String {
        DurationText.compact(seconds)
    }

    /// "18 km", "9.5 km", "6.2 mi": a planned distance, which is a round
    /// figure in the unit it was written in and not worth two decimals.
    @MainActor
    static func plannedDistance(meters: Double, units: DisplayUnits) -> String {
        "\(units.distanceValue(meters: meters).formatted(upTo: 1)) \(units.distanceUnit)"
    }
}
