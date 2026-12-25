# App Store screenshots

`screenshots/` holds the five images for the App Store listing, at the 6.9-inch
iPhone size (1320 × 2868). App Store Connect requires the set for the medium
display (1206 × 2622 or 1179 × 2556) and takes the large one as an optional
set beside it: `screenshots/medium/` holds the five scaled to 1206 × 2622, made
with `sips -z 2622 1206` from the large ones after every retake.
`screenshots/watch/` holds the three of the watch app, which the listing needs
too: see [Apple Watch screenshots](#apple-watch-screenshots).

They are composed, not hand-made: `raw/` has plain simulator captures,
`compose.html` adds the headline and device frame, and `render.sh` renders each
one with headless Chrome:

```sh
./AppStore/render.sh
```

Headlines and the screen order live in the `SHOTS` table in `compose.html`.

The texts and answers for the rest of the listing (subtitle, description,
keywords, age rating, review notes, App Privacy, trader status) are candidates
in [`listing.md`](listing.md). `python3 AppStore/check-listing.py` counts them
against App Store Connect's limits.

## Retaking the raw captures

The five captures show a made-up athlete on a demo server that runs on the Mac,
never a real account or a real server: the default theme, dark, in English with
kilometres, the status bar clean at 9:41. These are the steps of the last retake
(build 52, December 2026). `<UDID>` is the simulator's id from
`xcrun simctl list devices`.

1. **The simulator.** A 6.9-inch iPhone: the last retake used an iPhone 18 Pro
   Max on iOS 27.3. Check what it captures before anything else, and set it to
   dark for the system's own sheets:

   ```sh
   xcrun simctl boot <UDID>
   xcrun simctl io <UDID> screenshot /tmp/size.png
   sips -g pixelWidth -g pixelHeight /tmp/size.png    # 1320 and 2868
   xcrun simctl ui <UDID> appearance dark
   ```

2. **The app.** A Debug build, which has the seeder of step 6, installed and
   not started yet:

   ```sh
   xcodebuild build -project OpenHealthSync.xcodeproj -scheme OpenHealthSync \
     -configuration Debug -destination 'platform=iOS Simulator,id=<UDID>' \
     -derivedDataPath <build folder>
   xcrun simctl install <UDID> \
     <build folder>/Build/Products/Debug-iphonesimulator/OpenHealthSync.app
   ```

3. **The demo server.** The last retake ran it without Docker: Homebrew's
   `postgresql@16`, and the Python environment of the server's working copy
   (its `backend/.venv`, `<venv>` below). The code came from a clone of the
   server repository made for the retake, so that it stays on one commit
   whatever happens in the working copy. Ports 54311 and 8011 are a choice:
   check that nothing listens on them first.

   ```sh
   pg=/opt/homebrew/opt/postgresql@16/bin
   demo=<an empty folder outside both repositories>
   mkdir -p "$demo/sock"
   "$pg/initdb" -D "$demo/pgdata" -U loopback-demo \
     --pwfile=<a file holding a password made up for this> \
     --auth-local=trust --auth-host=scram-sha-256
   "$pg/postgres" -D "$demo/pgdata" -p 54311 -c listen_addresses=127.0.0.1 \
     -c unix_socket_directories="$demo/sock" &
   PGPASSWORD=<that password> "$pg/createdb" -h 127.0.0.1 -p 54311 \
     -U loopback-demo loopback-demo

   cd <server clone>/backend
   export DATABASE_URL='postgresql+psycopg://loopback-demo:<that password>@127.0.0.1:54311/loopback-demo'
   export ENVIRONMENT=PRODUCTION BACKUP_ENABLED=false
   export BOOTSTRAP_ADMIN_USERNAME=admin
   export BOOTSTRAP_ADMIN_PASSWORD=<the default of --admin-password in scripts/seed_demo.py>
   <venv>/bin/alembic upgrade head
   <venv>/bin/python -m app.cli bootstrap
   <venv>/bin/fastapi run app/main.py --host 127.0.0.1 --port 8011 &

   cd .. && <venv>/bin/python scripts/seed_demo.py --url http://127.0.0.1:8011 --skip-workouts
   ```

   `GET /api/health` says which version runs; the app needs the one in
   `requiredServerVersion` (`OpenHealthSync/API/ServerHealth.swift`) or newer.
   `--skip-workouts` leaves the runs to the app's seeder, so that a run has the
   same id in Health and on the server. Both seeds count their dates from the
   day they run: do this step and step 6 on the same day. The script ends by
   printing an API token for the athlete, on a line of its own. Step 4 needs
   it; keep it out of files and logs.

   Where Docker is installed, `docker compose -f docker-compose.demo.yml up -d`
   in the server repository starts the same server on port 8011. The last
   retake did not use it.

4. **Signing in.** Not through the sign-in screen: the app is set up through
   its defaults before its first launch. Nothing is typed into the simulator
   that way, and the app's first-run questions (onboarding, what to share)
   don't come up.

   ```sh
   prefs="$(xcrun simctl get_app_container <UDID> dev.ardenlab.loopback data)/Library/Preferences/dev.ardenlab.loopback"
   set_default() { xcrun simctl spawn <UDID> defaults write "$prefs" "$@"; }
   set_default trainingAPIBaseURL -string http://127.0.0.1:8011
   set_default trainingAPIKey -string <the token the seed printed>
   set_default hasCompletedOnboarding -bool true
   set_default dataDomains -int 31          # all five kinds of data shared
   set_default displayUnits -string metric
   set_default appTheme -string loopback
   set_default appThemeMode -string dark
   ```

   At its first launch the app moves `trainingAPIKey` into the Keychain and
   removes the default (`SessionStore.resolveCredentials`).

5. **Starting the app, in English with a decimal point.** Every launch for a
   capture is this one:

   ```sh
   xcrun simctl launch <UDID> dev.ardenlab.loopback -AppleLocale en_IE
   ```

   The simulator of the last retake was in English with Portugal as its region,
   and the app writes numbers as the region does: "5,57 km". `en_IE` is English
   with a decimal point, kilometres and a 24-hour clock. The argument holds for
   that launch only and changes nothing in the simulator.

   The first launch asks for notifications (Don't Allow, so that no banner
   lands in a capture) and for Health access (Select All, Continue, All
   Recorded Data and Future Data, Allow).

6. **Runs and health data.** Settings → Advanced: switch "Mark seeded runs as
   synced" off (it is on again after every launch), tap "Seed Sample Workouts"
   and allow the Health sheet for writing. The seeder writes six months of runs
   and thirty days of sleep, recovery, body, activity and nutrition samples, so
   every screen has data. The runs go to the server after the next launch. That
   launch brought one more Health sheet, for reading, and the upload went on
   only once it was answered. `GET /api/workouts?limit=200` lists what has
   arrived (200 is the most it takes): about ninety workouts.

7. **The watch permission, for screen 02.** A planned run opens only once it
   is on the watch's schedule, and the iOS 27.3 simulator refuses the app's
   request to schedule workouts without showing the question. The session then
   says "Not on your watch" and nothing opens. The simulator keeps that answer
   in a private table of its Health database. With the app terminated (the
   simulator can stay booted):

   ```sh
   sqlite3 ~/Library/Developer/CoreSimulator/Devices/<UDID>/data/Library/Health/healthdb.sqlite \
     "UPDATE WorkoutHealthPlugin_workout_external_configuration_providers
      SET syncPermission = 2
      WHERE bundleId = 'dev.ardenlab.loopback' AND syncPermission = 1;"
   ```

   1 is refused and 2 is allowed: found by trying, on iOS 27.3 only, and the
   row is there once the app has run. At its next launch the app puts the
   upcoming sessions on the schedule. This is for a simulator and nothing else,
   and step 10 puts the 1 back.

8. **The status bar.**

   ```sh
   xcrun simctl status_bar <UDID> override --time "9:41" --batteryState charged \
     --batteryLevel 100 --wifiBars 3 --cellularBars 4
   ```

   On a simulator with a 24-hour clock it reads 09:41.

9. **The five captures.** Start the app afresh (step 5) and take each one at
   the top of its page, without scrolling first: after a scroll down the tab
   bar shrinks to one button and stays that way on the screens that follow,
   until the app is started again.

   | File | Screen | The way there |
   | --- | --- | --- |
   | `01-training.png` | Training, as a calendar | Tap a day of this week with a finished run: the Wednesday, last time. |
   | `02-planned-tempo.png` | A planned workout | Swipe the week strip to next week, tap Wednesday, open its tempo session. |
   | `03-run-top.png` | A finished run | Swipe the week strip back to a Wednesday more than 14 days ago, open its run, and wait for the map. |
   | `04-trends-fuel.png` | Trends | The Trends tab, then Fuel. |
   | `05-sharing.png` | What is shared | The gear on Training, then Sync. |

   Screen 03 is a run of more than 14 days ago for the map's sake. A newer run
   that has no analysis from the coach shows the card that asks for one
   (`AnalysisAsk.window`), between the figures and the map, and the map ends up
   under the tab bar. The Wednesday of the plan's third week has no run: it is
   the session the seed skips.

   ```sh
   xcrun simctl io <UDID> screenshot AppStore/raw/01-training.png
   ```

   The last retake tapped and swiped with `axe` (Homebrew,
   `cameroncooke/axe/axe`). The Health sheets are not in `axe describe-ui`,
   which can also lag behind the screen: take a screenshot and tap by position.
   Then render (`./AppStore/render.sh`, `./AppStore/render-social.sh`) and look
   at every image at full size.

10. **Putting things back.** In the app: Settings → Advanced, "Remove All
    Scheduled Workouts" and "Delete Seeded Data" (one more Health sheet, for
    writing), then Settings → Account → Sign Out. Then:

    ```sh
    xcrun simctl uninstall <UDID> dev.ardenlab.loopback
    sqlite3 ~/Library/Developer/CoreSimulator/Devices/<UDID>/data/Library/Health/healthdb.sqlite \
      "UPDATE WorkoutHealthPlugin_workout_external_configuration_providers
       SET syncPermission = 1
       WHERE bundleId = 'dev.ardenlab.loopback' AND syncPermission = 2;"
    xcrun simctl status_bar <UDID> clear
    xcrun simctl ui <UDID> appearance light    # if it was light before
    xcrun simctl shutdown <UDID>
    ```

    Stop the server, stop Postgres (`"$pg/pg_ctl" stop -D "$demo/pgdata"`) and
    delete the `$demo` folder.

