#!/bin/bash
# Build and package "我的Launchpad.app"
# Usage: ./build.sh [--universal] [--install]
#   --universal  build for both Apple Silicon and Intel
#   --install    copy the app to /Applications when done
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="我的Launchpad"
BIN="MyLaunchpad"
VERSION="1.0.0"
APP="$APP_NAME.app"
UNIVERSAL=0
INSTALL=0

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --install)   INSTALL=1 ;;
    -h|--help)   sed -n '2,5p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (available: --universal, --install)"; exit 1 ;;
  esac
done

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Install Xcode or the command line tools first: xcode-select --install"
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Compiling..."
if [ "$UNIVERSAL" = 1 ]; then
  for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos14.0" main.swift -o "$TMP/$BIN-$arch"
  done
  lipo -create "$TMP/$BIN-arm64" "$TMP/$BIN-x86_64" -output "$TMP/$BIN"
else
  swiftc -O main.swift -o "$TMP/$BIN"
fi

echo "Packaging..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$TMP/$BIN" "$APP/Contents/MacOS/$BIN"
cat > "$APP/Contents/Info.plist" << PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$BIN</string>
<key>CFBundleIdentifier</key><string>local.mylaunchpad</string>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PL

codesign --force --sign - "$APP"
echo "Done: $APP"

if [ "$INSTALL" = 1 ]; then
  rm -rf "/Applications/$APP"
  cp -R "$APP" "/Applications/"
  echo "Installed to /Applications/$APP"
fi
