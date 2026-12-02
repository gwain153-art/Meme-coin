#!/bin/bash
# Builds an unsigned RugLord.ipa. Needs a Mac with Xcode installed (free from the App Store).
# Sign + install it with Sideloadly or AltStore afterwards.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  echo "❌ iOS SDK not found. Install Xcode from the App Store, open it once, then run:"
  echo "   sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
APP="build/Payload/RugLord.app"
rm -rf build && mkdir -p "$APP"

echo "🔨 Compiling..."
xcrun --sdk iphoneos swiftc -O \
  -target arm64-apple-ios15.0 \
  -sdk "$SDK" \
  Sources/main.swift \
  -o "$APP/RugLord"

echo "📦 Bundling..."
cp Resources/Info.plist "$APP/Info.plist"
cp Resources/index.html "$APP/index.html"
cp Resources/AppIcon60x60@2x.png Resources/AppIcon60x60@3x.png "$APP/"
cp Resources/AppIcon76x76@2x~ipad.png "$APP/" 2>/dev/null || true
printf 'APPL????' > "$APP/PkgInfo"
plutil -convert binary1 "$APP/Info.plist"

(cd build && zip -qry RugLord.ipa Payload)
echo "✅ Done: $(pwd)/build/RugLord.ipa"
