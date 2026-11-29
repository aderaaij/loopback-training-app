#!/bin/bash
# Renders the link preview cards and the README screenshot strip from the raw
# simulator captures in raw/ and the layout in social.html. Needs Google Chrome.
#
#   ./AppStore/render-social.sh
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
port=8767
profile="$(mktemp -d)"
out="$repo/AppStore/social"
mkdir -p "$out"

# Served from the repo root so the page can load the app's own fonts.
(cd "$repo" && exec python3 -m http.server "$port" >/dev/null 2>&1) &
server=$!
trap 'kill "$server" 2>/dev/null; rm -rf "$profile"' EXIT
sleep 1

# name:width,height — the sizes social.html lays each one out at.
for spec in app:1280,640 server:1280,640 og:1200,630 readme:1800,806; do
  name="${spec%%:*}"
  "$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
    --user-data-dir="$profile" --window-size="${spec##*:}" --virtual-time-budget=4000 \
    --screenshot="$out/$name.png" \
    "http://localhost:$port/AppStore/social.html?v=$name" >/dev/null 2>&1
  echo "rendered AppStore/social/$name.png"
done
