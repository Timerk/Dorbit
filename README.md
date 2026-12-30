# Dorbit

An original space shooter built with Godot 4. Explore five connected sectors, trace the fate of a missing fleet and restore the infrastructure around Outpost 01. Fly solo offline or join other pilots on a dedicated Linux server.

[Reclamation and surveys](docs/PLAYING.md#reclamation-and-surveys) · [Equipment Engineering](docs/PLAYING.md#engineering) · [Flight controls](docs/PLAYING.md#navigation-and-radiation)

[**Play in browser**](https://timerk.github.io/Dorbit/) (single-player; your browser keeps your progress; about 55 MB; desktop browser with keyboard and mouse) · Gameplay video coming soon

<!-- VIDEO: add YouTube link -->

![A pilot's laser hits an alien's shield among the asteroids near Outpost 01](docs/feedback/combat-laser-shield-1440.png)

## Engineering highlights

- **Server authority and persistence.** The server resolves combat and rewards, and stores pilot progress in a snapshot backed by a combat journal. [Combat](scripts/session_combat.gd) · [Pilot saves](scripts/pilot_store.gd)
- **Responsive multiplayer flight.** Clients predict their own ship's movement, reconcile with the server, and interpolate remote ships and aliens from buffered snapshots. [Prediction](docs/NETCODE.md#prediction-and-reconciliation-the-local-ship) · [Interpolation](docs/NETCODE.md#interpolation-everyone-else)
- **Snapshot compression.** Quantization and delta encoding cut measured server traffic from 14.4 to 5.2 KB/s per client in a four-pilot test with simulated latency and packet loss. [Codec](scripts/snapshot_codec.gd) · [Benchmark](docs/netcode-baseline.md)
- **Network regression tests.** A UDP relay simulates latency, jitter and packet loss. An end-to-end test checks combat, rewards and state agreement across clients under those conditions. [Simulator](scripts/net_simulator.gd) · [Playthrough](tests/degraded_network_playthrough.gd)
- **Release pipeline.** GitHub Actions validates Windows clients and Linux servers, publishes tested releases, and supports VPS deployment and on-demand PR previews. [Workflows](.github/workflows) · [Deployment guide](DEPLOYMENT.md)
- **Offline play on the server's rules.** Offline mode and the browser build run the unchanged dedicated server in-process, linked to the client by an in-memory multiplayer peer, so single-player progress uses the same authoritative handlers and pilot rules. The offline save is one simpler file without the server's combat journal and backup. [Offline authority](scripts/offline_authority.gd) · [Loopback peer](scripts/loopback_peer.gd)
- **Browser export.** A web-only export plugin reduces model texture sizes and converts UI images to WebP for the offline build. [Export plugin](tools/web_export)
- **Playtest bot.** A headless client uses the normal multiplayer path and can fly in formation and engage aliens in wingman mode. [Flight bot](tools/flight_bot.gd)

**Tech** · Godot 4.7 / GDScript · ENet · Linux / systemd · GitHub Actions · Python tooling

[Game plan](GAME_PLAN.md) · [Netcode](docs/NETCODE.md) · [Deployment](DEPLOYMENT.md)

## Project status

Milestones 1 and 2 have passed user playtesting. Milestone 3 has a dedicated server with provisioned pilot identities, persistent credits, hunting contracts, and station equipment purchases and fitting. The hunt board covers all twelve permanent alien types across the five sectors. Pilots can run three hunts at once. Outpost 01 has an original nebula/starfield background, a shaded planet, textured asteroid models and an industrial station. Combat uses procedural glowing lasers, shield ripples and hull sparks.

- [Development workflow](AGENTS.md)
- Blender sources, model reviews and concept art are kept outside the repository; see [Art sources](AGENTS.md#art-sources)

Scout, Sentinel and Heavy use the approved detailed textured models in flight
and contract previews. The game exports have centered, correctly oriented hulls,
2K material maps and generated distance LODs; editable Blender sources retain
the 4K maps. Review the [actual Godot previews](docs/feedback/alien-models-godot.png)
and [contract board at 960 × 600](docs/feedback/alien-contract-preview.png).
Collision sizes and combat tuning are unchanged. `tests/alien_assets_test.gd`
checks model/material integrity, shared previews, server isolation and respawn,
including loads from the exported Windows pack.

## Play

[Play in your browser](https://timerk.github.io/Dorbit/) for single-player, or
download the Windows client (`windows.zip`) from [GitHub Releases](https://github.com/Timerk/Dorbit/releases)
for offline or multiplayer play. See the [player guide](docs/PLAYING.md) to get started.

## Dedicated server and connections

### Current compatibility

The current network schema is **33** (`FlightSession.NETWORK_SCHEMA`), including
five-map membership, Custodian attack cues, transfers, Twin Tidal Docks collision and launch positions,
local relays, shared construction, cruise and evasive-burst prediction, campaign interceptors,
telegraphed alien attacks,
owner-only pilot progress and batched binary world snapshots. Clients and servers must use
matching builds and protocol fingerprints; the connection handshake rejects
incompatible builds before gameplay. **Save schema 8** governs the pilot snapshot
and combat journal. Update the provisioning tool alongside the server and back up
the entire data directory before upgrading. See [Saves, backups and recovery](#saves-backups-and-recovery)
for migration and rollback instructions.

The server supports **ten client pilots**, with no host player. It controls movement, boost, 25 roaming aliens across five maps, up to two campaign interceptors per map, gates, damage, repairs, rewards, destruction and respawning. It keeps running when the last player leaves.

See the [deployment guide](DEPLOYMENT.md) for VPS setup, releases and preview servers.
The [player guide](docs/PLAYING.md#connections-and-multiplayer) covers joining and reconnecting.

### Provision the private group

The operator assigns each pilot a stable lowercase ID and a random 256-bit token. There is no self-registration or password service. Stop the server before adding pilots or rotating credentials. Keep data outside the checkout and exported build, on a local filesystem.

On Linux, as the user that will run the server:

```bash
umask 077
mkdir -p "$HOME/dorbit-data" "$HOME/dorbit-credentials"
python3 tools/pilots.py "$HOME/dorbit-data" alex "$HOME/dorbit-credentials/alex.json" --init
python3 tools/pilots.py "$HOME/dorbit-data" sam "$HOME/dorbit-credentials/sam.json"
export DORBIT_DATA_DIR="$HOME/dorbit-data"
bash tools/server.sh run
```

Use `--init` only for the first pilot in a new ledger. A missing or invalid save prevents startup. The tool never prints tokens. Give each player only their own credential file through a private channel. Protect `pilots.json`, its backups, and credential files; the saved verifier can also authenticate. The Linux helper applies `umask 077`; apply it yourself if launching Godot directly. On Windows, use a directory accessible only to your user account.

On the Windows client, launch from PowerShell with the credential path set:

```powershell
$env:DORBIT_PILOT_FILE = 'C:\Users\YOUR_USER\Dorbit\alex.json'
& 'C:\Games\Dorbit\Dorbit.exe'
```

The client reads this file when connecting. The file contains only `id` and `token`; it contains no balance. For another pilot, restart with that pilot's file. Connection-menu integrations can supply `FlightSession.credential_id` and `credential_token` before calling the existing `join(address, port)` method. The menu remembers successful server addresses separately from pilot credentials.

Authentication uses a fresh server challenge and HMAC-SHA256 proof. The token is never sent over ENet. Unknown IDs, wrong proofs and duplicate logins fail before spawning or receiving world snapshots. The first connected login keeps its session; the newcomer is rejected. After an abrupt network loss, wait for ENet to detect the disconnect before retrying. Authentication attempts time out after five seconds. Gameplay RPCs use the authenticated peer mapping and never accept a pilot ID or balance.

ENet gameplay traffic is not encrypted and this handshake does not authenticate the server. Use a trusted LAN or private VPN, such as WireGuard, for the group. It is not a public-internet account or transport security service.

To replace a lost or exposed credential while preserving credits, stop the server and run:

```bash
python3 tools/pilots.py "$HOME/dorbit-data" alex "$HOME/dorbit-credentials/alex-new.json" --rotate
```

Distribute the new file and restart. The old token no longer works. To revoke access without redistributing a token, rotate it and retain the new file with the operator. Keep the same ID to keep the wallet. Do not rename a pilot or change credentials while the server runs.

### Saves, backups and recovery

The save is a **schema-8 pair**: `DORBIT_DATA_DIR/pilots.json` is the full snapshot and `pilots.json.combat` holds subsequent ammunition and boost transactions. Both files are required, even when the journal has only its header. Versions 1–7 migrate before the server opens its port, retaining progression and the existing industry/rocket migrations. Keep a dated copy of the entire data directory before upgrading: older servers and provisioning tools cannot read schema 8. Migration preserves the previous snapshot in `.bak`, which advances with normal saves. Modern records with missing or invalid equipment or industry fail validation rather than receiving replacements. The updated provisioning tool replays pending combat before rotating credentials, adding pilots or changing Premium, and checkpoints without restoring spent ammunition. See [combat persistence](docs/combat-persistence.md) for format, recovery boundaries and benchmarks.

Save schema 8 adds the combat journal to schema 7's persistent industry, ammunition and combat boosts; Foundry uses credits exclusively. Update the operator provisioning tool with the server so credential rotation preserves pending combat debits, every equipment model and industry jobs.

Every reward, repair charge, rescue fee, purchase and fitting change is committed before the server confirms it. All contributors' shares use one commit. Full snapshot writes use a sibling temporary file, flush and verify its contents, then rename over the destination. `pilots.json.bak` includes all committed combat debits preceding that checkpoint. Each laser/rocket debit appends a small ordered, checksummed journal record, flushes and verifies it **before damage or launch**; laser ammo and resource reserves commit together. Full economy saves, scheduled industry saves, clean shutdown and a 1 MiB journal limit checkpoint the journal. A save failure stops simulation and exits with code 1 before granting the pending transaction.

Each pilot's equipment record contains owned ship IDs, the active ship, item IDs with a single ship/slot location, and a successful-request sequence. Empty ship and slot strings mean storage. Inventory is sent reliably only to its owner. Player snapshots, map transfers and dock acknowledgements give every viewer on the map only public ship state: position, rotation, velocity (transfers and dock acknowledgements only), boost energy, hull, shield, flight life, combat and movement stats, hull model, docked state, map, radiation exposure and repair-robot state. Credits, kills, objective stage, rescue countdown and hunting contracts go only to the owning pilot, like ammunition, boosts, cargo and inventory. Purchase and fitting requests supply the next sequence and the current life, never a pilot ID, price or stat bonus. Retrying a successful sequence refreshes inventory without applying another transaction. After reconnecting, review the server inventory before making a new purchase.

Only one server or provisioning tool may own the directory. `pilots.json.lock` is an exclusive directory lock. Clean shutdown checkpoints pending combat and removes it. On Linux, use `tools/server.sh run`: its launcher translates SIGTERM and Ctrl+C into a scene-tree shutdown, allowing the server to release the lock. Signaling Godot directly bypasses this launcher. A crash, SIGKILL, power loss or shutdown timeout can still leave the lock behind and requires operator recovery. Missing, malformed, unsupported or out-of-range data fails closed, including a missing, mismatched, damaged or incomplete journal. The server does not replace invalid progression with zero balances. Never edit or replace either file while the server runs.

Recovery is an operator action:

1. Stop the server and confirm no other process uses this data directory. Copy the entire directory elsewhere before changing anything, including `.bak`, `.tmp`, `.bak.tmp` and the lock.
2. Inspect the snapshot **and journal** together. A crash alone leaves their complete records replayable; retain both when valid. If either is invalid or missing, restore a known-good stopped-server copy of the whole directory. A temporary file may contain an unconfirmed transaction; preserve it for inspection rather than promoting it automatically. To recover from the rolling snapshot backup, follow the explicit journal reset procedure in [combat persistence](docs/combat-persistence.md); copying `.bak` alone can mismatch the journal or roll back spent rounds.
3. Move leftover `.tmp`, `.bak.tmp` and `.combat.tmp` files out of the data directory, remove the now-stale empty `pilots.json.lock` directory, and fix any disk-space or permission problem. Restart with the same `DORBIT_DATA_DIR`. The server validates and replays the pair before opening its port.
4. Reconnect with an existing pilot and verify credits, ammunition and boosts. Restoring an older backup rolls back later transactions and credential rotations. Rotate exposed credentials again after a restore.

Keep dated copies of the entire data directory on another disk or machine, especially before provisioning and server updates. Stop the server while taking a copy. The automatic `.bak` is one full checkpoint old, not one volley old, and does not protect against disk loss. Godot's runtime flush does not guarantee directory metadata reaches physical storage before sudden power loss; recovery may require a backup after a machine or storage failure. Process restarts replay complete combat transactions. Public accounts remain outside this slice; owned ships, fittings and cargo persist.

[Periodic off-machine recovery](docs/periodic-recovery.md) provides an age-encrypted
stopped-server pull operation, bounded receiver retention, timer templates and a
disposable restore rehearsal. The destination, RPO, alert delivery and production
schedule still require operator configuration; repository tests do not install it.

### Start a server in Ubuntu / WSL2

Requires Linux x86-64, `bash`, `curl`, `python3` and `sha256sum`. On this Windows checkout, run in PowerShell:

```powershell
wsl -d Ubuntu -- bash /mnt/c/Users/timbe/Desktop/Projekte/Dorbit/tools/server.sh setup
wsl -d Ubuntu -- env DORBIT_DATA_DIR=/home/YOUR_LINUX_USER/dorbit-data bash /mnt/c/Users/timbe/Desktop/Projekte/Dorbit/tools/server.sh run
```

`setup` downloads and verifies the pinned Godot 4.7.2 Linux runtime. It is needed once. Provision pilots inside Ubuntu before `run`, using the instructions above. Replace the checkout path and `YOUR_LINUX_USER` with your own paths. Each new `wsl` invocation needs `DORBIT_DATA_DIR`; an export in another Ubuntu terminal does not carry over. `run` imports the project and starts a headless server on **UDP 24567**. Leave that terminal running; **Ctrl+C** stops the server. No graphical Linux desktop or export-template download is needed.

Find Ubuntu's address from PowerShell:

```powershell
wsl -d Ubuntu -- hostname -I
```

Enter that WSL IPv4 address in the Windows client's connection menu, with port **24567**. WSL's address can change after restarting. On this machine, the WSL IP worked for UDP; `127.0.0.1` did not. Localhost may work with other WSL networking configurations.

From a Linux checkout, the equivalent commands are:

```bash
bash tools/server.sh setup
bash tools/server.sh run
```

Append `--port=24600` to `run` to choose another UDP port, and use the same port in the client. For a VPS, clients use its reachable IP or DNS address and its firewall must allow the selected UDP port. Other PCs reaching WSL need suitable mirrored networking or UDP routing and Windows/WSL firewall rules; TCP-only `netsh portproxy` does not forward this game's UDP traffic. The helper does not change firewall rules.

## Develop on Windows

To build and play this checkout or T3 worktree offline, run this one command from
its root folder:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\play.ps1
```

`play.ps1` installs the pinned Godot engine if missing, builds
`build/windows/Dorbit.exe`, and launches it with `-- --offline`. Run the same
command after changing code. Worktrees share the pinned Godot editor and keep
their own export templates and imported assets. Setup or build errors
stop the script before launch. The script also works from another directory
when invoked by its full path.

Offline play keeps a single-player pilot on this PC, separate from online
pilots; see [offline mode](docs/PLAYING.md#offline-mode). Use the deployment workflow and
matching client/server builds for online play.

The helper installs the official Godot 4.7.2 editor in `%LOCALAPPDATA%\Programs\Godot\4.7.2-stable` after verifying the download's SHA-256 checksum. All local worktrees launch the same executable, so a Windows Firewall rule for that path covers them. Building also downloads the matching export-template archive, about 1.3 GB, and extracts only the Windows templates. Tools and generated builds stay out of Git.

Run from the repository root in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 setup
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 run
```

Setup is needed only once. To produce `build/windows/Dorbit.exe`, replace `run` with `build`. To run the automated checks, replace it with `check`. Running from source does not need export templates or a separate build. Use `editor` to open Godot, or import `project.godot` into an existing Godot 4.7.2 installation.

### Sharing imports between Windows worktrees

Run `powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 import` before the first direct Godot invocation in a new worktree. This headless step needs Python and Git. Local `check`, `verify`, `build`, `web` and the first `background` launch also use it. Existing imports stay in place for Godot's normal incremental scan.

Worktrees of the same Git repository share one snapshot under `%LOCALAPPDATA%\Dorbit\import-cache`. The first cold import populates it. Concurrent starts wait for that import, then copy matching files into their own `.godot/imported` directories. Source, import settings, tracked dependencies, project context and output hashes must match. Godot still runs on every import. To bypass sharing for a session, set `$env:DORBIT_NO_IMPORT_CACHE = '1'`. This leaves existing local imports intact. CI manages its own cache.

### Visual development

Use `$aaa-visual-development` in Codex or `/aaa-visual-development` in [Claude Code](.claude/skills/aaa-visual-development/SKILL.md).
Both use the [shared workflow](.agents/skills/aaa-visual-development/SKILL.md) for concept art, prototyping and independent review in gameplay.
For example, ask for a review of the starter ship from below, through a sunlit bank and in the chase camera.

The [review helper](.agents/skills/aaa-visual-development/references/ledger.md) runs with Python 3.9+.
Art sources and past inspection runs stay outside Git. You can start a new review without those archives.

### Playtest bot

To watch another ship move without a second player, run a scripted pilot alongside your own client. The bot joins the server like a real client with its own pilot credential, launches from the station and flies figure eights with boosts and strafes. It stays within 250 m of where it launched, relaunches after a respawn and reconnects if the connection drops. Provision a separate pilot for it (see [Provision the private group](#provision-the-private-group)). Use a checkout of the commit the server runs, so the protocols match, and run `setup` there first:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 bot --address=SERVER --pilot-file=C:\path\to\bot.json
```

Add `--netsim-rtt=150 --netsim-jitter=30 --netsim-loss=5` to send the bot through the network simulator, so its ship reaches you over a bad link while your own connection stays normal. `--leash=METRES`, `--port=PORT` and `--seconds=N` are also accepted; see the header of `tools/flight_bot.gd`. Stop the bot with Ctrl+C. Its status line every 10 seconds shows its position, speed, round-trip time and what it is doing.

Add `--wingman=1` to make the bot fly with you instead, for example to record a two-ship hunt. It escorts the nearest other launched pilot off their right wing, matches their heading and pace, and attacks the alien nearest them within 400 m (`--engage=METRES`), or one within its own laser range. It keeps one target until it is destroyed or strays away, closes to laser range, circles the target while firing and returns to formation when no alien is near. Until another pilot launches it flies figure eights. The server treats its fire like any player's, so an alien you both damage splits its reward between you. Its escort and targeting decisions live in `scripts/wingman_brain.gd`, which also flies the offline AI wingman.

### Browser build

The `Web` export preset builds the offline mode for browsers. The web build
always starts offline, because browsers pass no command line and cannot open
ENet's UDP sockets. See [browser controls](docs/PLAYING.md#browser-controls) for
playing in the browser. Build it after `setup`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 web
```

The `web` task extracts the no-threads Web templates from the export-template
archive when they are missing, imports assets and exports
`build/web/index.html` with its `.js`, `.wasm` and `.pck` files. The no-threads
templates run without the cross-origin isolation headers that GitHub Pages
cannot send. Browsers will not start the build from `file://`, so serve the
folder over HTTP and open <http://localhost:8060/>:

```powershell
python -m http.server 8060 --directory build/web
```

To keep the download small, the editor plugin in `tools/web_export/` changes the
Web export only: it re-encodes model textures and alien surface maps at 512 px,
drops imported shadow meshes and stores lossless UI images as lossy WebP. The
preset also leaves out the hulls that offline play never loads. Windows and
server exports are unchanged. The browser needs WebGL 2.

The page itself comes from `web/shell.html`, the preset's custom HTML shell. It
shows a loading bar, the default controls and a link to this repository while
the game downloads, and explains a missing WebGL 2. Touch-only devices are asked
to switch to a desktop browser before the download starts, with an option to
load anyway. The shell is self-contained: its Rajdhani subsets are inlined and
it loads nothing from other sites. Keep its controls list in step with
`GameSettings`; `tests/web_build_test.gd` checks the default keys. The `web`
task also writes `build/web/THIRD_PARTY_NOTICES.txt`, which a deployment should
publish next to the game.

A first visit finds no compiled shaders in the browser's cache, and Chrome and
Edge on Windows compile Godot's shaders slowly. After exporting, the `web` task
therefore runs `tools/web_shaders.mjs` with Node.js. The script opens the build
in a headless Chrome or Edge with software rendering, plays it three times as
a first visit up to the first seconds of flight, and records the shader
programs the engine linked in `build/web/index.shaders.bin`, about 70 KB. This
takes about three minutes, or longer when a play has to be retried. Set
`DORBIT_CHROME` to choose the browser, and pass `--loads N` to change the number
of plays. Every wait is bounded; when recording fails, the script removes the
record and fails, or with `--optional` warns and succeeds.
The Pages workflow builds and records one play on pull requests without
deploying, and deploys from `main` with three plays and `--optional`.

While the game downloads, the page compiles those programs in a background
WebGL context with `KHR_parallel_shader_compile`. This fills the browser's
shader cache without blocking the page. The page starts the engine once that is
done, or stops the compile after 30 s. The game then draws its flight view
behind the menu one material group per frame and shows its progress on the
loading screen. The page offers Play once that is done and the offline
session's ships are drawn. A build without the file still works and compiles
its shaders on first use.
[PERFORMANCE.md](PERFORMANCE.md) records the measurements.

Rajdhani has no arrows or circles, and browsers have no system fonts to fall
back on, so `StationUi` gives both Rajdhani fonts a fallback:
`assets/ui/fonts/NotoSansMath-UiSymbols.ttf`, a 4 KB subset of Noto Sans Math
(SIL Open Font License, `NotoSansMath-OFL.txt`) with the arrows, circles and
shapes the UI uses. `tests/ui_glyphs_test.gd` fails when UI text uses a
character neither font has.

The project uses Godot Compatibility rendering with 4x MSAA by default.
Committed ship, alien and sector assets are included; Blender is only needed to
regenerate art, not to run or build the game.

## Validation

### Verify a player report

Use `$verify-dorbit` in Codex or `/verify-dorbit` in Claude Code, followed by
the behavior to check. For example, ask whether toggling autopilot shows and
hides its label below the radar at 960 x 600. Both use the same
[verification workflow](.agents/skills/verify-dorbit/SKILL.md) and
[feature map](.agents/skills/verify-dorbit/references/flows.md).

Both agents use the same [progression checks](.agents/skills/verify-dorbit/references/progression.md).
They run three fresh pilots for economy or combat balance changes, one for
movement, saves or inventory, and skip the flight for purely visual changes.
For example, ask `$verify-dorbit compare Scout rewards against the baseline`
or `/verify-dorbit check that the second laser survives a restart`.
The agents report balance differences for review and leave tuning to you.

To run focused headless checks yourself, list the Windows groups and pass one
or more names from the first column. Use `tools/dev.ps1 setup` once on a new PC.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 verify --list
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 verify hunting_contracts_test economy_test
```

Each run imports the project, preserves each group's temporary profile across
its restart checks and prints a fresh `build/validation/verify-windows-*/checks.json`
path. Use the background replay below for screenshots. The full `check` command
still runs every group and writes `build/validation/checks-windows.json`.

### Existing gameplay checks

Tests save settings, HUD layouts and pilot files under `user://`, so they refuse
to run against your real profile (`tests/test_profile.gd`). Run them through
`tools/dev.ps1 check` or `python tools/check-game.py <godot> --suite windows`,
which give every group a temporary profile. To run one test directly, point
`APPDATA` (Windows) or `XDG_DATA_HOME` (Linux) at a temporary directory first,
for example in Git Bash:

```sh
godot="$(cygpath -u "$LOCALAPPDATA")/Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64_console.exe"
APPDATA="$(mktemp -d)" "$godot" --headless --path . --script res://tests/browser_menus_test.gd
```

A runner that isolates the profile somewhere other than the temporary directory
sets `DORBIT_TEST_PROFILE=isolated`.

For a connection diagnostic, launch the source runtime or exported client with
`--headless -- --print-protocol`. It prints `DORBIT_PROTOCOL=<hash>` and exits
without connecting or requiring credentials. Matching builds report the same hash.
`tools/dev.ps1 build` compares source and exported Windows fingerprints.

For a repeatable ten-client Linux server workload, CPU/memory measurements and their limits, see [PERFORMANCE.md](PERFORMANCE.md). Headless simulation measurements do not establish rendered client FPS.

`check` imports the project and runs headless integration tests against the actual scene and physics world, network checks with separate ENet peers, and a complete hunt-and-repair replay. It covers input actions, shield and hull damage, cooldowns, range, firing arcs, obstacles, rewards, repairs, rescue, movement, mouse steering, pause, joining, replication, and disconnects.

Settings checks also cover rebinding, conflicts, cancellation, default restoration, sensitivity, volume, graphics and persistence across processes. Run `res://tests/display_test.gd` with a renderer and an isolated `APPDATA` directory to capture all three settings tabs at 960 x 600, 1440 x 900 and 1920 x 1080, and check fullscreen/resolution changes. Run it again with `-- --restart` to check saved values and restore the test profile's defaults. The test changes local preferences, so do not run it against your normal player profile.

Earlier settings captures at the minimum window size include [Controls](docs/feedback/settings-controls.png), [Audio](docs/feedback/settings-audio.png) and [Graphics](docs/feedback/settings-graphics.png). Audio now also has separate Music, Engines and Environment sliders and a Night mode switch. Effects controls everything except music.

To record a silent audio test after importing the project, run this in a fresh PowerShell process. The script prints the stereo WAV path and timestamps. Use a fresh profile for each take. The console replay includes a purchase on its temporary offline pilot.

```powershell
$godot = "$env:LOCALAPPDATA/Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64_console.exe"
$env:APPDATA = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $env:APPDATA | Out-Null
$env:XDG_DATA_HOME = $env:APPDATA
$env:DORBIT_TEST_PROFILE = 'isolated'
& $godot --headless --audio-driver Dummy --path $PWD --script res://tests/audio_playthrough.gd -- --mix-audio --take=hunt
```

`hunt` follows a live fight. `console` covers the station, launch, skip and docking.
`cargo` collects two boxes together and a third separately through the offline server.
`combat` stages isolated attacks and wrecks followed by a full-volume stress test.
`space` mutes music for a gate and sector tour. `score` mutes effects and stages
combat, danger and victory. `crossfire` overlaps returning fire, shield breaks,
rockets and three capital wrecks. `exchange` repeats the same impact sequence
for all four laser cartridges. `regions` tours seven sectors between alien calls.
`cruise` follows a moving contact during
Watchpost flight. `sweep` covers rapid hover and overlapping responses.
`interrupt` covers skips on either side of the exterior cut, a lethal presentation
frame and a disconnect. The Dummy driver skips playback by default. Pass
`--mix-audio` after the separator to enable the same mixer as a hardware client.

For a rendered hunt-and-return replay on a private Windows desktop:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 background --script res://tests/flight_playthrough.gd
```

The replay renders at 2560 x 1440 and saves screenshots under `build/validation`. The `background` task uses a temporary profile and disables audio. It still uses the GPU, and in-game graphics settings can override the initial 60 FPS limit. Without arguments it exits after 300 frames. Codex sessions use this task automatically for `run`. Manual `run` and `play.ps1` still open the game normally.

Use Godot's `++` separator for script arguments through PowerShell. For tests that need to share settings across runs, set `APPDATA` to a disposable directory and invoke `python tools/background.py <godot> --path . --audio-driver Dummy --script res://tests/display_test.gd` directly. Append `++ --restart` for the second run.

GitHub Actions runs the Windows checks, exports the Windows client, and tests the dedicated server on Linux for each pull request. `bash tools/server.sh check` covers ten authenticated clients, combat, reconnects, restart recovery, duplicate logins, malformed credentials, corrupted saves and write failures. It also starts separate Linux processes to test SIGTERM, Ctrl+C, repeated restart, concurrent-server exclusion, crashes and shutdown timeout. Tests provision isolated disposable data directories under Godot's user-data directory or the system temporary directory; they do not read production credentials or saves.

The Scout hunt-and-repair replays follow the selected alien through 3D flight. For a two-client Windows-to-Linux replay, provision two fresh test pilots and run the server on port 24684 with a disposable data directory. Set a different `DORBIT_PILOT_FILE` for each Windows Godot process, then launch with `--path . --script res://tests/dedicated_client_playthrough.gd -- --address=YOUR_WSL_IP --label=a`, using `--label=b` for the other. Start both within ten seconds. Each replays the hunt and repair loop; rendered runs save screenshots under `build/validation`.

### Automated progression playtest

Measure the time from first control at Outpost 01 to fitting a second Tern I.
With the pinned engine installed, run these commands from the checkout root.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 import
py -3 tools/progression_playtest.py --runs 3
```

Omit `--runs 3` for one pilot. Pilots run sequentially by default. Use
`--workers 3` for concurrent trials on a machine that can sustain 60 physics
ticks per second for each pilot. Each run has a 45-minute limit (`--seconds
2700`) and stops after two minutes without flight progress. This longer
playtest is opt-in. The short economy checks still run in the regular suite.

Each pilot starts with zero credits in a temporary profile on the game's
private offline server. The bot turns off the wingman, accepts Scout hunts,
uses autopilot and auto fire against the nearest Scout, and flies to each
drop. It returns after a contract or as soon as selling the cargo can fund
the laser. It sells, repairs if another hunt is needed, and buys and fits
the laser in `laser2`. A rescue counts toward the time and costs. If a
flight crosses a story objective, the log identifies its reward separately
from Scout income. Closing and reopening the client and server checks the
item, fitting, wallet, cargo, contracts and story progress against the ledger.
Reload time is excluded.

The runner prints the path to `report.json` and each pilot log under
`build/validation/progression/`. Review each pilot's timestamped events,
phase times, sales, repairs and recovery fees. The median includes only
verified fittings. Any failed or timed-out pilot makes the command fail.
Compare wall time with simulated time to spot a machine falling behind.
Spawns and loot vary. The recorded spawn seed alone cannot replay a flight.
The bot knows the station actions and skips menu browsing and tutorials.
Use human sessions to judge discoverability and the provisional 15–30 minute
first-upgrade target in [GAME_PLAN.md](GAME_PLAN.md).

### Feedback validation

Dated implementation results, benchmark measurements, screenshots and assertion
counts are preserved in [Historical implementation and validation notes](docs/implementation-history.md).
They describe the builds tested at the time, including older reward values and
schemas; they are not current play instructions or guarantees about today's build.
Use the [player guide](docs/PLAYING.md) and the check commands in [Validation](#validation).

### Agent evaluation

Use `$eval-dorbit` in Codex or `/eval-dorbit` in Claude Code to prepare and
score recorded tasks, focused Godot probes, advanced repairs, multi-file
engineering incidents or repository-level integrations. The `repository`
suite covers hunt settlement, research resets and ammunition purchases
across a disposable station project. The harder `campaign` suite adds
competing saves, all-or-nothing orders and longer missions through combat,
resupply and research. Both suites run the submitted regression against
the untouched and edited application with one command. A separate sandbox
rechecks the test and randomized journeys after blind patch review.
The [evaluation workflow](.agents/skills/eval-dorbit/SKILL.md)
can pair each task with a copy of `verify-dorbit` from a local Git revision.
Candidates run in separate sessions. CI tests the grader without calling models.

### CI performance

See the [CI performance investigation](docs/ci-performance.md) for measured cache
effectiveness, remaining bottlenecks and ranked optimization options. The
[CI validation and packaging notes](docs/ci-performance.md#ci-validation-and-packaging)
describe the checks, caching and release build.

## Code layout

- `scripts/ship.gd`: shared combat state and weapon validation.
- `scripts/pilot.gd`: flight input and chase camera.
- `scripts/alien.gd`: type tuning, per-alien life/contributions, movement and leash returns.
- `scripts/sector.gd`: encounter lifecycle, targeting, rewards, repairs, and rescue.
- `scripts/flight_session.gd`: session menu, ENet connection lifecycle, host flight simulation, and client prediction/interpolation.
- `scripts/session_combat.gd`: server-owned independent alien encounters, per-player wallets, repairs, respawns, and combat snapshots/effects.
- `scripts/pilot_store.gd`: validated pilot snapshot/journal pair, challenge verification, combat debits, checkpoints and previous-save backup.
- `scripts/cargo_resources.gd`: resource values, enemy loot tables, per-model capacities and cargo validation.
- `scripts/resource_loot.gd`: bounded shared resource boxes, collection timing and placeholder visuals.
- `tools/pilots.py`: operator provisioning and credential rotation with the server stopped.
- `scripts/visuals.gd` and `shaders/space.gdshader`: procedural placeholder art and effects.
- `scripts/hud.gd`: flight instruments, targets and objectives.
- `scripts/settings_menu.gd`: flight menu and Controls, Audio and Graphics tabs.
- `scripts/game_settings.gd`: saved control/display preferences and input bindings.

Combat emits visual signals; visual effects do not award rewards or apply damage. Shared play samples flight input at 60 Hz and sends it to the host in 30 redundant packets per second, with fire intent. It receives authoritative snapshots at 20 Hz, predicts and reconciles the local ship, and draws other players and aliens from buffered interpolation. Each viewer receives quantized, delta-encoded unreliable snapshots (`scripts/snapshot_codec.gd`) containing every visible pilot and alien on its map; the owner's entry adds velocity, private progress, ammunition, rocket and boost state. [docs/NETCODE.md](docs/NETCODE.md) describes the design and its measurements. Rarely changing fields (hull model, stats, fitting, contracts, alien kind and home) are sent reliably only when they change, and again after each map visit begins. Only the host simulates combat; repair requests identify the requesting peer, never a client-supplied price or damage amount.
