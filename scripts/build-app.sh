#!/bin/zsh
# Builds a release version of the app and packages it as build/Screen Demo.app
# Usage: scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Screen Demo.app"

swift build -c release --product ScreenDemo
BIN="$(swift build -c release --product ScreenDemo --show-bin-path)/ScreenDemo"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ScreenDemo"
# SwiftPM labels the program as built with the macOS 14 SDK, so macOS draws old-style windows (sharper
# corners, no new toolbar look). Relabel it with the SDK that really built it. (Mari, 2026-11-16)
vtool -set-build-version macos 14.0 "$(xcrun --show-sdk-version)" -replace \
    -output "$APP/Contents/MacOS/ScreenDemo.tmp" "$APP/Contents/MacOS/ScreenDemo"
mv "$APP/Contents/MacOS/ScreenDemo.tmp" "$APP/Contents/MacOS/ScreenDemo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# App icon (redraw it with: swift scripts/make-icon.swift)
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The interface font (Inter, with its licence)
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"

# Sign with the app's own stable certificate (see signing.sh), so the screen recording permission
# survives rebuilds. Falls back to an ad-hoc signature (permission asked again after each build).
source scripts/signing.sh
if [[ -n "$SIGN_IDENTITY" ]] && codesign --force --sign "$SIGN_IDENTITY" --identifier com.marihirano.screendemo "$APP"; then
    echo "Signed with a stable certificate ($SIGN_IDENTITY)."
else
    # Ad-hoc, but told to be recognised by its bundle id rather than by this exact build's
    # fingerprint, so macOS keeps the screen recording permission across rebuilds.
    codesign --force --sign - --identifier com.marihirano.screendemo \
        -r='designated => identifier "com.marihirano.screendemo"' "$APP"
    echo "Signed ad-hoc, recognised by its bundle id (permission should survive rebuilds)."
fi

# Tell Finder about the app's file types (project packages).
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true

echo "Built: $APP"
