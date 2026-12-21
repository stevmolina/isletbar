#!/bin/bash
# Sets up the launchd job that keeps /Applications/Isletbar.app on origin/main
# (scripts/auto-install.sh). Safe to run again. --remove takes it away.
set -euo pipefail
LABEL=com.stevmolina.isletbar-autoinstall
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
REPO="${ISLETBAR_REPO:-$HOME/dev/projects/isletbar}"
STATE="$HOME/.local/state/isletbar-autoinstall"
DOMAIN="gui/$(id -u)"

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
if [[ "${1:-}" == --remove ]]; then rm -f "$PLIST"; echo "Removed $LABEL."; exit 0; fi

mkdir -p "$STATE" "$(dirname "$PLIST")"
cat >"$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$REPO/scripts/auto-install.sh</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>ISLETBAR_REPO</key><string>$REPO</string>
  </dict>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$STATE/launchd.log</string>
  <key>StandardErrorPath</key><string>$STATE/launchd.log</string>
</dict>
</plist>
PLIST
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Loaded $LABEL: every 5 minutes, a new origin/main is built and installed (never during a call)."
echo "Log: $STATE/auto-install.log"
