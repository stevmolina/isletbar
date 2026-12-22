# Isletbar

A menu bar app for Apple silicon Macs running macOS 14 or newer. Pick Essentials during setup or select individual tools. Open the floating island for media, clipboard history and local agent activity. Click the menu bar icon for system controls and **AI** for provider readings.

## Build from source

Use Xcode and current stable Rust with Cargo on arm64 macOS.

```sh
bash Tools/build-tokscale.sh
./build.sh
./build/Isletbar --selftest
open build/stage/Isletbar.app
```

The first command builds [tokscale 4.23.0](https://github.com/stevmolina/tokscale/tree/e1f2c3443c7d9ba956e2acdba8773f4835a6ed71) with its lockfile. Skip it for a local-only build. The AI panel prefers ISLETBAR_TOKSCALE if set, then the bundled binary, then common local installation paths. Other builds may lack session reporting.

The bundle ID is `com.stevmolina.isletbar`. The app uses separate preferences and permissions. A clean build signs ad hoc. For installation, `./build.sh --install` sets up an Isletbar local certificate. A privileged fan helper requires matching certificate signatures. Only set ISLETBAR_SIGN_ID to your own Developer ID. Automatic installation of updates is disabled. Build updates from [this fork](https://github.com/stevmolina/isletbar).

### Merged means installed

On Steven's Mac a launchd job keeps `/Applications/Isletbar.app` on `origin/main`:
`scripts/auto-install-setup.sh` loads it (`--remove` takes it away). Every 5 minutes
`scripts/auto-install.sh` builds and installs a new `main` through the shared heavy-build slot,
waits until the old app is gone, and opens the new one in the background. It skips a run when
the main checkout is not a clean `main`, and while a call-coach call is live. It says FAIL in its
log when a build fails or when an old island app (Vorssaint) runs too. Log:
`~/.local/state/isletbar-autoinstall/auto-install.log`.

## Provider access

On by default. Sign in through the provider apps and the AI page shows each provider's limits by itself, checked every 5 minutes while the page is open. **All providers** adds today's sessions and estimated spend. Turn **Provider access** off there or in agent settings. **AI → Sample** shows invented data offline. This also controls automatic Claude and Codex account checks in the island. Requests in flight may finish. Local log tracking and alerts remain independent. Downloading updated agent prices is a separate opt-in.

The AI page runs `tokscale usage --json`. **All providers** also runs Antigravity sync and `tokscale sessions --json --today --no-spinner`. These can read local logs, use saved credentials, refresh tokens, update caches and contact providers and pricing services. Extra Claude profiles use Keychain and the Anthropic usage API. Muse and OpenCode use their own installed command-line tools. No model prompt is sent to recover missing quota. The panel omits emails, transcript titles, paths and raw errors.

- The AI page has three tabs. **Limits** shows what is left on each plan. **Usage** shows tokens, estimated spend and activity. **Pace** forecasts how much of each plan you will have used by its reset, names the plan to use next and the one to ease off. The forecast assumes you keep using a plan at the average rate since its last reset.
- Limits include Claude, Codex, Antigravity model groups, Cursor, Grok, Grok Bot and any other cards returned by the tool. Reset dates, credits and plans appear where reported. A missing reading does not mean zero usage.
- Today groups sessions by client, including Gemini CLI. Expand a client to see model and estimated cost per session. These estimates are separate from the island totals and are not invoices.
- For an empty panel check provider sign-ins and the bundled tool. Session IDs are counted once per client. Quotas are separated by account or group.

## Credits

Independent fork of [Vorssaint](https://github.com/vorssaint/vorssaint-utils), copyright 2026 Vorssaint, under [GPL-3.0-or-later](LICENSE). See [trademarks](TRADEMARKS.md). The original icon by divisionseven is not used in the build. Isletbar draws its own four bars. Historical docs, community links and sharing services refer to upstream. Do not send sensitive material to those services.

Provider adapters and provider marks adapted from [Headroom](https://github.com/stevmolina/headroom/tree/eed27b18ea5806fe6c6f1bc121cf4d47d098bc71) by Steven Molina ([MIT](Resources/Headroom-LICENSE.txt)). Tokscale by Junho Yeo ([MIT](Resources/Tokscale-LICENSE.txt)). Both notices ship in the app.
