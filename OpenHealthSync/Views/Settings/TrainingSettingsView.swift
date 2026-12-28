//
//  TrainingSettingsView.swift
//  OpenHealthSync
//
//  Training preferences: preferred run time, week start, the iOS Calendar
//  mirror, the reminder of a planned session, the check-in after a run, the
//  reminder to ask for its analysis, distance and pace alerts on the watch, the coach app link, the strength app and
//  display units.
//

import SwiftUI

struct TrainingSettingsView: View {
    @AppStorage("preferredRunTime") private var preferredRunTime: String = PreferredRunTime.morning.rawValue
    @AppStorage("weekStartsOnMonday") private var weekStartsOnMonday: Bool = true
    @AppStorage(DisplayUnits.storageKey) private var units: DisplayUnits = .deviceDefault
    @AppStorage(CalendarSync.enabledKey) private var calendarSyncEnabled = false
    @AppStorage(DistanceAlert.storageKey) private var distanceAlert: DistanceAlert = .off
    @AppStorage(DistanceAlert.customValueKey) private var distanceAlertCustomValue = DistanceAlert.defaultCustomValue
    @AppStorage(PaceAlert.storageKey) private var paceAlert: PaceAlert = .current
    @AppStorage(RunCheckInStore.notifyKey) private var runCheckInNotifications = true
    @AppStorage(RunReminder.storageKey) private var runReminder: RunReminder = .off
    /// Notifications are switched off for the app in iOS Settings.
    @State private var notificationsRefused = false
    @State private var showingNotificationsAlert = false
    @AppStorage(AnalysisNudge.notifyKey) private var analysisNudges = true
    @AppStorage(CoachAppLink.storageKey) private var coachAppLink = ""
    /// "Another app" was picked: keeps its field open while the link is still
    /// empty, or reads like a listed app's on the way to being typed.
    @State private var typesCoachAppLink = false
    @AppStorage(StrengthApp.storageKey) private var strengthAppRaw = ""
    @State private var showingCalendarAccessAlert = false
    /// The alert settings the watch's runs were last built for; nil until the
    /// screen has appeared, which is not a change.
    @State private var appliedAlertSettings: String?
    @Environment(WorkoutScheduleManager.self) private var scheduleManager
    @Environment(WorkoutManager.self) private var workoutManager
    @Environment(\.openURL) private var openURL
    @Environment(\.hasServer) private var hasServer
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            LBSection("When do you usually run?") {
                Picker("Preferred time", selection: Binding(
                    get: { PreferredRunTime(rawValue: preferredRunTime) ?? .morning },
                    set: { preferredRunTime = $0.rawValue }
                )) {
                    ForEach(PreferredRunTime.allCases) { time in
                        // Both halves arrive translated; the dash between
                        // them is nothing for the string catalog.
                        Text(verbatim: "\(time.label) — \(time.description)").tag(time)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            LBSection {
                Picker("Week starts on", selection: $weekStartsOnMonday) {
                    // The calendar's own names for the two days (its list
                    // starts at Sunday), so they need no translating.
                    Text(Calendar.current.standaloneWeekdaySymbols[1]).tag(true)
                    Text(Calendar.current.standaloneWeekdaySymbols[0]).tag(false)
                }
                Toggle("Show in iOS Calendar", isOn: calendarSyncBinding)
            } header: {
                Text("Calendar")
            } footer: {
                Text("Adds your upcoming runs and strength sessions to a Loopback calendar in the Calendar app and keeps them up to date. Turning this off removes them again.")
            }

            LBSection {
                Picker("Reminder", selection: runReminderBinding) {
                    ForEach(RunReminder.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
            } header: {
                Text("Before a run")
            } footer: {
                if runReminder != .off, notificationsRefused {
                    Text("Notifications are off for Loopback, so no reminder is sent. Allow them in iOS Settings.")
                } else {
                    Text(
                        "A notification with the run or strength session you have planned: at \(Self.clock(RunReminder.eveningHour)) the evening before, or at \(Self.clock(RunReminder.morningHour)) on the day. A session you have done or skipped gets none.",
                        comment: "Under the setting for the reminder of planned sessions. The placeholders are times of day, as in 20:00 and 07:00."
                    )
                }
            }

            LBSection {
                Toggle("Ask when a run differs from the plan", isOn: $runCheckInNotifications)
            } header: {
                Text("After a run")
            } footer: {
                Text("When a run comes out shorter or longer than its planned session, or isn't run the way it was planned, Loopback sends a notification asking why and passes your answer to your coach. Switched off, the question still waits on the Training tab.")
            }

            // An analysis is the coach's, written on a server.
            if hasServer {
                LBSection {
                    Toggle("Remind me to ask for an analysis", isOn: $analysisNudges)
                } footer: {
                    Text("Shortly after a run, a notification opens it with the message to send your coach, so you can go through it while it's fresh. Strength sessions from your strength app get one too. Not sent once your coach has written an analysis of it.")
                }
            }

            LBSection {
                Picker("Distance alerts", selection: $distanceAlert) {
                    Text("Off", comment: "A choice for distance alerts on the watch: none.").tag(DistanceAlert.off)
                    Text("Every kilometer").tag(DistanceAlert.kilometer)
                    Text("Every mile").tag(DistanceAlert.mile)
                    Text(
                        "Every \(distanceAlertCustomValue) \(units.distanceUnit)",
                        comment: "How often the watch taps the wrist on a run. First placeholder: a whole number from 2 to 10. Second: km or mi."
                    )
                    .tag(DistanceAlert.custom)
                }
                if distanceAlert == .custom {
                    Stepper(
                        "Every \(distanceAlertCustomValue) \(units.distanceUnit)",
                        value: $distanceAlertCustomValue,
                        in: DistanceAlert.customRange
                    )
                }
            } header: {
                Text(verbatim: "Apple Watch")
            } footer: {
                Text("Taps your wrist as you pass each distance, like the Workout app does on a plain run. Loopback does this by dividing the run into shorter steps, so your watch counts them (3 of 8) and shows each as its own interval afterwards. Works for steps set by distance, not by time, and not during warmup or cooldown.")
            }

            LBSection {
                Picker("Pace alerts", selection: $paceAlert) {
                    Text("Current pace", comment: "A choice for pace alerts on the watch: they go by the pace of the moment.").tag(PaceAlert.current)
                    Text("Average pace", comment: "A choice for pace alerts on the watch: they go by an average, which is steadier.").tag(PaceAlert.average)
                }
            } footer: {
                Text("What your watch checks in a step with a pace target. Current pace reacts quickly but jumps about, so it can alert you often. Average pace is steadier but slower to follow: after a slow start, alerts may go on even when your pace is right again.")
            }

            LBSection {
                Picker("Assistant app", selection: coachAppBinding) {
                    Text("Not chosen", comment: "Choice of assistant app in Settings: the athlete has not said which app they talk to their coach in.")
                        .tag(CoachAppChoice.none)
                    ForEach(CoachApp.allCases) { app in
                        Text(verbatim: app.name).tag(CoachAppChoice.app(app))
                    }
                    Text("Another app", comment: "Last choice of assistant app in Settings: one that isn't listed. A field for its link follows.")
                        .tag(CoachAppChoice.other)
                }
                if coachAppBinding.wrappedValue == .other {
                    TextField("Coach app link", text: $coachAppLink, prompt: Text(verbatim: "myassistant://"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } header: {
                Text("AI coach")
            } footer: {
                if !coachAppLink.isEmpty, CoachAppLink.url(from: coachAppLink) == nil {
                    Text("That isn't a link yet. It starts with the app's name and ://, like claude:// or chatgpt://.")
                } else {
                    Text("The app you talk to your coach in. Where Loopback gives you a message for your coach, a button then copies it and opens that app.")
                }
            }

            // The choice is kept by a server, which tells the coach.
            if hasServer {
                LBSection {
                    Picker("Strength app", selection: strengthAppBinding) {
                        Text(StrengthApp.noneLabel).tag(StrengthApp?.none)
                        ForEach(StrengthApp.allCases) { app in
                            Text(verbatim: app.name).tag(StrengthApp?.some(app))
                        }
                    }
                } header: {
                    Text("Strength training")
                } footer: {
                    Text("Your coach is told which app you log strength training in. When that app is connected to your assistant as well, your coach can go through a strength session with you, set by set.")
                }
            }

            LBSection {
                Picker("Distance and pace", selection: $units) {
                    ForEach(DisplayUnits.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
            } header: {
                Text("Units")
            } footer: {
                Text("How distances and paces are shown here and on your dashboard, and the units your coach uses. Workouts on your watch and data on your server are unaffected.")
            }
        }
        .lbList()
        .navigationTitle("Training")
        .navigationBarTitleDisplayMode(.inline)
        // Runs already on the watch are rebuilt. The pause lets a few taps
        // on the stepper settle first.
        .task(id: alertSettings) {
            guard let applied = appliedAlertSettings else {
                appliedAlertSettings = alertSettings
                return
            }
            guard applied != alertSettings else { return }
            // Written down before anything else, in case it goes no further.
            AlertRebuild.owe()
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await applyAlertSettings()
        }
        // Leaving within that pause cancels it; the change still counts.
        .onDisappear {
            Task { await applyAlertSettings() }
        }
        // Also after a visit to iOS Settings.
        .task(id: scenePhase) {
            guard let reminders = scheduleManager.runReminders else { return }
            notificationsRefused = !(await reminders.isAllowed())
        }
        .alert("Notifications are off", isPresented: $showingNotificationsAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow notifications for Loopback in iOS Settings, then choose a reminder again.")
        }
        .alert("Calendar access is off", isPresented: $showingCalendarAccessAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow Loopback full access to Calendar in iOS Settings, then switch this on again.")
        }
    }

    /// Chosen only once iOS lets the app send notifications: a reminder
    /// that never comes shouldn't read as set.
    private var runReminderBinding: Binding<RunReminder> {
        Binding(
            get: { runReminder },
            set: { choice in
                Task {
                    let reminders = scheduleManager.runReminders
                    if choice != .off {
                        guard await reminders?.requestPermission() == true else {
                            showingNotificationsAlert = true
                            return
                        }
                        notificationsRefused = false
                    }
                    runReminder = choice
                    reminders?.refresh()
                }
            }
        )
    }

    /// "8 PM", or "20:00" where the clock runs to 24.
    private static func clock(_ hour: Int) -> String {
        (Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date())
            .formatted(date: .omitted, time: .shortened)
    }

    /// Everything the alerts on the watch's runs depend on. Units count only
    /// for the custom distance.
    private var alertSettings: String {
        let distance = switch distanceAlert {
        case .off, .kilometer, .mile: distanceAlert.rawValue
        case .custom: "\(distanceAlertCustomValue) \(units.distanceUnit)"
        }
        return "\(distance), \(paceAlert.rawValue)"
    }

    private func applyAlertSettings() async {
        guard let applied = appliedAlertSettings, applied != alertSettings else { return }
        appliedAlertSettings = alertSettings
        AlertRebuild.owe()
        await scheduleManager.reapplyAlertSettings()
    }

    /// Sent from here, on the athlete's own change, and not on every change
    /// of the stored value as the units are: adopting the account's choice
    /// must not send it back, since an app that only a newer build knows
    /// reads as none.
    private var coachAppBinding: Binding<CoachAppChoice> {
        Binding(
            get: { typesCoachAppLink ? .other : CoachAppLink.choice(for: coachAppLink) },
            set: { choice in
                typesCoachAppLink = choice == .other
                switch choice {
                case .none: coachAppLink = ""
                case .app(let app): coachAppLink = app.link
                case .other:
                    if CoachAppLink.choice(for: coachAppLink) != .other { coachAppLink = "" }
                }
            }
        )
    }

    private var strengthAppBinding: Binding<StrengthApp?> {
        Binding(
            get: { StrengthApp(rawValue: strengthAppRaw) },
            set: { choice in
                strengthAppRaw = choice?.rawValue ?? ""
                Task { await StrengthAppSync.push(choice, with: workoutManager.apiClient) }
            }
        )
    }

    /// On only while iOS still grants access: if that was revoked in iOS
    /// Settings, nothing is being written and the switch shouldn't claim so.
    private var calendarSyncBinding: Binding<Bool> {
        Binding(
            get: { calendarSyncEnabled && CalendarSync.hasAccess },
            set: { wantsOn in
                Task {
                    if wantsOn {
                        guard await CalendarSync.shared.requestAccess() else {
                            showingCalendarAccessAlert = true
                            return
                        }
                        calendarSyncEnabled = true
                        await scheduleManager.syncCalendar()
                    } else {
                        calendarSyncEnabled = false
                        await CalendarSync.shared.removeCalendar()
                    }
                }
            }
        )
    }
}
