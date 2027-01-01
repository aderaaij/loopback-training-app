# Loopback – Running Coach (iOS)

The iPhone app of Loopback. It puts the workouts an AI coach planned on the Apple Watch, and sends finished runs and daily health data from Apple Health to a Loopback Server that the athlete hosts.

The server lives at [aderaaij/loopback-training-server](https://github.com/aderaaij/loopback-training-server); a working copy is usually checked out as a sibling directory (`../loopback-training-server`). The server owns the API. Read its routes and its `CLAUDE.md` before changing what the app sends or expects, and `git pull` it first.

`README.md` tells people what the app does and how to set it up. This file holds what to know before changing the code, and what a review of a change should check.

## Build and test

- CI builds with Xcode 27.2; the deployment target is iOS 26. Swift 5 language mode with `MainActor` as the default isolation: a type is on the main actor unless it says otherwise.
- An app target, a widget extension (`LoopbackWidgets`), a watch app (`LoopbackWatch`) that the app carries inside it, the watch app's own widget extension (`LoopbackWatchWidgets`) inside that, and a test target. Workouts reach the Apple Watch through WorkoutKit, not through the watch app.
- The folders are synchronized with the project, so a new file needs no change to `project.pbxproj`. The one exception: a file that another target needs too is added to that target's list in `project.pbxproj`. For a file in the app's folder that is `Exceptions for "OpenHealthSync" folder in "LoopbackWidgets" target`, `… in "LoopbackWatch" target` or `… in "LoopbackWatchWidgets" target`; for a file of the iPhone widget that the complication shares it is `Exceptions for "LoopbackWidgets" folder in "LoopbackWatchWidgets" target`.
- Building the app builds the watch app and its widget extension too, for the watch simulator. That needs Xcode's watchOS SDK and no watch simulator.
- A Debug build for a real iPhone or Apple Watch is Loopback Dev, an app of its own that installs beside the one from the App Store (see "Loopback Dev" below). A build for a simulator is the app itself, and so is a Release build anywhere. `LOOPBACK_DEV=YES` or `NO` on the `xcodebuild` line chooses by hand.
- The only package is [Pulse](https://github.com/kean/Pulse), the network log under Settings → Advanced.

```bash
xcodebuild test -project OpenHealthSync.xcodeproj -scheme OpenHealthSync \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The tests use Swift Testing and are hosted in the app, so the app starts first: use a simulator where no copy of the app is signed in to a server. A test hands in its own date, calendar, time zone and language instead of reading the machine's. `tests.yml` runs the same build and tests on every pull request, with no secrets, so a fork's pull request is checked too.

The simulator has no Health data unless it is seeded (`Debug/DebugWorkoutSeeder.swift`), and no Apple Watch. A simulator run does not prove a change to reading Health, background sync, the watch schedule or what reaches the watch app: the pull request says what was tried and where.

## Layout

```
Identity.xcconfig      which app a build is: the bundle identifier, App Group, name, link scheme and icon of Loopback and of Loopback Dev
OpenHealthSync/
  App/            entry point, tab bar, logging
  API/            WorkoutAPIClient (every request), SessionStore (sign-in, token in the Keychain),
                  ServerHealth (the server version the app needs), the QR sign-in link
  Managers/       reading Health, syncing, the watch schedule, notifications
  Models/         wire types, and the logic that needs no phone; most tests aim here
  Views/          screens, with Settings/ and Onboarding/
  DesignSystem/   Theme.swift (colours, radius, spacing, type, shared components),
                  Palettes.swift (the themes' colours), ListSection.swift, CardStyle.swift
  Intents/        Siri and Shortcuts actions
  WithoutServer/  the phone in a server's place, to try the app without one
  Debug/          seeds workouts into the simulator's Health, debug builds only
  Localizable.xcstrings, AppShortcuts.xcstrings, InfoPlist.xcstrings    the three string catalogs
  PrivacyInfo.xcprivacy
LoopbackWidgets/       the widget extension: the Next Run and Race Countdown widgets for the Home Screen and the Lock Screen
LoopbackWatch/         the watch app: the next planned runs, as the phone handed them over
LoopbackWatchWidgets/  the watch app's widget extension: the Next Run complication for the watch face and the Smart Stack
OpenHealthSyncTests/   picked up by the test target without a project change
AppStore/              store screenshots and the README's picture
```

## Rules

### The server the app needs

- A change that needs a newer server, for an endpoint or for what the server does with an upload, raises `requiredServerVersion` and `latestKnownServerVersion` in `API/ServerHealth.swift` in the same change. An update installs itself on phones whose servers have not been updated, and a missing endpoint answers 404 or 405, which reads as "the app is broken".
- The README line of such a feature says which server it needs, as the existing lines do ("needs Loopback Server 0.1.44 or newer").
- Requests go through `WorkoutAPIClient`, which builds, sends and validates every one of them and reports a 401 so the app can sign out. Don't add a separate `URLSession` call to the server.
- The `yyyy-MM-dd` and `en_US_POSIX` formatters are wire formats. They stay as they are, whatever the phone's language.

### Text and translations

English is the source. Dutch (`nl`), Spanish (`es-ES`) and Portuguese (`pt-PT`) are complete and stay complete.

- Text a person reads goes through the catalog: a literal in a SwiftUI view, or `String(localized:)` in a model. Write it translatable: no plural built by hand, no sentence glued together from fragments.
- A change that adds or rewords text brings Dutch, Spanish and Portuguese with it, in the words the catalog already uses for the same thing. An outside contributor doesn't have to write them: the pull request says which are missing, and we add them before it merges. Native speakers read the translations over now and then.
- Xcode updates the catalogs when it builds; `xcodebuild` does not. Check that new text is in the catalog, and that text the change removed is not left behind in it.
- Same English, different meaning: an explicit key with `defaultValue:`, as `plans.upcoming`, `step.recovery` and `zone.recovery` have.
- Text that is not words to translate (a number, a symbol, a sentence the server wrote) stays out of the catalog with `Text(verbatim:)`.
- Numbers, durations and units go through `Models/LocalizedFormat.swift`, so they follow the phone's region.
- Siri phrases live in `AppShortcuts.xcstrings`, as a `stringSet` in every language.
- One name per thing: the app is "Loopback – Running Coach", the server is "Loopback Server".

### Design

- Colours, corner radii, spacing and type come from `DesignSystem/Theme.swift`: the `LB` colours, `LB.Radius`, `LB.Space`, and `.lbDisplay`, `.lbBody` and `.lbMono` for fonts. New UI has no literal colour, radius, padding or font size.
- The `LB` colours come from the theme the athlete chose, and each is light or dark by itself (`DesignSystem/Palettes.swift`; the choice is kept by `Managers/AppLook.swift`). Look at new UI in light and in dark. Read a colour in a view's body: one kept in a `static let`, a `cgColor` or a UIKit view doesn't follow a change. No system colour (`.secondary`, `.orange`) in place of an `LB` one.
- Text and icons on a fill of `LB.accent` are `LB.onAccent`; on a solid fill of green, amber or another colour with a meaning they are `LB.bg`. A glow is `.lbGlow`, which light mode leaves out.
- Light or dark is set on the window (`WindowMode`), not with `preferredColorScheme`, which leaves an open sheet as it was.
- A new theme is a case in `LBTheme`, its colours in both modes, its name in `AppLook.swift`, and its icons: run `AppStore/render-icons.py` and add the set to `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. `PaletteTests` checks its contrast. The app's own dark theme and its standard icon stay as they are.
- The picture of a run to share is in the chosen theme, light or dark as the app is, with the map behind the route to match.
- Grouped rows are an `LBSection`. Cards, chips, tiles and section headers have a shared component in `Theme.swift` (`LBCard`, `LBStatusChip`, `LBTrendTile`, `LBSectionHeader`): use it before writing a new one.
- A new page that scrolls up and down is an `LBScrollPage`. A plain `ScrollView` can come out a rounding error wider than the screen, and on iOS 27 such a page drifts sideways under the finger.

### Health data and privacy

- What leaves the phone follows what the athlete chose to share, kept as domains in `Models/DataDomains.swift`. A new kind of health data belongs to a domain: while that domain is off, none of it is asked for, sent or shown.
- The server puts an upload in place of what it has, so a workout never goes again with less than it went with. One rated later (`Models/WorkoutRatings.swift`) goes only after a look at what the server has of it, and keeps the session it counts for there.
- The app sends data to the athlete's own server and nowhere else, and `PrivacyInfo.xcprivacy` declares that no data is collected. A package that reports analytics or crashes, or anything from Health or the athlete going to another host, would break that. The one other place anything goes is the athlete's own paired Apple Watch: the Next Run snapshot, for the watch app.
- On iOS 27 the athlete can share only the recent part of a kind of data (`Models/HealthHistoryLimits.swift`). A daily total is never read for the day that limit cuts: a new read by day begins at `firstDay(of:from:)` in `HealthMetricsSyncer`. A kind of data without a limit is shared in full or not at all, and Health doesn't say which, so neither does the app.
- What is only shown on the phone and never sent is not in its domain's read types: those are asked of every athlete at launch, and the sync, the limited history notices and the observers go by them. Walking asymmetry and speed (`DataDomains.walkingReadTypes`, Recovery) are asked for by `Managers/WalkingStore.swift` alone, when the athlete chooses the card during an injury. The card describes, next to the athlete's own usual: no colour for good or bad, and nothing about being healed or ready to run.
- A new Health type that is sent is added to the permission request of its domain. Check that the purpose strings in `InfoPlist.xcstrings` still describe what is read and written.
- A new kind of data that is sent gets a line in the README and on the privacy page of the site (`aderaaij/loopback.ardenlab.dev`, a separate pull request).
- No real health or training data, account, token or server address in the repository: code, tests, seeds, screenshots, commit messages and pull requests use made-up values.

### The widget

- The widget draws from a file and from nothing else: the snapshot the app writes into the App Group folder (`Models/NextRunStore.swift`, written by `Managers/NextRunWidgetWriter.swift`). The extension makes no request, reads no Health data and holds no token. The snapshot is removed on sign-out.
- The snapshot holds text as the widget shows it, a length already in the athlete's units, because the extension can't read the app's settings. A new thing on the widget is a new field in `Models/NextRunSnapshot.swift`, optional so that a snapshot from an older build still reads.
- Planned strength sessions are in the snapshot apart from the runs (`strength`, from the agenda's entries that are still to do), so an older watch build doesn't take one for a run. `NextRunContent` puts the two together by day, the run first on a day with both. A strength session has no time, no length, no link and nothing to open in the Workout app, and the complication's week ahead lights runs only.
- The theme and its mode are in the snapshot too (`look`). The widgets on the Home Screen are light or dark as the athlete chose; in StandBy and CarPlay, where iOS takes the background away, they follow what is behind them (`LBLook.mode(onOwnBackground:)`); on the Lock Screen iOS picks the colours.
- The extension compiles a few of the app's files: `Theme.swift`, `Palettes.swift`, the fonts, `Localizable.xcstrings`, `NextRunSnapshot.swift` and `NextRunStore.swift`. Code in them is `nonisolated` where the widget's timeline needs it, and uses no type the extension doesn't have.
- The widget's text is in the app's catalog. To update the catalog from the command line, hand `xcstringstool sync` the extension's `.stringsdata` files too.
- A tap opens `loopbacktraining://open?item=run-<session id>`, the link the app's iOS Calendar events carry (`SessionLink`).
- The Race Countdown widget draws from the same snapshot: `race` is the soonest "A" race ahead among the running plans, `tuneUps` the "B" races on the way to it (`NextRunSnapshot.Race.next` and `onTheWay`, written by `NextRunWidgetWriter`). The app doesn't read race dates from the plan's metadata: the server lists a plan's races on every plan read (`races`, `PlanRace`), wherever the coach wrote them. Beside the count the medium shows the races on the way or the race's goal card (`RaceGoalCard`: the goal time and pace the server reads from the race goal, written as the widget shows them in the athlete's units, and the plan's week from `Race.plan`), as picked in Edit Widget (`RaceCountdownConfiguration`, offered on the medium only; "Automatic" shows the races on the way when there are any). Until the plans have been read this launch the race written before stays (`didLoadActivePlans`). A tap opens the app. Edit Widget also offers the race to count down to (`RaceEntity`, the parameter `race` of `RaceCountdownConfiguration`): `races` in the snapshot lists every race still ahead, "A" and "B" alike, soonest first and twelve at most (`Race.allAhead`, written by `NextRunWidgetWriter`), and `NextRunSnapshot.counting(on:)` reads the snapshot as if the race picked were `race` and the races listed before it `tuneUps`. A race picked that has gone by, or is no longer in the plans, gives way to the next main race.
- The App Group's name is in two places that have to agree: `Identity.xcconfig`, which the four `.entitlements` files take it from (`$(LOOPBACK_APP_GROUP)`), and `NextRunStore.appGroup(dev:)`. `IdentityTests` holds the two together. The version and build number of the three other targets equal the app's: a build bump changes `CURRENT_PROJECT_VERSION` on all four.

### The watch app

- The watch app shows what the phone handed it and nothing else: the Next Run snapshot, which `Managers/WatchLink.swift` sends as a Watch Connectivity application context each time the app starts, whenever the widget's snapshot changes, and on sign-out. The watch app keeps it in the App Group folder on the watch (`LoopbackWatch/PhoneLink.swift`). It makes no request, reads no Health data, holds no token and sends nothing back.
- It records nothing. Under the next run a button opens that session in the Workout app (`WorkoutPlan.openInWorkoutApp()`, which only a watch has), and the Workout app records the run as it does one started from its own list. The button says Open in Workout, prominent on the day of the run, when a double tap presses it too, and quieter before it; not Start, because the Workout app shows the run and asks for Start itself. For that the snapshot carries each session as WorkoutKit writes one down (`Run.workout`), under the id the phone scheduled it with. A run that came without its session has the line that runs start in the Workout app.
- The Workout app does not tick off on the watch's schedule a session opened that way (tried on a watch, December 2026). The phone finds the session of such a run by the plan WorkoutKit keeps with the recorded workout (`HKWorkout.workoutPlan`, `Models/RecordedSession.swift`), whose id is the session's. WorkoutKit can leave that question unanswered for as long as the app runs (seen on the first launch after an install, iOS 27.3 simulator), so ask through `Managers/KeptPlans.swift`, which stops waiting; a workout sent without an answer is noted and matched later.
- A run's steps are in the snapshot in words (`Run.steps`), with goals and targets in the athlete's units. `Models/SessionSteps.swift` writes them, and the phone's own session screen words its steps with it too: one wording for both.
- It can't read the watch's schedule itself: in a watch app `WorkoutScheduler.scheduledWorkouts` holds nothing of what the phone app scheduled (tried on a watch, December 2026). So it doesn't ask for access to the Workout app either.
- It is drawn in the dark colours of the theme in the snapshot (`look`), whatever the mode: the watch has no light one.
- What travels is `Models/WatchPayload.swift`. The watch app can be an older build than the phone app, so a new thing to show is a new optional field in the snapshot, as for the widget.
- It compiles the files the widget compiles, and `WatchPayload.swift`. `Theme.swift` leaves its iPhone-only parts and the shared components out on the watch (`#if !os(watchOS)`): the watch takes the colours, the spacing and the type.
- Its text is in the app's catalog too: `xcstringstool sync` gets the watch app's `.stringsdata` as well.
- Its bundle identifier starts with the app's, and its build settings name the app as its companion (`INFOPLIST_KEY_WKCompanionAppBundleIdentifier`).
- Watch Connectivity only works between a real iPhone and its Apple Watch. A change to what is sent or how it is received is tried on that pair.

### A race day's pacer

- The athlete can have the session of a race's day on the watch as WorkoutKit's `PacerWorkout`, under the session's own id (`Models/RacePacer.swift`, `Views/RacePacerSection.swift`). Which session is the race is a guess by day and length: it is offered, never switched on by the app.
- The choice is this phone's, with the planned session beside it, and the server isn't told. Every version of a session that goes on the watch comes from `watchPlan` in `WorkoutScheduleManager`, which picks the pacer or the steps; don't schedule a session around it. Code that needs the session's steps or place asks `plannedSession(of:)`.
- A `PacerWorkout` has no name, no steps and no alerts: `displayTitle` takes the name from the choice, and the watch app shows `Run.pacer` in place of steps. A run is held against a pacer by its total distance only.

### The complication

- The complication is a widget of the watch app (`LoopbackWatchWidgets`), and like the iPhone's widget it draws from a file and from nothing else: the copy of the snapshot the watch app keeps in the App Group folder on the watch. The watch app asks for it to be drawn again when the phone hands over something new (`PhoneLink`).
- Its timeline, its circle, its one line of text and its colours are the iPhone widget's: `NextRunTimeline.swift`, `NextRunCircular.swift`, `NextRunInline.swift` and `NextRunInk.swift` in `LoopbackWidgets/` are compiled into both extensions, so a change there shows on the iPhone and on the watch. The circle is laid out for a watch's 44 points and scaled to the size it gets; the disc behind it and its words for VoiceOver are the iPhone's, the run's name beside it (`widgetLabel`) is the watch's. The corner and the three lines are the watch's own, in `LoopbackWatchWidgets/NextRunComplication.swift`.
- The watch's Smart Stack doesn't go by the timeline's relevance, which counts on the iPhone and iPad only. It asks `NextRunProvider.relevance()`, on the watch alone, for the times to bring the complication up: an hour either side of a run's planned time, or 6 to 10 in the morning of its day (`NextRunContent.smartStackTimes`). By the clock only: a clue about sleep, a workout or a place needs a permission the watch app doesn't have.
- Its mark is the week ahead, seven days from today on with the days that have a run lit (`NextRunContent.weekAhead`): a ring around the circle, a row under the three lines. The circle draws a run's length as a figure with a small unit, which the phone writes into the snapshot for it (`NextRunSnapshot.Figure`).
- It is drawn in the app's colours and type where watchOS lets a complication keep its own, the Smart Stack and some faces. A tinted face keeps only how opaque a view is, so what must stand out there is `.widgetAccentable()`.
- Its text is in the app's catalog too: `xcstringstool sync` gets its `.stringsdata` as well.
- Its bundle identifier starts with the watch app's.
- No watch simulator is installed where this was built: how a form looks on a watch face is checked on a watch.

### Loopback Dev

- A Debug build for a real iPhone or Apple Watch is a second app, Loopback Dev, so that trying a build on a phone never takes over the athlete's own app: its sign-in, its record of what was sent, its widget and the runs it put on the watch. `Identity.xcconfig` decides (`LOOPBACK_DEV`) and gives each of the two a bundle identifier, an App Group, a name, a link scheme and an icon; every target takes them from there, and the code asks `AppIdentity.isDev`.
- A separate bundle identifier already keeps apart what iOS keeps per app: the Keychain, the settings, the files, the Health permission, the watch app and the schedule in the Workout app. What two apps would still share by name gets a name of its own for Loopback Dev: the App Group, the link scheme, and the calendar that `CalendarSync` finds again by its title. Something new that is kept outside the app's own container under a name follows that, with a line in `IdentityTests` when the name is also in `Identity.xcconfig`.
- The two share one Apple Health and one Apple Watch. The app only reads Health, so Loopback Dev changes nothing there, and it sends what it reads to the server it is signed in to. A run recorded on the watch from one of its sessions is a real workout, which the athlete's own app sends to their own server.
- Sample workouts (`Debug/DebugWorkoutSeeder.swift`) are offered in a simulator only. On a phone they would be in the athlete's own Health, for every app that reads it.
- The sign-in link of a QR code scanned with the Camera opens the app from the App Store, because the site's association file names that one. Loopback Dev signs in with its own scanner or by typing.
- The first signed build registers Loopback Dev's four identifiers and its App Group with the developer account that signs it. Someone building with another account changes the identifiers in `Identity.xcconfig`, in one place.

### Without a server

- The app can stand in for the server itself. It signs in to an address that exists nowhere (`WithoutServer.address`), and `WorkoutAPIClient` hands a request for a registered address to `API/StandInServer.swift` instead of the network. The rest is in `WithoutServer/`: the routes it answers (`PhoneRoutes`), the file it keeps (`PhoneStore`) and the reader of a plan an assistant wrote (`PlanFile`). A plan read lists the plan's races as a server's does (`PhoneRaces`, which reads the plan's goals the way `backend/app/plan_races.py` does), since the app takes a plan's races from there and nowhere else.
- It is offered in every build. `WithoutServer.isOffered` is the one switch: it decides both whether the address is answered and whether a phone that is signed in nowhere opens on the choice between the two ways in (both in `OpenHealthSyncApp`), so with it off a build answers for no address, opens on the sign-in screen and shows none of the mode. The README, the privacy page of the site and the notes for App Review say what the mode keeps on the phone and what leaves it: a change to either goes there too.
- Nothing changes for an athlete with a server. Outside the folder the mode is that hook, one lookup in `WorkoutAPIClient`, a line each in `AccountChange`, `SessionStore` and `LoginView` (whose form doesn't start with the phone's own address), the places of its screens (the first screen, a card on the Training tab, a row in Settings where Account and Sync are with a server, a card on a run's page), and one question a screen may ask. What the phone can't offer is a route `PhoneRoutes` doesn't have, which answers 404 as an older server does; where the app already takes that for an older server and leaves the thing out, nothing more is needed.
- Where a missing route would show an error or a promise instead, the screen asks `hasServer`: an environment value beside the hook (`API/StandInServer.swift`), true unless the phone answers for itself. It is read for one thing only, to leave out what nothing but a server can offer (Shoes, Fuelling, Illness & Injury, the Fuel tab, the card and the marks about sending a run, the reminder for an analysis) or to say a sentence another way that would be untrue without one (the onboarding's words about a server and about what is shared, time away reaching the coach, the footnote under Trends). An action for Siri asks the same of `StandInServer.hasServer` and says that it needs a server. Nothing is done differently for an athlete with a server because of it.
- What an athlete would otherwise run into is answered on the phone: closing a plan that is over (what they said about it is kept as a note, which the next briefing takes along), where a session is run, and why a run differed from its session (kept with the run, and told in the next update).
- Its screens are in `WithoutServerViews.swift`, with their text in the catalog like any other. What goes to the coach is not: the briefings and the faults `PlanFile` names are English, since an assistant reads them, and the screen beside them says so. What the athlete reads of a plan that was pasted is worded by the page, from `PlanFile.Notice` and a problem's kind.
- A plan is taken whole or not at all. `PlanFile` names every fault at once and keeps nothing while there is one. It is strict where the watch would run a session wrong: `WorkoutCompositionBuilder` reads a length unit it doesn't know as metres.
- A plan is asked for with a briefing the athlete takes to their assistant (`PlanBriefing`): what they told the app, twelve weeks of running from Health, rules for the coach and the format of the file to send back. The app knows no target time and often no race, so the briefing has the assistant ask first. Its rules and its words about the format are the ones assistants were tried with: a change to them is tried on assistants again, and its example has to be a file `PlanFile` takes. Its weeks start on the day chosen under Settings → Training. A run's heart rate and effort are read from Health as the briefing is written (`RunFigures`), and from the phone's file only where Health gives none: the file has them of a run only once the app has been through it, which a first briefing doesn't wait for. It is English in the athlete's units and leaves the phone as the text of a run does, by the athlete's own Copy or Share.
- While a plan is under way the briefing is an update of it: the plan as it stands, what became of its sessions with the reasons the athlete gave, and the ask for its next four weeks. It is whole in itself, since the chat it goes into may be a new one. A plan that comes back with the first day of the plan the phone has is that plan going on (`PhoneStore.Contents.take`): what was run, skipped or missed stays, and its sessions from tomorrow on make way for the new ones. Any other plan takes its place.
- The phone keeps a plan, its sessions, which run ticked off which session, and what the athlete told for the coach (the answers of the first questions, time away). Health data sent to that address is answered and not kept. Signing out deletes the file. A field added to the file later is optional, so that a file written before it still reads.
- No coach can look a run up on the phone, so the athlete takes the run along as a text (`RunBriefing`, on the run's page where an analysis is with a server): its figures, the session it counts for, its steps and splits and the weeks before it, with no route and no place. It is English with plain figures whatever the phone's language, in the athlete's units, and its first line asks for the answer in the athlete's language. It leaves the phone by the athlete's own Copy or Share and no other way, and the answer stays in their chat: the app takes none back.
- Between the phone and a server is another server to the app (`AccountChange`): the watch is cleared and the uploads start over.

### Siri and Shortcuts actions

`Intents/LoopbackShortcuts.swift` lists the actions offered to Siri and Spotlight, with their phrases in `AppShortcuts.xcstrings`; Apple allows ten of those per app. The other actions in `Intents/` show up in the Shortcuts app only.

### Asking for a rating

- The app asks for a rating by itself in one place, and with the App Store's own question only: as the athlete goes back from the page of a workout that counted for a planned session (`Views/RatingAskOnClose.swift`). `Models/RatingAsk.swift` says when: not before five such workouts, not within two weeks of the first, once for a version of the app, and with four months between two asks. No second place, and no question of the app's own in front of Apple's.
- "Went back" is read from the navigation stack. A page also disappears under a page pushed on top, under a sheet and behind another tab, and the environment's `isPresented` turns false for a page that is only covered (seen in the iOS 27.3 simulator): none of those may ask.
- The row under Settings → About opens the app's page on the App Store, for whoever wants to rate it without being asked.

### What's new after an update

- The news of a version is an entry in `WhatsNew.all` (`Models/WhatsNew.swift`): three or four things a person will notice, in the words the version's text on the App Store has (`AppStore/listing.md`), with Dutch, Spanish and Portuguese like any other text. A version of fixes has no entry. An entry is written in the change that raises the version or with the feature itself; one for a version still to come is not shown by the version before it.
- It is told once, on a sheet, on the first open after an update (`WhatsNewAfterUpdate`, on `MainTabView`), and never on a new install. The phone keeps the version it was last told (`WhatsNew.toldKey`), written when the sheet is seen and not when it is asked for. A new install starts at the version it runs, and a phone that had the app before the record is taken to come from 1.1.
- New to the app is a phone nobody signed in on: the server's address stays after a sign-out (`SessionStore.hasSignedInBefore`). That is asked as the app comes to the front and not as it starts, because the app can be started unseen before the phone's first unlock, when its settings read as empty.
- The sheet gives way to a link or a notification that opened the app, to a question that is waiting, to Settings, to a plan to close, and to an alert or a sheet of iOS's own, and then waits for another launch. One of those that comes while the sheet is up takes its place. Something new that takes the screen as the app opens is added to `somethingElseHasTheScreen` in `MainTabView`.
- An item about something only a server offers is marked `needsServer` and left out without one. Every entry has an item that is not.
- Under Settings → About the newest entry can be read again. In a debug build Settings → Advanced has a button that brings the sheet up once more at the next launch.

### Pull requests

- One change per pull request, with tests for the logic that needs no phone.
- The description says what was tried and where (simulator, phone, watch), and what was not.
- A feature a person can see gets a line under Features in the README.
