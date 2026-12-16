# Loopback – Running Coach (iOS)

The iPhone app of Loopback. It puts the workouts an AI coach planned on the Apple Watch, and sends finished runs and daily health data from Apple Health to a Loopback Server that the athlete hosts.

The server lives at [aderaaij/loopback-training-server](https://github.com/aderaaij/loopback-training-server); a working copy is usually checked out as a sibling directory (`../loopback-training-server`). The server owns the API. Read its routes and its `CLAUDE.md` before changing what the app sends or expects, and `git pull` it first.

`README.md` tells people what the app does and how to set it up. This file holds what to know before changing the code, and what a review of a change should check.

## Build and test

- CI builds with Xcode 27.2; the deployment target is iOS 26. Swift 5 language mode with `MainActor` as the default isolation: a type is on the main actor unless it says otherwise.
- An app target, a widget extension (`LoopbackWidgets`) and a test target. There is no watch target: workouts reach the Apple Watch through WorkoutKit.
- The folders are synchronized with the project, so a new file needs no change to `project.pbxproj`. The one exception: a file in the app's folder that the widget needs too is added to the list `Exceptions for "OpenHealthSync" folder in "LoopbackWidgets" target` in `project.pbxproj`.
- The only package is [Pulse](https://github.com/kean/Pulse), the network log under Settings → Advanced.

```bash
xcodebuild test -project OpenHealthSync.xcodeproj -scheme OpenHealthSync \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The tests use Swift Testing and are hosted in the app, so the app starts first: use a simulator where no copy of the app is signed in to a server. A test hands in its own date, calendar, time zone and language instead of reading the machine's. `tests.yml` runs the same build and tests on every pull request, with no secrets, so a fork's pull request is checked too.

The simulator has no Health data unless it is seeded (`Debug/DebugWorkoutSeeder.swift`), and no Apple Watch. A simulator run does not prove a change to reading Health, background sync or the watch schedule: the pull request says what was tried and where.

## Layout

```
OpenHealthSync/
  App/            entry point, tab bar, logging
  API/            WorkoutAPIClient (every request), SessionStore (sign-in, token in the Keychain),
                  ServerHealth (the server version the app needs), the QR sign-in link
  Managers/       reading Health, syncing, the watch schedule, notifications
  Models/         wire types, and the logic that needs no phone; most tests aim here
  Views/          screens, with Settings/ and Onboarding/
  DesignSystem/   Theme.swift (colours, radius, spacing, type, shared components),
                  ListSection.swift, CardStyle.swift
  Intents/        Siri and Shortcuts actions
  Debug/          seeds workouts into the simulator's Health, debug builds only
  Localizable.xcstrings, AppShortcuts.xcstrings, InfoPlist.xcstrings    the three string catalogs
  PrivacyInfo.xcprivacy
LoopbackWidgets/       the widget extension: the Next Run widget for the Home Screen and the Lock Screen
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

English is the source. Dutch (`nl`) and Spanish (`es-ES`) are complete and stay complete; Portuguese (`pt-PT`) is being added by a contributor and may trail.

- Text a person reads goes through the catalog: a literal in a SwiftUI view, or `String(localized:)` in a model. Write it translatable: no plural built by hand, no sentence glued together from fragments.
- A change that adds or rewords text brings Dutch and Spanish with it, in the words the catalog already uses for the same thing. If it can't, the pull request says so, and they are added before it merges.
- Xcode updates the catalogs when it builds; `xcodebuild` does not. Check that new text is in the catalog, and that text the change removed is not left behind in it.
- Same English, different meaning: an explicit key with `defaultValue:`, as `plans.upcoming`, `step.recovery` and `zone.recovery` have.
- Text that is not words to translate (a number, a symbol, a sentence the server wrote) stays out of the catalog with `Text(verbatim:)`.
- Numbers, durations and units go through `Models/LocalizedFormat.swift`, so they follow the phone's region.
- Siri phrases live in `AppShortcuts.xcstrings`, as a `stringSet` in every language.
- One name per thing: the app is "Loopback – Running Coach", the server is "Loopback Server".

### Design

- Colours, corner radii, spacing and type come from `DesignSystem/Theme.swift`: the `LB` colours, `LB.Radius`, `LB.Space`, and `.lbDisplay`, `.lbBody` and `.lbMono` for fonts. New UI has no literal colour, radius, padding or font size.
- Grouped rows are an `LBSection`. Cards, chips, tiles and section headers have a shared component in `Theme.swift` (`LBCard`, `LBStatusChip`, `LBTrendTile`, `LBSectionHeader`): use it before writing a new one.
- A new page that scrolls up and down is an `LBScrollPage`. A plain `ScrollView` can come out a rounding error wider than the screen, and on iOS 27 such a page drifts sideways under the finger.

### Health data and privacy

- What leaves the phone follows what the athlete chose to share, kept as domains in `Models/DataDomains.swift`. A new kind of health data belongs to a domain: while that domain is off, none of it is asked for, sent or shown.
- The app sends data to the athlete's own server and nowhere else, and `PrivacyInfo.xcprivacy` declares that no data is collected. A package that reports analytics or crashes, or anything from Health or the athlete going to another host, would break that.
- A new Health type is added to the permission request of its domain. Check that the purpose strings in `InfoPlist.xcstrings` still describe what is read and written.
- A new kind of data that is sent gets a line in the README and on the privacy page of the site (`aderaaij/loopback.ardenlab.dev`, a separate pull request).
- No real health or training data, account, token or server address in the repository: code, tests, seeds, screenshots, commit messages and pull requests use made-up values.

### The widget

- The widget draws from a file and from nothing else: the snapshot the app writes into the App Group folder (`Models/NextRunStore.swift`, written by `Managers/NextRunWidgetWriter.swift`). The extension makes no request, reads no Health data and holds no token. The snapshot is removed on sign-out.
- The snapshot holds text as the widget shows it, a length already in the athlete's units, because the extension can't read the app's settings. A new thing on the widget is a new field in `Models/NextRunSnapshot.swift`, optional so that a snapshot from an older build still reads.
- The extension compiles a few of the app's files: `Theme.swift`, the fonts, `Localizable.xcstrings`, `NextRunSnapshot.swift` and `NextRunStore.swift`. Code in them is `nonisolated` where the widget's timeline needs it, and uses no type the extension doesn't have.
- The widget's text is in the app's catalog. To update the catalog from the command line, hand `xcstringstool sync` the extension's `.stringsdata` files too.
- A tap opens `loopbacktraining://open?item=run-<session id>`, the link the app's iOS Calendar events carry (`SessionLink`).
- The App Group's name is in three places that have to agree: both `.entitlements` files and `NextRunStore.appGroup`. The extension's version and build number equal the app's: a build bump changes `CURRENT_PROJECT_VERSION` on both targets.

### Siri and Shortcuts actions

`Intents/LoopbackShortcuts.swift` lists the actions offered to Siri and Spotlight, with their phrases in `AppShortcuts.xcstrings`; Apple allows ten of those per app. The other actions in `Intents/` show up in the Shortcuts app only.

### Pull requests

- One change per pull request, with tests for the logic that needs no phone.
- The description says what was tried and where (simulator, phone, watch), and what was not.
- A feature a person can see gets a line under Features in the README.
