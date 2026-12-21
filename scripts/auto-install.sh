#!/bin/bash
# Merged means installed: keeps /Applications/Isletbar.app on the newest commit of origin/main.
#
# A launchd job (com.stevmolina.isletbar-autoinstall, made by scripts/auto-install-setup.sh)
# runs this every 5 minutes. One run:
#   1. Leave at once when the main checkout is not on main, not clean, or has commits
#      origin/main lacks: someone is working there.
#   2. Fetch origin/main. Leave when the installed app was built from it (Info.plist
#      IsletbarSourceCommit), or when that commit already failed to build.
#   3. Leave when a call is live: the call-coach engine on 127.0.0.1:4747 has a call session
#      (an older engine: says waiting, listening or error). Replacing the app would blank the Meeting page mid-call.
#   4. Fast-forward the main checkout, build and install through the shared heavy-build
#      slot (~/.agents/scripts/mac-heavy-build.sh ./build.sh --install), wait until the old
#      process is gone, open the new app in the background (open -g), and check it runs.
#   5. Fail loudly when two island apps run (Isletbar plus an old Vorssaint copy).
# Every run also reopens Isletbar (open -g) when it is not running.
# Log and state: ~/.local/state/isletbar-autoinstall/. It runs from a copy of itself there, so
# the fast-forward can rewrite this file safely.
set -euo pipefail

STATE="${ISLETBAR_AUTOINSTALL_STATE:-$HOME/.local/state/isletbar-autoinstall}"
REPO="${ISLETBAR_REPO:-$HOME/dev/projects/isletbar}"
APP="/Applications/Isletbar.app"
COACH="${CALL_COACH_URL:-http://127.0.0.1:4747}"
HEAVY="$HOME/.agents/scripts/mac-heavy-build.sh"
mkdir -p "$STATE"

if [[ "${ISLETBAR_AUTOINSTALL_COPY:-}" != 1 ]]; then
  cp "$0" "$STATE/run.sh"
  ISLETBAR_AUTOINSTALL_COPY=1 exec /bin/bash "$STATE/run.sh" "$@"
fi

LOG="$STATE/auto-install.log"
if [[ -f "$LOG" ]] && (($(wc -l <"$LOG") > 4000)); then tail -n 2000 "$LOG" >"$LOG.tmp" && mv "$LOG.tmp" "$LOG"; fi
exec >>"$LOG" 2>&1
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin"

say() { printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
status() { printf '{"at":"%s","result":"%s","detail":"%s"}\n' "$(date -u +%FT%TZ)" "$1" "$2" >"$STATE/status.json"; }

# One run at a time.
exec 9>"$STATE/lock"
/usr/bin/lockf -s -t 0 9 || exit 0

# Isletbar must always run: on 2026-12-21 it quit mid-call and nothing noticed. Reopen it
# in the background (only when no build of ours is replacing it, which holds the lock).
# Any island app counts, wherever it runs from: a build started from a
# worktree is still an island, and opening the installed one beside it
# would put two on screen.
if ! pgrep -f '\.app/Contents/MacOS/(Isletbar|Vorssaint)' >/dev/null && [[ -d "$APP" ]]; then
  say "FAIL: Isletbar was not running. Reopening it."
  open -g "$APP" || say "FAIL: could not open $APP"
fi

cd "$REPO"
branch="$(git symbolic-ref --short -q HEAD || echo detached)"
if [[ "$branch" != main ]]; then status skipped "checkout on $branch"; exit 0; fi
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then status skipped "checkout has changes"; exit 0; fi
if ! timeout 60 git fetch -q origin main 2>/dev/null; then status skipped "fetch failed"; exit 0; fi
if [[ -n "$(git rev-list origin/main..HEAD)" ]]; then status skipped "checkout has unpushed commits"; exit 0; fi

newest="$(git rev-parse origin/main)"
installed="$(/usr/libexec/PlistBuddy -c 'Print :IsletbarSourceCommit' "$APP/Contents/Info.plist" 2>/dev/null || true)"
# Builds from before the stamp: trust what this job last installed.
[[ -n "$installed" ]] || installed="$(cat "$STATE/installed-commit" 2>/dev/null || true)"
if [[ "$installed" == "$newest" ]]; then status current "$newest"; exit 0; fi
if [[ "$(cat "$STATE/failed-commit" 2>/dev/null || true)" == "$newest" ]]; then status failed "build of $newest failed; waiting for main to move"; exit 0; fi

# The always-on engine says whether a call session runs; an older one only has the status.
coach_state="$( { curl -s --max-time 2 "$COACH/health" || true; } | /usr/bin/python3 -c 'import json,sys
try:
    h = json.load(sys.stdin)
    if h.get("mode") == "always": print("live" if h.get("session") else "idle")
    else: print(h["status"]["state"])
except Exception: print("off")' 2>/dev/null || echo off)"
case "$coach_state" in
  live|waiting|listening|error)
    say "A call is live (coach says $coach_state). Installing ${newest:0:8} after it."
    status deferred "call live"
    exit 0 ;;
esac

say "Installing ${newest:0:8} (installed: ${installed:-unknown})."
git merge -q --ff-only origin/main
if ! "$HEAVY" ./build.sh --install; then
  echo "$newest" >"$STATE/failed-commit"
  say "FAIL: the build of ${newest:0:8} failed. The installed app stays. Next try when main moves."
  status failed "build of $newest failed"
  exit 1
fi
rm -f "$STATE/failed-commit"

# build.sh --install stops the app; make sure the old process is gone before opening the new one.
for _ in $(seq 1 50); do pgrep -f "$APP/Contents/MacOS/Isletbar" >/dev/null || break; sleep 0.2; done
if pgrep -f "$APP/Contents/MacOS/Isletbar" >/dev/null; then
  say "FAIL: the old Isletbar did not quit; not opening a second copy."
  status failed "old process still running"
  exit 1
fi
open -g "$APP"
for _ in $(seq 1 30); do pgrep -f "$APP/Contents/MacOS/Isletbar" >/dev/null && break; sleep 1; done
if ! pgrep -f "$APP/Contents/MacOS/Isletbar" >/dev/null; then
  say "FAIL: Isletbar ${newest:0:8} is installed but did not start."
  status failed "did not start"
  exit 1
fi
others="$(ps -axo command= | grep -E '/Contents/MacOS/(Vorssaint|VorssaintDeveloper|IsletbarDeveloper)( |$)' | grep -v grep || true)"
if [[ -n "$others" ]]; then
  say "FAIL: another island app runs too, so two islands draw: $others"
  status installed-with-warning "another island app runs"
  exit 1
fi
echo "$newest" >"$STATE/installed-commit"
say "Installed and running ${newest:0:8}."
status installed "$newest"
