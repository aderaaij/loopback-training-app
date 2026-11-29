# Loopback – Running Coach (iOS)

An open-source running coach for iPhone and Apple Watch that keeps your training data on a server you host yourself. An AI assistant you connect to that server (Claude or ChatGPT, for example) writes your plan, the app puts each structured workout on your Apple Watch, and your finished runs, sleep and recovery data go back to the server so the next plan can take them into account.

**[Join the beta on TestFlight](https://testflight.apple.com/join/fV73tucs)** · [Website](https://loopback.ardenlab.dev/) · [Loopback Server](https://github.com/aderaaij/loopback-training-server) · [Privacy](https://loopback.ardenlab.dev/privacy/) · [Support](https://loopback.ardenlab.dev/support/)

![Five screens of the Loopback app: the training plan, a planned workout, a finished run, trends, and the settings for what you share](AppStore/social/readme.png)

> **You need to run your own server.** The app only works with the open-source [Loopback Server](https://github.com/aderaaij/loopback-training-server), which runs in Docker on a home server, NAS or VPS. There is no hosted version to sign in to.

**Want to look first?** The [demo dashboard](https://loopback-demo.ardenlab.dev/) is a Loopback Server filled with made-up training. Sign in as `demo` with the password `loopback-demo`. It is read-only and resets every night.

## How it works

1. **The coach writes a plan.** An AI assistant connected to your server builds a training plan and queues workouts, using your history as context.
2. **The app sends it to your watch.** Structured workouts with warm-up, intervals, cooldown and pace or heart-rate alerts are scheduled on Apple Watch.
3. **You run.** Apple Watch records the workout as usual. There is nothing to start in Loopback.
4. **The run uploads to your server.** Route, splits, heart rate and running dynamics are sent in the background and matched to the planned workout.
5. **Recovery data syncs daily.** Sleep, resting heart rate, HRV and anything else you chose to share, so the coach can take them into account.
6. **The plan changes when you miss a session.** You say why, then move or skip it, and the coach adjusts the workouts that follow.

## Features

### Training Plan Management

Displays your active training plan with phase tracking, completion progress, and workout details. Plans are created by your AI coach via MCP and automatically synced to the app.

- Plan overview card with current phase, week progress, and completion rate
- Tappable phase pills showing workouts per phase
- Completed workouts show actual metrics (distance, duration, pace) alongside the plan

### Workout Scheduling & Tracking

Fetches planned workouts from your Training API and schedules them on Apple Watch via WorkoutKit:

- Structured workouts with warm-up, interval blocks, and cooldown
- Training goals (distance, time, energy, open)
- Training alerts for heart rate zones, pace, cadence, and power
- Auto-sync: new queued workouts are pulled automatically on app launch and foreground
- Queue lifecycle preserved (pending → synced → completed) for full traceability

### Workout Extraction & Upload

Pulls detailed workout data from HealthKit and sends it to your Training API:

- GPS routes with altitude, speed, and course data
- Heart rate, cadence, power, speed, stride length, vertical oscillation, and ground contact time series
- Auto-computed 1km splits with elevation gain/loss and average metrics
- Structured activity segments from WorkoutKit compositions
- Workout events (pause, resume, lap, segment, marker)
- Plan workout linking: completed workouts matched to their originating plan by time proximity
- All workout types synced (running, cycling, strength, flexibility, yoga, HIIT, 30+ types)
- Background sync via HealthKit observers — workouts upload automatically after completion

### Health Metrics Sync

Syncs daily health metrics directly from HealthKit to your Training API, giving your AI coach full context:

- Sleep duration and stages (awake, REM, core, deep)
- Resting heart rate, HRV (SDNN)
- Weight, body fat percentage, lean body mass
- VO2 Max, respiratory rate, SpO2
- Daily steps and active energy burned
- Syncs on app launch, foreground, and incrementally

### Missed Workout Detection

Detects past-due incomplete workouts and collects structured feedback:

- Reason tracking (busy, tired, weather, soreness, motivation)
- Action selection (reschedule, adjust plan, skip)
- Feedback synced to Training API for LLM pattern analysis

### Also in the app

- **Move, skip or do it today**: change a planned run before it lapses, with a reason the coach can read; the watch follows
- **Link a run to its session**: tie a run you did to the planned session it belongs to when the app did not match them
- **Illness and injury**: log a setback, check in each day, and get a prompt when you look recovered
- **Fuelling**: save the gels and drinks you use, log what you took on a run, and plan what to take on a long one
- **Shoes**: see how far each pair has gone
- **Calendar**: runs and strength sessions in one month view, and in iOS Calendar if you want them there
- **Trends**: mileage and missed sessions over time, plus nutrition if you share it
- **Pace calculator**: work out pace, distance or finish time from the other two, with splits, in kilometres or miles
- **Sharing by kind of data**: Training is required; Recovery, Body, Daily activity and Nutrition are each a switch, and what you share goes to your server and nowhere else

### Siri & Shortcuts

Seven actions, available by voice, in Spotlight and in the Shortcuts app:

- "What's my next run in Loopback": the next planned run and when, answered from the phone's copy of the watch schedule, so it works offline
- "How was my last run in Loopback": distance, time and pace of the latest run in Health
- "Do my next run today in Loopback": brings a later run forward to today, after confirming which one
- "Move my next run in Loopback": moves a run to another day in the next two weeks, asking for the day and the reason
- "Skip my next run in Loopback": skips a run, asking for the reason
- "I'm feeling better in Loopback": today's check-in on an illness or injury that is still going on
- "Log fuel on my last run in Loopback", or with a saved product's name in place of "fuel": adds a gel, drink or other saved product to the latest run's fuelling log

## Requirements

- iOS 26+
- Xcode 26+, only if you build from source. The [TestFlight beta](https://testflight.apple.com/join/fV73tucs) installs without it.
- A self-hosted [Loopback Server](https://github.com/aderaaij/loopback-training-server) (the Training API)

## Server Setup

Loopback connects to a self-hosted [Loopback Server](https://github.com/aderaaij/loopback-training-server) (FastAPI + PostgreSQL) that stores workouts, manages training plans, syncs health metrics, and provides an MCP server for AI integration.

```bash
git clone https://github.com/aderaaij/loopback-training-server.git
cd loopback-training-server
cp .env.example .env      # set BOOTSTRAP_ADMIN_PASSWORD
docker compose up -d      # pulls a prebuilt image; migrations run automatically
```

Open the dashboard at `http://localhost:8001`, sign in as `admin`, and create an account for each athlete — the app signs in with those credentials. The full quick start, multi-user walkthrough, and exposure options are in the [server README](https://github.com/aderaaij/loopback-training-server#quick-start). The API runs on port 8001 by default; expose it over HTTPS using [Tailscale Funnel](https://tailscale.com/kb/1223/funnel/) or a reverse proxy like Caddy/nginx.

### Key Endpoints

| Method | Endpoint | Description |
|---|---|---|
| `POST` | `/api/workouts` | Accepts extracted workout JSON (upserts by workout ID) |
| `GET` | `/api/workouts/queue` | Returns pending workout compositions for Apple Watch |
| `PATCH` | `/api/workouts/queue/{id}` | Updates queue item status (synced, completed) |
| `PUT` | `/api/workouts/inventory` | Syncs device workout inventory (completion status) |
| `POST` | `/api/health/metrics` | Bulk upsert daily health metrics |
| `GET` | `/api/plans?status=active` | Returns active training plan with phases and goals |
| `GET` | `/api/plans/{id}/workouts` | Returns all workouts for a plan |
| `POST` | `/api/workouts/feedback` | Records missed workout feedback |

All endpoints require a per-user bearer token, which the app mints via `POST /api/auth/login` when you sign in (tokens can also be created in the server dashboard under **Settings → Create token**).

### MCP Integration

The Training API includes an MCP server at `/mcp` that lets AI assistants (like Claude) create training plans, queue workouts, query performance data, read health metrics, and analyze missed workout patterns. See the [Loopback Server repository](https://github.com/aderaaij/loopback-training-server) for setup instructions.

## App Setup

The quickest way in is the [TestFlight beta](https://testflight.apple.com/join/fV73tucs): install it, then sign in to your server. To build from source instead:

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

## Architecture

| Component | Role |
|---|---|
| `WorkoutScheduleManager` | Fetches planned workouts from the API, schedules on Apple Watch, manages queue lifecycle and plan data |
| `WorkoutManager` | Fetches workouts from HealthKit, deduplicates, coordinates extraction/upload, matches plans to completed workouts |
| `WorkoutExtractor` | Actor that concurrently extracts routes, time series, splits, activities, and events |
| `WorkoutAPIClient` | Actor-based HTTP client for all Training API endpoints |
| `HealthMetricsSyncer` | Actor that queries HealthKit for daily health metrics and syncs to Training API |
| `BackgroundSyncManager` | Registers HealthKit background delivery observers for automatic workout and metrics sync |
| `MissedWorkoutDetector` | Detects past-due incomplete workouts and manages feedback collection |

### Key Patterns

- `@MainActor` isolation for all UI-bound state managers
- Swift actors for thread-safe async operations (`WorkoutExtractor`, `WorkoutAPIClient`, `HealthMetricsSyncer`)
- `async/await` throughout
- `@AppStorage` for config persistence
- HealthKit background delivery for automatic sync
- Auto-sync on launch and foreground with manual refresh fallback

## License

[MIT](LICENSE) — same as the [Loopback Server](https://github.com/aderaaij/loopback-training-server).

The name **Loopback** and the app icon are not covered by that licence. Fork
and build freely, but ship your fork under its own name and icon so nobody
mistakes it for the App Store build.
