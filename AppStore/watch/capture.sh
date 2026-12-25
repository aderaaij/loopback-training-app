#!/bin/bash
# Saves what the watch simulator shows as AppStore/screenshots/watch/<name>.png:
# a plain capture, without the alpha channel simctl writes and App Store
# Connect refuses.
#
#   ./AppStore/watch/capture.sh 01 ["simulator name"]
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
name="${1:?Which screenshot? 01, 02, ...}"
device="${2:-Apple Watch Series 12 (46mm)}"
out="$repo/AppStore/screenshots/watch/$name.png"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$(dirname "$out")"
xcrun simctl io "$device" screenshot "$work/capture.png" >/dev/null 2>&1

swift - "$work/capture.png" "$out" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let paths = CommandLine.arguments.suffix(2).map { URL(fileURLWithPath: $0) as CFURL }
guard let source = CGImageSourceCreateWithURL(paths[0], nil),
      let capture = CGImageSourceCreateImageAtIndex(source, 0, nil),
      let space = capture.colorSpace,
      // The same pixels, with no room for an alpha value.
      let page = CGContext(
          data: nil, width: capture.width, height: capture.height, bitsPerComponent: 8, bytesPerRow: 0,
          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      ) else { exit(1) }
page.draw(capture, in: CGRect(x: 0, y: 0, width: capture.width, height: capture.height))
guard let opaque = page.makeImage(),
      let file = CGImageDestinationCreateWithURL(paths[1], UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(file, opaque, nil)
exit(CGImageDestinationFinalize(file) ? 0 : 1)
SWIFT

echo "saved AppStore/screenshots/watch/$name.png ($(sips -g pixelWidth -g pixelHeight "$out" | awk '/pixel/ { printf "%s%s", sep, $2; sep = " x " }'))"
