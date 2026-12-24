#!/bin/bash
# Собирает «Пульт.app» из релизной сборки и подписывает локальной подписью.
# Автозапуск при входе этот скрипт не ставит.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/pult"
# Кто ставил раньше под именем «Пульт», у того оно и остаётся: на него смотрит автозапуск.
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

# ./scripts/make-app.sh --install кладёт копию в ~/Applications, откуда её находит Spotlight.
if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/$NAME.app"
    cp -R "$APP" "$HOME/Applications/$NAME.app"
    echo "Installed: $HOME/Applications/$NAME.app"
    # Если стоит автозапуск, перезапускаем через launchd: так не появится второй экземпляр.
    JOB="gui/$(id -u)/com.gadilovtech.session-pult"
    if launchctl print "$JOB" >/dev/null 2>&1; then
        launchctl kickstart -k "$JOB"
        echo "Restarted through launchd"
    else
        echo "Start it: open ~/Applications/$NAME.app (or ./scripts/autostart.sh install)"
    fi
fi
