# App Store screenshots

`screenshots/` holds the five images for the App Store listing, at the 6.9-inch
iPhone size (1320 × 2868) — the only iPhone set the listing needs.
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

1. Run the demo server locally (`docker compose -f docker-compose.demo.yml up -d`
   in the server repo) and seed it with `python3 scripts/seed_demo.py --skip-workouts`.
2. Run a Debug build on an iPhone 17 Pro Max simulator and sign in to
   `http://localhost:8011` as the demo athlete.
3. Settings → Developer: untick "mark as synced" and run the seeder. It writes
   six months of runs and thirty days of sleep, recovery, body, activity and
   nutrition samples, so every screen has data.
4. Set a clean status bar and capture:

   ```sh
   xcrun simctl status_bar booted override --time "9:41" --batteryState charged \
     --batteryLevel 100 --wifiBars 3 --cellularBars 4
   xcrun simctl io booted screenshot AppStore/raw/01-training.png
   ```

The route in `raw/03-run-top.png` was captured with a real GPS trace swapped into
the seeder locally; the seeder in the repo draws a generic riverfront line.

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

GitHub has no API for a repository's social preview: upload the file by hand under
the repository's Settings → General → Social preview. Render these again after
retaking a capture, then copy `og.png` to the site and upload the two cards again.
