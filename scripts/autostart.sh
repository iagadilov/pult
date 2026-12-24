#!/bin/bash
# Автозапуск пульта при входе в систему.
#   ./scripts/autostart.sh install   поставить и сразу запустить
#   ./scripts/autostart.sh remove    убрать
#   ./scripts/autostart.sh status    что сейчас
set -euo pipefail

LABEL="com.gadilovtech.session-pult"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
NAME="Pult"
[[ -d "$HOME/Applications/Пульт.app" ]] && NAME="Пульт"
BIN="$HOME/Applications/$NAME.app/Contents/MacOS/pult"
DOMAIN="gui/$(id -u)"

case "${1:-status}" in
install)
    [[ -x "$BIN" ]] || { echo "$BIN is missing. First run ./scripts/make-app.sh --install"; exit 1; }
    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key>
    <array><string>$BIN</string></array>
    <key>RunAtLoad</key><true/>
    <!-- Перезапускать только после сбоя. «Выйти из пульта» в меню оставляет его выключенным до следующего входа. -->
    <key>KeepAlive</key>
    <dict><key>SuccessfulExit</key><false/></dict>
    <key>ThrottleInterval</key><integer>20</integer>
    <key>ProcessType</key><string>Interactive</string>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST_EOF
    plutil -lint "$PLIST" >/dev/null
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    pkill -x pult 2>/dev/null || true
    sleep 1
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "Autostart installed: $PLIST"
    ;;
remove)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Autostart removed and Pult stopped. Start it by hand: open ~/Applications/$NAME.app"
    ;;
status)
    if [[ -f "$PLIST" ]]; then echo "file: $PLIST"; else echo "no autostart file"; fi
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E "state =|pid =|last exit code" || echo "service is not loaded"
    ;;
*)
    echo "install | remove | status"; exit 2 ;;
esac
