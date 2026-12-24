#!/bin/bash
# Builds Pult.app from a release build and signs it locally.
# This script does not set up autostart.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/pult"
# Early installs were named "Пульт" and keep that name: their autostart points to it.
NAME="Pult"
[[ -d "$HOME/Applications/Пульт.app" ]] && NAME="Пульт"
APP="out/$NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/pult"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>com.gadilovtech.session-pult</string>
    <key>CFBundleExecutable</key><string>pult</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Pult switches to the terminal tab where the session you clicked is running.</string>
    <key>NSHumanReadableCopyright</key><string>MIT License. Reads Claude Code files on this Mac only.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1
codesign --verify "$APP"
echo "Built: $APP"

# ./scripts/make-app.sh --install puts a copy into ~/Applications, where Spotlight finds it.
if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/$NAME.app"
    cp -R "$APP" "$HOME/Applications/$NAME.app"
    echo "Installed: $HOME/Applications/$NAME.app"
    # If autostart is set up, restart through launchd, so a second copy does not appear.
    JOB="gui/$(id -u)/com.gadilovtech.session-pult"
    if launchctl print "$JOB" >/dev/null 2>&1; then
        launchctl kickstart -k "$JOB"
        echo "Restarted through launchd"
    else
        echo "Start it: open ~/Applications/$NAME.app (or ./scripts/autostart.sh install)"
    fi
fi
