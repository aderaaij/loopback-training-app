# Loopback – Running Coach (iOS)

An open-source, self-hosted running coach for iPhone and Apple Watch. Claude, ChatGPT or another AI assistant you already use writes your training plan, the app puts each structured workout on your Apple Watch, and your finished runs, sleep and recovery data go back to a server you host yourself, so the next plan can take them into account.

There is no AI built into Loopback and no Loopback subscription: the coach is the assistant you connect, and you choose which kinds of Apple Health data it can read.

**[Download on the App Store](https://apps.apple.com/app/loopback-running-coach/id6833410252)** · [Website](https://loopback.ardenlab.dev/) · [Loopback Server](https://github.com/aderaaij/loopback-training-server) · [Privacy](https://loopback.ardenlab.dev/privacy/) · [Support](https://loopback.ardenlab.dev/support/)

![Five screens of the Loopback app: the training plan, a planned workout, a finished run, trends, and the settings for what you share](AppStore/social/readme.png)

> **Loopback is made for a server you run yourself.** The open-source [Loopback Server](https://github.com/aderaaij/loopback-training-server) runs in Docker on a home server, NAS or VPS, and there is no hosted version to sign in to. To try the app before you set one up, you can [use it without a server](#without-a-server): your plan stays on your iPhone, and you carry your running to your assistant and the plan back yourself.

## How it works

[![Twelve seconds of the loop on a running track: the coach writes the plan, the server keeps it, the iPhone sends it to the Apple Watch, you run, and the run goes back](AppStore/social/loop.webp)](https://loopback.ardenlab.dev/#loop-title)

[Watch the film](https://loopback.ardenlab.dev/#loop-title) (70 seconds, with sound).

1. **The coach writes a plan.** An AI assistant connected to your server builds a training plan and queues workouts, using your history as context.
2. **The app sends it to your watch.** Structured workouts with warm-up, intervals, cooldown and pace or heart-rate alerts are scheduled on Apple Watch.
3. **You run.** The run is waiting in the Workout app on your Apple Watch: you start it there, and the watch records it as usual. Loopback's watch app can open it there for you.
4. **The run uploads to your server.** Route, splits, heart rate and running dynamics are sent in the background and matched to the planned workout.
5. **Recovery data syncs daily.** Sleep, resting heart rate, HRV and anything else you chose to share, so the coach can take them into account.
6. **The plan changes when you miss a session.** You say why, then move or skip it, and the coach adjusts the workouts that follow.

## Features

### Training Plan Management

Displays your active training plan with phase tracking, completion progress, and workout details. Plans are created by your AI coach via MCP and automatically synced to the app.

- Plan overview card with current phase, week progress, and completion rate
- The plan's goals, a race with its date and goal time
- Tappable phase pills showing workouts per phase
- Completed workouts show actual metrics (distance, duration, pace) alongside the plan, and a completed session in a plan's list opens the run you recorded
- A finished running plan opens on a summary: what you ran in its weeks, its goals and what became of them, and weekly distance, longest run, VO2 max and resting heart rate at the start, at their best and at the end. The review your coach saves after looking back on the plan with you is kept there too (needs Loopback Server 0.1.44 or newer)

### Workout Scheduling & Tracking

Fetches planned workouts from your Loopback Server and schedules them on Apple Watch via WorkoutKit:

- Structured workouts with warm-up, interval blocks, and cooldown
- Training goals (distance, time, energy, open)
- Training alerts for heart rate zones, pace, cadence, and power. Pace alerts go by your current pace, or by your average pace if you choose that in Settings under Training
- A run with one main part goes to your watch with that part named after the run, so an easy run doesn't say "Work"
- Your coach's note on a session, why it is in the plan and how to run it, on the planned run's page and with the plan on the page of the finished run
- Auto-sync: new queued workouts are pulled automatically on app launch and foreground
- Queue lifecycle preserved (pending → synced → completed) for full traceability

### Workout Extraction & Upload

Pulls detailed workout data from HealthKit and sends it to your Loopback Server:

- GPS routes with altitude, speed, and course data
- Heart rate, cadence, power, speed, stride length, vertical oscillation, and ground contact time series. Cadence is made of your steps, so it is read and sent only while you share Daily activity
- Auto-computed 1km splits with elevation gain/loss and average metrics; a workout's page shows them per mile if you read in miles
- Structured activity segments from WorkoutKit compositions
- Workout events (pause, resume, lap, segment, marker)
- A workout's page shows its heart rate over time and how long it spent in each of the five zones: your own zones from Apple Health on iOS 27, an estimate where it has none
- A run's route full screen: tap the map on its page to move and zoom it, with the route coloured by pace. Drag along the chart of pace and heart rate under it, and a dot on the map shows where you were, with the time, distance, pace and heart rate of that moment
- The earlier times you ran the same route, on a run's page: date, time, pace and heart rate, with this run among them and the fastest marked
- Running form on a run's page: cadence, ground contact time, vertical oscillation, stride length and running power, each next to your own usual range on runs at about the same pace in the three months before. It describes and gives no score, and the comparison is made on your phone
- The temperature and humidity your watch noted with an outdoor workout, on its page
- A run done from a structured session shows it step by step: warm-up, each rep, recovery and cooldown, with what was planned beside the pace, time or distance and heart rate you ran
- Plan workout linking: completed workouts matched to their originating plan by time proximity
- All workout types synced (running, cycling, strength, flexibility, yoga, HIIT, 30+ types)
- Background sync via HealthKit observers — workouts upload automatically after completion
- Under Settings → Sync, how many of the workouts in the workout history you chose there this phone has sent to your server, so uploads that aren't getting through don't go unnoticed. It is the phone's own count, which starts over after a reinstall
- How hard you say a workout was, on the watch or in the Fitness app, also when you say it days later: the workout is sent once more with your rating, so your coach's training load counts it. A rating you change or take back follows too

### Health Metrics Sync

Syncs daily health metrics directly from HealthKit to your Loopback Server, giving your AI coach full context:

- Sleep duration and stages (awake, REM, core, deep)
- Resting heart rate, HRV (SDNN)
- Weight, body fat percentage, lean body mass
- VO2 Max, respiratory rate, SpO2
- Daily steps and active energy burned
- Syncs on app launch, foreground, and incrementally
- Works when you share only the past 30 days with it, a choice Apple Health offers on iOS 27: the day the limit falls in is left out rather than sent as half a day, Settings → Sync says from which day your data is shared, and the older data follows by itself once you share it
- Sleep, weight, body fat, lean body mass and VO2 Max you delete in Apple Health leave your server as well (needs Loopback Server 0.1.59 or newer)

### Missed Workout Detection

Detects past-due incomplete workouts and collects structured feedback:

- Reason tracking (busy, tired, weather, soreness, motivation)
- Action selection (reschedule, adjust plan, skip)
- A reason straight from the notification: Too busy, Tired / low energy or Weather with one tap and without opening the app, from the Lock Screen too, and any other reason in the app. A second, silent notification then asks what should happen with the run: Move to tomorrow, Pick another day or Skip it for good. Leave it, and your coach reads the reason and brings the run up; until then the run on the Training tab still opens the choice, with your reason filled in. With several missed runs the notification opens the check-in instead
- Feedback synced to your Loopback Server, where the coach can look for patterns
- The number on the app's icon: how many missed workouts still wait for a reason, the same ones the app asks about. It goes down as each is settled, and a workout missed while the app was closed joins it when you next open the app. iOS Settings has the switch for it, under Badges

### Without a server

To try Loopback before you run a server, choose **Try Without a Server** on the first screen, which offers it beside setting up with a server. Your plan is then kept on your iPhone, and you carry things between the app and your coach yourself. In the [TestFlight beta](https://testflight.apple.com/join/fV73tucs) first.

- **Ask for a plan**: the app writes a briefing for your assistant: what you told the app, twelve weeks of your running from Apple Health with the heart rate and effort of your latest runs, rules for a careful plan and the format to answer in. Paste it into a chat with Claude, ChatGPT or another assistant, answer its questions, and paste the plan it writes back into the app. The sessions go on your Apple Watch as they do with a server
- **Update your coach**: while the plan runs, the app writes an update instead: the plan as it stands, what became of each session and the reason you gave, and your running since. The assistant answers with the next weeks or with a change, and your plan goes on with the new sessions
- **Ask about a run**: a run's page has the run as a text for your coach: its figures, the session it was, each step with its target and the pace you ran it at, its splits and the weeks before it, without its route
- **What it leaves out**: a coach that reads your data by itself and keeps its analysis with the run, sleep and recovery data for the coach, shoes, fuelling, illness and injury, and the dashboard. Those need a server
- Nothing leaves your iPhone unless you copy or share it yourself, and what you paste goes to the assistant you chose. Signing out removes the plan from the phone. Your runs stay in Apple Health, so you can connect a server later and start there with your history

### Also in the app

- **Move, skip or do it today**: change a planned run before it lapses, with a reason the coach can read; the watch follows
- **Optional runs**: a run your coach planned as optional says so, and leaving it out doesn't count as missed: no reminder, no number on the app's icon and no question why. It is on your watch like any other run, and counts like any other when you do run it. Ask your coach to make a run optional (needs Loopback Server 0.1.65 or newer)
- **On a treadmill**: switch it on for a planned run, on the run's page, and your watch starts it as an indoor run. The coach sees it too, and you can take it back until you run
- **Race day pacer**: on the page of the run planned for a race's day, have your watch open it as Apple's Pacer, for the race's distance and the goal time in your plan. It takes the place of the session's steps and alerts, follows the goal when your coach changes it, and you can switch it off until you run. Off unless you choose it, and offered only when the race has a goal time
- **Time away**: going on holiday or travelling for work? Give the first and the last day, and settle every run planned in between in one go: keep it, move it to a free day just before or after, or skip it. Your coach reads the days and what you wrote about them, and you can take them back
- **A reminder of what's next**: a notification with your next planned run or strength session, the evening before or on the morning itself. A tap opens the run. Off until you choose it in Settings
- **Link a run to its session**: tie a run you did to the planned session it belongs to when the app did not match them
- **Why a run differed**: when a run comes out shorter or longer than its planned session, or isn't run the way it was planned, the app asks why and the coach reads your answer with the run
- **A reminder to ask for the analysis**: shortly after a run reaches your server, a notification reminds you to go through it with your coach while it's fresh, and a tap opens the run with the message to send. Strength sessions from your strength app get one too. Not sent once your coach has written about the run, and it can be switched off in Settings
- **Illness and injury**: log a setback, check in each day, and get a prompt when you look recovered
- **How you walk during an injury**: how even your steps are and how fast you walk, the last week next to your own usual from before the injury, as your iPhone measures it when you carry it near your waist. You choose it for each injury, and only then does the app ask Apple Health for it. It describes and doesn't say whether you have healed, and it stays on your iPhone: it isn't sent to your server. Only while you share Recovery data
- **Going on with your plan**: once you've recovered, pick up where you left off, go back one more week, or keep the dates. The plan, its phases and the runs on your watch move with your choice, with easy weeks first after a longer break, and the app gives you the message that asks your coach to fill them. With a race ahead the plan stays put and your coach fits it to the race (needs Loopback Server 0.1.54 or newer)
- **Your coach's app**: pick Claude, ChatGPT or another assistant in Settings, and a message for your coach comes with a button that copies it and opens that app
- **Fuelling**: save the gels and drinks you use, log what you took on a run, and plan what to take on a long one
- **Shoes**: see how far each pair has gone
- **Strength app**: say in Settings that you log strength training in Hevy, and your coach is told. With Hevy connected to your assistant as well, a recent strength session from Hevy offers a sentence that asks your coach to go through it with you, set by set, and keep its analysis on the workout (needs Loopback Server 0.1.50 or newer)
- **Calendar**: runs and strength sessions in one month view, and in iOS Calendar if you want them there. A run the app isn't allowed to put on your watch is there too, with where to change that
- **Next Run widget**: your next planned run on the Home Screen or the Lock Screen, with its day, how long it is and the shoes you planned for it; a tap opens the run. On the Lock Screen it is three lines, one line of text, or a small circle like the one on the Apple Watch: the day and the length, with the week ahead as a ring around them. The strength sessions in your plan show too, each on its day
- **Race Countdown widget**: the days left until the race your plan builds to, on the Home Screen (small, or medium with the races on the way or the race's goal beside it: its goal time, pace and the plan's week, picked in Edit Widget) or the Lock Screen (a circle, three lines or one line of text). It counts down to the plan's main race, or to another race of your plans that you pick in Edit Widget, and says Race day on the day itself (needs Loopback Server 0.1.52 or newer)
- **Apple Watch app**: your next planned runs on your wrist, the first one with its day, how long it is, the shoes you planned for it and its steps. A button opens that run in the Workout app, which is where runs are started and recorded; on the day of the run a double tap presses it. Planned strength sessions are listed among the runs. The iPhone app hands the runs to the watch; the watch app has no sign-in of its own
- **Apple Watch complication**: your next run on the watch face and in the Smart Stack, with the week ahead drawn around it: seven days from today on, lit where a run is planned. A planned strength session shows when it is what comes next. As a circle, three lines, a corner or one line of text. The Smart Stack can bring it up around the time of a run, or in the morning of its day. A tap opens the watch app
- **Export a run**: the route of a finished run as a GPX file, from the share button on its page, for Files, a route planner or another training app. With time and height, and heart rate and cadence where the run has them. The places where you started and finished are left out unless you choose to keep them
- **Themes**: six colour themes, each with a light and a dark mode, or light and dark with your phone. The widgets, the Apple Watch app and the picture you share of a run take the theme too, and there is an app icon to match each. In Settings under Appearance
- **Larger text and VoiceOver**: the app's type follows the text size set in iOS, up to about twice the standard size, and VoiceOver reads the calendar, the charts and the effort gauge in words
- **Trends**: mileage and missed sessions over time, plus nutrition if you share it. On a new phone, or after installing the app again, the missed sessions come back from your server with the reasons you gave (the latest hundred)
- **Recovery trends**: under Trends, if you share recovery data: resting heart rate, HRV, sleep, breathing rate, blood oxygen and wrist temperature over the last week next to your own usual range, and steps and active energy if you share those; and when you slept, night by night, with your usual times. It describes and gives no score (needs Loopback Server 0.1.56 or newer)
- **Pace calculator**: work out pace, distance or finish time from the other two, with splits, in kilometres or miles
- **A server that is behind**: when your Loopback Server is older than the app needs, the Training tab says so, with the version it runs, the version the app needs and a link to the update guide. The app asks your server for its version each time it opens, so the note goes once the server is updated
- **Data received**: under Settings → Sync, the latest day your server has of each kind of data you share, and on how many of the last 30 days there was any, so data that stopped arriving doesn't go unnoticed (needs Loopback Server 0.1.56 or newer)
- **Sharing by kind of data**: Training is required; Recovery, Body, Daily activity and Nutrition are each a switch, and what you share goes to your server and nowhere else. The app asks once, also when your plan was made before you first signed in on the phone. The choice is kept with your account, so it is there again after a reinstall or on a new phone
- **Rating the app**: under Settings → About a row opens the app's page on the App Store for a rating or a review. The app itself asks rarely, with the App Store's own question: as you go back from a run that counted for a planned session, not before five of those, no sooner than two weeks after the first, once for a version and with four months between two asks
- **What's new**: after an update that brought something to notice, the app says what in a few lines, once, and not to someone who has just installed it. Under Settings → About the lines can be read again

### Siri & Shortcuts

Nine actions, available by voice, in Spotlight and in the Shortcuts app:

- "What's my next run in Loopback": the next planned run and when, answered from the phone's copy of the watch schedule, so it works offline
- "How was my last run in Loopback": distance, time and pace of the latest run in Health
- "Ask my coach about my last run in Loopback": copies the message that asks your coach to go through your latest run and opens your coach app when you chose one in Settings, so you only have to paste it
- "Do my next run today in Loopback": brings a later run forward to today, after confirming which one
- "Move my next run in Loopback": moves a run to another day in the next two weeks, asking for the day and the reason
- "Skip my next run in Loopback": skips a run, asking for the reason
- "I'm feeling better in Loopback": today's check-in on an illness or injury that is still going on
- "Log fuel on my last run in Loopback", or with a saved product's name in place of "fuel": adds a gel, drink or other saved product to the latest run's fuelling log
- "What's the fuel plan for my next run in Loopback": what to take on the next planned run and where, read from the copy on the phone when the server can't be reached

More actions are in the Shortcuts app under Loopback, for shortcuts you build yourself. They have no phrase of their own:

- **Copy Last Run Message**: the sentence that asks your coach to go through your latest run, for a shortcut of your own to pass on
- **Set Last Run Shoes**: puts one of your pairs on your latest run, asking which one when the shortcut doesn't name it
- **Link Last Run to Its Session**: counts your latest run for a planned session when the app couldn't tell which one it was, asking which when the shortcut doesn't name it
- **Confirm Last Run's Fuel Plan**: says what the fuel plan on your latest run was, asks whether you took it and logs it as taken on a yes; it returns the outcome, so a shortcut can ask more only when it went differently

## Requirements

- iOS 26+
- Xcode 26+, only if you build from source. The app from the [App Store](https://apps.apple.com/app/loopback-running-coach/id6833410252) installs without it.
- A self-hosted [Loopback Server](https://github.com/aderaaij/loopback-training-server)

## Server Setup

Loopback connects to a self-hosted [Loopback Server](https://github.com/aderaaij/loopback-training-server) (FastAPI + PostgreSQL) that stores workouts, manages training plans, syncs health metrics, and provides an MCP server for AI integration.

```bash
git clone https://github.com/aderaaij/loopback-training-server.git
cd loopback-training-server
cp .env.example .env
docker compose up -d      # pulls a prebuilt image; migrations run automatically
```

Open the dashboard at `http://localhost:8001`, choose a password for the `admin` account on the setup screen, and create an account for each athlete — the app signs in with those credentials. The full quick start, multi-user walkthrough, and exposure options are in the [server README](https://github.com/aderaaij/loopback-training-server#quick-start). The API runs on port 8001 by default; expose it over HTTPS using [Tailscale Funnel](https://tailscale.com/kb/1223/funnel/) or a reverse proxy like Caddy/nginx.

### Key Endpoints

| Method | Endpoint | Description |
|---|---|---|
| `POST` | `/api/workouts` | Accepts extracted workout JSON (upserts by workout ID) |
| `GET` | `/api/workouts/queue` | Returns pending workout compositions for Apple Watch |
| `PATCH` | `/api/workouts/queue/{id}` | Updates queue item status (synced, completed) |
| `PATCH` | `/api/queue/{id}` | Sets where a planned run is done: outdoors or on a treadmill |
| `PUT` | `/api/workouts/inventory` | Syncs device workout inventory (completion status) |
| `POST` | `/api/health/metrics` | Bulk upsert daily health metrics |
| `GET` | `/api/plans?status=active` | Returns active training plan with phases and goals |
| `GET` | `/api/plans/{id}/workouts` | Returns all workouts for a plan |
| `POST` | `/api/workouts/feedback` | Records missed workout feedback |
| `GET` | `/api/workouts/feedback?limit=100` | Returns the latest missed workout feedback |

All endpoints require a per-user bearer token, which the app mints via `POST /api/auth/login` when you sign in (tokens can also be created in the server dashboard under **Settings → Create token**).

### MCP Integration

Loopback Server includes an MCP endpoint at `/mcp` that lets AI assistants (Claude or ChatGPT, for example) create training plans, queue workouts, query performance data, read health metrics, and analyze missed workout patterns. See the [Loopback Server repository](https://github.com/aderaaij/loopback-training-server) for setup instructions.

## App Setup

The quickest way in is the [App Store](https://apps.apple.com/app/loopback-running-coach/id6833410252): install the app, then sign in to your server. New builds reach the [TestFlight beta](https://testflight.apple.com/join/fV73tucs) first. To build from source instead:

### 1. Clone the repository

```bash
git clone https://github.com/aderaaij/loopback-training-app.git
cd loopback-training-app
```

### 2. Open in Xcode

```bash
open OpenHealthSync.xcodeproj
```

### 3. Run

Build and run on a physical device. On first launch, connect the app to your server (accounts are created by the admin in the server dashboard). The quick way is a QR code: in the server's dashboard open **Settings → Phone app → Show QR code**, then tap **Scan QR Code** on the app's sign-in screen. Typing the server URL, username, and password works too, and pasting a pre-minted token remains as an advanced alternative. The app will request HealthKit permissions for workout and health metric access.

> HealthKit is available in the simulator but has no data. For full testing, use a physical device with an Apple Watch.

A Debug build on a phone installs as **Loopback Dev**, beside the app from the App Store instead of over it. It has its own sign-in, widget, watch app and list of runs in the watch's Workout app, so you can try a build against a test server while your own app carries on. The two share Apple Health and the Apple Watch: Loopback Dev sends what it reads from Health to the server it is signed in to, and a run you record from one of its sessions is a real workout that your own app picks up too. To build the app itself onto a phone, use the Release configuration, or pass `LOOPBACK_DEV=NO` to `xcodebuild`. The identifiers of both are in [`Identity.xcconfig`](Identity.xcconfig); change them there to sign with your own developer account.

## Tests

The `OpenHealthSyncTests` target holds unit tests for the logic that needs no phone: the server version check, the QR sign-in link, comparing a run with its planned session, reading plans and working out their weeks and phases, building watch workouts from the server's queue, what the Next Run widget shows on which day, and what the iPhone hands the watch app. They use [Swift Testing](https://developer.apple.com/documentation/testing) and run in the simulator, without a server, a network or Health data.

The shared `OpenHealthSync` scheme runs them:

```bash
xcodebuild test -project OpenHealthSync.xcodeproj -scheme OpenHealthSync \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

Any installed simulator will do (`xcrun simctl list devices available`), but pick one you do not use the app on. The tests are hosted in the app, so the app starts first: on a simulator where a copy is signed in, a test run replaces that copy and starts its sync with the server. A test hands in its own date, calendar, time zone and language instead of reading the machine's, so the result is the same on any Mac on any day. New tests go in the `OpenHealthSyncTests` folder, which the target picks up by itself.

Every pull request, and every push to `main`, gets the same check on GitHub Actions ([`tests.yml`](.github/workflows/tests.yml)): the app is built for the simulator with Xcode 27.2 and the tests are run. It signs nothing and uses no secrets, so a pull request from a fork is checked the same way.

## Architecture

| Component | Role |
|---|---|
| `WorkoutScheduleManager` | Fetches planned workouts from the API, schedules on Apple Watch, manages queue lifecycle and plan data |
| `WorkoutManager` | Fetches workouts from HealthKit, deduplicates, coordinates extraction/upload, matches plans to completed workouts |
| `WorkoutExtractor` | Actor that concurrently extracts routes, time series, splits, activities, and events |
| `WorkoutAPIClient` | Actor-based HTTP client for all Loopback Server endpoints |
| `HealthMetricsSyncer` | Actor that queries HealthKit for daily health metrics and syncs them to Loopback Server |
| `HealthDeletionSync` | Actor that passes on what was deleted in Apple Health. HealthKit names a deleted sample by its id only, so `HealthRecordStore` keeps a list on the phone of what each id was |
| `BackgroundSyncManager` | Registers HealthKit background delivery observers for automatic workout and metrics sync |
| `MissedWorkoutDetector` | Detects past-due incomplete workouts and manages feedback collection |
| `NextRunWidgetWriter` | Writes the next planned runs, and the race the plan builds to, to the App Group folder that the `LoopbackWidgets` extension draws the Next Run and Race Countdown widgets from |
| `WatchLink` | Hands the same snapshot to the `LoopbackWatch` app on the paired Apple Watch, over Watch Connectivity. Its complication (`LoopbackWatchWidgets`) draws from the copy the watch app keeps |

### Key Patterns

- `@MainActor` isolation for all UI-bound state managers
- Swift actors for thread-safe async operations (`WorkoutExtractor`, `WorkoutAPIClient`, `HealthMetricsSyncer`)
- `async/await` throughout
- `@AppStorage` for config persistence
- HealthKit background delivery for automatic sync
- Auto-sync on launch and foreground with manual refresh fallback

## Thanks

To the people who have made the app better:

- [@johnzanussi](https://github.com/johnzanussi) found that signing in with `http://` on an https-only server signed you out again after onboarding ([#10](https://github.com/aderaaij/loopback-training-app/issues/10)), and fixed it ([#11](https://github.com/aderaaij/loopback-training-app/pull/11)).
- [@alexpablo](https://github.com/alexpablo) reported that sleep had stopped syncing, traced it to the part of the app that sends it, and proposed the fix that shipped in build 21 ([#67](https://github.com/aderaaij/loopback-training-app/issues/67)).

The [Loopback Server](https://github.com/aderaaij/loopback-training-server#thanks) has its own list.

A bug report or an idea is as welcome as code: [open an issue](https://github.com/aderaaij/loopback-training-app/issues).

## License

[MIT](LICENSE) — same as the [Loopback Server](https://github.com/aderaaij/loopback-training-server).

The name **Loopback** and the app icon are not covered by that licence. Fork
and build freely, but ship your fork under its own name and icon so nobody
mistakes it for the App Store build.
