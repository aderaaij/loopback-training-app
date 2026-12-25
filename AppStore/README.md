# App Store screenshots

`screenshots/` holds the five images for the App Store listing, at the 6.9-inch
iPhone size (1320 × 2868) — the only set an iPhone-only app needs.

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
