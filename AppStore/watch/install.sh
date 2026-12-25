#!/bin/bash
# Puts a made-up week on a watch simulator and opens the watch app on it, for
# the App Store's Apple Watch screenshots. The watch app shows what the phone
# hands it, and a simulator has no phone: so this builds the watch app, has
# Fixture.swift write a snapshot with the app's own types, and puts that where
# the watch app keeps the phone's (next-runs.json in its App Group folder).
#
#   ./AppStore/watch/install.sh ["simulator name"]
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
device="${1:-Apple Watch Series 12 (46mm)}"
bundle=dev.ardenlab.loopback.watchkitapp
group=group.dev.ardenlab.loopback
build="$repo/build/watch-screenshots"

xcrun simctl bootstatus "$device" -b >/dev/null

# The scheme builds the iPhone app around it too, so the first build takes a
# few minutes.
mkdir -p "$build"
xcodebuild -project "$repo/OpenHealthSync.xcodeproj" -scheme LoopbackWatch -configuration Debug \
  -destination "platform=watchOS Simulator,name=$device" -derivedDataPath "$build" -quiet build \
  > "$build/build.log" 2>&1 || { tail -n 40 "$build/build.log" >&2; exit 1; }
xcrun simctl install "$device" "$build/Build/Products/Debug-watchsimulator/LoopbackWatch.app"

# The fixture runs in the simulator, where WorkoutKit is, and counts its days
# from today.
xcrun --sdk watchsimulator swiftc -parse-as-library \
  -target "$(uname -m)-apple-watchos26.0-simulator" \
  "$repo/AppStore/watch/Fixture.swift" \
  "$repo/OpenHealthSync/Models/NextRunSnapshot.swift" \
  "$repo/OpenHealthSync/DesignSystem/Palettes.swift" \
  -o "$build/fixture"
xcrun simctl spawn "$device" "$build/fixture" > "$build/next-runs.json"

folder="$(xcrun simctl get_app_container "$device" "$bundle" groups | awk -F '\t' -v group="$group" '$1 == group { print $2 }')"
[ -n "$folder" ] || { echo "No App Group folder for $bundle on $device" >&2; exit 1; }
cp "$build/next-runs.json" "$folder/next-runs.json"

# The watch app reads the snapshot when it starts. English, with the 24-hour
# clock the iPhone screenshots have.
xcrun simctl terminate "$device" "$bundle" 2>/dev/null || true
xcrun simctl launch "$device" "$bundle" -AppleLanguages "(en)" -AppleLocale en_GB >/dev/null
echo "Loopback is open on $device with the made-up week"