The route in `raw/03-run-top.png` is a stretch of a real run, not the one the
seeder draws (straight stretches along the Lisbon riverfront). For the capture
its waypoints took the place of the six entries of `routeWaypoints` in
`OpenHealthSync/Debug/DebugWorkoutSeeder.swift`, locally and before the build of
step 2: about 5 km one way and well away from where the run started and ended,
so that the seeder's out-and-back of up to 10 km stays on it. The coordinates
are never committed: restore the seeder
(`git checkout -- OpenHealthSync/Debug/DebugWorkoutSeeder.swift`) before
committing the images, and delete the build folder, which holds them too.
Step 10 takes them out of the simulator and off the demo server.

## Apple Watch screenshots

`screenshots/watch/` holds three plain captures of the watch app, with no frame
and no headline, at the Apple Watch Series 12 (46mm) size (416 × 496). An app
that has a watch app must have at least one; App Store Connect takes up to ten,
in one of the sizes on its
[Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)
page, the same size in every language, and without an alpha channel. On the
version page they go in under View All Sizes.

The watch app shows what the phone hands it over Watch Connectivity, which a
simulator doesn't have. So the week on the screenshots is made up:
`watch/Fixture.swift` writes it as a snapshot with the app's own types, the first
run today, and `watch/install.sh` builds the watch app, puts the snapshot where
the watch app keeps the one from the phone, and opens the app. It boots the
simulator if it has to and leaves it running.

