#!/bin/bash
# Build "MyLaunchpad.app" with the custom app icon.
# Wraps build.sh (unchanged): builds first, then adds assets/AppIcon.icns and re-signs.
# Usage: ./build-with-icon.sh [--universal] [--install]
#   --universal  build for both Apple Silicon and Intel
#   --install    copy the app to /Applications when done
set -euo pipefail
cd "$(dirname "$0")"

APP="MyLaunchpad.app"
ICON="assets/AppIcon.icns"
BUILD_ARGS=()
INSTALL=0

for arg in "$@"; do
  case "$arg" in
    --universal) BUILD_ARGS+=("--universal") ;;
    --install)   INSTALL=1 ;;   # handled here, after the icon is added
    -h|--help)   sed -n '2,7p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (available: --universal, --install)"; exit 1 ;;
  esac
done

[ -f "$ICON" ] || { echo "Icon not found: $ICON"; exit 1; }

# ${arr[@]+"${arr[@]}"} keeps this safe on macOS's bash 3.2 when the array is empty
bash ./build.sh ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}

echo "Adding icon..."
mkdir -p "$APP/Contents/Resources"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$PLIST"

# Info.plist and Resources changed, so the ad-hoc signature must be redone
codesign --force --sign - "$APP"
touch "$APP"
echo "Done: $APP (with icon)"

if [ "$INSTALL" = 1 ]; then
  rm -rf "/Applications/$APP"
  cp -R "$APP" "/Applications/"
  echo "Installed to /Applications/$APP"
fi
