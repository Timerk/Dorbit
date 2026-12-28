# Playing Dorbit

- [Launch and controls](#launch-and-controls) and [playing with a controller](#playing-with-a-controller)
- [Connections and multiplayer](#connections-and-multiplayer), [offline mode](#offline-mode) and [browser controls](#browser-controls)
- [Accessibility](#accessibility) and [crash reports](#crash-reports)
- [Flight HUD](#flight-hud), [sector environment](#sector-environment) and [navigation](#navigation-and-radiation)
- [Story prologue](#story-prologue-operation-foothold), [story chapter 1](#story-chapter-1-operation-groundwork), [reclamation and surveys](#reclamation-and-surveys) and [hunting contracts](#hunting-contracts)
- [Station equipment](#station-equipment), [Engineering](#engineering), [quickslots](#quickslots), [extras](#extras), [laser ammunition](#laser-ammunition) and [rockets](#manual-rockets-and-launchers)
- [Player trading](#player-trading), [cargo](#resource-cargo-and-selling), [refining](#refining-and-resource-upgrades), [research](#research-skill-tree) and [credit income](#credit-income)
- [Preview test credits](#preview-test-credits)

## Launch and controls

Launch `build/windows/Dorbit.exe` after building, or download the `Dorbit-Windows-<commit>-<attempt>` artifact from a successful GitHub Actions run. Extract the artifact, then its `windows.zip`, before playing and keep the included third-party notices with the executable.

Set `DORBIT_PILOT_FILE` to your private credential file as described in [Provision the private group](../README.md#provision-the-private-group). Enter the server address and UDP port in the connection menu, then choose **Connect**. Use matching client and server builds.

After connecting, the **main menu** keeps your pilot docked before entering the
map. Visit **Shop** to buy ships and equipment, **Hangar** to activate a hull and
equip it, **Quests** for side quests and hunting contracts, or **Cargo trade** to sell saved
resources. **Foundry** manages persistent collectors, refining, upgrades, robots
and shipments to ship cargo; see [Foundry rules and balance](skylab.md).
**Settings** and **Connection** are also available. **Galaxy Gates** shows your
parts and operations for the Vashar, Korrath and Sylith gates; see
[Galaxy gates](../GAME_PLAN.md#galaxy-gates-the-vashar-gate). Choose the amber **START** button on Overview
to spawn at Outpost 01 with your selected ship and fitting. Esc or Back returns to
the overview; these actions do not launch. Docked ships are hidden from other
pilots and cannot move, fight or collect loot. Each reconnect returns to this menu
with your saved credits, inventory, ships, cargo and quests.

On desktop, the camera follows your ship out of the bay before the flight
instruments appear. Start flying to take control immediately. To skip the
sequence every time, enable **Reduce motion** in Settings under Interface.

To leave the map without disconnecting, press **Esc** and choose **Quit to main
menu**. This works from anywhere on the map and returns you to the docked console,
where Shop, Hangar and Quests are available before choosing **Start** again. Your
progression and current ship health/charge remain; returning does not repair or
refill the ship. Normal shield recovery and service cooldowns continue. If rescue
is pending, it finishes in the menu before Start becomes available. **Quit to
desktop** remains a separate action.

[Review the native menus and offline instructions](menu-design/implementation.md).

The menu integration replay runs in both check commands and exercises actual
ENet admission, purchases, fitting, quests, launch, observer visibility and
reconnects. Run Godot with `--path . --script res://tests/main_menu_test.gd` in a
rendered window to capture the overview and station pages at 960 x 600 and
1440 x 900 under `build/validation/main-menu-*.png`.

The opaque full-screen console disables the sector viewport's 3D rendering while
any of its pages is visible. Closing it restores rendering before the next draw;
the active camera, multiplayer simulation, physics and network session keep running. Isolated
menu previews still render on demand. Partial flight menus and the sector map
leave 3D enabled because the sector remains visible around them.
`tests/menu_rendering_test.gd` covers offline and authenticated server transitions,
page switching and background shield recovery/snapshots. Run it with a renderer
to capture the first restored flight frames under `build/validation/menu-rendering-*.png`.

[Overview](menu-design/overview-implemented.png),
[Shop](menu-design/shop-implemented.png), and
[Hangar](menu-design/hangar-implemented.png) show the current layout.

The docked overview now has a live ship preview: drag to rotate, scroll to zoom,
or double-click to reset. The [ship material review](ship-materials.md)
shows all twelve hulls with textured coated armor, exposed metal and distinct
cockpit glass in both the hangar and flight.

Downloading an artifact from the validation workflow does not deploy its server. To playtest an open PR, run **Actions > Deploy preview** for that PR, download the Windows client from that preview run and connect to the preview address and UDP port. See [preview playtesting](../DEPLOYMENT.md#preview-a-pr-before-merging) for setup. Production uses its own matching release client. Incompatible client/server RPC definitions are rejected during connection with a build-mismatch message, before combat starts. This handshake requires both sides to be updated; older servers are rejected too.

1. Hold right mouse and move the mouse to steer. Use W/S for forward/backward movement, A/D to strafe, and Q/E to descend/rise.
2. Start with an amber Scout near the station approach. Tab selects the on-screen alien closest to the mouse cursor, or screen center while steering; left click selects the ship under the pointer. The lock persists beyond weapon range and when you turn away or the alien returns home. Space toggles automatic lasers. Enemy encounter resets stop automatic fire while retaining the lock; death clears it.
3. Keep the alien ahead, within 310 m, and clear of obstacles. Shift boosts while energy is available. Releasing movement brakes the ship. X fires an evasive burst; see [dodging attacks](#dodging-attacks).
4. Scout, Sentinel and Heavy kills grant pools of **300, 1,500 and 10,000 credits** respectively, split equally among eligible contributors. Return within 120 m of the green outpost marker, slow below 8 m/s, and press R to repair. Repairs require five seconds without taking damage.

Shields split each hit between shield and hull: starter generators absorb 40%, aliens absorb 80%, and depleted shield damage spills into hull. After six seconds without damage, shields recover at one twelfth of capacity per second. Destruction returns the ship to the station after three seconds and costs up to 10 credits. Hull repairs cost up to 15 credits according to the missing hull percentage, capped at the available balance so a player with no credits can recover. Scouts respawn after 10 seconds, Sentinels after 12, and the Heavy after 18. Each encounter respawns independently.

Esc opens the flight menu and releases the mouse. Choose **Settings** there or in the connection menu. The Controls tab adjusts mouse sensitivity from 0.1x to 3x and rebinds movement, steering, targeting, fire, boost and repair. Select an action, then press a key or mouse button. Occupied bindings swap actions; Esc cancels capture. Restore default controls resets bindings and sensitivity. HUD prompts follow your bindings.

The Audio tab has separate Master, Music, Effects, Engines and Environment volume controls, plus Night mode, mute and a test sound. Night mode narrows the difference between quiet and loud sounds. The Graphics tab contains fullscreen, VSync, a typed frame rate limit, antialiasing, the performance overlay and window resolution. Enter a whole-number FPS limit from 1 to 1000, or 0 for unlimited, then press Enter or leave the field to apply and save it. The default is unlimited. VSync is off by default; enable it to synchronize rendering with your screen's refresh rate and reduce tearing. VSync may limit FPS below the entered cap. Resolution choices fit the current screen with room for borders and the taskbar. Selecting one switches to windowed mode; fullscreen uses the desktop resolution. You can also resize the window manually. Mouse steering uses unscaled screen motion so viewport scaling does not change sensitivity.

Changes apply immediately except anisotropic strength changes, which require restarting the game. Controls and graphics persist in `user://settings.cfg`, and existing audio preferences remain in `user://audio.cfg`. Esc returns to the previous menu. Fixed shortcuts remain available outside settings: F11 toggles fullscreen, F3 shows performance, F8 shows the netcode overlay, F4 toggles antialiasing, and F5/F6 cycle resolutions while paused. F10 quits from a menu. The server keeps running while menus are open; losing focus releases your controls, but incoming damage can continue.

For netcode debugging, the Graphics tab's **Route connections through the network simulator (debug)** option, or launching with `--netsim`, sends the next connection through a local relay that adds latency, jitter, loss and duplication in both directions. `--netsim-rtt=MS`, `--netsim-jitter=MS` (± round trip), `--netsim-loss=PERCENT` and `--netsim-duplicate=PERCENT` set starting conditions. The F8 overlay shows round-trip time, traffic, snapshot jitter, unacknowledged and replayed inputs, the server's input buffer and lost, late and duplicate input counts, the simulation error at each reconciliation and the smoothed visual offset that hides it, has sliders that change the simulator's conditions live, and can draw a translucent ghost at the server's position for your ship. Normal connections never use the relay, and the option is not saved.

The flight quickslot bar has ten mixed, rebindable slots (`1–0` by default). By
default it sits centered on the bottom edge between the ship and target cards,
just above the control hints; the speed readout moves above the ship card to
make room. Only a HUD narrower than the 1440 x 900 stretch base stacks the bar
above the cards. Its
`+` button opens item categories and allows assigning, swapping or clearing items
and changing orientation during flight. Ctrl + Alt separately edits HUD placement.
Layout and slot assignments persist independently.
See [quickslot controls and extras integration](quickslots.md).

Graphics also includes 3D render scale (Off/native, 85%, 75%, 50%), anisotropic
filtering (Off/2x/4x/8x/16x), bloom/glow and ambient occlusion toggles, shadows
(Off/Low/Medium/High), and combat effects (Off/Low/High). Antialiasing offers
Off/2x/4x/8x MSAA. Settings save on this device. Reduced render scale keeps the
HUD and menus sharp. HUD scale (Auto, 80%, 90%, 115%, 130%) sizes the flight HUD:
Auto keeps it the same share of the screen at any resolution, and the steps make
it smaller or larger.
Warnings of an alien's telegraphed attack stay visible at every setting.
Combat effects Off removes existing and future laser/impact/explosion meshes;
audio and gameplay continue. Low simplifies effects and caps them at 32 effect
roots with fewer child meshes.
High retains the new lasers, shield ripples and ship-sized destruction effects.
The default remains native rendering, new lighting/filtering options off, and
High combat effects. The game continues to use Godot's Compatibility renderer.
Compatibility reads anisotropic strength at startup. Strength choices write
`user://graphics-renderer.cfg`, loaded by Godot before renderer initialization
on the next launch; the menu shows the active strength and any pending restart.
Filtering Off switches material samplers immediately. Ship hulls, previews and
asteroids follow the filtering mode; asteroid textures include mipmaps. Existing
Off/4x antialiasing profiles migrate to the corresponding MSAA choice.

Run `tests/graphics_test.gd` headlessly with an isolated APPDATA profile, then
repeat with `-- --restart` and then `-- --filter-restart 2`,
`-- --filter-restart 3`, and `-- --filter-restart 4`, to
check menu application, every startup filtering strength, persistence, malformed
preferences and effects-independent damage/rewards. `tools/dev.ps1 check`
includes all five runs. Run `tests/graphics_playthrough.gd` with a rendered window
and an isolated profile to exercise keyboard toggles/popups and capture native
Graphics menu and effect screenshots under `build/validation/graphics`.

These values are initial tuning settings, not a finished economy or combat balance.

## Playing with a controller

An Xbox-style controller plays the whole game: menus, launch, flight, combat, the
map and docking pages. Press any button to switch to it. The cursor hides, and
on-screen prompts name controller buttons until you press a key, click or move
the mouse; either device works at any time. Steering needs no held button.

| Control | In flight | With LB held |
| --- | --- | --- |
| Left stick | Thrust, reverse and strafe, in proportion to the stick | |
| Right stick | Steer | |
| A / B | Up / down | Gate jump / local relay |
| X / Y | Rocket / load or fire launcher | Repair / autopilot |
| RT | Toggle automatic fire | Quickslot 10 |
| LT | Hold to boost | Quickslot 9 |
| RB | Lock the contact nearest the nose; press again for the next one | Select at the reticle |
| D-pad up, right, down, left | Quickslots 1 to 4 | Quickslots 5 to 8 |
| Left stick click (L3) | Cruise until you stop thrusting, fire or click again | |
| Right stick click (R3) | Evasive burst along the left stick's strafe | |
| Select / View | Sector map | Discovery journal |
| Start / Menu | Flight menu | |

In menus the D-pad or left stick moves the highlight, A selects and B goes back.
LB and RB change the page, LT and RT change tabs, and the right stick scrolls a
list or turns the ship. On the sector map the right stick rotates the view, LT
and RT zoom, LB and RB change the view, and clicking the right stick resets it.
Left and right change a highlighted slider, tab or number. Start returns to flight.

Pages that use dragging have button alternatives. In the Hangar, X equips a stored
item in the first compatible slot or stores a fitted one; A selects an item, then
A on a slot fits it there. The flight menu gains **Quickslots** and **HUD layout**
while a controller is in use. In Quickslots, X selects a slot and A on an item
assigns it. In HUD layout, the D-pad chooses a panel, the left stick moves it, the
right stick resizes it and A shows or hides it.

**Settings > Controls > Controller** sets steering sensitivity (0.25x to 3x), the
stick dead zone, inverted vertical steering and every button except Start. Select
an action, then press a button, or hold LB and press one for its second function.
Occupied buttons swap; Start or Esc cancels. The stick assignments are fixed.
Everything is saved on the device beside the keyboard bindings, which it never
changes. Restore default controls resets both.

Limits: typing a server address needs a keyboard, prompts always use Xbox button
names, and losing the controller connection pauses to the flight menu. The
response curve and default turn rate still need testing on real controllers.
Run `res://tests/gamepad_test.gd` for the simulated session, or with a renderer to
save `build/validation/gamepad-*.png` at 960 x 600 and 2560 x 1440.

## Connections and multiplayer

**F7** opens the connection menu; **Disconnect** returns to that menu. A server shutdown also returns clients to the menu.

The client remembers the last successfully connected address and UDP port on this device in `user://connection.cfg`. Failed or cancelled attempts do not replace it. After a disconnect, the fields stay filled in; choose **Connect again** or press Enter on the focused button to retry. You can edit either field or cancel a pending connection. Reconnecting is always manual. Connection messages identify the attempted endpoint and report failure or timeout without guessing the network cause.

Other living pilots have cyan markers with shield and hull bars and current/maximum values. Hull turns red at 30% or below. Their health reflects server state, including repairs. Markers disappear on destruction and return on respawn.

Each alien kill splits its credit pool among connected pilots who damaged that alien in its current life; integer shares differ by at most one credit. Dead contributors remain eligible while connected. Spectators receive no reward. Each contributor receives one kill. An alien you hit from out of its range sprints after you past its leash, up to twice that distance from home. Boost to open the gap again. Leash returns reset contribution eligibility while preserving hull damage and shield charge. Returning aliens cannot be damaged until they are back inside their leash; from there they fly home as an ordinary patrol, and you can resume the fight. An alien you out-range holds at its leash rather than following you out. Hull resets after 30 continuous seconds without engagement, a provisional playtesting delay. Shields follow the pilot regeneration rules: six seconds without a hit, then one twelfth of maximum capacity per second. Returning home does not refill either pool. Station protection blocks combat in both directions. Repairs and the up-to-10-credit rescue fee are charged to the requesting pilot's saved server balance. Credits are capped at 2 billion.

Credits survive disconnects and server restarts. Ship position, health, kills and encounter objectives reset on a new connection. Offline mode, started with `--offline` after Godot's `--` separator or `Dorbit.exe -- --offline`, and the browser build play single-player with saved progress; see [offline mode](#offline-mode). It opens the main menu docked at Outpost 01: START launches, and the Esc menu's Quit to main menu docks again. During flight, use **Esc > All menus**, or **B** (Shop), **I** (Hangar), **C** (Quests) and **F7** (Connection). These open the same header and sidebar without docking. **Resume flight** or **Esc** closes the menus; START is shown only on the preflight Overview. The offline pilot is separate from every dedicated server's wallets and credentials. The listen-host mode remains a development fixture with temporary wallets.

## Offline mode

Offline mode plays the whole single-player game: earn credits from kills,
contracts and story steps, buy and fit equipment and ships, collect and refine
cargo, and run Foundry, research and galaxy gates. It does so by running the
dedicated server itself, not a copy of its rules:

- `FlightSession.start_local()` adds an `OfflineAuthority`
  ([offline_authority.gd](../scripts/offline_authority.gd)) to the tree root. It is
  a `SubViewport` with its own 3D world and `SceneMultiplayer`, holding an
  unchanged `Sector` with `dedicated_server = true`, as the in-process server
  tests already do.
- `LoopbackPeer` ([loopback_peer.gd](../scripts/loopback_peer.gd)) is an in-memory
  `MultiplayerPeerExtension`. The server listens on it instead of ENet, and the
  client joins it as it would join a server: same handshake, snapshots and
  station RPCs. More clients can join the same server peer.
- The server opens an `OfflineStore` ([offline_store.gd](../scripts/offline_store.gd)),
  which keeps the `PilotStore` rules for one pilot, `guest`, in
  `user://offline-pilot/pilots.json`. On desktop that folder is in the Godot
  user folder, apart from any server's data directory and pilot credentials; in
  the browser, `user://` is the page's persistent storage.

The offline server ignores `DORBIT_PREVIEW_TOOLS` and the network environment,
leaves the client's key bindings alone, and ends only the offline session, not
the game, if saving fails.

Offline saves are deliberately simple. The save is one small file, rewritten
whole through a temporary file and a rename after each change: rewards,
purchases, fitting, contracts and other station results at once, and ammo and
boost use in combat at most about once a second. There is no combat journal,
backup or ledger lock, unlike the dedicated server. **A crash or a closed tab
can lose changes from about the last second.** A failed write, or a failed
IndexedDB copy in the browser, ends the offline session with a message and is
never shown as saved.

A save that is invalid, or not this game's guest pilot, is kept as
`pilots.json.corrupt` and a new pilot starts with a notice. A save that cannot
be read is left alone, and the session plays without saving. If not even a new
save can be written, offline mode falls back to browsing the station pages with
the starter fitting.

Only one copy writes the save, and none takes over from another
([offline_ownership.gd](../scripts/offline_ownership.gd)). In the browser, the tab
that gets the Web Lock `dorbit-offline-pilot` at once reloads the save from
IndexedDB under the lock and writes it
([web_storage.gd](../scripts/web_storage.gd)). Every other tab, and every tab in a
browser without Web Locks, plays the saved pilot in memory and says "Progress is
not saved in this tab". The owner's copies to IndexedDB always include the
offline save folder, even when a file's timestamp has not changed. On desktop,
the first copy creates `owner.lock` in the save folder, and other copies play
without saving. A lock left by a crash looks the same as a running copy's, so
it is never cleared automatically: Settings shows **Recover save lock**, which,
after a second press confirming that no other copy is running, clears it and
reloads the saved pilot in that window.

Offline play also brings an **AI wingman** by default: a bot labelled
WINGMAN-BOT / AI on the HUD and radar, with a square radar marker, that launches
and docks with you, flies in formation, follows you through gates and attacks
aliens near you. The **AI WINGMAN** switch above START turns it off, and the
choice is remembered. It is an NPC ship on the offline server
([offline_wingman.gd](../scripts/offline_wingman.gd)): aliens target it like a
pilot, but it has no credential, ledger entry or share of rewards. Its kills pay
you, in full, only for aliens you damaged too, and an alien it destroys alone
pays and drops nothing. Destroyed, it relaunches from Outpost 01 after eight
seconds; it stays out of galaxy gate arenas. It is a stand-in for the multiplayer
game, where your wingmen are other pilots: it never exists on a dedicated
server, and the storage-failure preview has none. Nothing about it is saved, so
it plays the same in a tab or copy that does not save progress.

**Settings > Reset progress** deletes the save file after a second press within
five seconds and docks a new pilot; only the copy that writes the save can reset
it. In the browser it says so only once the new save has reached IndexedDB.
Automatic offline reconnects stop after three sessions in a row fail to log in
or to receive the first sector, with a message to reload or reset. Player trading needs a second pilot, so it has no partner
offline. On desktop, Connection can still join a dedicated server; leaving it
returns to the offline pilot. `tests/offline_economy_test.gd` buys, fits, takes
a contract and earns credits through the real handlers, reloads, checks the
one-file save and once-a-second combat writes, sets damaged and foreign saves
aside, plays an unreadable save without saving, reports write and reset
failures and short reads, bounds login retries and sessions without a sector,
keeps a second copy from writing, recovers a lock only when asked, checks
loopback delivery and disconnects and per-sector
gate state, and checks that the dedicated server keeps ENet, its data
directory, ledger lock and combat journal.

## Browser controls

The browser build requires WebGL 2 and is designed for a desktop browser with a keyboard and mouse. A controller also works where the browser exposes it to pages; press a button on it once the game has started. Progress stays in the browser between visits. Private windows or a browser set to clear site data keep it only until the page closes.

Play starts the sound. If it stays silent after switching tabs, click inside the game or press a key, then check Volume and the browser's site audio permission.

The browser draws the game and mixes audio on the same thread. During slow flight frames it prepares more sound ahead, so effects may respond later. For choppy or delayed sound, try Settings > Graphics > Quality preset > Low. This reduces 3D render scale to 75% and turns off shadows. If already on Low, try 50% under Advanced graphics > 3D render scale. Use hardware acceleration and close busy tabs. Software rendering can still cause long pauses even at 50%. If that continues, try the Windows client.

Once the game has loaded, the page waits for a click on **Play fullscreen** or
**Play in window**, because browsers enter fullscreen only from a click or key
press. While playing in a window, a small button at the middle of the right
edge enters fullscreen; it hides while right-drag steering captures the mouse.
In the game, F11 and the Fullscreen setting under Graphics toggle it too: Godot
handles input a frame after the browser event, while the browser still counts
it as a user gesture. Some browsers keep F11 for their own full-screen window,
which only enlarges the page, so the button is the dependable way in. The game
enters and leaves fullscreen through `window.dorbitFullscreen` in the shell,
which always fullscreens the canvas (as Godot's `DisplayServer` does), pairs
standard and prefixed Fullscreen API calls and reports the confirmed state.
The page keeps no fullscreen preference and never enters fullscreen on load.

Escape is the game's pause and station menu key, and browsers also use it to
leave fullscreen. On Chrome and Edge the page locks Escape and F11 with the
Keyboard Lock API while fullscreen: a short Escape reaches the game and opens
the menu, and holding Escape leaves fullscreen, as the browser's notice says.
Chrome still keeps F11 for itself in fullscreen and leaves without passing the
key on, so the game keeps flying when a locked fullscreen ends without its
asking. The lock ends when fullscreen ends or the tab is hidden, and the
Graphics help follows whether it currently holds. Firefox and Safari have no
Keyboard Lock and spend Escape on leaving fullscreen without passing it on.
There, fullscreen ending without the game asking pauses the game and shows its
menu, so the first Escape opens the menu in every browser; an exit within a
second of the game seeing F11 counts as requested.
Every exit from fullscreen releases right-drag steering; pressing the right
mouse button captures the mouse again.

In the browser, the menus leave out what a page cannot do: Quit to desktop,
Disconnect, the Connection page and Multiplayer session, Window resolution,
VSync and the network simulator. F7, F8, F10, F5 and F6 do nothing there.
`Sector.browser` holds the check, so `tests/browser_menus_test.gd` can exercise
the browser menus and fullscreen handling on desktop.

## Accessibility

**Settings > Accessibility** holds the options below. They apply at once, save on
this device and work in the browser too. The defaults change nothing.

| Option | What it does |
| --- | --- |
| Color vision | **Red-green friendly** and **Blue-yellow friendly** recolor hostile, friendly, station and objective markers, the radar and the shield and hull bars. Every alien has the one hostile color; captions name the type. Station pages follow at the next start. |
| Symbols beside colors | Adds a diamond to hostiles, a dot to pilots, a square to the station, a ring to gates and sites, and a hollow diamond to objectives, on markers and edge arrows. The radar and maps always use shapes. Shield and hull gain symbols and percentages beside the reticle, a critical hull shows a warning triangle, and urgent notices start with "!". Choosing a color option turns this on; you can turn it off again. |
| Text size | 100% to 160% for story radio subtitles, notifications and the sector edge warning, on top of the HUD scale. |
| Solid background | Puts an opaque panel behind those messages. |
| Camera shake | 0% to 100%. Combat effects Low still halves the shake and Off removes it. |

HUD scale and Reduce motion are under **Graphics > Interface**, and the volume of
story dialogue is under **Audio**.

`res://tests/accessibility_test.gd` checks the colors against simulated protanopia,
deuteranopia and tritanopia. With a renderer it also saves plain and simulated
captures as `build/validation/accessibility-*.png`. Nobody with a color vision
deficiency has reviewed the palettes yet.

## Crash reports

If the Windows game ends without a normal quit, the next start offers to open a
report folder. **Nothing is sent anywhere.** The folder is
`%APPDATA%\Godot\app_userdata\Dorbit\crash-reports\<date and time>`; the latest five
are kept. Each holds:

- `log.txt`: the log of the session that ended, including the engine's crash trace
  when it wrote one.
- `report.txt`: the game build, network protocol, engine, renderer, graphics card,
  Windows version and your graphics and interface settings.

Pilot credentials, server addresses, your Windows account and computer names, email
addresses and paths outside the game are replaced with placeholders. Read both files
before you share them all the same. Dismissing the offer keeps the folder.

Quitting from a menu, F10 and closing the window never cause an offer. Ending the game
in Task Manager, a power cut or shutting Windows down while it runs do. Dedicated
servers, the browser build, headless runs and runs from source do not write reports;
add `++ --crash-reports` to try it from source. `res://tests/crash_reports_test.gd`
covers real and forced exits and the removal of private details.

## Flight HUD

The flight HUD follows the menu's graphite panels, amber accents and Rajdhani
typeface. Hunting Contracts and Local Radar share a small top margin; ship
health/boost, destination and target cards align along the bottom. The header
is removed, and credits/cargo quantities remain in the station menus. Cargo
FULL, pending rewards, notifications, station prompts, radiation and rescue
remain visible when relevant. Control keycaps use your current bindings.

A new pilot's first flight starts with fewer panels. The radar and destination
card appear when the Operations prologue reaches **Survey Run**, its first
waypoint beyond the outpost, and the station shortcuts card (shop, equipment,
repair and contracts) appears at **Beacon Parts**, the first step that sends you
back to dock. Until the destination card appears, the Controls pop-up takes its
place at the top centre. The repair robot's status still shows while it is
repairing away from the outpost. The compass follows the active objective by
default. Picking a destination on the map overrides that suggestion, and
autopilot always waits for you to engage it.

Short control cards introduce a skill once per session and close after use
or 12 seconds of flight. In **Survey Run**, open the map and select the gold
Survey point to see the autopilot shortcut. **Ring Scan** introduces vertical
movement and the HUD editor. The target panel teaches locking and firing in
**First Contact**. In **Heavier Resistance**, lock an enemy in range to see
the single rocket shortcut. A launcher needs a fitted rack and ammunition
before its lesson can appear during a fight.

The two introductory chapters show a compact quickslot bar. A starter ship
shows Pulse I, Kite I and rocket fire. A hidden slot's key does nothing.
Open **+** or the HUD editor to see all ten
slots. Changing an assignment or the orientation keeps all ten until **Reset
slots**, and moving the bar in the HUD editor keeps all ten until **Reset
layout**. Assignments never change. The full bar appears in **Dead Air**,
including after skipping both introductory chapters. A panel you show,
hide or move in the HUD editor keeps that choice
whatever the tutorial step, and **Reset layout** returns to these defaults.
**Dead Air** introduces cruise, and **Thread the Eye** points out the Discovery
Journal. For the trip to Kepler in **Ore Tax**, follow the compass to the M2
gate. The jump key appears within 50 m of a ready gate.

Press **Ctrl + Alt** together during flight to customize the HUD. Drag a panel
or its title bar to move it, drag the lower-right corner to resize it, and use
its **×** to hide it. The editor's icon sidebar reopens or selects any instrument.
The reticle can be resized but always stays centered; it cannot be dragged to
another position, and older saved reticle positions are ignored.
The ten-slot quickslot bar moves, resizes and hides as one instrument. It supports
horizontal and vertical orientation; use its `+` picker to customize assignments
separately from HUD placement mode. See [Quickslots](#quickslots).
Hide the sidebar to edit the whole screen; a Show sidebar button brings it back.
Panels can sit flush with every screen edge. Near the top, the editor title bar
overlaps the panel so its drag and close controls remain accessible.
The grid makes editing clear and supports optional snapping. Panels preserve
their proportions and stop shrinking at 80% of their default size. **Escape**,
**Done**, or Ctrl + Alt finishes and saves positions, sizes and hidden panels on
this device. **Reset layout** restores the default arrangement. Custom layouts
adapt when resizing the game window. Editing stops your local controls and fire;
the multiplayer world continues. World contact markers still track their contacts,
and rescue/radiation effects still signal their gameplay states.

Review the [HUD editor](feedback/hud-editor-1440.png) and a
[customized flight layout](feedback/hud-customized-1440.png).

`tests/first_flight_test.gd` launches a new offline pilot and checks which
panels the first flight shows, each reveal step, the early-lock target card,
the shorter quickslot bar, the HUD editor lesson and that saved layouts and
quickslot choices keep their panels and slots. Run it with a renderer and
`DORBIT_CAPTURE_LABEL=<name>` to save `build/validation/first-flight-<name>-*.png`
at 1920×1080 and 1920×870 instead.

`tests/hud_customization_test.gd` checks real editor input, moving/resizing,
minimum sizes, closing/reopening, saved layouts, screen bounds and moved radar
buttons and ammunition tiles. Run with a renderer for editor and customized-flight screenshots in
`build/validation`, at 960, 1440 and 1920 pixel widths. Use an isolated APPDATA
profile for tests, as with the other settings/HUD checks.
The Windows build helper also runs `tests/hud_shortcut_export_test.gd` against
the exported pack: it launches actual offline flight and verifies Ctrl + left
Alt in both key orders with native Windows modifier flags.

See the [approved concept](hud-design/README.md) and native
screenshots at [960×600](feedback/hud-flight-960.png),
[1440×900](feedback/hud-flight-1440.png) and
[1920×1080](feedback/hud-flight-1920.png), plus
[contextual alerts](feedback/hud-alerts-960.png),
[station actions](feedback/hud-station-960.png) and
[radiation](feedback/hud-radiation-960.png).
The sector overview shares the graphite surfaces, amber headings and waypoint
ring, with a muted grid and the existing contact colors. Native map screenshots:
[960×600](feedback/hud-map-960.png),
[1440×900](feedback/hud-map-1440.png) and
[1920×1080](feedback/hud-map-1920.png).
`tests/hud_playthrough.gd` checks resizing, card alignment and separation,
caption displacement, native radar/map clicks, active-only autopilot and current
fire bindings/blockers. Its screenshots include illustrative contract/alert
states with simulation frozen; dedicated-server and contract tests separately
check authority and payouts. Run with a renderer for visual captures; both
check runners include its headless checks.

## Sector environment

The environment takes composition cues from classic planet and nebula maps,
adapted to full 3D flight. Original Blender assets replace the smooth placeholder
rocks and station. Distant freighter wrecks and an asteroid belt provide parallax
beyond the safe sector; they have no services, loot or collision. Inside each sector, the industrial sites, wrecks and asteroid
clusters have solid surfaces. Fly down the central axis of a facility to pass
through it. Watch for patrols near remote signals as well as the gates.

See [sector assets and regeneration](../assets/sector/README.md) and
[environment validation](sector-art/README.md) for screenshots and checks.
Blender is only required to regenerate assets, not to run, build or deploy the game.

## Navigation and radiation

Five sectors are open from the start. Fly from **M1 / Outpost 01** to
**M2 / Outer Patrol**. From there you can reach both **M3 / Debris Fields**
and **M4 / Frontier**, which also connect to each other. The Frontier has the
only gate to **M5 / Last Light**. Every route works in both directions.
M2 has Skirmishers and Raiders, M3 Marauders and Wardens, and M4 Ravagers
and Overlords. Last Light is the hardest connected sector.

On arrival in Last Light, the Orchard lies straight ahead. The central lane
is clear for cruise. Two Needles sweep past your flanks on either side of
the approach. Grafters guard the lifeboat racks. Keep hitting a Grafter once
its shield breaks to slow its attacks. Below the keel, the Custodian opens
its blades and turns amber two seconds before a three-shot burst. Boost
beyond 270 m or get behind cover to interrupt it.

Press **M**, then **Connected maps**, to see the network, your current map, your
objective and the threat in each sector. An open galaxy gate appears below M1.
Click another map to select the next gate on its route. Fly within **50 m** of
the labeled ring and press **J** to jump (rebindable in Settings). Gates have a
75 m protected zone and a two-second jump cooldown. Travel keeps ship health,
boost energy, ammunition, cargo and progression, and clears movement and combat
intent. Station services, rescue, reconnect and quitting to the station menu
return to M1. Each map has its own local radar, alien roster, resource boxes and
radiation boundary.

Review captures: [connections at 960 × 600](feedback/connected-map-network.png),
[local gate contacts](feedback/connected-map-local.png),
[home travel gate](feedback/connected-map-gate.png).

Each connected sector has an **8 km safe diameter**. Galaxy Gate arenas
retain their 2.4 km safe diameter. You can fly beyond the boundary at your own risk.
The upper-right radar follows your ship: forward is up, left/right match your
steering, and small arrows show contacts above or below. Green marks Outpost 01,
cyan marks other pilots, and aliens use their type colors. An amber ring identifies
your destination on the local radar. Use **− / +** to change range from 250 m to 8 km.
Press **M** or click Map for the navigation page. Rings around your ship mark
distances from you, the amber ring is the sector's flight limit, and a line leads
from your ship to the waypoint. Contacts that would cover each other are drawn
apart, with a short line to a dot at their true position. Click a contact or its row to select a destination. Markers, names and height lines are clickable directly
on the map and highlight under the pointer. Hold left mouse and drag to rotate
horizontally or vertically; a short click selects instead of rotating. Right-mouse
drag also rotates. **Mouse wheel** zooms around the cursor, from 0.6× to
3×. **Reset view** restores rotation and zoom.
Choosing an alien also selects it for combat. Choosing the outpost or another
pilot clears the combat target. M or Esc returns to flight. Multiplayer keeps
running while the overview is open.

### Dodging attacks

An amber glow and a rising tone mean an alien is winding up. When it turns red
and pings twice, the shot's direction is fixed and drawn as a line. Leave that
line before the shot arrives:

- **Charge** (Scouts and other fast ships): break sideways.
- **Lance** (Sentinels and other gunships): change course. Reversing your strafe works well.
- **Fan** (Heavies and other large ships): climb or dive with Q/E. The bolts spread sideways.

Press **X** (R3 on a controller) for an evasive burst along the direction you are strafing or climbing,
or to starboard if you aren't. It costs 25 boost energy and is ready again after
2.5 seconds. The small arc under the aim point shows when. You can rebind it in
Settings. Rocks and structures stop these attacks, and a ship that charges into
one is stunned. Holding still, flying straight or circling steadily gets you hit,
and distance alone no longer keeps you safe.

### Cruise and autopilot

Hold **V** with thrust to engage the cruise drive. Release it to brake.
Cruise is unavailable in gate arenas, during automatic fire and for five seconds
after combat. Let the ship slow back to normal speed before firing.

Press **P** to fly to the selected contact, including signals and mission sites. A small
**Autopilot enabled** label below the top-right radar appears while active.
P can be rebound in Settings. Clear
travel follows the shortest straight 3D route; obstacles use the shortest route
through sampled detour points, an approximation around the actual colliders.
Autopilot engages cruise on long clear legs. It aims for 20 m from ships and
survey sites, 5 m from story objectives and 50 m from the outpost, within service range. It follows moving contacts without enabling
automatic fire or boost. Press P again, move or steer manually, change targets,
or open a menu to cancel. Target loss, rescue and disconnect also cancel it.
Radiation guidance takes priority until re-entry. A blocked route stops autopilot
with a message.

Blocked-route searches run across frames with a soft 1.5 ms planning budget and a
64-work-unit limit per tick. The ship brakes while planning. Only direct blockers
initially generate detour points; the graph expands to include any candidates
that could shorten the route, with a full-graph fallback if needed. Visibility
checks use obstacle bounds and cache both edge directions during each search.
Clear routes still start immediately. Clearance and arrival distances are unchanged.

`tests/autopilot_test.gd` exercises direct and vertical travel, braking, real
asteroid detours, moving destinations, station arrival, cancellation and normal
authoritative ENet movement. Both check runners include it. Run with a renderer
to exercise the keyboard toggle and status label, and save 960 x 600 and 1440 x 900
captures under `build/validation`.
Use `-- --planning-only` for the geometry regressions and timing diagnostics:
total planning time, frame-slice peak, candidate counts and visibility cache hits.
These checks compare reduced graphs with full graphs and cover disconnected-route
fallback and cache reuse. The full fixture also checks pending-plan cancellation
and moving contacts during planning.

The destination compass shows where to turn, distance and relative height.
Center its dot to face the destination; a hollow dot means it is behind you.
Radiation temporarily replaces your destination with the nearest safe return
point, then restores your choice when you re-enter. Alien homes are
randomized across the sphere at server startup and each respawn, retaining two
Scouts, two Sentinels and one Heavy.

The HUD warns within 120 m of the edge. Outside, an alert, red screen pulse and
border warn of **radiation**, and a return marker points to the nearest safe
space. Damage grows the longer you stay outside, using normal shields, hull and
rescue. Returning inside immediately resets exposure. Opening multiplayer menus
does not stop damage. Radiation currently starts at 1% of maximum hull per second,
increasing by 0.5 percentage points each second; these rates need playtesting.

Map size targets roughly **20–45 s across** with representative engine fittings,
using the reachable speeds in [ship PR 34](https://github.com/Timerk/Dorbit/pull/34).
It is not a hard travel-time limit: slower/empty hulls take longer, engine-heavy
fittings can be faster, and boost/acceleration affect the trip. See
[the game plan](../GAME_PLAN.md#sector-size-radiation-and-3d-navigation) for examples.
The ship roster from PR 34 is included. Use matching client and server builds. See [Current compatibility](../README.md#current-compatibility).

Review the [960×600 radar and guidance](feedback/map-navigation-960.png),
[1440×900 layout](feedback/map-navigation-1440.png) and
[sector overview](feedback/map-overview-960.png),
[rotated view](feedback/map-overview-rotated-960.png) and
[zoomed view](feedback/map-overview-zoom-960.png), plus the
[radiation alert](feedback/map-radiation.png).
The map integration fixture (`tests/map_layout_test.gd`) checks 100 random homes,
respawn and late-join replication, every boundary axis, increasing authoritative
damage, re-entry, rescue, menu behavior and packet budgets over ENet. The flight
replay (`tests/map_layout_playthrough.gd`) crosses the edge through actual flight,
turns back to safety and checks ship-relative guidance, keyboard/menu behavior,
real mouse range/contact selection, rescue cleanup and both layouts with a renderer.
Both check runners include these fixtures. The single-encounter network combat
test keeps unrelated aliens away from its scripted encounter so random spawning
cannot alter damage and repair expectations. Human travel, encounter-density and
radiation tuning remain pending; Linux execution is left to PR CI.

## Story prologue: Operation Foothold

Every pilot, including existing ones, starts a personal ten-step prologue that teaches the game through Outpost 01's first operations. Commander Vance, Chief Engineer Brell and Dr. Sato brief each step in an incoming-transmission box below the flight card, with each speaker's portrait beside their lines, which shows the current step, objective and a hint using your bindings. Positional steps show a holographic objective in space: waypoints and the recorder use a camera-facing gate that fades as you fly through it, scans use a gridded field that fills as the scan progresses, and a tall beam marks distant sites after the launch rendezvous. A short burst marks each completed site. Short **Controls** cards introduce new actions as they become available. Each card closes after use or 12 seconds of flight. Move or hide it like any other panel in the HUD editor (Ctrl + Alt). Each site is also a selectable contact on the sector map, so **M** and **P** fly you there.

In **First Contact** and **Field Test**, Scouts approach one at a time in M1.
Leave station protection and drop out of cruise to engage them. Watch ahead
for the first contact and use the radar if it approaches from the side.
Regular patrol kills count too.

| Step | Objective | Reward |
| --- | --- | --- |
| Comms Check / Survey Run | Fly to two waypoints | 300 / 500 CR |
| Ring Scan | Stay inside the scan field for 5 s | 800 CR |
| First Contact / Heavier Resistance | Destroy 2 Scouts, then a Sentinel | 1,200 / 2,500 CR |
| Black Box | Fly into the garrison flight recorder | 1,500 CR + 1 RP |
| Field Salvage | Collect 10 resource units from fresh loot | 1,500 CR |
| Beacon Parts | Deliver 5 Cinderite at the Quests board | 2,000 CR |
| Light the Beacon | Hold near the relay dish for 6 s until its lights turn green | 2,000 CR |
| Standing Orders | Hold any hunting contract | 5,000 CR + 3 RP |

Press **C** and choose **Story** to read briefings, review completed steps, deliver cargo or skip either introductory chapter. Skipping asks for a second press and pays that chapter's remaining step rewards. Kills count with the hunting-contract contribution rules; scans restart when you leave the field; the recorder and the lit beacon are personal. Skipping works anywhere; deliveries are handed in at Outpost 01. The server saves each step and its reward together in the equipment record, using save schema 8. Use matching client and server builds. Run `res://tests/story_test.gd` for the full authenticated playthrough, and run it with a renderer to capture `build/validation/story-*.png`. Review the [flight card and transmission](feedback/story-flight.png), the [waypoint gate](feedback/story-objective-gate.png), the [scan field](feedback/story-objective-field.png), the [controls pop-up](feedback/story-controls.png) and the [Story tab](feedback/story-board.png). Run `res://tests/objective_art_preview.gd` with a renderer to capture every objective visual under `build/validation/objective-review`. Sites, quantities and rewards need playtesting.

## Story chapter 1: Operation Groundwork

The prologue hands over to a six-step chapter that explains Foundry and research. Pilots who already finished or skipped the prologue start here.

| Step | Objective | Reward |
| --- | --- | --- |
| Industry Online | Start a Basic module upgrade in Foundry (**Esc > Foundry**) | 1,000 CR + Emberglass x50, Jadesteel x50 in Foundry |
| Countermeasures | Learn any research level (**Esc > Research**) | 2,000 CR + 1 RP |
| Field Test | Destroy 3 Scouts outside station protection in M1 | 2,500 CR |
| Raw Supply | Start an ore collector upgrade once Basic allows it | 1,500 CR |
| Supply Line | Send a Foundry shipment to your ship from Transport | 1,500 CR |
| Shield Samples | Destroy a Sentinel | 3,000 CR + 2 RP |

The granted stock covers a first research level, which also costs one of the prologue's research points. Foundry and research steps complete with the command that satisfies them, and the Foundry or Research confirmation names the finished step. Contact transmissions wait while a menu is open. The Story tab lists each chapter under its own heading and offers the skip option through Groundwork. Rewards and dialogue need playtesting.

## Reclamation and surveys

**C > Story** continues from Groundwork with 48 missions across eight chapters.
The [briefing board](sector-art/mission-briefing.jpg) opens at your current
mission. Select a completed row to reread the transmission and its closing line.
Existing pilots resume at their saved step. The new chapters require playing each
mission. All five sectors are open from the start, including for pilots just
joining an advanced server.

Vance, Brell, Sato and Vale speak over the radio while you fly. Open a menu to
pause a briefing, then return to flight to hear the rest. An interceptor
warning can interrupt the speaker. Your controls and mission timers keep
working during dialogue. Read the transmission for rewards and key bindings.

* **C > Story > Listen** replays the selected briefing. Completed missions
  include the closing message. Choose **Stop** to end a replay.
* New field logs and lost memories play when you recover them. Press **N**,
  select a recovered entry and choose **Listen** to hear it again.
* **Settings > Audio > Story dialogue** changes the voice volume. Set it to
  zero for text only. The effects slider controls scan and waypoint sounds.

Watch for a radio warning on approach. At some sites, activating equipment or
closing on a rescue draws one or two interceptors. You can fight, have a friend
cover you or push through under fire. Hits alone won't break a scan. Stay in
range and keep your nose on AIM when required. For a rescue, keep moving with
the capsule. If you break off to fight, return to restart the transfer.
Interceptors share normal bounties and loot rules. They withdraw when they
lose contact. Silent listening missions don't call in reinforcements.

| Chapter | Destination | What to look for |
| --- | --- | --- |
| 2 · Silent Frequencies | M1 · Aegis Array | A severed defense ring still receiving a colony broadcast |
| 3 · The Harvest | M2 · Kepler Excavation | Mining machinery working a seam the human crews avoided |
| 4 · Ghost Fleet | M3 · Ashfall Shipyards | An empty berth and a disputed launch record |
| 5 · The Choir | M4 · Meridian Relay | A human signal inside an alien transmission |
| 6 · The Counterattack | Across the network | The cost of answering the signal |
| 7 · Passenger Twenty | M1 to M5 | A missing name on the evacuation manifest |
| 8 · The Orchard | M5 · Last Light | An ark that locked its own hatches |
| 9 · First Rain | M4 and M5 | A tug full of comet ice and one call home |

Pilots who finished **Clear to Depart** resume with **Night Shift**. On a
speed run, hold forward thrust through the gold rings. Boost or engage
cruise if your ship falls short of the speed on the mission card. You keep
every successful crossing.

Before you leave the Outpost in a larger ship, check your hull. Changing
ships keeps your current hit points. Repair near the station to fill the
extra capacity. In **Yellow Flag**, release cruise after the fifth collar
and turn toward the quarantine float. Match its sideways motion and stay
within 45 m for seven seconds. Watch for a Needle on the approach.

For the last call, stop in the field and hold
your nose on **Private** or **Public** for six seconds without firing.
Turning away resets the timer. Your choice stays in the completed mission.

On approach, look for the open ring of [Aegis Array](sector-art/aegis-array.webp),
the twin rock clamps of [Kepler Excavation](sector-art/kepler-excavation.webp),
the cranes below the flight path at [Ashfall Shipyards](sector-art/ashfall-shipyards.webp)
and the paired violet cores of [Meridian Relay](sector-art/meridian-relay.webp).
These flight views show the four original facilities after restoration.

Fly through route markers in order. When a rescue pod drifts, match its movement
to stay in the scan field. For alignment, turn the nose toward **AIM**. For silent
reconnaissance, stop firing and slow to 3 m/s or less. Leaving the field or losing
alignment interrupts a scan.

**N** opens the [discovery journal](sector-art/discovery-journal.webp) in flight. Choose the first unidentified signal,
set a waypoint and press **P**. Hold inside the violet field for three seconds
within 42 m. The journal and flight prompt tell you whether to brake to 15 m/s,
aim at the source or drift quietly. Each of the 20 personal records pays credits
and 1 RP, with a second RP for the last record in each sector. One record can
point to the next. You can also find signals out of order by passing within
680 m, or 1,050 m when Aegis is operational.

**Return Address** is an optional investigation. After two records in a
sector, choose **Trace a lost memory**. Autopilot takes you to the search
area. Check the clue, watch the distance readout and fly through the spinning
gold fragments within 20 m. You can also stumble on them before you have
a clue. Each of the five memories grants credits, 2 RP and a permanent
5% reduction in Engineering credit fees, up to 25%. The discount belongs to
the pilot and leaves material costs unchanged.

**Rebuilding is shared.** Chapters 2 through 5 each restore a facility.
Watch its machinery and the matching hardware on Outpost 01 change.
Chapters 8 and 9 restore the Orchard's local relay.
When online, press **L** within 65 m of the facility or local beacon to jump
between them out of combat. Use **J** for the separate gates between sectors.
Each pilot keeps their own story, discoveries and rewards.

After all four local discoveries and commissioning, select the facility in the
journal to plot a repeatable assignment. Sample two sites and return to the hub.
A full circuit pays 1 RP and 12,000 to 60,000 CR. Kepler, Ashfall, Meridian and the Orchard also
send refined stock to the Foundry up to available capacity. Every second circuit
completed across the server jams that facility. Any pilot can restore service
and earn a reward by holding within 42 m of its local beacon at 15 m/s or less
for three seconds. Construction and personal progress survive interruptions.

## Station assaults

Once a server's Aegis hub is running, an alien fleet attacks Outpost 01 about once
an hour. Pilots who finished Chapter 1 are called to defend it; newer pilots can
carry on, because attackers leave them alone unless they shoot first.

1. **Warning.** A three-minute countdown appears in flight, on the station console
   and on other maps. Resupply, then launch. Red chevrons mark the first approach.
2. **Waves.** Aliens go for three defense emitters outside the outpost, named
   Alpha, Bravo and Charlie. Emitters under attack are red on the status plate.
   Scouts hunt pilots while Sentinels and Heavies fire at the emitters. Shooting
   an attacker draws its fire away from the emitter.
3. **Harbinger.** Bring down the crimson command ship's shield, destroy the drones
   that feed its barrier, then attack its exposed hull.
4. **Aftermath.** Winning pays up to 60,000 CR, 4 RP and 5,000 Pulse IV, depending
   on the waves you helped to clear. The last hit doesn't matter.

If all three emitters fall, the outpost's local relay is jammed for ten minutes.
Hold within 70 m of each wreck for six seconds to repair it sooner. The station,
its services and your progress are never damaged. More nearby pilots bring
bigger waves, up to five. Reconnecting keeps your contribution.

On preview servers, allowed pilots can choose **Preview: start a station assault**
on the Galaxy Gates page. `tests/station_assault_test.gd` covers the rules, and
`tests/assault_playthrough.gd` flies a whole assault for screenshots.

## Roll Call side quests

At Outpost 01, open **Quests → Side quests** and track any of the three cases.
Each tells part of the story of a missing night shift. You can play them in
any order, even during the prologue. The tracked case takes the Operations
card and adds turquoise markers to your flight display. The campaign and
your hunts keep progressing. Pause or switch cases anywhere; choose outcomes at Outpost 01.

The briefing plays when you return to flight. On the **Side quests** tab,
choose **Listen** to hear the message on screen or **Flight log** to replay
the signals you’ve recovered in that case. **Stop** ends a replay. After
all three decisions, the last entry follows the selected outcome. The
**Story dialogue** volume applies to these recordings too.

* **One Breath Left** starts in M1. Stop near the transponder, then follow
  the pulse. Range and direction work with sound off. Port means left and
  starboard means right. Once you get a lock, hold within 32 m of the boat
  at 10 m/s or less for four seconds.
* **The Graveyard Shift** starts beyond the M1 arrival gate in M2. Fly through
  the lit ring at 50 m/s or faster. Give yourself room to accelerate with
  boost. You can cross a missed ring from either side.
* **The Empty Choir** takes you to M3. Use the rhyme to work out the order
  of the bells. Slow to 10 m/s within 36 m to sound one. A hollow note
  leaves the notes you already found intact.

Each checkpoint saves automatically. Return to **Quests → Side quests** at
Outpost 01 for the debrief. Each outcome pays a different mix of credits
and research points. Select the same outcome twice to confirm it permanently.
Revisit a resolved case to read the aftermath. Return to the yard in M3 to
see what became of the bells. Resolve all three to unlock the final entry.

## Hunting contracts

Press **C** at Outpost 01 to choose from twelve repeatable hunts. You can
carry three different hunts at once. The board shows the sector, target,
credit reward and research points for each. The final qualifying kill pays
the reward in flight and frees the slot. C or Esc returns to flight.

Accept or abandon hunts anywhere while your ship is alive. Each eligible contributor earns a full kill of matching progress after acceptance, separately from split kill credits. Death preserves progress. Abandonment costs nothing and removes only the selected hunt. Completed or abandoned offers can be accepted again. Counts and rewards need playtesting.

Contracts and their accepted terms are saved with the pilot. Kill progress, credit shares, automatic rewards and cleared runs commit together. Completed runs cannot pay twice. A wallet too close to the credit cap keeps the whole reward pending and pays automatically after credits are spent. Existing version-1 ledgers without contracts load with no active hunts; legacy single-contract saves retain their run and progress, and completed legacy hunts pay automatically on connection. Malformed contract data stops startup for recovery. Updated saves use the `contracts` collection; use matching client and server builds and back up saves before upgrading. Older single-contract builds cannot read the new progression correctly.

## Station equipment

Press **B** anywhere to open the shop. Purchases go into inventory. Every menu works in flight; only fitting or removing equipment and switching ships need Outpost 01: within 120 m, moving at most 8 m/s and five seconds clear of damage. Your ship stays vulnerable while you browse. Press **I** for ship equipment, with the active hull's model preview and owned-ship selector on the left, its laser, shared generator and reserved extra slots in the middle, and scrollable inventory on the right. Drag an item into a compatible empty slot to equip it, or from a slot back into inventory to remove it for free. Shields and engines share generator slots. Remove an installed item before replacing it. You can also select an item and click an empty slot, or use Tab and Enter with the slot and removal controls. The screen previews resulting stats and explains blocked actions. The server keeps running while it is open.

B, I and C switch between Shop, Hangar and Quests in the shared sidebar. Only one page is visible at a time; Esc resumes flight and F7 opens Connection. The flight pause popup stays hidden while browsing menus.

The shop has category tabs, a scrollable item grid, a large item preview and a purchase summary. Browse Weapons, Generators, Shields or Engines, select a card, then type a quantity or use **+ / −** to change it by one. Use BUY to purchase the selected 1–999 copies into storage. The summary shows the total cost and remaining balance; insufficient funds reject the entire batch. Selecting another item resets the quantity to one. The core catalog shows five lasers, seven shields and six engines. Tern V and Ward IV show their stats and are awarded through gate victories. Ships lists all twelve modeled hulls with their stats, credit prices and ownership. Buy ship delivers an empty hull to the hangar. Choose it in the Hangar and press ACTIVATE at the station; fittings and cargo stay with their hulls, and switching does not repair or refill them. Each model can be owned once, including the free Pinhole; the starter Waymark counts as already owned. See [playable ships](ships.md) for the roster and prices. The summary shows owned copies, the price, the remaining balance and any purchase blocker. Purchases do not equip items or change ship stats.

See the [original catalog review captures](implementation-history.md#catalog-review-captures) at 960 x 600. The shop test covers category filters, catalog scrolling, real mouse card selection, B/I/C navigation, authenticated purchases, double-click blocking, ownership updates, insufficient funds, station restrictions and layout with preview tools at 960 x 600 and 1440 x 900. It runs in both standard check commands. To capture fresh shop screenshots, run Godot with `--path . --script res://tests/shop_test.gd` in a rendered window.

[Review the equipment screen at 960 x 600](feedback/rebalance-equipment.png) and [the lower generator and extra slots](feedback/rebalance-extra-slots.png). Open Hangar in the docked main menu to prepare equipment before Start, or press I during flight. Change equipment near the station. Inventory groups weapons, shield generators, speed generators and extras in that order. Choose All equipment or a category in the inventory filter. Shift + left click equips a stored item into the first compatible empty slot on the active ship; full slots leave the item in inventory with an explanation. Shields and speed generators share the generator slots. [Extras](#extras) go in the dedicated extra slots. Back and Esc return to the docked overview without launching; Start keeps the prepared fitting.

The equipment test drives Godot's mouse drag routing through authenticated RPCs for install and removal, rejects incompatible and occupied slots, and checks ordinary clicks, docked Shift-click fitting, rapid-click and pending-request blocking, station restrictions and persistence. It also checks Hangar navigation, Back/Esc, filter retention and launch with the prepared fitting. Presentation fixtures check grouping across the expanded equipment catalog, every category filter, selection clearing, scrolling with 31 and 39 stored items, and flight/docked layouts at 960 x 600 and 1440 x 900 with Start accessible. Review the [docked grouped inventory](feedback/inventory-category-groups.png) and [shield filter](feedback/inventory-category-filter.png). Run `res://tests/equipment_test.gd` with a renderer to capture fresh views under `build/validation`.

The Waymark has 116,000 hull. New pilots start with Tern I, Ward I and the original Ion engine installed: 65 laser damage, 1,000 shield capacity at 40% absorption, and +8 m/s cruise and boost speed. The Waymark has 33 m/s base cruise, 75 m/s base boost and 400 cargo units, giving 41/83 m/s with its starter engine. Existing starter items and purchased Ion engines retain their fitting and bonuses; Ion engines are no longer sold. Tern I costs 10,000 CR and Ward I costs 8,000 CR. Vector engines add +2/+3/+4/+5/+7/+10 m/s. Tern III costs 500,000 CR, Tern IV and Ward VI are 1,000,000 CR each, Ward V is 250,000 CR, and Vector V and VI are 100,000 and 200,000 CR. See the complete [equipment catalog](../GAME_PLAN.md#equipment-catalog).

Tern IV adds 175 base damage and 15% more for that laser against aliens (201.25 total) per installed copy. Its bonus never multiplies other lasers. Ward Flux adds 3,200 shield, 70% absorption and +6.25% regeneration; its regeneration bonuses add together and multiply normal shield recovery after the existing six-second delay. Shield capacity adds, while absorption is weighted by each generator's capacity. Current fitting and installation previews show these special bonuses. Fitting changes do not repair or refill your ship. Inventory and fittings survive rescue, reconnects and restart. Equipment purchases need a persistent server: the dedicated server, or offline mode's in-process one. Reference prices need human progression playtesting with the existing rewards.

## Quickslots

The flight bar has **ten customizable slots**, bound to **1 through 0** by default.
Default assignments are Pulse I, Pulse II, Pulse III, Pulse IV, Kite I, Rook S, single-rocket fire,
launcher load/fire, unload and one empty slot. Keys belong to slot positions
and can be rebound in Settings > Controls. Ammo slots select ammunition;
**Space** toggles laser fire and **F/G** retain their dedicated rocket actions.

Click **+** to open the Lasers, Rockets, Launcher and Extras picker without
stopping flight or firing. Drag an item into a slot, drag between slots to swap,
or click a slot then a picker item to assign it. With no slot selected, clicking
a picker item uses it directly. **Clear slot** removes an assignment; **Reset
slots** restores defaults. Choose horizontal or vertical orientation. Closing
the picker finishes customization. Ctrl + Alt separately edits HUD placement
and stops local input while open.

A new pilot's untouched bar shows only its usable slots until the Heavier
Resistance step; see [Flight HUD](#flight-hud).

Assignments and orientation persist on this device in `user://quickslots.cfg`.
HUD layout reset does not clear assignments. Empty or unavailable actions remain
disabled; Extras is empty until usable extras are implemented. See
[quickslot controls, integration and validation](quickslots.md) for details
and current screenshots.

## Engineering

At Outpost 01, open **Hangar > Engineering** and select an installed or stored
laser, shield or engine. Choose **Plan ranks** and select any future rank
through +10, including locked ranks. Compare what each path adds to the item.
**Total cost** covers every step from your current rank. **Missing** shows
how many credits and materials you still need.

Open **Details** for exact stats, holdings and Foundry recipes. Fitted copies
show their effect on the whole ship. Stored copies affect only the item until
you fit it. **Summary** returns to the same rank. **Back to gear** returns to
the slots and inventory.

Run the matching refineries in Foundry and leave the materials in storage.
Each lost memory cuts credit fees by 5% up to 20%, with rounding at each step.

The left card always quotes **one level**. Choose the path there and check the
rank and specialization on **Upgrade**. The first purchase permanently sets
that copy's path. Planning spends nothing and never changes the choice.

| Equipment | First choice | Second choice |
| --- | --- | --- |
| Laser | Power increases general damage | Hunter adds damage against aliens |
| Shield | Capacity stores more charge | Recovery improves regeneration |
| Engine | Cruise improves normal and boost speeds | Sprint adds more speed during boost |

Every purchase guarantees one level up to +10. Pay with credits, Emberglass and
Jadesteel from Foundry storage. Sunsteel joins the cost at +4 and Violetite at +6.
Archive three different survey sites to unlock purchases from +6 onward.
The level and specialization follow the item through refitting, storage and
trading. Trading for an upgraded copy does not transfer its owner's discoveries.

## Extras

Buy the seven utilities under **Shop > Extras**, then fit them in **Hangar**.
Mender I and Mender II repair hull outside combat; Watchdog starts a fitted robot
automatically. Stowaway doubles cargo capacity. Junction Slot Expander adds two extra slots
while occupying one base slot. Each ship can fit one utility per type, with
Mender I and Mender II sharing the repair type.

Away from Outpost 01, press **R** (the rebindable Repair action)
to start a fitted robot after five seconds outside combat, including while moving.
Incoming damage or firing interrupts it. Station repairs retain their paid instant behavior.
Open quickslot editing with **+**, then click a fitted CPU in the Extras picker
or its assigned bar slot to toggle **ON/OFF**. Unfitted CPUs show **UNFITTED**;
pending changes show **WAIT**. Ammunition spending and generator resource use
default off; choose Pulse I, II or III for the buyer in the quickslot Extras menu. It purchases
10,000 rounds below 1,000 remaining at ordinary ammo prices. The Regulator
consumes one best available resource when a shield/engine boost expires and
preserves existing reserves. Both require a launched living ship.

Removing Junction Slot Expander returns equipment from its added slots to inventory. Cargo
capacity removal is blocked until excess cargo is sold. Items and settings persist
with the pilot. Use matching client and server builds. See
[the agreed mechanics and prices](../GAME_PLAN.md#extras-equipment) and
[generated artwork and prompts](../assets/ui/extras/README.md).

Run `tests/extras_test.gd` with Godot to validate authenticated purchases, fitting,
repair interruption, automatic supplies and reload. A rendered run captures shop,
hangar and repair HUD screenshots under `build/validation/extras-*.png`.

## Laser ammunition

Select laser ammo through a quickslot (**1 / 2 / 3 / 4** by default) or the picker.
Pulse I uses fitted laser damage; Pulse II, Pulse III and Pulse IV apply 2x, 3x and 4x damage, including
laser bonuses against aliens. Each fitted laser on the active ship consumes one
round per successful volley. For example, four fitted lasers consume four rounds.
Blocked shots use none, and insufficient rounds for the whole volley stop fire.
The destination tracker can be moved in HUD placement mode.

The HUD and shop use generated metallic energy-cartridge artwork. Pilot lasers
match their icons: ice-blue Pulse I, cyan Pulse II, amber Pulse III and violet Pulse IV; aliens fire red.
Each network shot carries its firing ammo type so observers see the same color.
See the [ImageGen prompts](ammo-art/generation-prompts.md) for the asset source.

Each new pilot receives **10,000 Pulse I shots**. Ammo is shared across owned ships and
survives rescue, reconnects and server restart. In **Shop > Ammo**, Pulse I, II and III cost
**10 / 50 / 100 credits per 100 shots**, as confirmed by the user. The quantity
field buys batches of 100, up to 10,000 batches / 1,000,000 rounds per order.
Pulse IV is awarded through gate victories. Station purchase restrictions and duplicate protection apply.

Current saves use schema **8**; migration grants missing starter ammo once.
Back up the entire data directory before updating; older servers cannot read the current schema 8. Consumption
is committed before each volley, and a failed save stops progression. Client and
server need matching builds. Run `res://tests/ammo_test.gd` headlessly or with a
renderer to check purchases, multipliers, inventory recovery and HUD interactions;
rendered runs save shop and flight views under `build/validation/ammo-*.png`.

## Manual rockets and launchers

Manual rockets share the flight quickslot bar with lasers. Select rocket ammunition,
then press **F** (or use the single-rocket quickslot) with an alien selected and in range.
**G** loads an empty equipped Rook launcher; press it again to fire the loaded
volley. Loading needs no target. **Unload** returns reserved rounds to availability.
F/G can be rebound in Settings. Lasers continue independently. Rocket Turbo and
automatic rocket firing are deferred.

Buy rocket batches under Shop > Ammo and Rook I and Rook II under Weapons, then fit the
launcher in Hangar's launcher slot. Balance settings are in `scripts/ammunition.gd` and
`scripts/rocket_weapons.gd`; see [the game plan](../GAME_PLAN.md#manual-single-rockets-and-launchers).
Use matching client and server builds and save schema 8. Back up server data before upgrading; older servers need the previous
ledger for rollback. New/migrated pilots receive 100 Kite I once.

Run `tests/rocket_test.gd` with Godot (headless for authoritative checks, rendered
for UI captures). It exercises actual authenticated ENet intentions, purchases,
reservations, independent weapons, deterministic hits/misses and replay protection.

## Player trading

From anywhere, open **Hangar > Player trade**, choose an available pilot and send
an invitation. The other pilot opens the same window and accepts. Select stored
equipment and a credit amount, then press **Update offer**. Both pilots must
confirm the displayed offers to finish. An offer can contain up to twelve items;
one-sided gifts are allowed. Remove fitted equipment before trading it.

Updating an offer clears both confirmations. Closing the window, disconnecting,
losing a ship or changing an inventory cancels the trade. Idle
trades expire after two minutes. The server saves both sides together, including
item settings; completed trades survive restart. Cargo, ammunition and ships
cannot be included. Use matching client and server builds.

[Trade window at 960 x 600](feedback/player-trade.png).

## Resource cargo and selling

Destroyed Scouts, Sentinels and Heavies leave glowing resource boxes. Fly within 12 m to collect them automatically. The Waymark holds 400 units, with one unit per resource; other hulls use their catalog capacities in the [ship catalog](ships.md). A full hold leaves loot in space; partial pickups take valuable resources first. Boxes are shared, with the nearest living ship collecting first, and expire after three minutes. The server keeps at most 64 boxes.

Press B and select **Trade raw materials**. Eight ore cards show the resource images, unit prices, held quantities and sale totals. Use minus/plus or type a quantity, then choose **SELL** to sell that amount; **Sell all cargo** sells the entire hold. Sales work anywhere while your ship is alive. Resource value increases in this order: Cinderite, Frostspar, Limespar, Emberglass, Jadesteel, Chalksalt, Sunsteel, Violetite. Provisional prices are 10, 20, 40, 80, 160, 200, 320 and 640 CR per unit. Stronger aliens drop larger quantities and higher resource tiers. Full drop tables are in [GAME_PLAN.md](../GAME_PLAN.md#enemy-resources-cargo-and-station-sales).

Cargo belongs to each owned ship and survives death, reconnects and restarts. Collected cargo and sale credits are server-owned saves. Uncollected boxes remain session state. Foundry shipments can overfill their dispatch ship if cargo fills during transit; collection then waits for free space. Real Chalksalt is an eighth collectible and saleable mineral, with a custom development price of 200 CR and Heavy drops of 1–3 units. Save versions 1–7 migrate to schema 8; preserve a pre-migration backup when deploying. Credential rotation with `tools/pilots.py` retains cargo and industry.

`res://tests/resources_test.gd` checks actual ENet kills, replicated and late-join loot, two-pilot pickup conservation, full and partial holds, client authority, station restrictions, per-resource and sell-all actions, duplicate sales, restart recovery, wallet limits, expiry and failed writes. Run it headlessly or with the renderer to capture the cargo panel and resource boxes at 960 x 600 under `build/validation`. Windows and Linux check scripts include it. Operator-tool tests cover cargo-preserving migration and credential rotation, and reject corrupted cargo without altering the ledger.

Review captures show the [full cargo panel](feedback/resources-full-hold.png), [confirmed sale](feedback/resources-sold.png) and [resource box in space](feedback/resources-in-space.png) (captured before the HUD marker and caption were removed). Prices and capacities still need human balance playtesting.

## Foundry production forecast

Open **Foundry > 24h forecast** to compare current stock, net change and
projected stock. Each trend shows hourly stock relative to its own peak.
**Low** means there will be too little for a batch. **Empty** means zero.
Select any part of a row to see the suggested action and follow the recipe.

Open **Details** for production, consumption and exact forecast times.
**First full** includes hitting capacity before refining
in the same minute. **First empty** uses stock after refining. **Now** means
the bin already meets that condition and a dash means no crossing in 24 hours.

Follow **Inputs** or **Feeds**
by click or Tab and Enter. Quantities are per unit of output. Sunsteel uses
virtual Catalyst first, then stored Chalksalt. **Back to modules** returns to
the same controls. Planning never places an order.

Estimates include pending upgrades and robot replacements and assume no new
orders. The snapshot omits fractional progress and the shared Frostspar tie
turn. The estimate starts the current minute with zero carry, the default tie
turn and current settings. Actual amounts and timings can differ.

## Refining and resource upgrades

Open **Refining** in the shared menu anywhere in the sector. Refining uses the
active ship's cargo and works while moving or recently hit. Its **Refining** tab shows
the ore recipe tree; select Emberglass, Jadesteel or Sunsteel, choose an amount and
confirm. Emberglass uses 20 Cinderite + 10 Frostspar; Jadesteel uses 10 Frostspar +
20 Limespar; Sunsteel uses 10 Emberglass + 10 Jadesteel without Chalksalt. Violetite is
produced in Foundry, not ship refining; Violetite in cargo can boost equipment.

Missing intermediates are refined automatically: existing Emberglass and Jadesteel
are used first, then only their shortfall is made from raw ores. The preview shows
the actual cargo cost and automatic steps; Max includes shared Frostspar costs.
One Sunsteel from raw ores uses 200 each of Cinderite, Frostspar and Limespar.
The complete batch saves together, with no partial spending on shortages or failure.

The **Update** tab retains Outpost 01 service restrictions and has a resource bar
above illustrated equipment cards. Drag a
held resource onto lasers, shields or engines, then choose an amount and confirm
on the right. Selecting both cards also works without dragging. Compatible drop
targets highlight; a drop never spends cargo by itself. Each equipment card's
bottom-left square shows its currently applied resource, with remaining rounds
or time below. Previewing a replacement keeps the old icon until confirmed;
depletion clears it.

The boost amount field caps typed input, spinner changes and Max at current stock.
Selecting another resource or receiving a cargo update refreshes the cap. Empty
stock shows zero and disables editing and applying boosts.

Emberglass adds 15% weapon damage; Jadesteel adds 10% shield capacity/speed; Sunsteel adds
30% weapon damage and 20% capacity/speed; Violetite adds 60% weapon damage and
40% capacity, with no engine bonus. Each unit provides ten individual laser
rounds or ten minutes. Four lasers use four rounds per volley, and a final
partial volley boosts only the remaining rounds. Adding the same resource
extends the reserve at a fixed percentage. Replacing it requires acknowledging
the discard warning. Rocket **boosts** show Coming later and cannot consume resources;
manual rocket weapons are available independently.

Boosts stay with their hull. Timers count while online in the active ship,
including menus and rescue, and pause when disconnected or using another hull.
Shield capacity and fitted cruise/boost speeds reflect the active multiplier;
applying a shield boost does not refill charge or alter absorption.
Durations checkpoint every five seconds and flush on disconnect/shutdown and
successful station changes; an abrupt crash can restore up to five seconds.
Weapon rounds commit before damage. Server writes validate ingredients,
compatibility, quantities and duplicate protection. Refining and equipment boosts
work anywhere and require a living ship and the current ship life.

Use matching client and server builds. Ledger schemas 1–7 migrate to
schema 8, preserving progression and adding any missing reserves and rocket ammo; keep a backup for
rollback. The provisioning tool preserves and validates boosts during rotation.
`res://tests/resource_upgrades_test.gd` exercises authenticated refining and
upgrades, partial volleys with mixed lasers, online timing, restart, duplicate
protection, unsupported resources, failed writes and real mouse menu actions.
Run it with a renderer for 960 × 600 and 1440 × 900 screenshots under
`build/validation`. Both check runners include it. Human balance playtesting
remains necessary.

The upgrade fixture includes real drag-and-drop at 960 × 600 and 1440 × 900,
including drops onto corner badges, compatibility, replacement confirmation,
pending/offline actions and icon updates on depletion. Review the
[refining menu](feedback/refining-menu.png),
[compact Update tab](feedback/resource-upgrades-compact.png) and
[active boosts and replacement warning](feedback/resource-upgrades-menu.png).
Human economy and balance playtesting remains necessary.

## Research skill tree

Open **Research** in the ship menus to spend research points from hunting
contracts on eleven skills in Defense, Economy and Offense rows.
Each of the five levels per skill costs one point plus refined Foundry stock
(Emberglass, Jadesteel, Sunsteel and Violetite); a skill unlocks when the previous one in
its row is complete. Pilots can hold 30 levels at once. Reset refunds points, not
materials, for 100,000 credits, doubling each time up to the 2,000,000,000-credit
wallet cap. Learning and resetting work anywhere and apply to the
flying ship immediately. See [the agreed values](../GAME_PLAN.md#research-skill-tree).
`res://tests/research_test.gd` covers the rules, contract rewards, authenticated
learn/reset transactions and ledgers reopening after capped resets; the offline
menu test captures the page.
Review the [Research page at 1440 × 900](feedback/research-menu.png).

## Credit income

Kills now pay shared pools of **300 CR (Scout), 1,500 CR (Sentinel), and 10,000 CR
(Heavy)**. Resource sales pay **10 / 20 / 40 / 80 / 160 / 200 / 320 / 640 CR** per unit
for Cinderite, Frostspar, Limespar, Emberglass, Jadesteel, Chalksalt, Sunsteel and Violetite. Matching contracts add the full reward above to each eligible pilot. Five Scout contracts plus sold loot fund a 10,000-CR Tern I;
Sentinel hunts fund early ships, while Heavy contracts support the larger hull
prices. See [income assumptions](../GAME_PLAN.md#credit-income-tuning-for-the-ship-roster)
for solo/group totals and provisional pacing. Existing accepted and pending
contracts keep their saved terms; new offers use the increased payouts. Held
cargo sells at current prices. Use matching client and server builds.

`tests/economy_test.gd` earns and purchases an upgrade from a zero wallet using
minimum Scout loot, checks three-pilot Heavy shares and full contract payouts,
rejects repeated destruction payouts, and reloads the earned equipment and
credits after restart. Both check runners include it. Timing still needs human
playtesting; the test exercises transactions rather than travel time.

## Preview test credits

On a preview server with test tools enabled, press **B** and choose
**Preview: +100,000,000 CR**. You can repeat this when you need another
shopping budget, without disconnecting or restarting the server. Credits save
immediately, can buy normal equipment, and survive reconnects and restarts.
Seeded sessions test item behavior; use an unseeded pilot to evaluate progression
speed and prices.

Allowed preview pilots also start every session with a maxed Foundry: every module
at its final level with full storage. The Foundry footer has **Preview: Max
Foundry** and **Preview: Reset Foundry**; reset returns modules, stock and robots to
the starting values so you can test progression until your next login. In
Research, **Preview: +30 research points** grants saved points under the same
rules as test credits.

The operator enables this once in the preview service environment, for example
`/etc/dorbit-preview/server.env`, then deploys or restarts preview:

```ini
DORBIT_PREVIEW_TOOLS=1
DORBIT_PREVIEW_PILOTS=preview
```

`DORBIT_PREVIEW_PILOTS` is a comma-separated list of stable pilot IDs. Both
settings are required. Keep them out of the production service environment.
Clients cannot enable tools through their own environment or select a different
wallet. The button is hidden for other pilots and on servers without this opt-in.
Grants require a living ship and obey the credit cap. Duplicate requests cannot
grant twice, including after a reconnect or restart. Use matching client/server
builds; the original PR #15 client does not have this button.

The authenticated preview-credit checks run with both Windows and Linux check
commands. They cover disabled tools, allowed pilots, actual shop purchases,
duplicate requests, restart persistence, the credit cap and failed saves.
[Review the shop at 960 x 600](feedback/preview-test-credits.png).
