#!/bin/bash
# Builds an unsigned .ipa. Needs Xcode (or the GitHub Actions Mac runner).
# Usage: ./build_ipa.sh [resources_dir] [AppName]
#   ./build_ipa.sh                      -> Rug Lord (Resources/, RugLord)
#   ./build_ipa.sh lifesim TenKLives    -> 10K Lives
#   ./build_ipa.sh roomlights RoomLights Sources/roomlights.swift -> Room Lights (Bluetooth LED control)
# Each resources dir needs: index.html, Info.plist (CFBundleExecutable = AppName), AppIcon PNGs.
set -euo pipefail
cd "$(dirname "$0")"
RES="${1:-Resources}"
NAME="${2:-RugLord}"
SRC="${3:-Sources/main.swift}"

if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  echo "❌ iOS SDK not found. Install Xcode, open it once, then: sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
OUT="build/$NAME"
APP="$OUT/Payload/$NAME.app"
rm -rf "$OUT" && mkdir -p "$APP"

echo "🔨 Compiling $NAME..."
xcrun --sdk iphoneos swiftc -O -target arm64-apple-ios15.0 -sdk "$SDK" "$SRC" -o "$APP/$NAME"

echo "📦 Bundling..."
cp "$RES/Info.plist" "$APP/Info.plist"
cp "$RES/index.html" "$APP/index.html"
cp "$RES"/AppIcon*.png "$APP/"
printf 'APPL????' > "$APP/PkgInfo"
plutil -convert binary1 "$APP/Info.plist"

(cd "$OUT" && zip -qry "../$NAME.ipa" Payload)
echo "✅ Done: $(pwd)/build/$NAME.ipa"