```sh
./AppStore/watch/install.sh        # on "Apple Watch Series 12 (46mm)", or on the simulator you name
./AppStore/watch/capture.sh 01     # the next run and Open in Workout
# scroll until Warmup is the first line under the clock
./AppStore/watch/capture.sh 02     # its steps
# scroll until Tomorrow is the first line under the clock
./AppStore/watch/capture.sh 03     # the days after it
```

`capture.sh` saves the capture without the alpha channel `simctl` writes. Scroll
in the Simulator window, or with `axe` from Homebrew, where a swipe of 100 points
moves the page 90. From the top, a swipe of 100 and one of 81 bring up the
steps, and two more of 91 the days after it:

```sh
axe swipe --start-x 104 --start-y 210 --end-x 104 --end-y 110 --duration 1.5 --udid <the simulator's UDID>
```

- The watch simulator takes no status bar override, so the clock is the Mac's.
  Take the three within one minute and look at the clock on each: it can stay a
  minute behind.
- The fixture counts its days from the day it runs. Run `install.sh` again on
  the day of the captures; on a Friday the long run falls on the Sunday.
- A simulator has no Workout app. A tap on Open in Workout leaves the line that
  the run didn't open under the button; `install.sh` starts the app afresh.

## Link preview cards and the README strip

`social/` holds four more images drawn from the same captures, laid out in
`social.html`:

```sh
./AppStore/render-social.sh
```

| File | Size | Used for |
| --- | --- | --- |
| `social/readme.png` | 1800 × 806 | The strip of five screens at the top of this repository's README |
| `social/app.png` | 1280 × 640 | This repository's social preview on GitHub |
| `social/server.png` | 1280 × 640 | The server repository's social preview on GitHub |
| `social/og.png` | 1200 × 630 | The website's link preview; copied to `public/og.png` in the site repository |
| `social/loop.webp` | 1280 × 720 | The animation under "How it works" in this repository's README; the server repository's README has a copy in `.github/assets/` |

GitHub has no API for a repository's social preview: upload the file by hand under
the repository's Settings → General → Social preview. Render these again after
retaking a capture, then copy `og.png` to the site and upload the two cards again.

`social/loop.webp` is not drawn from the captures. It is twelve seconds of the Loopback
film, an animation with a made-up athlete and made-up runs, which is rendered from the
films project kept outside this repository; the film itself is on the website. It is an
animated WebP because a GIF of the same picture is six times the size. From the loop's
master:

```sh
ffmpeg -i MASTER.mp4 -vf "fps=30,hqdn3d=3:2:6:4,scale=1280:720:flags=lanczos" frames/f-%04d.png
img2webp -loop 0 -lossy -q 66 -m 6 -d 33 -kmin 0 -kmax 0 frames/f-*.png -o AppStore/social/loop.webp
```
