# Dorbit game requirements and development plan

Status: Milestones 1 and 2 accepted after user playtesting, including internet combat, rewards, death, repairs, health synchronization and good observed performance with five clients, including a laptop below the original reference hardware. Milestone 3 now includes the dedicated Linux server, persistent pilot progression, ship and equipment purchases, hunting contracts, Foundry industry and research; the first connected-map expansion is also implemented. Current saves use schema 8 with the combat journal, and the network uses schema 33. Repeat-session progression and ten-player performance still need representative playtesting; combat and economy balance remain provisional.

This document records the planning discussion. Proposed values and open questions are marked separately so they can be adjusted through playtesting.

## Vision

Build a 3D space shooter with responsive flight, multiplayer with friends, alien hunting and progression without pay-to-win.

The initial audience is a private group of approximately 10 simultaneous players. A public release is a possible long-term outcome, with no release deadline currently planned.

The core loop is to explore sectors, fight aliens, collect rewards, return to a station, improve the ship, and tackle harder encounters.

## Agreed direction

| Area | Decision |
| --- | --- |
| Engine | Godot |
| Initial platform | Native Windows application |
| Movement | Full 3D flight from the beginning |
| Camera | Third-person camera behind the ship, 65° vertical field of view, widening to 73° on boost and cruise |
| Combat | Target selection and automatic weapon tracking |
| Multiplayer | Approximately 10 concurrent players |
| Enemies | Aliens controlled by the game server |
| Hosting | A dedicated Linux server; all players connect as clients, including when playing alone |
| Local server testing | Ubuntu on WSL2, followed by a small Linux VPS |
| Persistence | Save progression between sessions, starting with the progression milestone |
| Progression | Frequent small upgrades and larger goals requiring several sessions |
| PvP | Planned after cooperative gameplay works |
| Monetization | No paid gameplay advantages; no monetization needed for the private version |
| Renderer | Desktop defaults to the Cinematic Forward+ path (Vulkan/Direct3D 12) with Compatibility selectable and as automatic fallback; the browser and dedicated server keep Compatibility/headless |

Browser support is limited to a showcase build of offline mode for desktop browsers, published on GitHub Pages. It always starts offline; online play stays on the desktop client, and browser compatibility beyond that build is not a commitment. The user decided against a public online server for the browser. Instead, offline mode offers the full single-player economy by running the dedicated server's rules in-process (see [offline mode](#offline-mode)), and the browser keeps that progress between visits. The game will use full 3D movement from the first prototype.

## Flight and controls

The following controls are agreed as the starting layout. Check comfort and usability in the first prototype.

| Input | Action |
| --- | --- |
| W / S | Move forward / backward |
| A / D | Strafe left / right |
| Q / E | Move down / up |
| Hold right mouse and move mouse | Turn the ship; the camera follows |
| Left click an enemy | Select that target |
| Tab | Select the on-screen enemy closest to the mouse cursor |
| Space | Toggle automatic laser fire |
| Shift | Boost using rechargeable energy |
| X | Evasive burst along the held strafe, using boost energy (rebindable) |
| M | Open/close the local sector and connected-maps overview |
| J | Jump through a gate within 50 m (rebindable) |
| P | Toggle autopilot to the selected destination |

Flight should have noticeable weight and inertia while staying responsive and arcade-like. Ships retain momentum through turns, build speed gradually, and use assisted braking on release plus stronger counter-thrust when reversing. Mouse steering eases over a few frames. There is no unlimited coasting or manual braking requirement.

The user requested toggled autopilot to the selected target by the shortest route.
P (rebindable) enables it for the current alien, friendly pilot or outpost
destination. Following playtesting, the user requested a small "Autopilot enabled"
label below the top-right radar instead of the large toggle button. The label
appears only while autopilot is active. It flies directly in full
3D when clear, otherwise chooses the shortest visible polyline through sampled
asteroid rings and expanded station corners. These detours approximate the
continuous shortest route and keep clearance for the ship collider. Flight uses
normal cruise thrust, inertia and server movement commands, with no automatic
boost or fire. It replans for moving contacts and brakes to stop 20 m from ships
or 50 m from the outpost, within station service range. Manual thrust or steering,
retargeting, menus, target loss, rescue and disconnect cancel it. Radiation
guidance takes priority until safe re-entry, then restores the chosen destination.
If no clear route exists, it cancels with feedback. Arrival distances, turn speed
and clearance remain playtesting settings.

Xbox-style controllers play every part of the game (user request, December 2026).
The left stick gives analog thrust and strafe and the right stick steers without a
held button. The remaining actions use one button, or LB plus a button, so all ten
quickslots stay reachable. Prompts and the cursor follow the device used last,
menus use visible focus, and drag-only editing has button alternatives. Controller
buttons rebind with the same swap rule in their own list; sensitivity, dead zone
and inverted vertical steering are device settings. Clicking the right stick fires
the evasive burst along the left stick's strafe. Sticks feed the existing server-validated flight
commands, whose 8-bit axes carry partial thrust, so the network format is
unchanged. The response curve, 1.9 rad/s turn rate and layout are starting values
for playtesting on real hardware. See
[playing with a controller](docs/PLAYING.md#playing-with-a-controller).

Settings are available from the connection menu and the Esc flight menu. Players can adjust mouse sensitivity, music, effects, engine and ambience levels, master volume and mute, and rebind flight and combat actions to a single key or mouse button. Assigning an occupied binding swaps the actions; default controls can be restored. Fullscreen, window resolution, VSync, a typed frame rate limit, antialiasing and the performance overlay live on the Graphics tab. The frame rate limit accepts whole numbers from 1 to 1000 FPS, with 0 for unlimited by default. Enter, leaving the field or closing settings applies and saves the limit on the device. Invalid input retains the previous limit. Dedicated servers do not apply device frame rate limits. VSync is disabled by default and can be enabled to synchronize rendering with the screen's refresh rate; it may limit FPS further. Changes apply immediately and persist on the device, except anisotropic strength changes that require restarting the Compatibility renderer. Menu shortcuts remain fixed so settings and navigation stay accessible. In multiplayer, menus stop the local pilot's input and fire while the server continues running.

Original flight tuning before the ship roster: 36 m/s cruise, 78 m/s boost, 40 m/s² acceleration, 60 m/s² braking, 80 m/s² counter-thrust, and a 65 ms mouse-steering response time constant. From cruise, release stops the ship in about 0.6 seconds; mouse steering completes about 95% of a turn command within 0.2 seconds. These values remain tuning decisions.

Following faster-ship playtesting, the user requested exponentially decreasing
inertia as speed generators increase speed. The starter Waymark's 41 m/s cruise
handling and boost remain unchanged. Above 41 m/s fitted cruise speed, braking
and momentum redirection receive assistance scaled by `(cruise_speed / 41) / inertia`,
where `inertia = 0.3 + 0.7 * exp(-(cruise_speed - 41) / 40)`. Braking and removal
of old-direction momentum therefore approach 30% of the starter's response times
instead of growing with speed. Following playtesting, the user accepted braking
and combat handling but requested restoring the original acceleration. Gaining
speed is capped at the original 40 m/s², including launch, boost, reversal and
recovery after turns; assistance only sheds or redirects existing momentum.
Slower hulls retain their existing forces. The curve uses fitted cruise speed
consistently on clients and servers. Mouse steering retains its existing
smoothing. The 40 m/s falloff scale and 30% floor remain playtesting settings
within Milestone 3.

The user approved six independent Graphics controls and additional antialiasing
levels while retaining the Compatibility renderer: 3D render scale (Off/native, 85%, 75%, 50%), anisotropic
filtering (Off, 2x, 4x, 8x, 16x), antialiasing (Off, 2x, 4x, 8x MSAA), bloom and
ambient occlusion toggles, shadow
quality (Off, Low, Medium, High), and combat effects (Off, Low, High). Changes
persist across restarts. Native rendering, 4x MSAA, disabled
filtering/bloom/occlusion/shadows and High combat effects remain the defaults for
existing profiles. Render scaling leaves menus and HUD at native resolution.
Effects Off removes visual laser, impact and destruction feedback while retaining
sound, damage, rewards and targeting. Low simplifies geometry and limits feedback
to 32 effect roots with fewer child meshes; High preserves the existing 64/80
root limits and the updated combat visuals. Shadows apply only to the
sun, with bounded distances; distant scenery and transient effects do not cast
shadows. Effect appearance and quality budgets remain playtesting settings; menu
performance costs are estimates, not hardware benchmark results.
Compatibility does not implement runtime anisotropy strengths. The selected
strength is saved as a device-local engine override and takes effect after
restarting; the menu displays the current strength and pending restart. Filtering
Off and all other graphics changes apply immediately. Existing antialiasing
profiles retain Off/4x behavior, and F4 remains an Off/4x shortcut.

## Combat

Players select an enemy and engage it with weapons that track the target. Precise manual aiming is not the basis of the initial combat system.

The starting combat proposal is:

- Lasers track the selected enemy within weapon range and a generous forward firing arc.
- Obstacles can block line of sight.
- Shields absorb their configured fraction of each hit; the remainder damages hull immediately. Any shield share exceeding remaining charge also damages hull.
- Destroying an alien grants a reward.
- The station supports repairs.
- Player ships and aliens use consistent targeting, weapon, shield, and damage rules where applicable.

Weapon ranges, firing arcs, damage, shield recovery, and alien behavior need playtesting. Additional weapons and abilities can follow after basic laser combat is enjoyable.

### Combat ranges and out-ranging

On 2026-12-22 the user approved changing the rule that pilots always out-range aliens. Fights should reward flying well, so staying at long range is no longer safe by itself. Pilots keep automatic aiming and a general range advantage: ordinary alien lasers still fall short of pilot lasers by the gaps below. Most types now also have a telegraphed attack that can reach a pilot beyond those lasers, up to 300–370 m, and that a course change, an evasive burst or solid cover avoids. See [telegraphed attacks](#telegraphed-attacks-and-the-evasive-burst). The table lists automatic lasers only.

After the enlarged alien models made fights feel cramped, the user requested longer attack ranges and a clearer, but not trivial, margin by which pilots out-range aliens. A first pass at least doubled the ranges, which playtesting found slightly too large, so every range was then reduced by 30%. Pilot lasers reach 310 m, up from the original 170 m. Alien weapon ranges stay 40–105 m shorter than pilot lasers: starter Scouts and Skirmishers leave the widest margin, and the gap narrows by tier to 40 m for Overlords. Originally Scouts trailed by 50 m, Sentinels by 15 m and Heavies by 5 m, while Wardens, Ravagers and Overlords out-ranged pilots.

| Type | Weapon range | Gap to pilot lasers | Detection | Home leash | Speed | Pursuit speed |
| --- | --- | --- | --- | --- | --- | --- |
| Scout | 205 m | 105 m | 230 m | 315 m | 38 m/s | 60 m/s |
| Skirmisher | 210 m | 100 m | 240 m | 340 m | 38 m/s | 62 m/s |
| Sentinel | 235 m | 75 m | 250 m | 345 m | 24 m/s | 38 m/s |
| Raider | 235 m | 75 m | 260 m | 360 m | 30 m/s | 46 m/s |
| Heavy | 245 m | 65 m | 285 m | 315 m | 16 m/s | 32 m/s |
| Marauder | 245 m | 65 m | 275 m | 375 m | 32 m/s | 50 m/s |
| Warden | 255 m | 55 m | 285 m | 390 m | 22 m/s | 40 m/s |
| Ravager | 260 m | 50 m | 295 m | 400 m | 30 m/s | 48 m/s |
| Overlord | 270 m | 40 m | 310 m | 415 m | 18 m/s | 28 m/s |
| Needle | 260 m | 50 m | 300 m | 430 m | 43 m/s | 64 m/s |
| Grafter | 265 m | 45 m | 310 m | 420 m | 16 m/s | 32 m/s |
| Custodian | 270 m | 40 m | 310 m | 415 m | 11 m/s | 24 m/s |

Detection stays beyond each alien's weapon range, so aliens engage pilots before those pilots reach their weapon range, and pilot lasers still reach every detection radius. Playtesting found the original leashes, close to detection range, too short: out-ranging an alien regularly dragged it home. At the user's request leashes are now 1.5 times those values, and combat maneuvers reserve braking distance inside the leash while the pilot is within the longer of detection and the pilot's longest weapon reach (lasers or rockets) of it. Flanking and close passes therefore cannot clear contributions. Playtesting on 2026-12-24 found that aliens then sat at their leash while pilots shot them from out of range. An alien that has been hit now hunts its attacker past the leash and stays vulnerable while it does. The hunt ends at twice the leash, or once the attacker is beyond detection and has landed no hit for five seconds. The alien then returns and its contributions reset. The next playtest found aliens too slow compared to pilot ships: a starter Waymark cleared Map 1 almost unharmed. Ordinary alien speeds rose by about a third. An alien hunting a pilot beyond 90% of its weapon range now flies at its pursuit speed, and so does one returning to its leash. Scouts in pursuit outpace the starter Waymark's 41 m/s cruise, Sentinels nearly match it and Heavies lag behind. Boost still opens a gap on every type. Gate aliens keep their speeds. Rocket ranges are 1.4 times their original values to keep their relationship with lasers. Projectile speeds are unchanged, so long rocket shots take longer to land. The gaps, maneuvers and leashes need human playtesting.

### Alien combat tactics

The user selected more intelligent enemies, with difficulty coming from behavior alongside existing statistics. The server and offline authority use the same decisions. The nearest eligible pilot and last-attacker fallback still determine engagement. A group shares timing and positioning only against a common target on its map. Allies cannot extend detection or inherit credit. A blocked firing line prompts ordinary enemies to try a different angle.

| Sector | What pilots can watch for |
| --- | --- |
| M1 | Scouts stagger approach and breakaway runs on opposite wings. Sentinels intercept strafing pilots. The Heavy turns to defend the threatened side of its home. |
| M2 | Skirmishers weave above and below a wide flank. Raiders reverse their hook across the pilot's wake. |
| M3 | Marauders close on the pilot's projected course. Wardens move ahead of crossings along their perimeter. |
| M4 | Ravagers stagger dives and peel vertically toward support. Overlords cover the fight from high or low ground. |
| M5 | Two Needles sweep opposite flanks and reverse after each pass. A Grafter whose shield breaks moves and fires at half speed until it recharges. The Custodian stops and opens its petals for two seconds, then fires three shots. Cover, distance or a closer wingmate cancels its burst, and it never moves for a better angle. |
| Vashar | Shardlings make diagonal passes while Spireguards climb or dive to cover crossings. |
| Korrath | Husks drive close before breaking off. Bulwarks steadily advance to hold a shorter firing line. |
| Sylith | Wisps spiral into their runs while Veilcasters slowly circle the line of approach. |
| Station assault | Scouts, Sentinels and Heavies fly as in M1, around the emitter they attack. Shield drones hold their orbit around the Harbinger. |

Heavy ships commit to a firing direction near the end of reload. Crossing that line at close range can force them to turn again. Fast attackers can cover nearby guards between runs. Existing gate reinforcements leave opposite hangars with a one-second firing delay, join the formation and use the same limited pool. A blocked exit can prevent a launch.

Each gate boss winds up facing a committed direction, fires a limited volley, then pauses. An arena message calls out each new phase. The Mothership goes from straight volleys to horizontal and then vertical sweeps. The Siegebreaker braces, then leads pilots with split and closing salvos. The Ascendant anticipates motion, then displaces its pulses vertically and finally alternates axes. Change course after it aims, cross the sweep or take cover. The Mothership, Siegebreaker and Ascendant answer pilots beyond their lasers with a telegraphed attack. Shield depletion starts phase two and 40% hull starts the shorter final recovery cycle. Shield regeneration cannot reverse a phase. Bosses remain damageable throughout.

### Telegraphed attacks and the evasive burst

The user asked for enemy attacks that a pilot can see, hear and dodge, and for one evasive move. Each attack has the same three stages:

1. **Wind-up** (0.8–1.4 s; 0.45 s for follow-up shots). The alien holds still, faces its pilot and gathers a growing amber glow with a rising sound. Its automatic lasers pause. The HUD rings the alien, or points to it from the screen edge.
2. **Lock** (0.4 s). The direction is committed and drawn as a red line inside a faint corridor as wide as the danger. Two pings sound, and the HUD says which way to break.
3. **Launch.** A bolt or the ship itself travels along that line. Nothing re-aims.

| Attack | Types | How to avoid it |
| --- | --- | --- |
| Charge | Scout, Skirmisher, Marauder, Ravager, Husk, Wisp | Break sideways. A charge that hits a rock or structure leaves the alien stunned for 2.5 s |
| Lance | Sentinel, Raider (2 shots), Spireguard, Veilcaster (2), Mothership (2), Harbinger (2), Ascendant (3) | Change course after the lock |
| Fan | Heavy and Bulwark (3 bolts), Warden (3), Overlord and Siegebreaker (5) | Climb or dive; the bolts spread level with the horizon |

The aim leads the pilot's present course to the point where pilot and attack meet, including a steady circle, so holding still, flying straight and orbiting evenly are all hit at any distance and hull speed. After the first playtest found attacks missing pilots who had not dodged, charges and bolts became faster (charges 195–225 m/s, lances 340–350 m/s, fans 250–280 m/s), and an attack begun within reach carries on up to 120 m farther after a pilot who backs away. The wind-up and lock kept their length, so an evasive burst about 0.3 s after the lock still avoids every type. A pilot outside an alien's lasers draws its attack twice as soon. An alien that nobody has damaged readies its attack four times slower, so a pilot flying past a guard has about six seconds to leave. Only one alien at a time winds up against a pilot, and one volley hits a pilot at most once. Damage is 3–10 times one of that alien's laser hits. The three gate bosses and the Harbinger use theirs only against pilots beyond their lasers, because their phases already demand movement up close. Shardlings and shield drones have none, and the Last Light machines keep their own patterns, such as the Custodian's bloom. A hunting alien brakes to aim, and its charge may use the longer hunting distance. Tutorial interceptors keep their four-second grace period. Rocks, stations and structures stop every telegraphed attack, and an alien does not wind up without a clear line. Docked and station-protected pilots cannot be hit. Killing or driving off the alien also removes its bolts.

**X** (rebindable) starts the evasive burst: 0.3 s sideways at 55 m/s above cruise speed, along the held strafe or climb direction, or to starboard without one. It costs 25 of 100 boost energy and recovers in 2.5 s. An arc under the aim point shows its readiness. It is not available during cruise. It gives no invulnerability: the ship simply is not where the shot goes. Movement alone can also avoid an attack.

The server decides every launch, hit and burst. Clients draw attacks from announced stages and predict only their own burst. Warnings remain visible with combat effects Off, without their decoration, because they carry information a pilot needs. Reduce motion keeps the warning ring still. Attacks need network schema 32 and no save change. Damage, timing, the burst's strength and its default key are playtesting settings.

Timings and thresholds are provisional. See the [seeded encounters and ten-player measurements](docs/alien-tactics.md) for evidence and playtest limits.

### Laser ammunition

The user requested four pilot-wide ammunition types, shared across owned ships:
Pulse I applies the fitted laser damage, Pulse II doubles it, Pulse III triples it and Pulse IV quadruples
it. The multiplier includes each fitted laser's existing alien damage bonus.
Each fitted laser on the active ship consumes one round per successful volley.
The full volley requires enough selected ammo for every fitted laser; otherwise
it fires no lasers and consumes no rounds. Stored equipment and inactive ships
do not add to consumption. Cooldown, range, arc, obstacles, protection and other rejected shots spend
no ammo. Aliens retain their existing damage and do not consume pilot ammunition.
Empty selected ammo blocks fire until the pilot selects another type; there is
no automatic substitution of ammunition.

New pilots start with 10,000 Pulse I shots and none of the other types. Existing pilots
receive the same one-time grant on migration to save schema 5; reconnect, rescue,
ship changes and server restart preserve remaining ammo. The server commits each
debit before firing and saves purchases together with credits and transaction
sequence. Back up the ledger before migration; older servers cannot read schema 5.

The user requested reducing combat save stalls while retaining commit-before-damage.
Save schema 8 pairs the full pilot snapshot with a small combat journal: each
laser or rocket debit is flushed and verified before firing, with laser ammunition
and boost reserves in one record. The synchronous pilot combat pass shares its
integrity check; full economy saves, scheduled industry saves and clean shutdown
checkpoint the journal. Recovery and provisioning must preserve or replay the
snapshot/journal pair. This changes persistence, not combat costs or shot timing.

Pulse I, Pulse II and Pulse III are sold at Outpost 01 in batches of 100 shots. The user confirmed
prices of 10 credits for Pulse I, 50 credits for Pulse II and 100 credits for Pulse III per batch.
The user requested orders of up to 1,000,000 rounds (10,000 batches) at once;
ammo has its own purchase limit independent of the equipment quantity limit.
Pulse IV can be earned by winning gate encounters and appears in the shop as a reward-only round. Ammunition prices remain subject to playtesting.

The user approved replacing the fixed ammunition selector with one mixed,
customizable ten-slot quickslot bar. Slots default to keys 1 through 0 and contain
Pulse I, Pulse II, Pulse III, Pulse IV, Kite I, Rook S, single-rocket fire, launcher load/fire, unload and
one empty slot. Keys belong to slot positions and are rebindable in Controls,
using the existing conflict-swap behavior. Migrating older device preferences
preserves previously customized flight bindings, swapping a conflicting new slot
to the flight action's former default key. Ammo slots select ammo. The user
requested attacks from the bar: with an attackable alien locked,
a laser ammo slot also starts automatic laser fire and a single-rocket slot also
fires one rocket of that type. Without a target, or with a returning alien, they
only select ammo. Launcher ammo slots stay select-only because switching
launcher ammo unloads the launcher. Space retains its laser auto-fire toggle and
F/G retain their rebindable rocket actions.

A collapsible picker provides Lasers, Rockets, Launcher and Extras categories.
Its `+` button opens customization directly during flight without entering HUD
editing or stopping flight and firing. Drag an item into a slot, drag between
slots to swap, or select a slot then click an item. Dragging shows the complete
tile, including its icon, count/status, title, shortcut and background at the
displayed scale. Picker items can be used directly when no slot is selected;
click assignment clears that selection afterward. Clear slot removes an assignment;
Reset slots restores only the default assignments. Closing the picker finishes
slot customization. Ctrl + Alt opens HUD placement mode separately, which
moves, scales, hides and restores the whole bar and stops local input as before.
Horizontal and vertical orientation are available. The instrument retains the
HUD minimum scale and screen bounds. Quantities, selected ammo, enabled extra toggles, weapon cooldowns,
launcher loading and loaded capacity remain visible.

Assignments and orientation persist on the device in `user://quickslots.cfg`;
position, scale and visibility keep the existing `ammo` layout entry for migration.
Layout reset does not clear assignments. Stable action IDs survive unavailable
equipment or missing extra implementations and remain disabled until available.
Only extras with real activation/toggle commands belong in the picker; passive
equipment requires no quickslot. Extras register their live display state and
existing authoritative request command through the bar integration API. This
slice introduces no extra effects, automatic firing, purchasing or server-save
schema changes. Rocket actions use the existing combat commands; extras can
integrate once their separate implementation supplies usable actions. Bar comfort and default
slot choices remain playtesting settings.

The user requested generated metallic laser-energy cartridge pictures for the
four ammo types. Their ice-blue, cyan, amber and violet colors also tint each
pilot's beam and glow. The server sends the ammo type with each shot so other
pilots see its firing color, including when selection changes between shots.
Alien shots retain their hostile red color.

### Combat feedback and station navigation

Implemented for Scout, Sentinel and Heavy encounters during Milestone 3:

- The selected target has larger lock brackets, its type and slot number, distance, shield and hull readouts. Friendly contacts say FRIEND with their peer ID; enemies say HOSTILE with their type and slot number. Station and selected-target captions are placed first. Secondary enemy and friendly captions are suppressed when they overlap; their off-screen labels and duplicate 3D labels are omitted.
- Automatic fire distinguishes no target, disabled fire, active fire, out of range, outside the firing arc and blocked line of sight. Feedback consumes the existing `SpaceShip.firing_blocker` result used by shot validation. A client's interpolated geometry can briefly differ from the server under latency; the server still decides whether a shot fires.
- Lasers are layered bolts in the cartridge colour (orange-red for aliens): a white-hot core, coloured falloff, scrolling energy noise and a bright bolt head, with a star-shaped muzzle flash and an impact splash with sparks. Shield hits light a hexagonal energy lattice around the hit point and ride an expanding ripple; the hit that empties a shield breaks only the cells around it, and a shield at zero shows no dome. Hull hits add a hot flash, a spark burst, small glowing debris and a molten spot that sticks to the hull and cools. Destruction is a multi-stage blast (see Realistic in-flight lighting and effects). Shield effects follow moving ships and remain at the final position on death. Clients observe authoritative health decreases without replaying damage. The existing reward message reports the local pilot's actual awarded share.
- Outpost 01 retains its distance marker, with a labeled edge arrow when outside the view. Station and target captions take priority over friendly captions.
- The client plays original spatial combat audio even with visual effects off. A 14-voice pool prioritizes the pilot, incoming attacks, the selected target and large wrecks. Distance, direction and overlapping volleys affect the mix. Each laser cartridge, rocket ignition, shield break and hull strike has a distinct sound. Wrecks layer pressure, debris and a tail shaped by size and alien faction. Dedicated servers create no audio node or impact meshes. Presentation never changes damage, prices or rewards.

Alien feedback integration retains the per-alien reward-share calculation and has passed a rendered ten-client run with all five aliens fighting and dying. Equipment purchase sounds use the server-confirmed transaction revision: failed and duplicate requests do not trigger a cue, and wallet snapshots never infer purchases. Ship models are not a dependency.

The October combat visual rework uses procedural additive shaders in the existing Compatibility renderer, without post-processing bloom or imported effect assets. The ordinary effect budget remains 64 roots, with a destruction reserve up to 80; each root owns a fixed number of short-lived meshes. Incoming shot endpoints supply cosmetic contact direction and surface placement. If a health snapshot arrives before its unreliable laser cue, the hit falls back to the camera-facing side. Shot validation, damage and cooldowns are unchanged. Glow strength, shield radius and timing remain visual playtesting settings.

Following playtesting, the user requested larger destruction effects that scale to the destroyed ship and reveal loot afterward. Blasts now last 1.2 seconds and scale flash, expansion, flare and debris to the modeled bounding diameter. Scouts are smaller than Sentinels and Heavies; player hulls use their catalog visual diameter (3.5 m for Pinhole, 7 m by default). The server sends the visual diameter in the reliable destruction cue, without creating meshes. Matching updated client/server builds are required by the compatibility handshake. The glowing loot box remains hidden until all local explosion effects at that wreck have expired. Resource boxes have no HUD marker or caption. Loot state, expiry, collection and rewards remain authoritative and are not delayed.

The rendered replay covers click/Tab selection, fire-state reasons using real collision geometry, shield/hull hits, rewards and return/repair. Two processes verify 38/37-credit cooperative shares. A ten-pilot presentation fixture checks bounded effects and crowded labels; it is not a multi-alien or network capacity benchmark. See [README.md](README.md#feedback-validation) for evidence and limits.

#### Client sound and music

Each of the twelve player hulls has its own synthesized engine, maneuver jets
and boost sounds. Acceleration, braking, steering and strafe shape the local
drive. Repeated impacts shorten to reveal sustained laser fire and nearby
rockets. First contact, shield breaks and critical hits retain full tails.
The departure
tracks the pad release, exterior cut and chase camera. Skipping fades the flyby.
Short launches, confirmed docking and successful jumps have separate cues.
Collected cargo and gate parts give the collecting pilot a short two-note
confirmation after the pickup succeeds. Expired boxes stay silent.
Under the shared score, M2 uses soft patrol pulses, M3 has passing dust
clouds and M4 has slow swells.
Station traffic, each sector's background, nearby gates and visible aliens change
with the listener's location. Each region has a second independently timed
layer, intermittent activity and four contact calls. Distance and closing
speed influence calls, which follow their source while it remains alive and visible.

*Night Meridian* is an original five-movement, 224-bar score at 96 BPM. Its
exploration, combat and danger arrangements share a cycle lasting 9 minutes and
20 seconds. Exploration has a second orchestration on alternate cycles and
rests that let the sector come forward. Combat alternates percussion with quieter passages. Critical hull
during combat and radiation bring in the danger part. Confirmed kills can add
one of three short replies tuned to the current bar. Each gate has two victory cadences.
Changes follow existing client state and require no extra network messages.

Settings > Audio saves master, effects, music, engines and ambience, night mode
and mute in `user://audio.cfg`. Effects also controls engines and ambience. Their
separate sliders let pilots reduce continuous sounds while retaining impacts and
alerts. Night mode narrows the dynamic range. Existing volume and mute choices
survive the update. A limiter protects the combined mix. Balance and long-session
comfort remain subject to listening tests on player hardware.

### Huntable sector and initial enemy variety

Milestone 3 now includes multiple simultaneous aliens in the current sector. This slice precedes equipment and hunting contracts. It adds no connected sectors, bosses, loot tables, missions or art pipeline.

- Five stable identities support independent encounters, with random homes across the sector at startup and after each death. Every alien owns its identity, movement, target choice, health, contribution list, life number, death and respawn timer. The server controls these and all rewards, including when no pilots are connected.
- Scouts are starter encounters; Sentinels require additional lasers or cooperative hunting. The Heavy is intended for upgraded pilots or a small group. Their colored contacts appear on the radar and sector overview. Enemy hull, shields and damage were increased for the starter equipment rebalance. Credit pools now reflect the equipment and ship prices; movement and respawn timers retain their previous tuning.
- Each kill splits that type's credit pool equally among connected pilots who damaged that alien in its current life. Contributors awaiting rescue remain eligible; disconnected pilots are removed. Integer remainders go in ascending peer-ID order. Persistence commits the shares before clients see them.
- Killing or resetting one alien must leave other encounters, contributions and active fire intact. Player rescue also leaves encounters independent.
- Station protection is a 120 m sphere. Aliens cannot attack protected pilots. Protected pilots cannot damage aliens.
- Exceeding the home leash, or losing all eligible targets after engagement, starts a return. Contributions reset and the life number advances, while current hull, shield charge and the last-hit shield delay are preserved through retreat and arrival home. Hull resets only after 30 continuous seconds without engagement; acquiring a target or taking damage restarts that delay. Alien shields regenerate by the same rules as pilot shields: after six seconds without a hit, they recover one twelfth of maximum capacity per second. The hull delay remains a provisional playtesting value. Returning aliens reject damage and cannot attack. At the user's request the return ends once they are back inside their leash, less their braking distance, and they then fly home as an ordinary patrol, so pilots can resume the fight by attacking or approaching them; the resumed fight starts a fresh set of contributions. Losing every target while inside the leash therefore resets the encounter without a visible return. If direct flight is blocked, a separate 30-second server timeout places them at home so a rock cannot strand an invulnerable slot. Old fire commands cannot cross a reset or respawn. Death and respawn still restore full health.
- Joining clients receive every alien's current identity, transform, health, life, engagement/return state and respawn countdown. Snapshot ordering is tracked per entity.
- Left click selects the visible alien intersected by the camera ray. Tab selects the available on-screen alien closest to the mouse cursor each time, using screen center while right-mouse steering captures the cursor. Selection has no combat-range limit. Repeated Tab over the same enemy retains the lock and fire intent; Tab with no on-screen candidate preserves an existing lock. Locks persist through distance, camera turns and a living alien's return home until manual retargeting or deselection. Target death, player rescue and disconnect clear the lock. Encounter resets stop automatic fire without clearing a living target, so stale fire cannot cross lives. Weapon range, firing arc, protection and line of sight still decide whether lasers fire.
- Names and numbered markers distinguish contacts. Scouts have smaller amber-accented hulls, Sentinels retain the reference shape with red accents, and Heavies use larger purple-accented hulls with an extra armor block.

Provisional tuning lives in `Alien.TYPES`, `Sector.ALIEN_KINDS` and `Sector.MAP_RADIUS`. These values need human balance playtesting.

| Type | Count | Hull / shield | Speed | Laser damage / interval | Weapon range | Detection | Home leash | Credits | Respawn |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Scout | 2 | 1,000 / 500 | 38 m/s | 1,500 / 0.85 s | 205 m | 230 m | 315 m | 300 | 10 s |
| Sentinel | 2 | 4,000 / 2,000 | 24 m/s | 5,000 / 0.75 s | 235 m | 250 m | 345 m | 1,500 | 12 s |
| Heavy | 1 | 10,000 / 5,000 | 16 m/s | 12,000 / 0.9 s | 245 m | 285 m | 315 m | 10,000 | 18 s |

Home coordinates are server-selected random points throughout the safe sphere, with clearance for the entire home leash plus 35 m, station detection/protection, asteroids and other homes. IDs 0 and 3 remain Sentinels, 1 and 2 Scouts, and 4 Heavy. Patrols stay within 18 m horizontally and 8 m vertically of home before engagement. Returning living aliens keep their current home; a death chooses a new home on respawn. Timers never create extra nodes. Clients and late joiners receive authoritative homes and transforms.

The historical implementation order was alien variety first, hunting contracts second. Implemented contracts use `Alien.kind` plus each kill's contribution eligibility. The existing `SessionCombat.destroyed()` reward path holds the eligible contributor list until rewards are committed and applied.

### Sector size, radiation and 3D navigation

The user requested a substantially larger map, random alien positions, radiation instead of invisible walls, and a navigation display for full 3D flight. The initial safe sector used a 1,200 m radius (2.4 km diameter), up from 700 m. Reclamation expands each connected sector to a 4,000 m radius and retains the original arena radius. This increases safe volume about fivefold. The outpost, service/protection radii and physical asteroid cluster retain their positions. Decorative derelicts and the distant belt move outward beyond the enlarged safe sphere.

Crossing the diameter should be on the order of 20–45 seconds for representative fitted ships, with meaningful differences between hulls and engine/shield choices. These are tuning targets, not hard limits. [PR 34's merged ship roster](https://github.com/Timerk/Dorbit/pull/34) supplies 26–38 m/s base cruise; Ion engines add 8 m/s each. At steady cruise, a Waymark with three engines (57 m/s) takes 42.1 s; a Breakline with six engines (86 m/s) takes 27.9 s; a Longspan with eleven engines (118 m/s) takes 20.3 s. Acceleration adds time, boost temporarily reduces it, and shorter routes take less time. Empty/low-engine hulls can exceed 45 s and extreme engine fittings can cross in under 20 s. Travel feel and the five-alien density need human playtesting.

The edge has no movement clamp. Within 120 m of it, the HUD warns of radiation ahead. Outside, a persistent alert, soft red full-screen pulse and red border signal danger, with a marker pointing toward the nearest safe re-entry point. Radiation damage starts at 1% of maximum hull per second and adds 0.5 percentage points per second of continuous exposure. It uses the existing shield absorption/hull damage and rescue rules. Exposure resets immediately inside the sphere or on rescue. Only the authority applies damage; multiplayer menus do not stop exposure. These rates remain provisional.

Following playtesting, the user approved replacing the paired world-axis maps with ship-relative navigation. One local radar keeps forward at the top, left/right aligned with steering, and height arrows for contacts above or below. Its range buttons select 250, 500, 1,000 or 2,400 m. A destination compass shows turn guidance, distance and relative height; forward contacts use a filled dot and contacts behind use a hollow dot. Manual alien selection updates the waypoint. Radiation temporarily guides toward the nearest safe re-entry point, then restores the chosen destination.

The user accepted the current map and navigation after playtesting. The center destination panel aligns its bottom with the ship-health and selected-enemy panels at every supported window size.

The user requested device-local HUD customization during flight. Press Ctrl + Alt
together to toggle the editor; Escape or Done finishes. A visible placement grid,
window outlines, close controls and an icon sidebar identify the mode. Every
flight instrument can be dragged, resized proportionally from its lower-right
corner, hidden and reopened from the sidebar. The reticle can be resized but
always remains centered in the screen; dragging it cannot move it and earlier
saved positions are ignored. Minimum scale is provisionally 80% of the default
panel size, with a maximum of 300% and screen bounds enforced.
Grid snapping can be disabled. The sidebar can be hidden to place panels across
the full screen, including flush with every screen edge. Editor title bars overlap
panels near the top edge so their controls stay accessible without reserving a gap.
Selecting a panel the sidebar covers exposes that panel without changing
its saved position. Reset restores the approved default layout and visibility.
Position, scale and visibility persist locally in `user://hud-layout.cfg` and
adapt to window resizing. Local movement, steering, autopilot and fire stop while
editing; the multiplayer world continues. Conditional notifications and navigation
status retain their gameplay triggers after editing. Contact markers track their
world positions, and rescue/radiation screen effects retain their gameplay role.
Minimum sizes, grid spacing and editor comfort remain playtesting settings.

On 2026-12-04 the user found the first flight too busy and asked for a calmer
start. A new pilot's first flight hides the destination card, the radar and the
station shortcuts card. Each returns at the first Operations step that needs it:
the radar and destination at Survey Run (step 2), the first waypoint beyond the
outpost, plotted with the map and autopilot; the station shortcuts at Beacon
Parts (step 8), the first step that sends the pilot back to dock, repair and
deliver. The repair robot's status still appears while the robot is repairing
away from the outpost; an idle robot waits for Beacon Parts. While the destination card is hidden, the Controls pop-up moves up to
the top centre. Reveals follow the synchronized story step, so the dedicated
server and offline mode behave alike, and pilots past those steps, including
those who skipped the prologue, see the full HUD. Without a synchronized
inventory every panel shows. A saved HUD editor entry outranks the tutorial:
panels shown, hidden or moved keep their saved state, and the sidebar can reopen
any instrument. Reset layout returns to the tutorial defaults. Existing layout
files are unchanged.

On 2026-12-12 the user requested clearer flight composition and fewer
simultaneous prompts. The chase camera looks over the port shoulder, with a
local hull fill and less nebula glare behind the reticle. The locked target
gets first choice of caption space. Operations shows chapter progress and an
outlined diamond for the current site. Reduce motion skips the diamond's
entrance. During Comms Check within 260 m of Outpost 01 the rendezvous takes
priority over station and gate markers and distant, unselected contacts
outside their detection range. A transmission replaces the plain
launch confirmation, while warnings and control reminders still appear.
The wingman's bot label stays visible. Its check-in waits at least five
seconds of flight and yields to incoming transmissions without using up
its reading time. Vance's opening line lasts eight seconds. During that
briefing Operations keeps steering and thrust visible, then the default
Controls card adds the remaining bindings. Custom layouts keep their choices.

The December 15 playtest prompted a second pass on tutorial timing. Opening
lessons teach steering, the survey map and a plotted course, then vertical
flight and the HUD editor (Ctrl + Alt) at Ring Scan. Autopilot guidance waits
for selection of the Survey point. Short transmissions scale with reading
length. Control cards time out after 12 seconds of visible flight or close
after use. A lesson appears at most once in the current pilot session.

The compass suggests the current objective or the next gate on the way there,
leaving manual destinations and flight control to the pilot. At First Contact
the target panel teaches locking and firing. A single rocket prompt waits for
a valid target in Heavier Resistance. The launcher lesson needs a fitted and
supplied rack and a target it can engage during a hunt or interception.
Groundwork uses objective directions and the station's own controls. Dead Air
introduces cruise and Thread the Eye points out the Discovery Journal. Off-map
hunts such as Ore Tax guide pilots to the correct gate. Show the jump binding
within 50 m of an available gate and suppress it during transit and cooldown.

The two introductory chapters keep the quickslot bar limited to the slots
the pilot can use. Show selected or stocked ammunition, single-rocket fire,
the equipped launcher and its unload action, and usable extras.
For a starter ship that is Pulse I, Kite I and rocket fire. The kept slots pack
together, centred where the full bar sits, and keep their own key labels.
Loading or firing the launcher never adds or removes a tile, so Load and Fire
stay on one spot. A hidden slot's key does nothing; an empty ammunition key
says so instead of selecting rounds the ship lacks. This short bar is a display
mode only. Assignments never change. Opening the `+` picker or the HUD editor
shows every slot. Changing an assignment or the orientation records a
quickslot customization in `user://quickslots.cfg` that keeps the whole bar,
even after a slot is changed back; Reset slots clears it. A bar position or
size saved in the HUD editor also keeps the whole bar until Reset layout, while
the placement an orientation change writes does not. The same story-step,
editor-precedence, Reset layout and no-story-state rules as above apply, and
step indices, save schema and the network protocol are unchanged.

The native flight HUD follows the [approved shared UI design](docs/hud-design/README.md).
Contracts and radar share a small top margin; ship, destination and target cards
align along the bottom. Contextual objectives, pending rewards, cargo FULL,
notifications, station actions, firing blockers, radiation/re-entry, rescue and
configured-control feedback remain available. Credits and cargo quantities are
in the station menus. The sector overview uses the same presentation while
preserving contact colors and navigation behavior. This work changes neither
gameplay tuning nor network rules.

The user requested a published-game finish for the flight HUD on 2026-12-10, keeping the
palette and layout. Panels use shader glass plates with chamfered corners and accent glow.
Bars are segmented, with damage trails, hit flashes, shield-break and low-hull warnings. The
locked target has an animated lock, a hit marker and pooled floating damage numbers.
Off-screen arrows, the radar sweep and staggered entrances on launch, rescue and jumps
complete the finish; see [the current layout](docs/hud-design/README.md#orbital-layout).
On 2026-12-11 the HUD gained resolution-aware scaling: Auto keeps the HUD the same share of
the screen height (1.0 at 1080p, 1.33 at 1440p, 2.0 at 2160p), and a Graphics HUD scale
setting offers 80%, 90%, 115% and 130% steps. Only the flight HUD layer scales.
On 2026-12-22 Settings gained an Accessibility page: red-green and blue-yellow friendly
palettes, optional shapes beside every colour-coded marker, bar and alert, a text size and
an opaque background for radio subtitles and messages, and camera shake as its own strength.
The defaults keep the approved look. `HudPalette` owns FlightHud's role colours; new
information coded by colour should use a role from it and a shape or label as well.
Desktop clients also write a local, redacted crash report after an unclean exit and offer
its folder at the next start. Nothing is sent; see [playing Dorbit](docs/PLAYING.md#crash-reports).
Lasers are hit-scan, so there is no lead indicator. Presentation reads authoritative health
only and changes no tuning, rules or protocol.
On 2026-12-17 the user requested a visual redesign trial of the flight HUD that keeps the
information, customization and controls, then approved a second pass toward a generated
"Orbital" art direction, pending assessment in play. The default view drops the rectangular
cards for open instruments on soft local shade: a ship dial with shield, hull and boost
sweeps, a round radar, a mission insignia, an italic speed readout, quickslot keys on a
shallow arc, glyph-marked shield and hull arcs at the aim point, and a target readout that
follows the lock on a leader. Saved layouts keep their positions; a covered dial hands
shield and hull figures to the aim point. See [the Orbital layout](docs/hud-design/README.md#orbital-layout).

The sector overview supports direct clicks on contact markers, names and height lines, with hover feedback. A left click selects on release; holding left mouse and dragging at least six pixels rotates the view horizontally and vertically without selecting. Right-mouse drag also rotates. Mouse wheel zooms around the pointer from 0.6× to 3× without requiring a modifier key, with clipping inside the map panel. Reset view restores the original angle, zoom and center. These controls affect presentation only.

M opens a full-screen navigation page with a rotatable sector chart and a contact list grouped into places, objective, hostiles and pilots. The chart shows the ground plane with distance rings and the flight limit, height stems, the ship's heading and view cone, and a line to the waypoint; the strip below describes the waypoint or the hovered contact. The chart, list, legend and radar share one icon set (see [Map language](docs/menu-design/composition.md#map-language)). Clicking a contact or its row sets the destination and returns to flight; alien destinations also use normal combat selection, while outpost/friendly destinations clear the combat target. M or Esc closes it. Opening releases steering and disables automatic fire. Solo simulation pauses; multiplayer and radiation continue on the server. Rescue and disconnect close the overview, and missing contacts fall back to the outpost. This adds navigation controls within the current sector, with no fog of war or arbitrary-coordinate waypoints. Network schema 6 introduced exposure and random home state and deliberately rejected older builds, including PR 34's schema 4 (current is 33).

### Death and recovery

The agreed starting direction is to retain owned ships and installed equipment, respawn at the station, and apply a modest repair cost. Losing some unbanked loot is a possible additional penalty to test.

Death should create consequences without routinely erasing hours of progress. Exact repair costs and loot-loss rules are deliberately undecided.

### PvP

Player-versus-player combat is a planned feature, introduced after cooperative combat is working. Its eventual presence is agreed; its location and rules are not yet settled.

Protected starting areas and dangerous PvP sectors are the current recommendation. Open-world attacks, duels, safe-area boundaries, and PvP-specific penalties remain design questions.

## Progression and rewards

Progression should include repeatable hunts and contracts. Players should receive useful smaller improvements regularly while saving for larger purchases.

Initial balancing proposals:

| Goal | Proposed effort |
| --- | --- |
| First equipment upgrade | Within the first 15 to 30 minutes |
| Further small upgrade | A few successful hunts or missions |
| Progress toward a major purchase | Noticeable during a normal evening of play |
| New ship or major equipment upgrade | Several sessions |

These are playtesting targets, not fixed timers or final economy values.

Progression uses credits, equipment upgrades and collectible resources sold at the station. The shop offers twelve hulls. Driftward and Watchpost each cost 150,000 CR, between Longwake and Crosswind. See the [playable ship roster](docs/ships.md) for all hull stats and prices.

Proposed progression principles:

- Start with a ship that is already enjoyable to fly and fight with.
- Let early weapon, shield, and engine upgrades provide clear improvements.
- Give later ships different strengths while retaining meaningful power progression.
- Offer predictable progress through hunting and missions.
- Reward useful contributions to group fights. Determine reward-sharing rules during implementation.
- Allow rare drops to add excitement without making luck necessary for basic advancement.
- Avoid extreme grind and paid power advantages.

Exact prices, ship roles, upgrade limits, rewards, and sector unlocks remain open.

Preview playtesting includes an optional station-shop button to add 100,000,000 test
credits without restarting the server. The server enables it only for explicitly
allowlisted private test pilots; it is disabled by default. Grants commit through
the normal persistence path with duplicate-request protection and preserve owned
equipment and contract progress. Production does not enable these tools. Seeded
wallets are for testing equipment behavior, not measuring the economy's progression
speed. See README.md for configuration and use.

### Docked main menu and launch

Normal clients connect to the persistent server into a docked pilot console before
entering the map. The graphite-and-amber console presents saved credits, active-ship
preparation, Hangar, Shop, Quests, Cargo Trade, Settings and Connection. The user
approved persistent Foundry industry on 2026-10-08 as a Milestone 3 extension.
The Galaxy Gates page manages gate parts and the Vashar Gate; see
[Galaxy gates](#galaxy-gates-the-vashar-gate).

Docked pilots can buy ships/equipment, activate owned hulls, fit items, trade saved
cargo and accept or abandon hunts through the same server-validated persistence
paths. Their internal ship state is hidden from other pilots and has no collision,
movement, fire, alien targeting or loot pickup until Start is acknowledged by the
server. Fitting and launch preserve current health, charge and cooldowns. Esc and
screen Back actions return to the console without launching. Start closes station
pages and launches the selected hull at the existing station spawn. Reconnection
requires a fresh explicit launch; saved progression is retained. Menus opened
after launch use the same header, sidebar, artwork and page layouts. Esc > All
menus opens the console without docking; B, I, C and F7 open Shop, Hangar, Quests
and Connection in that shared layout. Resume flight or Esc closes the console.
Start appears only on the preflight Overview. Flight Overview retains its ship
statistics without Start. The multiplayer world keeps running.

On 2026-12-25 the user asked for every menu to work away from the station.
Buying, selling, contracts, quests, research, engineering, refining, boosts,
galaxy gates and player trading now need only a living ship. Fitting or removing
equipment and switching ships still use the station rules: within 120 m of
Outpost 01, at most 8 m/s and five seconds clear of damage. So do quest
deliveries and side quest outcomes, which send the pilot to the outpost.
Repairs are unchanged.

Offline mode uses the same docked flow against its in-process server, described
under [offline mode](#offline-mode). Only when that server cannot start, as
when not even a new save can be written, does offline flight fall back to a
preview: every page can be browsed with the
starter fitting, station actions are disabled with a message, and the temporary
wallet, health and position last until the session ends.

After launch, Esc > Quit to main menu leaves the map from any position without
disconnecting. The server returns the internal ship to its station spawn, removes
it from other pilots' maps, clears movement/fire and its current encounter
contributions, and invalidates commands from that flight. Credits, inventory,
fitting, cargo and quests remain. Returning grants no immediate repair or refill;
normal shield recovery, weapon and damage cooldowns continue while docked. A
pending rescue completes in the menu with its existing fee and timer; Start is
unavailable until the ship is alive. Start can then launch the prepared ship again.

The console fits 960 x 600 through 1440 x 900 and larger windows; station panels
scale inside the content area to leave the top bar and left navigation accessible. Client and
server builds must match (docked state and launch RPCs were introduced in network schema 7; current is 33).

### Menu visual direction

Menus and the flight HUD share the [approved graphite-and-amber UI direction](docs/menu-design/README.md).
Use Rajdhani typography, concise functional labels and contextual feedback.
Menus retain a left navigation rail and a top-right wallet with credits, without
an outpost/docked label. Start belongs only to preflight Overview; flight browsing
uses Resume flight. Ship specifications appear only on Overview and Hangar.

The user requested a published-game finish for every page except Overview on
2026-10-14, keeping the palette. Pages sit directly on the dimmed hangar backdrop,
filling the content area. Each page has a section label, a large title and an amber accent rule. Pages use
chamfered cards, underlined tabs, switch toggles, keycap bindings and slim
scrollbars. A bottom-right Esc hint shows Back or Resume flight. The flight
pause menu uses the same header with a left-aligned list of entries. The
Ctrl + Alt HUD editor sidebar and the quickslot item picker share this finish;
quickslot tiles on the flight bar keep the HUD style.
On 2026-10-15 the user extended the finish to Overview, the header and the
navigation rail. The header shows Preflight or In flight beside the brand.
The rail groups pages by purpose and marks the open page with an amber edge glow. Overview
shades the hangar art behind its text and uses a chamfered specifications card
and Start button.
On 2026-12-10 the user requested an AAA front-end finish for the docked console,
keeping every layout and function. Pages cross-fade and slide in with staggered
cards; the rail glow and a shared hover/focus glow glide between items; wallet
changes count up; cards use a shared glass material; the hangar backdrop drifts
under a vignette; and the Overview hull orbits slowly. Desktop windows open on a
boot screen with real start-up progress and tips, and Start plays a short
launch transition over the live flight view. After the server confirms Start,
the desktop camera tracks the selected hull rising from the apron,
then follows the starboard turn into chase view. This is local presentation.
The authoritative pilot remains at the assigned spawn until the pilot flies.
The briefing and instruments wait for the chase view. Flight input cuts to it
immediately and still reaches the controls. Quiet synthesized interface sounds
follow the audio settings. Settings > Graphics > Interface > Reduce motion turns
every animation off. None of this blocks input or delays launch. See the
[front-end finish rules](docs/menu-design/README.md#front-end-finish).
Overview shows the live hull against the painted hangar. Hangar seats the
inspected hull on a service lift with a contact shadow and floor reflection.
Browsing another owned hull compares fitted values without temporary boosts
and shows retained health. Only activation switches the active fitting.
Shop tiers that share one render get a
tier glow and rank badge, and the product pane compares the item with what is
fitted. The docked console holds flight-key hints until launch.
Equipment tiers now share a consistent colour across the lights, paint
stripes and rank badge. Stripe and pip counts show rank without relying on hue.
On 2026-12-25 the user requested a polish pass over every menu, the flight
interface and the maps, keeping the game's identity. All pages now follow one
[composition guide](docs/menu-design/composition.md): a clear lead element per
page, one meaning per colour, artwork staged on shared surfaces, and layouts
that hold from 960 x 600 upward. The change is presentation only; prices,
rules and progression stay as they were.

The [approved flight HUD](docs/hud-design/README.md) omits the full-width header,
uses a shared small top margin for contracts/radar, and aligns ship, destination
and target status along the bottom. Preserve contextual gameplay feedback.
Reference images and prompts are design guidance; game state and tuning remain
in the implementation and this plan. See [native menu screenshots and offline
review instructions](docs/menu-design/implementation.md) for the implemented menus.

### First station equipment shop and fitting

The first Milestone 3 equipment slice added fittings for the Waymark starter. It now supports the twelve modeled hulls, each with its own slot counts, owned equipment and cargo.

- Each equipment item is individually owned, either in storage or installed in exactly one slot on one owned ship. Players may buy multiple copies of each model.
- Ships own their fittings. Installing, removing and transferring items between owned ships is free at the station. Switching ships will not move equipment automatically.
- The Waymark starter has four laser slots, six shared generator slots and two extra slots for ship utilities. A generator slot accepts either a shield generator or an engine.
- Lasers add damage, shield generators add shield capacity, and engines add speed. Damage, capacity and speed bonuses stack by addition. Shield absorption is the capacity-weighted average of installed shield generators, never the sum of their percentages. Hull and base movement belong to the ship; empty slots never prevent flight.
- New pilots receive one laser, one shield generator and one engine installed. Existing saves receive the same starter fitting exactly once, retaining credits and unrelated progression fields.
- Press B for the shop and I for a separate ship equipment screen, anywhere in flight. Changing equipment or ships uses the repair checks: alive, within 120 m, speed at most 8 m/s, and at least five seconds since damage. The server checks every action again.
- The shop has category navigation, a scrollable two-column item catalog, a selected-item preview and a purchase summary. Weapons contain lasers; generators have shield and engine submenus. The core catalog lists five lasers, seven shields and six engines. Tern V and Ward IV are available as gate rewards and can be previewed in the shop. Ships lists all twelve modeled base hulls with stats, credits and ownership. Selecting categories or items never purchases anything. Equipment uses the same artwork as inventory; ships use their saved model renders.
- The shop shows visual item cards, prices and credits, and delivers equipment to inventory and empty hulls to the hangar. The equipment screen shows the active ship's model preview and an owned-ship selector on the left, its actual laser and shared generator slots in the middle, and scrollable storage inventory on the right. Activate an owned hull for free at the station; switching preserves absolute hull, shield charge, boost energy and cooldowns, clamped to the new fitting. Drag items to compatible empty slots to install them, or back to inventory to remove them. Selecting an item and clicking an empty slot, plus a removal button, also supports keyboard use. Occupied slots require removal first.
- Storage groups items in order: weapons, shield generators, speed generators, then extras. A category filter or All equipment view reduces crowding without changing ownership. Shift + left click on a stored item installs it in the first compatible empty slot on the active ship; shields and speed generators use the same shared generator pool. This works in the docked main menu's Hangar before Start and in the station equipment screen during flight. Back and Esc return docked pilots to the overview without launching; Start preserves the prepared fitting. Full slots leave the item in storage with an explanation. Extras accept the utilities described below.
- Current and proposed damage, shield capacity, absorption, cruise and boost speeds remain visible. Unavailable purchases and fitting actions explain why. B, I and C switch station screens; Esc returns to flight. Generated item art and a temporary ship preview do not depend on the final ship models.
- Fitting changes never repair hull, refill shields or boost energy, or reset weapon cooldowns. Added shield capacity starts empty and recovers through the normal shield regeneration rules. Removing capacity discards excess charge.
- The server commits a purchase's credit deduction, new item and request sequence together. Successful requests cannot run again, even after restart. A new intentional purchase uses the next sequence. Inventory and fittings survive death, reconnects and server restarts.
- Equipment purchases have an editable quantity with minus/plus buttons that change it by one, defaulting to one when selecting another model. The shop shows the batch total and remaining balance. Each request buys 1–999 items into storage as one saved transaction; insufficient funds reject the entire batch. Ships remain limited to one owned hull per model. Batch purchases were introduced in network schema 10 (current is 33), requiring matching clients and servers; save schema 5 introduced resource boosts (current is 8).
- Direct player trading is described below. Equipment selling to the station, rarity, equipment leveling, loot acquisition and assembly remain outside this slice. Resource cargo and sales are described below.

### Direct player trading

On 2026-10-21 the user requested trading inventory items directly with other
players. This Milestone 3 addition exchanges stored equipment and credits
wherever both pilots are. Open Hangar and choose Player trade, select an available pilot and
send an invitation. The recipient opens the same window and accepts. Each pilot
can offer up to twelve unequipped items and an integer credit amount, including
one-sided gifts. Ships, fitted equipment, resource cargo, ammunition, research
and Foundry stock are outside this first slice. Starter equipment can be traded
after removal; pilots can fly with empty fittings and buy replacements normally.

Both pilots review the server's offers and confirm the current offer version.
Local edits require Update offer before confirmation. Updating either offer
clears both confirmations; delayed confirmations cannot accept changed terms.
After confirming, that pilot's editors lock; Cancel withdraws the trade, while a
partner's offer update unlocks both sides for another review.
The server checks ownership, quantities, credit limits, the reviewed inventories
and that both pilots stay alive. They can trade from anywhere, including
docked before launch. Offers go only to the two participants, with the
counterparty seeing only offered equipment and credits.

The final confirmation saves both wallets, both inventories and both request
revisions together before publishing success. Incoming equipment gets a new
recipient-local ID and retains its instance settings. The existing save schema 8
needs no migration. New trade RPC signatures change the protocol fingerprint,
requiring matching client/server builds. Cancelling, closing the trade window,
disconnecting, changing ship life, or changing an
inventory cancels the exchange without transferring anything. Invitations and
offers expire after two minutes without accepted activity, and are discarded on
server restart. Completed trades survive reconnects and restarts; duplicate
confirmations cannot repeat them. Failed persistence stops progression under the
existing save-failure policy. The item cap and timeout remain playtesting settings.

### Extras equipment

The seven utilities use individually owned equipment instances and each hull's dedicated extra slots. Find them under Extras in the shop and inventory. One item per utility type may be fitted on a ship. Mender I and Mender II share the repair type. Stored items and items on inactive ships have no effect.

| Extra | Credits | Effect |
| --- | ---: | --- |
| Mender I Repair Robot | 10,000 | Full hull repair in 165 seconds |
| Mender II Repair Robot | 64,000 | Full hull repair in 120 seconds |
| Watchdog Repair Controller | 1,000,000 | Automatically activates a fitted repair robot |
| Stowaway Cargo Expander | 1,000,000 | Doubles the fitted ship's cargo capacity |
| Junction Slot Expander | 600,000 | Adds two extra slots; occupies one base extra slot |
| Quartermaster Ammo Controller | 1,500,000 | Buys 10,000 configured rounds below 1,000 remaining |
| Regulator Boost Controller | 1,500,000 | Replenishes expired shield/engine resource boosts |

Prices and repair timings are playtesting values.

Away from the station, the existing Repair action (R by default) starts/stops a
fitted robot. It restores maximum hull divided by its full-repair time each second,
with no recurring credit cost. The ship must be alive, launched, and five seconds
past both incoming damage and its last shot. Movement does not block activation
or ongoing repairs. Incoming damage, firing intent, docking and death interrupt manual
repair. The Watchdog defaults on and resumes when conditions permit; it needs a
separately fitted robot. Station repair retains its instant paid behavior within
120 m. A flight HUD prompt shows robot availability and active repair. While the
robot works, its picture-guided metallic model hovers above the hull: Mender I has
a spherical plated body and two welding arms; Mender II has a taller armored body,
four tool arms and twin amber power canisters. Both retain cyan optics, copper
fittings and amber welding beams attached to their modeled tool tips. Both models
deploy at 30% of their authored size, with a lower hover position,
following the user's size review. The existing extra scale reduction for the
smaller Pinhole remains. The fitted tier follows the already replicated repair
duration on local and remote ships;
it disappears when repair stops and is not created on dedicated servers.

Cargo expansion affects pickup, cargo displays and save validation. Removing it,
including indirectly by removing the slot expander, is rejected while cargo exceeds
the resulting capacity. Removing the slot expander returns items in the two disappearing
slots to storage atomically; no equipment or cargo is deleted. A slot expander must
occupy a base extra slot and cannot support itself from its added slots.

Open quickslot editing with `+` and left-click an equipped automation CPU in
either the Extras picker or its assigned bar slot to toggle ON/OFF. Drag assigns
or swaps automation extras; Shift-click selects an assigned slot for clearing
or reassignment. Automation clicks outside editing explain how to open editing
without changing settings. Unfitted extras show UNFITTED rather than OFF; clicks
explain that the extra must be fitted. Pending requests show WAIT.
Automation setting replies, including rejected requests, appear as flight notifications.
Only CPUs fitted on the active ship can toggle in flight; the server saves the
setting and validates ownership and ship life. The repair robot itself can also
be assigned as a manual quickslot action. Ammunition spending and generator
resource consumption default off. Hangar has no automation controls. The quickslot
Extras menu selects Pulse I, Pulse II or Pulse III independently of the weapon's selected ammunition; Pulse IV cannot be
purchased. Refills cost 100 ordinary 100-round batches and require the entire
price. No automatic ammunition substitution occurs.

The Regulator consumes one best compatible held resource for each expired
boost group on a launched living ship with the corresponding generators fitted:
Violetite > Sunsteel > Jadesteel for shields, Sunsteel > Jadesteel for engines.
Each unit supplies the existing 600-second reserve. It preserves active reserves
and never overwrites them with stronger resources. Automation checks once per
second; all debit/refill effects commit together before applying or replicating.
Fitting never repairs or refills hull, shield or boost energy.

Items and per-item automation settings survive death, reconnect and server restart
in the current save schema 8 without an extras starter grant or extra-specific migration. Older binaries cannot read
new extra model IDs: back up before introducing these items. These extras were introduced in network schema 16; current schema 21
requires matching clients and servers. Original generated images and their exact
prompts are under `assets/ui/extras`; prices, repair gates and automation behavior
still need user playtesting.

### Equipment catalog

The user approved original names for Dorbit's equipment, ammunition and ships. Equipment uses a family name and Roman mark where applicable. Tern lasers, Ward shields, Vector engines and Rook launchers have separate model lines. Ward Flux identifies a shield with a regeneration bonus. Extras use a product name plus their function. Pulse laser rounds and Kite single rockets use numbered marks. Rook S and Rook H identify standard and heavy launcher rounds. Hulls use names drawn from flight and navigation, listed in the [ship roster](docs/ships.md).

The shop, fitting, trading, quickslots and reward text use catalog display names. Model IDs, ammo keys and ship aliases remain stable in schema-8 pilot ledgers and network traffic. Prices are in credits. The shop previews Tern V and Ward IV and rejects purchase requests for them. The Vashar and Sylith Gates can award Tern V, and the Korrath Gate can award Ward IV.

| Model | Price | Bonus per installed item |
| --- | --- | --- |
| Tern I | 10,000 CR | +65 damage per shot |
| Tern II | 40,000 CR | +70 damage per shot |
| Tern III | 500,000 CR | +140 damage per shot |
| Tern IV | 1,000,000 CR | +175 damage per shot; +15% for this laser against aliens (201.25 total) |
| Tern V | Vashar (20%) and Sylith (35%) victory rewards | +200 damage per shot |
| Ward I | 8,000 CR | +1,000 shield / 40% absorption |
| Ward II | 16,000 CR | +2,000 shield / 50% absorption |
| Ward Flux | 256,000 CR | +3,200 shield / 70% absorption; +6.25% shield regeneration |
| Ward III | 128,000 CR | +5,000 shield / 60% absorption |
| Ward IV | Korrath victory reward (20%) | +9,000 shield / 70% absorption |
| Ward V | 250,000 CR | +9,500 shield / 70% absorption |
| Ward VI | 1,000,000 CR | +10,000 shield / 80% absorption |
| Vector I | 2,000 CR | +2 m/s cruise and boost |
| Vector II | 4,000 CR | +3 m/s cruise and boost |
| Vector III | 8,000 CR | +4 m/s cruise and boost |
| Vector IV | 16,000 CR | +5 m/s cruise and boost |
| Vector V | 100,000 CR | +7 m/s cruise and boost |
| Vector VI | 200,000 CR | +10 m/s cruise and boost |

Waymark is the starter hull with 116,000 hull, 4 laser slots, 6 shared generator slots, 2 extra slots, a launcher slot and 400 cargo units. An empty fitting has no laser damage or shield capacity, with 33 m/s cruise and 75 m/s boost. The starter fitting contains Tern I, Ward I and an Ion engine, for 65 damage, 1,000 shield with 40% absorption, 41 m/s cruise and 83 m/s boost. Owned Ion engines give +8 m/s to cruise and boost and remain transferable. Ion engines are starter equipment. The shop sells Vector engines. Four Tern I lasers deal 260 per shot and six Ward I shields provide 6,000 capacity with 40% absorption. Acceleration is 40 m/s² and laser interval is 0.42 seconds.

Installed Tern IV bonuses add 26.25 damage per copy (15% of 175) only when shooting an alien, on top of additive base laser damage; they never multiply other installed lasers. Each installed Ward Flux adds 6.25 percentage points to the regeneration bonus (two give +12.5%); the multiplier applies to the normal capacity-based recovery rate, retains Dorbit's existing six-second recovery delay, and caps at maximum shield. Removing or storing either model removes its special bonus. Fitting never grants charge. Current fitting and proposed changes display both bonuses. Equipment remains server-authoritative, with both additional stats replicated to clients. The provisioning tool accepts each persisted model ID and preserves fittings during credential rotation.

For 80% absorption, a 100-damage hit takes 80 shield and 20 hull. With only 30 shield remaining it takes 30 shield and 70 hull. No shield means the entire hit damages hull. Starter shields use 40%; all current aliens use 80%. Hull can reach zero while shield remains. Shield recovery waits six seconds without damage, then restores one twelfth of maximum capacity per second. Station fitting never refills charge. Repairs cost `ceil(missing hull fraction × 14.4)` credits, capped at the wallet, preserving the old full-hull price of 15 CR at the new scale; rescue still costs up to 10 CR.

With continuous in-range fire and no regeneration, one starter laser kills a Scout in about 9.7 seconds; three lasers kill a Sentinel in about 12.6 seconds; four lasers kill a Heavy in about 23.9 seconds. Scouts suit starter solo hunts, Sentinels reward filling laser slots, and Heavy damage encourages a group. Equipment and ship prices retain their agreed values. Kill pools, contracts and resource sale prices are tuned together below; actual progression timing and multi-pilot encounters need human playtesting.

### Credit income tuning for the ship roster

The income targets use the first four laser prices: Tern I costs 10,000 CR, Tern II 40,000 CR, Tern III 500,000 CR and Tern IV 1,000,000 CR.
Scouts fund the first fittings; Sentinels fund early hulls and intermediate
items; upgraded or cooperative Heavy hunts fund the million-credit equipment
and hulls. These are provisional playtesting values.

| Encounter | Shared kill pool | Contract (kills / full payout per eligible pilot) | Resource box sale value (min / mean / max) | Solo credits per kill with repeated contracts and all loot sold (mean) |
| --- | ---: | ---: | ---: | ---: |
| Scout | 300 | 3 / 900 | 140 / 200 / 260 | 800 |
| Sentinel | 1,500 | 2 / 4,500 | 700 / 970 / 1,240 | 4,720 |
| Heavy | 10,000 | 1 / 30,000 | 3,340 / 4,670 / 6,000 | 44,670 |

Means use uniform loot rolls. Kill pools and boxes are shared; each contributor
with an accepted matching contract receives its full contract reward. Resource
prices are ten times the original values, preserving the original seven-resource
value order and quantities. Foundry adds Chalksalt at a custom 200 CR with Heavy
drops of 1–3, adding 400 CR mean loot value. A box still belongs to whoever collects it;
there is no automatic cargo split.

Five Scout contracts (15 kills) earn 11,100 to 12,900 CR including sold loot,
before repairs, enough for a 10,000-CR Tern I from an empty wallet with a repair
reserve. The 15 to 30 minute first upgrade target assumes 60 to 120 seconds per
kill including approach, pursuit, collection, station trips and acceptance.
The controlled 9.7-second combat fixture does not establish this cadence;
efficient pilots may progress faster. Scouts without contracts average 500 CR
per kill including loot. The 2,000-CR Vector I is an earlier optional purchase;
it is slower than the free starter Ion engine and is not the first combat upgrade.

At the mean contracted Sentinel income, about 22 kills fund the 100,000-CR
Longwake and 32 fund either 150,000-CR hull, before repairs and fitting expenses.
For three contributors all running Heavy contracts, each kill pays each pilot
33,333 or 33,334 CR before loot. With equal loot collection over time, the mean
is about 34,890 CR each: a 1-million-CR item takes about 29 hunts, and an
8-million-CR hull about 231 hunts. Assuming 1 to 3 minutes per Heavy and
contract return gives about 4 to 12 hours for the hull, spread over several
sessions. Travel, survival, fitting purchases, unequal pickups and downtime
can increase this. The Sentinel-to-Heavy income jump supports the expensive
roster and is a priority for human solo and group playtesting; this sector has
no higher enemy tiers. Full endgame fittings remain longer goals than one hull.

Existing wallets, fittings and cargo quantities survive unchanged; held cargo
sells at the new prices. Accepted and completed pending contracts retain their
saved required kills and payout, including the former 90/150/200-CR terms.
Only newly accepted runs use the new offers. This tuning requires no additional
ledger or network schema change beyond PR 35. Servers determine payouts; use
matching builds so price and offer previews agree with the server.

### Enemy resources, cargo and station sales

This agreed Milestone 3 addition extends alien hunting with physical resource boxes, limited ship cargo and resource sales at Outpost 01. The original seven resources follow the supplied reference order, with increasing value; the approved Foundry extension adds real Chalksalt. Existing kill credits and hunting-contract rewards remain in place.

| Resource | Credits per unit | Scout drop | Sentinel drop | Heavy drop |
| --- | --- | --- | --- | --- |
| Cinderite | 10 | 6 to 10 | 10 to 16 | 18 to 24 |
| Frostspar | 20 | 2 to 4 | 6 to 10 | 12 to 18 |
| Limespar | 40 | 1 to 2 | 4 to 6 | 8 to 12 |
| Emberglass | 80 | None | 2 to 4 | 6 to 10 |
| Jadesteel | 160 | None | 1 to 2 | 4 to 6 |
| Chalksalt | 200 | None | None | 1 to 3 |
| Sunsteel | 320 | None | None | 2 to 4 |
| Violetite | 640 | None | None | 1 to 2 |

Each alien leaves one shared box at its destruction position. The server rolls quantities once; damage repeats and client claims cannot create drops. Stronger types always drop more total units and include more valuable resources.

Living ships collect automatically within 12 m. The nearest ship with free capacity collects first; exact distance ties use peer-ID order. Any connected pilot can collect, independently of kill-credit contribution eligibility. Partial pickups take the most valuable resources first and leave excess units for another pilot or a later trip. Uncollected boxes expire after three minutes. At most 64 boxes exist; a new drop replaces the oldest when that limit is reached. Late joiners receive current boxes. Space loot resets with the server session.

The Waymark holds 400 units; every resource uses one unit. Capacity is defined by ship model for future ship types, and cargo belongs to each individual owned ship. The approved header-free flight HUD retains a cargo FULL warning; routine usage moves to the existing station cargo page, alongside resource quantities, prices and total sale value. Collected cargo survives death, reconnects and server restarts. A future death penalty needs a separate decision.

Press B and choose Trade raw materials. Eight horizontal ore cards use generated high-resolution transparent mineral renders in the supplied reference colors, with unit prices, held amounts, minus/plus and editable quantity controls, sale totals and Sell buttons. Select a quantity of one resource or sell all active-ship cargo. Sales work anywhere while the ship is alive. The server validates the selected amount and saves cargo removal, credit payment and the transaction sequence together before confirming success. Duplicate and stale requests cannot pay twice. A sale that exceeds the wallet limit leaves all cargo intact. Cargo collection also commits before removing units from space; a save failure stops progression.

Save schema 3 adds validated per-ship cargo. Versions 1 and 2 migrate once to empty holds while retaining credits, equipment, contracts and unrelated progression. The operator provisioning tool preserves cargo when rotating credentials. Older servers cannot read schema 3; rollback requires a pre-migration ledger backup.

Capacity, pickup distance, box lifetime, quantities and prices are provisional playtest values. Resource income changes the previous equipment-price estimates; hunting and selling need human economy playtesting before prices are finalized. Resource missions and general crafting remain future work. Refining and resource boosts extend this slice below.

### Resource refining and equipment boosts

The user requested one Refining menu with **Refining** and **Update** tabs, using the current Cargo Trade resource renders and the shared graphite/amber styling. The first tab follows the supplied ore tree: three raw ores above Emberglass and Jadesteel, which feed Sunsteel. Select an output, choose an integer amount or Max, review the ingredient totals and confirm. The active ship's cargo supplies all ingredients and receives the output.

Refining automatically makes missing intermediate ingredients from raw ores. Existing Emberglass and Jadesteel are used first; only their shortfall is produced for Sunsteel. The preview lists the actual resources consumed from cargo and intermediate units made, and Max includes the whole chain with shared Frostspar accounted for once across both recipes. One Sunsteel made entirely from raw ores requires 200 Cinderite, 200 Frostspar and 200 Limespar. The whole batch is one saved transaction; shortages or failed saves consume nothing.

| Output | Ingredients per unit |
| --- | --- |
| Emberglass | 20 Cinderite + 10 Frostspar |
| Jadesteel | 10 Frostspar + 20 Limespar |
| Sunsteel | 10 Emberglass + 10 Jadesteel |

Ship refining omits the Chalksalt catalyst as its existing policy. Violetite production and virtual Catalyst support belong to Foundry below; Violetite cannot be refined aboard the ship. Existing Violetite loot can already be applied to equipment.

| Resource | Laser / rocket damage | Shield capacity | Speed |
| --- | --- | --- | --- |
| Emberglass | +15% | — | — |
| Jadesteel | — | +10% | +10% |
| Sunsteel | +30% | +20% | +20% |
| Violetite | +60% | +40% | — |

The Update tab follows the user's two-row reference: a four-resource bar above illustrated Lasers, Rockets, Engines and Shields cards. Drag a held resource onto compatible equipment (or select both cards), then choose an amount and confirm. A drop never spends cargo by itself. Compatible targets highlight during dragging; incompatible, empty-cargo, pending and offline drops cannot apply boosts. Each equipment card shows remaining rounds/time and a small bottom-left square containing its currently applied resource image; it stays empty without a boost and clears on expiry. Previewing a replacement leaves the active resource icon unchanged until the server confirms.

The Update quantity field caps typed values and spinner/Max changes at the selected resource's current cargo stock. The cap refreshes when selecting another resource or when server cargo changes. Empty stock shows zero with editing and boost application disabled.

One unit provides ten boosted **individual laser rounds or rockets**, or ten minutes for shields/engines. Each installed laser consumes one round when an authoritative volley actually fires; blocked shots and cooldowns consume none. A final partial volley boosts only as many lasers as rounds remain, in laser-slot order. Each laser's own NPC bonus is included before the resource multiplier. The user requested enabling rocket resource updates now that manual rocket combat is implemented. Single rockets and each launcher rocket consume one rocket boost round at launch, including misses; loading and rejected shots consume none. A final partial launcher volley boosts the first rockets in launch order. Damage retains the bonus captured at launch, including after reserve expiry or replacement. Ammunition and live per-ship boosts commit together before projectiles launch.

The same resource adds rounds or duration without changing its percentage. A different resource replaces the remaining reserve only after the player checks an explicit discard warning, as chosen by the user. Boosts belong to the ship; switching hulls preserves its reserve. Shield capacity multiplies the installed total without changing absorption or granting charge; expiry clamps excess charge. Engines multiply fitted cruise and boost speeds without changing acceleration. Applying resources never repairs hull or resets cooldowns.

The user chose timers that count only while online. They count with that hull active, including station menus and rescue; inactive hulls and disconnected pilots retain their time. The server checkpoints durations every five seconds and flushes them on disconnect, shutdown and successful station actions. Abrupt termination can restore up to five seconds of unused duration. Weapon-round consumption saves before damage, so consumed rounds cannot return after restart.

The user requested ship refining anywhere because its ingredients come from the active ship's cargo. Refining is available outside outpost range, while moving and immediately after damage. It still requires a connected living ship, the current ship life, sufficient ingredients, successful persistence and sequence protection. The Update tab follows the same rule for equipment boosts. Save schema 5 adds validated per-ship boost reserves and migrates schemas 1–4 while preserving progression; provisioning and credential rotation preserve boosts. Rollback needs a pre-migration backup. These resource actions were introduced in network schema 10; current schema 21 requires matching clients and servers. Offline mode refines and boosts through its in-process server; only the storage-failure preview disables these actions. Balance and timer feel need human playtesting; Rocket weapons and Foundry are implemented below.

### Persistent Foundry industry

The Foundry labels its raw ores Cinderite, Frostspar and Limespar. It refines Emberglass, Jadesteel, Sunsteel and Violetite, with Chalksalt as the physical catalyst. Resource and module IDs are stable across saves and network messages.

The user approved the original station concept and the industry specification
on 2026-10-08, then requested a closer match to its detailed station artwork and
reference module windows using the shared graphite/amber styling. The live page
uses original concept-derived illustration with clickable labels and leader lines,
module-specific tables/recipe diagrams, comparison build costs and footer controls.
It fills the navigation content area and uses detailed transparent Standard/Advanced
robot renders in Productivity, as requested in the follow-up visual review.
Foundry replaces its coming-soon menu page and is available docked
or while browsing menus in flight, independently of station service restrictions.
It uses the existing authenticated dedicated server, pilot ledger, economy request
sequence and per-ship cargo; there is no client-owned economy.

Twelve clickable modules provide Basic, Solar, Storage, level-1 Transport, three
raw collectors, four refineries and Catalyst. Exact recipes are 20 Cinderite +
10 Frostspar → Emberglass; 10 Frostspar + 20 Limespar → Jadesteel; 10 Emberglass +
10 Jadesteel + one catalyst → Sunsteel; 10 Sunsteel → Violetite. Catalyst supplies
virtual throughput, consumed before real Chalksalt. Virtual support never becomes
stock, cargo or saleable ore. Lower Catalyst limits throughput rather than upgrades.

The read-only Foundry forecast opens with stock trends and supply warnings.
Its detail view shows production, consumption, stock
and storage limits over 24 hours from the latest snapshot. Pilots can trace
recipes in both directions and inspect bottlenecks and suggested upgrades.
Estimates have no effect on authoritative industry or orders.

Independent ore capacities, deterministic power admission, proportional shared
Frostspar allocation, manual controls and blockers constrain production. Concurrent
upgrades deduct configured credits and raw ore, pause industrial output and keep
the completed level until the timer finishes. Basic caps other target levels at
20; Transport cannot upgrade. Canceling forfeits credits/raw ore. Infrastructure
retains completed-level service; construction uses completed-level power and
continues while disabled. Instant construction also requires the ordinary cost.
Instant construction costs twice the normal build credits and requires the same
raw ore; finishing a paid job scales its equal-to-normal acceleration fee by the
remaining construction time. Instant transport remains a flat 125,000 credits.

The server settles ore on fixed UTC minute boundaries and integrates job, robot
and delivery events at their real times. Saved fractional progress and clock phase
make offline advancement independent of menu refresh frequency. Blocked work
cannot accumulate a large catch-up burst. Robots have twelve slots per collector,
48-hour active lifetimes, Advanced-first queued replacement and additive +1% Standard
or +4% Advanced boosts, priced at 250 / 5,000 credits respectively. Queued robots do not age.

One lab-to-ship shipment removes stock at dispatch, validates free cargo then and
delivers once to that dispatch ship, even after hull switching or cargo filling.
Delivery may overfill cargo, blocking collection until space is freed. Premium
halves duration. Ship-to-lab transfer and ore combat bonuses are outside this work.

[Balance v1](assets/skylab/balance-v1.json) explicitly supplies all level values as
Dorbit development data. New/migrated
pilots get all modules at level 1, 1,200 of each raw ore, sufficient solar power,
Premium off. Foundry uses credits exclusively: legacy wallets convert at 100:1;
instant send costs a flat 125,000 credits for any valid manifest. Chalksalt artwork, sale price and Heavy drops are custom
Drobit choices requiring playtesting. Premium is an optional operator-set duration flag; no real-money purchase flow is introduced.

The historical save-schema-7 migration preserved versions 1–6 before admission, including both earlier
ammunition/boost and industry layouts. Legacy industry wallets convert once at
100 credits per unit; active/queued robots retain their lifetime.
These changes were introduced in network schema 16; current schema 21 requires matching client/server builds. See [implementation policies,
rounding, operation and remaining balance gaps](docs/skylab.md). The screenshot's
454/870 power budget and exact inventories/capacities remain a separate debug fixture.

### Research skill tree

The user requested a personal skill tree on 2026-10-17 and chose the starting
rules below. It is the first slice of the personal research proposed for the
reclamation campaign in [PR #76](https://github.com/Timerk/Dorbit/pull/76). Story
steps and hunting contracts award research points; chapter 1,
[Operation Groundwork](#implemented-chapter-1-operation-groundwork), teaches
Foundry and the first research level.

A Research console page shows three rows. Each skill has five levels, and each
level costs one research point plus refined Foundry stock. A skill unlocks once
the previous skill in its row is complete.

Each skill has an original generated equipment illustration in its node and
selected-skill detail panel, with cyan Defense, violet Economy and orange-red
Offense accents. Artwork and prompts live in `assets/ui/research`.

Values are cumulative per skill:

| Row | Skill | Effect at levels 1–5 |
| --- | --- | --- |
| Defense | Reinforced Plating | +5,000 / 10,000 / 15,000 / 25,000 / 50,000 max hull |
| | Shield Capacitors | +4 / 8 / 12 / 18 / 25% shield capacity |
| | Field Repairs | +5 / 10 / 15 / 20 / 30% repair robot speed |
| | Shield Harmonics | +2 / 4 / 6 / 8 / 12 percentage points absorption (max 100%) |
| | Composite Armor | As Reinforced Plating |
| Economy | Cargo Compression | +4 / 8 / 12 / 16 / 25% cargo capacity |
| | Salvage Drones | +2 / 6 / 10 / 15 / 20% resources from collected boxes |
| | Bounty Claims | +4 / 8 / 12 / 18 / 25% of the pilot's alien kill credit share |
| Offense | Catalyst Targeting | +2 / 4 / 6 / 8 / 12% laser damage against aliens |
| | Guidance Systems | +1 / 2 / 4 / 6 / 10 percentage points rocket hit chance |
| | Warhead Tuning | +2 / 4 / 6 / 8 / 15% rocket damage |

Skills for experience, PvP, mines or evasion can follow once those systems exist.

Scout, Sentinel and Heavy contracts award 1, 2 and 4 research points with their
credits. Runs accepted before this change pay their offer's current points.
Each level takes Foundry stock: 50 Emberglass + 50 Jadesteel; 100 Emberglass +
100 Jadesteel + 10 Sunsteel; 25 Sunsteel; 50 Sunsteel + 2 Violetite; 80 Sunsteel
+ 5 Violetite. Pilots can hold at most 30 of the 55 levels, so they must specialize.
A reset refunds all points but not materials. It costs 100,000 credits and doubles
each time, capped at the 2,000,000,000-credit wallet maximum from the 16th reset
onward. Resets that would leave cargo or a Foundry shipment above the reduced
Cargo Compression capacity are refused.

Learning and resetting work anywhere and use the economy request
sequence; research changes apply immediately to the flying ship. Research lives in
the pilot's saved equipment record, absent meaning nothing researched, so save
schema 8 is unchanged. Network schema 21 requires matching builds. Bounty Claims
adds to the pilot's own share without reducing others'. Salvage Drones bonus units
do not come from the shared box; fractional units round up by chance. Effect
values, point rewards, material costs, the level cap and reset price are
provisional playtesting values.

### Manual single rockets and launchers

The user requested independent manual single rockets and fitted Rook
launchers alongside lasers in Milestone 3. Rocket Turbo and automatic rocket
firing are deferred at the user's request. No subscription mechanics are added.
The shared quickslot picker also selects four single-rocket types and two
launcher types, with separate counts and controls: F fires one single rocket;
G starts loading an empty launcher or fires every loaded round, including a
partial volley. Both actions are rebindable. The bar shows cooldowns, loading
time and capacity dots and provides an Unload button. It sits above the three
bottom status cards to fit the additional controls at 960 x 600.
HUD customization moves, scales, hides and restores every ammo selector and
rocket action together as one bar. HUD placement mode disables selection and firing;
quickslot customization through `+` leaves flight and weapon shortcuts active.
The user requested original generated item artwork: six distinct transparent
rocket icons and Rook I and Rook II launcher renders are shared by the shop and ammo bar.
The equipped launcher is also pictured on its fire/load button. Prompts are
recorded in `docs/rocket-art/generation-prompts.md`.

Single rockets are inherent to every hull and need no launcher. Kite I,
Kite II, Kite III and Kite IV retain absolute maximum damages of 1,000,
2,000, 4,000 and 6,000. Game defaults are respectively 310/310/335/335 m
range, 70/80/90/65% hit probability and 150/170/190/190 m/s projectile speed.
Every accepted shot consumes one round and starts a shared 2-second cooldown,
including misses. Successful damage varies from 80 to 100% of maximum. Probabilities, variation, distances and timings are playtesting defaults. Settings live in `Ammunition.ROCKETS`.
Rockets use target tracking without a laser forward-arc requirement. No rocket
reaches less far than the 310 m player laser range, so any target the lasers
can hit is also a valid rocket target.

Every hull has one dedicated launcher slot. Rook I holds three rounds and
Rook II holds five. Rook S and Rook H are dedicated launcher ammunition,
with fixed 2,000 and 4,000 damage respectively; configured variation defaults
to 1.0–1.0 and accuracy to 100%. Both use 310 m range and 170 m/s speed.
Loading reserves one unit per second; activating again fires all loaded units.
After firing, loading is blocked for three seconds. These timings live in
`RocketWeapons`. Single and launcher cooldowns survive ammo/ship changes.

The server owns validation, hit/damage rolls and projectile travel. It rejects
friendly targets, inactive or returning aliens, safe-zone fire, other worlds,
out-of-range shots, empty ammo and cooldown attempts. It binds each projectile
to the original target and encounter life. Death, encounter reset, map/world
transition or an attacker flight-life change invalidates pending impacts with
no refund. Existing shield absorption, hull damage and contribution/reward
paths apply. Reliable confirmed launch/resolve events render cosmetic homing
rockets, exhaust and impact flashes. Each volley has distinct visual paths;
presentation never applies damage. Effects respect the existing quality budget.

Owned inventory includes loaded reservations; HUD available counts exclude
them. Loading reserves rather than permanently debiting inventory. Firing
commits the exact volley debit before launching. Unload, ammo change, fitting
removal, hull change, rescue and reconnect release unfired reservations. This
also preserves unfired units through a server crash without requiring refunds
or a second saved reservation ledger. Failed saves cancel firing and stop
progression. Per-peer request sequences reject replayed firing intentions.

| Rocket or launcher | Price |
| --- | ---: |
| Kite I | 100 CR per rocket |
| Kite II | 500 CR per rocket |
| Kite III | 500 CR per rocket |
| Kite IV | 700 CR per rocket |
| Rook S | 1,500 CR per rocket |
| Rook H | 2,500 CR per rocket |
| Rook I | 500,000 CR |
| Rook II | 1,500,000 CR |

Rocket orders are batches of 100. Rocket economy needs playtesting.

The historical save-schema-7 migration preserved schemas 1–6 and granted
100 Kite I once, with zero other rocket ammo. New pilots receive the same grant.
The provisioning tool supports the same migration and launcher fittings.
Back up the ledger before upgrading; rollback needs a pre-migration backup.
These changes were introduced in network schema 16; current schema 21 requires matching client/server builds. Resource rocket
boosts use the existing per-ship reserve and combat journal formats; no new save
or network schema is required. Laser/timed reserve behavior is unchanged.

## Multiplayer and hosting

### Dedicated server direction

The user chose a dedicated Linux server at the start of Milestone 3. Everyone connects to the same server; playing alone means being the only connected pilot. The server runs independently of any player's game client and controls movement, alien behavior, damage, rewards and action validation. The normal client has a connection menu and does not fall back to a playable offline world.

Clients predict their own facing and send it with each flight command. The server does not adopt it directly. It turns each remote ship toward the requested angles at no more than 720°/s, plus one 50 ms command interval of allowance for network jitter. Firing arcs, rocket launch points and snapshots use this server-limited facing. That rate lets a 180° mouse flick complete in the 0.2 seconds normal steering already takes, so local steering and prediction are unchanged; a modified client can no longer snap onto a target behind it. The rate remains a playtesting setting, and the limit is required before any PvP work. This facing limit did not change the then-current network schema 15 (current is 33).

World snapshots (introduced in network schema 18; current is 33) send each viewer one batched, unreliable binary packet per 20 Hz tick, containing every pilot and alien on its map. Each entity is packed once per tick. Owner-only velocity, progress, ammunition, rocket and boost state ride in the owner's own entry. Model, stats, fitting, contracts, alien kind and home position travel reliably only when they change, and are resent when a viewer starts a new map visit. Each entry names the profile revision it was packed with, and clients skip an entity until that revision arrives, so fresh state is never combined with an outdated model or fitting. With ten pilots and five aliens on one map this cut measured traffic from about 6.9 KB and 16 datagrams to 0.9 KB and one datagram per client per tick. Interpolation, reconciliation, per-entity sequence checks and map-visit rejection are unchanged.

Client requests that can save the ledger (station, Foundry, player trade, contract and repair requests) share a per-pilot server budget of 20 requests at once, refilling at 10 per second (`RequestBudget`). Each accepted request can rewrite the whole ledger on the server's main thread (about 2–5 ms p95, see PERFORMANCE.md), so without a limit one modified or faulty client could stall combat for everyone. Normal play never reaches it: the UI keeps one station or trade request in flight and refreshes the Foundry every 15 seconds. Over budget, the server saves nothing and replies "Server busy. Try again." through the normal station, trade or message reply, so the client's waiting state clears; the request consumes no sequence number, the pilot stays connected and the server logs the first rejection of each burst. The budget is forgotten when the pilot disconnects. Flight inputs, rocket, ammunition, docking, launch, jump and wingman requests are not budgeted because they do not save the ledger. Offline mode runs the same server rules, budget included.

The first implementation runs headlessly from source with Godot 4.7.2 on Linux x86-64, initially in Ubuntu on WSL2. It supports ten client pilots without a host ship and keeps simulating when everyone disconnects. Offline mode (`--offline` and the browser build) is a separate single-player progression path, never mixed with dedicated-server credentials or saves; see [offline mode](#offline-mode). The listen-host mode remains a development fixture.

The flight menu stays centered and readable across supported window sizes.
Quit to main menu also stops a temporary development host and returns to the
offline pilot. Connected clients retain their session and use server docking,
including clients launched with `--offline` that subsequently joined a server.

The persistence slice adds operator-provisioned stable pilot IDs and private credentials, with one login per pilot. The server saves credits after each reward or charge and restores them on reconnect or restart. Invalid saves and write failures stop progression for operator recovery; each successful write retains the previous ledger as a backup. Save ownership belongs to the server; there is no client-owned wallet to transfer between worlds. Position, health and encounter objectives remain session state. Equipment purchases were implemented after this slice, as described above.

A netcup Linux VPS has passed initial two-client internet testing. The graceful shutdown fix is deployed and has passed a live stop/start and full VPS reboot with unchanged saved credits. A separate VPS systemd service passed a two-release update/rollback rehearsal. Abrupt crashes and power loss still require operator recovery. Repository-owned periodic off-machine recovery tooling now provides encrypted stopped-server copies, bounded retention, failure status and a disposable restore rehearsal; see [periodic recovery](docs/periodic-recovery.md). Destination, RPO, alert delivery and production schedule installation remain hosting work; this does not establish whether an external routine already exists. Pilot provisioning, token rotation and save recovery are documented in README.md. ENet traffic remains unencrypted; the user chose Tailscale for private friend-group access. The VPS and both operator PCs are enrolled, with key-only OpenSSH and game access over Tailscale; restricted friend-group grants remain to be configured as described in DEPLOYMENT.md. No public account service or automatic matchmaking is included in the initial server.

### Offline mode

The user decided (December 2026) that the browser build gets no public online
server. Offline mode instead plays the full single-player economy, so a visitor
can earn credits, buy and fit equipment and ships, take contracts and story
steps, collect and refine cargo, run Foundry and research, and open galaxy gates.

- **Same rules.** Offline mode starts an unchanged dedicated-server `Sector` in
  the same process (`OfflineAuthority`), in its own 3D world and multiplayer
  branch, and connects the normal client to it through an in-memory
  `LoopbackPeer`. Every reward, charge and station action runs through the
  dedicated server's handlers and `PilotStore`; no rule is duplicated in UI code.
- **One guest pilot.** The offline save holds one pilot, `guest`, in the
  standard `pilots.json` format under `user://offline-pilot/`: browser storage on
  the web, and a folder separate from any server data or credentials on desktop.
  It starts like a newly provisioned pilot. Server preview tools stay off.
- **One small save file.** The user chose (December 2026) simple offline saves
  over the dedicated server's crash protection. `OfflineStore` keeps the
  `PilotStore` rules but writes only `pilots.json`, rewritten whole through a
  temporary file and a rename: no combat journal, backup, ledger lock or
  multi-file recovery. Rewards, purchases, fitting, contracts and other station
  results are written at once. Ammo and boost use in combat is written at most
  about once a second, so a crash or closed tab can lose up to about a second of
  it; in the browser the IndexedDB copy follows each write by about a frame. A
  write failure ends the offline session with a message and is never shown as
  saved. IndexedDB copies run one at a time, in order. A copy that fails is
  retried with backoff, four tries in all, and a slow one is waited for, so slow
  frames or a busy device do not end the session; later writes queue behind it.
  A copy counts as finished only once its IndexedDB transaction is over. Only
  failure on every try, or a copy unanswered for 60 s of play time, ends the
  session. That failure is final for the page: nothing more is copied, since
  the unanswered copy may still land, and the player is told recent changes
  may be lost and to reload to continue from what browser storage kept. A save
  reload waiting behind such a copy fails, so the tab plays without saving and
  releases the lock. Play time advances with animation frames, at most 50 ms
  per frame, and not in a background tab. The dedicated server's `PilotStore`, journal and
  lock are unchanged.
- **Damaged and unreadable saves.** A save that is invalid, or not this game's
  guest pilot, is kept as `pilots.json.corrupt` and a new pilot starts with a
  notice. A save that cannot be read is left alone, and that session plays
  without saving, with a notice.
- **One writer, no takeover.** Only one copy writes the save. The browser tab
  that gets the Web Lock at once reloads the save from IndexedDB under the lock
  and writes it. Other tabs, and every tab in a browser without Web Locks, play
  the saved pilot in memory with "Progress is not saved in this tab". The
  owner's IndexedDB copies always include the offline save folder, whatever the
  file timestamps. On desktop the first copy creates `owner.lock`; another copy
  plays without saving. The user decided (December 2026) that a desktop lock is
  never cleared automatically, since a crashed copy's lock looks like a running
  one: **Recover save lock** in Settings clears it after the player confirms no
  other copy is running.
- **Reset.** Settings has **Reset progress**, which needs a second press within
  five seconds, deletes the save file and docks a new pilot at Outpost 01. Only
  the copy that writes the save can reset it. In the browser, success is shown
  only after the new save reaches IndexedDB.
- **Login.** The in-process login has no wall-clock timeout. Automatic offline
  reconnects stop after three sessions in a row fail to log in or to receive the
  first sector, with a message to reload or reset.
- **Limits.** Player trading needs a second pilot, so it has no partner offline.
  Desktop `--offline` can still join a dedicated server from Connection; the
  offline pilot returns afterwards.
- **AI wingman.** Offline play brings an AI wingman, on by default and switched
  on the Overview above START; the choice is saved with the device settings. The
  offline server flies it as an NPC `Pilot` with `WingmanBrain`
  (`scripts/wingman_brain.gd`, shared with the `--wingman=1` playtest bot),
  through the normal flight, weapon and damage code, and streams its state to
  the client. It is never a session pilot: it has no credential, ledger entry or
  reward share, and only the offline in-process server may create it. Aliens
  target it like a pilot. Its kills pay the player the full reward only when the
  player damaged that alien life; its solo kills pay and drop nothing. It
  launches and docks with the player at collision-checked slots, follows them
  through gates but not into galaxy gate arenas, regroups when left 400 m behind,
  and relaunches eight seconds after destruction, unaffected by the player's
  rescue. It is always labelled WINGMAN-BOT / AI in its own colour, and its first
  launch notes that the full game is multiplayer with other pilots. Formation
  and escort tuning need playtesting.

### PR playtesting on the existing VPS

One manually deployed preview instance shares the current VPS with production.
The operator chooses an open PR from this repository; Linux server and Windows
client are checked and built from the same frozen head commit before preview
deployment. Gameplay PRs can remain unmerged during playtesting, including stacked
branches such as equipment and contracts. Fork PRs cannot deploy.

Preview has its own service, Linux user, deployment key, UDP port, private test
pilot and save directory per PR. An explicit fresh-save option archives old test
data first. Production saves and pilot credentials are never copied into preview.
The operator can stop preview before a production session with friends. Preview
does not start at boot. No CPU or memory limits are needed for the current solo
development phase; both instances share host resources. Production deployment
remains a separate manual action. See DEPLOYMENT.md for setup and recovery.

### Real-time netcode rework

The user agreed to rework client/server movement networking into a measurable,
demonstrable system. The work spans six stacked PRs, measuring first. Gameplay
stays server-authoritative. Clients never send wallet, health, hit or reward
outcomes.

1. **Network simulator and netcode overlay.** An in-process threaded UDP relay
   sits between the client's ENet socket and the server. It adds latency,
   jitter, loss and duplication in both directions, so ENet's real reliability
   and ordering still apply. It is opt-in: a debug setting or `--netsim`,
   applied on the next connection. Once it's on, the sliders change conditions
   live. F8 toggles an overlay in the F3 style showing the sliders, RTT, bytes/s
   up and down, snapshot arrival jitter, the latest and largest correction, and
   a translucent server ghost. Baseline numbers are recorded at 0, 100 and
   200 ms, each with 0% and 5% loss.
2. **Ticks, input sequencing and reconciliation.** The 60 Hz simulation tick is
   numbered. Each client input carries its tick, sequence number, movement,
   boost and requested facing, and sends are redundant so loss doesn't drop
   inputs. The server buffers inputs per pilot and consumes exactly one per
   tick. Snapshots carry the server tick and each pilot's last processed
   sequence. The client rewinds to the authoritative state, replays
   unacknowledged inputs, and hides corrections with a decaying render offset.
   The 720°/s facing limit and life checks remain.
3. **Snapshot interpolation.** Remote pilots and aliens render about 100 ms in
   the past, between two buffered server-tick snapshots. When the buffer runs
   dry they extrapolate for at most 250 ms. The overlay shows buffer depth and
   underruns.
4. **Snapshot encoding.** Positions, angles and health are quantized. Each
   viewer gets fields delta-encoded against the last snapshot it acknowledged,
   falling back to full state, and packets stay under the ENet MTU. Bytes per
   client per second are reported before and after.
5. **Degraded-network tests.** Headless multi-client playthroughs run through
   the relay at 150 ± 30 ms with 5% loss in both CI jobs. They assert limits on
   worst correction, lost inputs and bandwidth, and that hits and rewards stay
   authoritative.
6. **docs/NETCODE.md.** Architecture, a timeline, tradeoffs and before/after
   tables. The user approved a short README link to it; restructuring the
   README still needs their approval.

The interpolation delay, extrapolation cap, correction smoothing and the
redundancy count are playtesting settings. Each PR bumps the network schema.
On 30 November 2026 the user playtested the deployed build. They used a scripted
second pilot, and the simulator at up to 255 ± 50 ms with 10% loss. Flight,
remote ships and combat stayed smooth and responsive. The user judged that
worse than real conditions, so the settings keep their current values. Raise
the interpolation delay first if remote ships stutter on real links.

## Ship visual refinement

The user requested a visual refinement of the existing twelve playable ships
using the generated Waymark hangar image as the quality reference. Generate
matching concept turnarounds for the roster, including fixed angles and
undersides to support modeling, then update the editable Blender studies and
their game exports. Keep each base ship's recognizable silhouette and colors.
The shared finish uses fitted armor, recessed machinery, machined trim and
restrained copper markings. The concepts are design guidance; one mesh supplies
consistent final angles where generated views disagree. See
ship concepts (`art/ship-review/concepts/README.md` in the art archive).

Following model review, the Crosswind has a longer forward hull and a sharper,
tapered bow, retaining its paired rear turbines and swept wings.

The Waymark is the first in-game material benchmark: fitted panels receive
individual roughness variation and subtle normal-map grain, with coated blue
armor separated from exposed metal. The docked overview shows the active hull
in a lit, rotatable 3D hangar using the same mesh and materials as flight.
Its isolated preview renders on demand and stops when hidden. The user accepted
the Waymark finish and distinct cockpit glass, then requested the same treatment
across the remaining roster. All twelve hulls use portable surface maps, coated
colored armor, exposed metal and dark tinted cockpit glazing; Godot review views
and shop thumbnails show the actual game finishes.

Following size review, the Pinhole is the smallest hull. Its exported visual
bounding diameter is 3.5 m, half the other hulls' 7 m default, with the same
scale used in flight, the hangar and shop previews. Catalog `visual_diameter`
controls export size independently of the shared gameplay collision sphere.

The hero finish adds fitted service covers, recessed cooling grilles and
position lights to the twelve existing hulls. Satin livery, primer and exposed
metal separate the panels under dock and flight lighting. Shared 2K atlases
carry chipped paint, streaks, hatch seams, rivets and registration marks.
Cockpit instruments, running lights and the recessed drive throats are emissive.
The original hull geometry, catalog dimensions and exhaust coordinates define
the fit. Compare the [Godot before-and-after views](docs/ship-materials.md#hero-finish).

The user requested an exhaust animation when ships accelerate, styled as a
futuristic drive rather than a chemical rocket. Every modeled nozzle emits a
shader-only ion plume: a white-cyan core fading to blue, travelling energy pulses
and helical filaments, with a matching nozzle glow. Nozzles idle with a faint
glow, holding cruise sustains a short plume, and forward acceleration stretches
it to full length. Boost lengthens it further, tightens the pulses and shifts the
tail toward violet. Clients infer thrust from each ship's rendered motion and
boost energy, so remote pilots animate without network or save changes;
dedicated servers create no exhaust. Plume length, brightness and colors remain
playtesting settings.

This is presentation work on the existing roster within the current milestone.
Ship statistics, collision size, equipment, ownership and progression retain
their agreed behavior. Art acceptance and performance on representative
friend-group hardware still require user review.

## Alien model review

The user approved the generated Scout, Sentinel and Heavy spacecraft concepts
and requested editable models and renders. The existing amber, crimson and
violet identities guide fitted armor, machined trim, exposed wing mounts,
recessed drives and sensor slits. Scout retains a narrow hull and long crescent
wings; Sentinel has a broader wedge and angular talons; Heavy adds reinforced
shoulders and a thicker ventral armor block. See the
alien model review (`art/alien-review/README.md` in the art archive) for Blender sources, portable
textured GLBs, surface maps and six consistent views rendered from each mesh.

The user requested a more detailed match to the approved concepts after reviewing
the first models. The refinement adds contoured interlocking plating, machined
chine blades, exposed hydraulic joints and service bays, ribbed cannons, layered
drive cowls and turbine throats. Heavy gains a raised overlapping command shield
and shorter talons; Sentinel and Heavy have distinct exhaust grilles. Packed 4K
surface maps include coating chips along real polygon edges, seam grime and
brushed wear. Each craft also has three actual mesh close-ups for detail review.

This is art for the existing three alien types within the current milestone.
Following approval of the detailed models, the user requested game integration.
Derived runtime GLBs face -Z with +Y up and preserve the previous visual size
tiers. Flight and contract previews share the same meshes, with generated
distance LODs and three shared 2K material maps per type. Editable review models
retain their packed 4K sources. Collision sizes, alien statistics, combat and
destruction size retain their existing behavior; dedicated servers do not load
the visual meshes. Representative-hardware performance still needs playtesting.

Following playtesting, the user requested brighter aliens with more contrast
against the space background, including at close range. The first answer was a
flat emission lift, which hid the shading. Since December 2026 the hulls are lit
instead (`AlienFinish`, `shaders/alien_hull.gdshader`): painted plates, bare metal
and recesses are separate materials with baked contact shade, panel seams and
wear, and a soft key and a rim in the type's colour grow with distance so every
type stays readable at 60 to 250 m. `tools/bake_alien_surfaces.py` writes the
baked map and its second UV set for each GLB. Brightness remains a visual
playtesting setting.

Every alien with an authored model has engine plumes in its own colour
(`AlienDrive`; add a line to `NOZZLES` for a new alien). Thrust, banking and pitch
come from the motion the client already draws (`AlienMotion`): light fighters snap
into turns, heavy hulls roll slowly. This changes the artwork only. Position, aim,
collision, AI and network state do not see it, and reduced motion keeps hulls
level. Dedicated servers create none of it.

Following cooperative visibility feedback, stronger aliens now have larger
visual models. Relative to their prior sizes, Sentinel is 1.15x, Heavy 1.5x and
Raider 1.4x; M3 Marauder/Warden are 2.0x/2.4x and M4 Ravager/Overlord are
3.2x/3.5x. Scout and Skirmisher keep their sizes. Strength produces a steadily
increasing visual size across the roster, with the largest silhouettes reserved
for M3 and M4 group encounters. Contract previews frame the same scaled models;
shield, impact and destruction presentation follow the larger hulls. Gameplay
collision and click-selection spheres remain 2.2 m, and combat statistics and
rewards retain their tuning. No mesh detail or additional geometry is added.
Size multipliers remain subject to group playtesting.
Rendered flight captures at 90 m: [M3 Warden](docs/feedback/connected-map-warden-enlarged.png)
and [M4 Overlord](docs/feedback/connected-map-overlord-enlarged.png).

## Performance

Reference PC supplied by the user:

- CPU: AMD Ryzen 7 5800X.
- RAM: 16 GB.
- GPU: AMD Radeon RX 7600.

Other players generally have Ryzen 5 7600X-class or better CPUs, 32 GB RAM, and RX 6800-class or better GPUs.

The proposed target is 60 FPS at 1440p on the reference PC, with adjustable graphics settings. This is a development target requiring measurement, not an established minimum specification or a performance guarantee.

Test representative encounters with approximately 10 players, active aliens, and weapon effects. Determine the alien count and scene complexity budget through measurement. Check performance throughout development, starting with the first prototype.

Map scenery is built for the local pilot's current map at startup and for other
maps on first entry. Visited scenery stays cached until the sector is freed, so
return jumps avoid rebuilding geometry; memory grows with visited maps and can
approach the former four-map allocation after visiting all of them. First visits
use a brief gate-transit cover while geometry and the first frame render. All map
colliders, gate range/protection data, arrival positions and alien populations
exist from startup, including on dedicated servers, which build no visual scenery.
Each distant asteroid belt uses three instanced batches. M1 and M2 use their
own distant rocks with up to 900 triangles. M3 uses 320-triangle iron slag.
Frontier shows 73 sharp 80-triangle shards per batch, and every other batch has
160 instances. The gate arenas share three 320-triangle meshes and three
compressed, mipmapped 512 px material maps. Foreground rocks use Godot's
imported mesh LODs. All seven maps keep the
existing 512 px sky radiance cubemap.

## Art and tools

Use placeholder ships, a simple station, and basic effects initially. Custom modeling is not a prerequisite for the first playable version.

Blender is a free, open-source option for creating models later. Properly licensed third-party assets are another option.

Dorbit uses its own names, interface and audio. Further refine the ship and alien designs for the public game.

The precise visual style and detailed asset pipeline remain open. Improve models, lighting, effects, and sound progressively after the core gameplay works.

The twelve ship meshes and model previews live under `assets/ships` and `assets/ui/ships`. Keep the editable studies from PR 14 under `art/ship-review` in the art archive. See [playable ships](docs/ships.md) for the roster, export conventions and art history.

### Outpost 01 environment art

Outpost 01 looks out on a blue and teal nebula and the war-damaged colony
ocean world. Surface shading adds coastal variation, sun glint, layered cloud
cover with offset shadows, surviving night settlements and a luminous atmospheric
limb. Broad nebula glow gives way to narrow dust lanes and emission filaments.
Star clusters, distant galaxies and a structured solar corona enrich the sky.
The corona tracks the flight light and the existing lens flare.

The hunting grounds between the station and the M2 gate form a lane through
fractured basalt: a column cliff on the left, piled blocks and a torn frigate on
the right, and rock banks that recede into blue dust. The middle stays clear so
enemies read as silhouettes. M1's 24 physical asteroids share the basalt and turn
slowly inside unchanged collision spheres. Everything else in the lane is client
scenery without collision. It stays at least 26 m off the straight runs between
the station, gates, relay and survey sites, and it crumbles near the hull and
along the line to the selected target, so it never looks solid at contact. Low
keeps every large rock and the wreck but draws half the loose stone and no wreck
lights. See [the lane's art](assets/sector/lane/README.md).

Outer Patrol is a working quarry in orbit, taken over by the aliens. Terraced
sandstone carries the bucket wheel and its haul roads, a cutter still grips the
ledge beside the M1 gate, and a broken ore hauler lies on the bench across the
lane. Rock banks ring the hunting grounds and thin into amber dust, with open sky
between them. Teal stays reserved for aliens: their sculpted collectors hang over
the planet, and enemies stand out against the brown stone. M2's 24 physical
asteroids, the mineral vein and Kepler's ore bodies share the sandstone inside
unchanged colliders. Everything else is client scenery without collision. It
stays at least 40 m off the straight runs between gates, Kepler, the relay and the
survey sites, and it crumbles near the hull and along the line to the selected
target. Low keeps every large rock and machine but draws half the rubble. See
[the quarry's art](assets/sector/patrol/README.md).

In Debris Fields the pilot enters Ashfall's breaking yard beside an exposed
rib arch. A carrier about 600 m long has broken across its flight decks.
An alien cutter grips the bow, and the crossing from the M4 gate to the relay
passes through the gap to the drive section. Loose plates, engine parts and
torn frames gather around the hunting grounds in red dust. The wrecks stay
at least 40 m from straight flight routes and clear the pilot's hull and line
of fire to a selected target. Low keeps the wrecks and halves the splinters.
The eight physical drive banks and 24 iron slag asteroids retain their original
collision shapes. See [the yard's art](assets/sector/yard/README.md).

On Frontier a snapped ivory ring rises from ash-coated volcanic glass. Black
roots grip its recessed service deck. The broken arcs above the planet share
the same hull and docking collars. Silver light shines through the ash behind
the span, with teal concentrated in the growths and the Meridian Relay. The
24 asteroids, ten field reeds and eight resonators retain their physical hulls.
The span and loose glass stay at least 40 m from straight flight routes and
clear the camera and selected target. Low keeps the landmarks and thins the
small shards. See [Frontier art](assets/sector/frontier/README.md).

Blender supplies three asteroid families with narrow fracture bevels, deep impact
craters and shared basalt, regolith and mineral seam maps. Derelict freighters
have exposed frames, stained paneling, emergency lights and a sheared radiator. An external
supply gantry with cargo racks dresses the station's reconstruction area
beyond the flight boundary. The runtime art renders on both the Cinematic
(Forward+) and Compatibility renderers (see [cinematic rendering](#cinematic-renderer-and-graphics-presets)),
and dedicated servers build only obstacle physics. Editable Blender sources and
review renders live under `art/environment-upgrade/` in the local archive.

The Outpost sun and dimmer reflected light give the colony a visible night
crescent. Settlement lights fade out across the shadowed half of twilight. The
colony's broken defenses form a debris belt with scattered deck sections and
smaller fragments. The supply gantry uses weathered enamel, marked loading
bays and recessed work lights.

### Twin Tidal Docks at Outpost 01

The approved fourth study defines the Home landmark. Two unequal towers frame
an open amber U beyond a long working apron. A stepped workshop and hovering
freight line the deck, with an inhabited crossbeam and a hanging keel below.
The flight model spans about 459 m across, 387 m deep and 234 m high. The
scale and the service point near the apron keep the docks legible from a
normal chase approach without a special field of view or zoom.

Outpost 01 retains its name, progression, console, rescue and services. Service
and protection extend 120 m from the marked point. The tower gap is optional.
Autopilot aims to stop 50 m from the marker and can choose a clear alternative
when the radial endpoint is inside the structure. Clients and servers share
the same station collision manifest. The authority assigns launch and rescue
positions above the crossbeam and checks for returning pilots before release.
Twin Tidal Docks introduced network schema 28. The earlier Reclamation builds used schema 30 to distinguish the new docks from the earlier campaign preview. Saves are unchanged.

The selected ship lifts off the deck and banks right into open space.
The desktop shot hands over to the live chase camera. Flight input skips it
immediately. Ten hover carriers shuttle freight between loading stops along
the shoulders while twelve stay parked. The center lane stays open. This
traffic runs locally without collision or network updates. Pausing freezes
the carriers. Reduced motion also freezes them and skips the departure shot.
The renderer batches fittings by size and location, keeps the structural frame
visible at range and instances hover freight. Home uses the blue dust sky
from the same study. Other sectors keep their existing skies.

The docks wear a reusable [surface kit](assets/sector/surfaces/README.md) of
armour slabs, hull plates and deck panels sized in metres, with joints, hatches,
run-off stains and worn edges. Painted tower numbers, registry text, berth rings
and hazard stripes carry the station's identity. The wet-looking deck reflects
the workshop, towers and amber guide from a stored exposure, so both renderers
show it without a reflection probe. Floods climb the towers and inspection
lights pool under the hull. The browser build uses half-size plates.
Silhouette, collision and flight lanes are unchanged.

### Realistic in-flight lighting and effects

The user requested a more realistic in-flight look, leaving menus unchanged. This
first pass stayed within the Compatibility renderer and existing graphics settings:

- Lighting uses filmic tonemapping, a stronger sun and a dimmer cool ambient, so
  hulls, rock and station plating show distinct sunlit and shadowed sides.
  Asteroids use a darker, fully rough rock albedo.
- Every map's sky shows the star that casts its sunlight, with a disc and corona
  aligned to the Sun light and tinted with that map's sunlight colour.
- Client-only space dust wraps around the camera in one instanced draw. Motes
  stretch into short streaks along the camera's motion, giving cruise and boost a
  sense of speed. Rescues and jumps reset the streaks; dedicated servers create none.
- Destruction effects add turbulent fireballs that cool into smoke on both effect
  levels. High also adds a shockwave ring, glowing debris fragments and a brief
  orange light that illuminates nearby hulls and rock. Loot timing and the
  1.2-second effect lifetime are unchanged.

The user then allowed more demanding effects, since the group's PCs are stronger
than the development laptop:

- Forty large gas wisps per map, in one instanced draw, float inside and around the
  flight sphere in that map's nebula colours. They give the painted sky parallax and
  dissolve as the camera flies into them. They add noticeable fill-rate cost.
- A screen-space sun flare adds glare, a horizontal lens streak and ghosts. A physics
  ray hides it when asteroids, the station or ships block the sun.
- On High effects, each pilot's drive lights its aft hull in the plume colour,
  brightening with thrust and boost. Laser hits and blasts briefly light nearby
  surfaces, sharing a cap of 12 simultaneous effect lights.

The December combat effects overhaul aims for a premium look on both renderers
without changing combat timing, damage, networking or server behaviour:

- Bright cores are HDR (above 1.0), so the Forward+ cinematic path's bloom picks
  them up, while filmic tonemapping keeps them from clipping in Compatibility.
  Additive light draws after fire and smoke so flashes are never buried in them.
- Every ship breaks up as itself. `HullFracture` reads the meshes, textures and paint of
  the live model at the moment of death, so a new model or finish needs no work here, and
  `ShipWreck` moves the sections. Each section draws the ship's own mesh and discards the
  rest of it along ragged cuts that fall between wings, noses and engine blocks. Torn
  edges glow, cool to dull red and leave scorched paint. Sections keep the ship's motion
  and the push of the last shot, tumble slower the bigger they are, trail burning smoke
  and may cook off and split again. Break lines are prepared while loading.
- The blast scales with the hull. Under 16 m a ship is gone within a few frames. Up to
  62 m, detonations walk through the hull for 0.3 to 1.1 seconds before it lets go. The
  Mothership, Siegebreaker and Ascendant take about 11 seconds: explosions run the length
  of the ship, the core fails after 2.5 to 3 seconds and large sections drift apart while
  fires still find fuel. Cuts, timing and direction differ with every kill.
- Loot timing is unchanged: the 1.2-second blast root still reveals the drop, and the
  wreck beside it may outlive it. At most six wrecks burn at once (three on Low); an
  extra kill retires the oldest of the smallest. In network play a cue that arrives
  before the death is fire alone until the victim's hull is confirmed.
- Shield hits keep the hex lattice local to the impact; the rest of the dome stays a
  faint rim of about 25% that falls off towards the edges and fades further as the
  shield runs low.
- Every alien's shield is an ellipsoid fitted to its hull (`Alien.SHIELD_RADII`). It
  encloses each wing and barrel, and turns and leans with the ship. Colliders and hit
  validation do not use it.
- On High with full motion the local pilot sees a continuous blue crest sweep
  from the contact across the banked field. At depletion two jagged edges peel
  apart over the ship. The hull and drives stay visible through the opening.
- Loose scraps are irregular charred hull plates and shards (three flat-shaded mesh
  variants) with varied size and spin. Torn edges glow
  orange and cool through dull red to black within about a second. The pooled debris
  particles draw the same fragment meshes, lit, each tumbling about its own axis, so
  no debris draws as a glowing streak that could read as a laser bolt.
- Fire is a ray-marched ball of billowing gas (`blast_volume.gdshader`, 14 steps at most):
  the folds burn longest, then the outside cools into sunlit smoke that opens up and thins
  out. Hull sections fly out of it with correct depth. Small distant ships get up to 2.3
  times the fire, so a fighter's death reads across weapon range.
  Smoke puffs are lit by the sun and effect lights through a rounded, noise-bumped
  normal, so each puff has a lit and a shadowed side, plus a floor of scattered light
  so smoke seen against the sun still reads. Fresh smoke glows from the fire for about
  0.4 s; puffs then billow to about twice their size and thin out over 3.4 s. Both
  fade softly where they cut through hulls (depth fade on both renderers).
- Effects tune a few constants per renderer on their shared materials
  (`CombatVfx.tune_material`): on Forward+, laser cores are about 3.5 times hotter
  with a wider soft halo, sparks are brighter and the flash bloom is tighter. On both
  renderers cooled fireball soot is lifted off black and smoke gets extra scattered
  light, opacity and albedo, so they read against black space; Forward+ needs it too,
  since ACES crushes dark grey towards black. Compatibility
  tonemaps each additive material alone, which bleached hostile lasers into a thin
  pale line, so there the beam keeps its hue in the core, resaturates its tint and
  draws a wider, brighter halo. Engine trails run more energy and a brighter tail there.
- Every effect material and particle shader is drawn once by an invisible probe
  (`CombatVfx.build_warm_probe`) registered with `BrowserWarmup.probe_factories` (the
  loading-pass hook from the Cinematic renderer work; builds without it skip it), and
  again after each graphics change on Forward+, so first hits and kills do not stall.
- Rockets carry a bright flickering engine, a hot ion streak and a world-space smoke
  trail that dissipates after the rocket ends. Hits detonate in a small blast; misses
  fizzle.
- Engaging boost flashes each nozzle briefly (at most once every 1.5 s per ship);
  boost runs the plume hotter blue, in the engine's own colour family. Arriving through a gate
  plays a decelerating streak tunnel, a flash and a field-of-view kick on the local
  camera. Loot boxes have a soft pulsing halo and sparkle when they disappear.
- The chase camera shakes slightly on local shield and hull hits, nearby blasts,
  boost and gate arrival, with a brief directional kick on hits. Shake offsets the
  lens only; aim, flight and simulation are untouched. It reuses the effects level:
  full on High, half on Low, none on Off. Amplitude is capped (0.22 m, 0.7 degrees).
- Sparks, embers, debris, shards and smoke come from one pooled set of GPUParticles3D
  emitters per rendered sector, reused round-robin, so steady fighting allocates no
  particle nodes, buffers or materials. Low emits 40% of the particles, cuts
  hulls into fewer sections and drops dynamic lights, distortion and burning trails.
  Hulls keep at most three molten spots.
  Reduced motion slows the tumbling and drops distortion, trails and shake.
  Hit bursts and long-lived destruction bursts use separate emitter slots, so rapid
  fire never cuts off a kill's embers or smoke. Dedicated servers create no roots,
  pools, shake or transit effects.
- Changing the effects level, jumping, disconnecting or starting a session clears
  every effect root, wreck, pooled particle, detached rocket trail, molten mark and camera
  shake, tunnel and field-of-view kick; rescues and respawns clear that ship's marks.
  Replicated health updates pass the incoming shield, so a shield emptied by a
  snapshot shatters just as it does on the authority.
- Renderer parity pass (December): Compatibility, which the browser build also uses,
  must read as the same effect as Forward+.
  - Lasers run on a steady clock that advances at most 1/15 s per frame, so a
    first-use shader compile cannot end a beam before it is drawn.
  - The shield dome gets three times the rim presence on Compatibility.
  - Fireball highlights spill over into white and stay orange there, standing in for
    ACES and bloom.
  - On High, the flash adds a warm halo and ring on Compatibility.
  - Smoke is domain-warped and erodes into wisps as it ages instead of drawing as
    round discs. It is held to six noise lookups per pixel for fill rate.
  - Pooled particles step at a fixed 60 Hz with interpolation. With a variable step,
    Compatibility dropped long bursts after about half a second, losing the embers,
    debris and smoke.
- The hit that empties a shield shatters: the hex cells around the impact tear off
  as one mesh of spinning, cooling shards (`CombatVfx.shield_shards`, on the shield
  shader's lattice). A white starburst, a blue bloom and a brief crackle of arcs run
  over the bubble, then the shot reaches the hull in sparks about 0.09 s later.
  Nothing stays after 0.65 s, so a 0 shield still shows no dome.
- Each nozzle has a short, intense plume and a short, faint camera-facing engine trail
  ribbon (`ShipExhaust`). The ribbon steps back from the nozzle along the direction
  each sample of gas left in over the last 0.5 s, so straight flight gives a straight
  trail and a turn gives a scaled-down copy of the arc just flown, bending to the
  inside of the turn by the turn rate times 0.5 s. It depends only on attitude
  history, so speed estimates and snapshot corrections never distort it. A hot core
  continues the plume for the first stretch; the body is dim gas with soft edges and
  patchy, drifting breakup that fades out well before its tip. Its length follows
  thrust (about 6 nozzle radii idle and 48 at full thrust, 1.6 times on boost: about
  10 m on a boosting Driftward), not the ship's speed. On screen it also fades out
  within 30% of the screen height from its nozzle, so from the chase camera it covers
  roughly 15-25% of the height and never reaches the screen edge, even when a turn
  swings it sideways. Rescues and jumps clear the history. Both renderers draw the same
  geometry; Compatibility gives the ribbon more energy since it has no bloom.
- On Compatibility, the sky blends a blurred copy of the nebula painting into its gas
  structure and trims the gas brightness, since without bloom, TAA and volumetric haze
  the painted dust lanes read as hard cut-outs. Asteroids there use less metal and
  specular and a warmer albedo (except Sylith ice), because without SSAO the cool
  ambient and sky reflections turned brown rock blue-grey.

`tests/combat_vfx_gallery.gd` renders fixed shield, hull, hostile-fire and explosion
review shots (including the shield break and a boosting turn) on either renderer to
`build/validation/combat-vfx`. `--kills=Heavy,Mothership` films real deaths of any ships
instead, at a chosen `--kill-range`. `docs/combat-vfx/` keeps before/after
comparisons. Shake strength, particle counts and blast timing remain playtesting
settings.

#### Cinematic renderer and graphics presets

The desktop client now starts with the **Cinematic** renderer (Godot Forward+ on
Vulkan, with Direct3D 12 and then Compatibility as automatic fallbacks).
Settings > Graphics > Renderer switches between Cinematic and Compatibility; the
choice is saved in `user://graphics-renderer.cfg` and applies after a restart,
with the menu showing a pending restart or a fallback. The browser showcase always
uses Compatibility; the dedicated server stays headless.

- Cinematic uses ACES tonemapping (AgX was compared and lifted space's blacks),
  energy-conserving mix bloom on HDR emissive cores, SSAO, SSIL, screen-space
  reflections on polished hulls and station armour, faint volumetric nebula dust
  that scatters sunlight into shafts, TAA or FSR 2 with sharpening, and FSR
  upscaling below 100% render scale. Low sun shadows use a single filtered map
  out to 180 m. Medium and High shadows use cascades and soften with distance.
- Cinematic adds a small contrast/saturation adjustment and an optional generated
  3D colour-grade LUT (cool shadows, warm highlights). Compatibility, which the
  browser also uses, keeps the same ACES exposure and always applies a parity LUT
  fitted to the Cinematic captures. It lifts blacks towards navy and deepens the
  pale cyan nebula, so the two renderers read as one look. Warm colours (rock, alien
  hulls) keep their hue and take only the brightness change. The planet's night side
  still differs, because the planet shader lights it differently in each renderer.
- A restrained lens and film layer (vignette, edge colour fringing, mid-tone grain)
  sits between the 3D view and the HUD on desktop. It is on by default and toggleable.
- Quality presets (Low, Medium, High, Ultra, or Custom after any change) set every
  image-quality option. Cinematic-only options are disabled on Compatibility, where
  presets that rely on temporal AA use 2x MSAA instead. FSR 2 and MSAA are
  exclusive: with FSR 2 the MSAA selector shows Off and is disabled, and F4 turns
  MSAA back on by switching temporal AA to TAA. A first desktop start picks Ultra
  for selected high-end desktop GPUs including the RX 6800, High for other
  dedicated GPUs and Medium otherwise. Saved profiles keep their settings.
  OpenGL does not report the adapter type, so Compatibility recognises graphics
  cards by name (GeForce, Radeon RX/Pro, Intel Arc, Quadro).
- Ultra is High plus what shows on screen: four-split 4096 shadows, SSR and the
  sunlit dust. It was trimmed rather than made heavier: FSR 2 at native scale and
  full-size high-quality SSAO/SSIL made Ultra cost about 75% more frame time than
  High on an RX 6800 with no visible difference, so Ultra uses TAA with 2x MSAA and
  the same half-size passes as High. FSR 2 stays selectable as a custom option.
- Forward+ compiles each preset's effect pipelines on first use. Rendered desktop
  clients therefore draw the flight view once behind the opening menu, as the
  browser build already did, and again after a graphics change made in the menu.
  Preset changes show "Preparing graphics..." until that pass has drawn. The first
  start for a game version, renderer and graphics driver also draws the scene with
  each preset up to the machine's recommended one (or the player's, if higher)
  behind the menu, one material group per frame, plus FSR 2 once TAA is included.
  A later switch then finds its pipelines in Godot's shader and pipeline caches.
  An integrated GPU sweeps Low and Medium only: the first TAA frame compiles
  Godot's motion-vector shaders in one frame of about 5–6 s there, which must
  not happen on a first start. A higher preset chosen later in Settings compiles
  while Settings stays open, behind "Preparing graphics...".
  `user://shader-warmup.cfg` records every variant compiled either way, so it is
  paid once. A "Preparing graphics n/N" label, or a boot screen following
  `BrowserWarmup.sweep_progressed`, shows the sweep's progress. Effects
  that only exist on demand register a `BrowserWarmup.probe_factories` callable
  that returns a node for the pass to draw in view and then free.
- Desktop clients start in a light boot scene that draws a loading frame within
  about a second, then loads the sector and its art on worker threads, so the
  window keeps answering. Behind that screen the sector then sets itself up one
  step per frame (environment, backdrop, station, pilot, each map's aliens, HUD,
  menus), with the progress bar following the steps. The browser and dedicated
  servers load the sector directly and set it up in one frame.
- Forward+ compiles a material's shaders the first time a 3D render processes
  geometry that uses it, visible or not, so a cold first start compiled the
  whole sector in its first drawn frame (about 21–24 s on an integrated GPU with
  TAA). The boot scene now renders a tiny empty 3D view (`ShaderPump`) that turns
  on the warm-up's effects (TAA, SSAO and others) before the loads create
  materials. The setup parks each step's geometry on one shared material
  (`ShaderStager`), then after the last step draws each material group as a
  proxy in that view and gives it back its materials, about a dozen groups per
  frame, under "PREPARING GRAPHICS". Frames stay under 5 s, but a cold start
  takes a few seconds longer overall. `user://shader-warmup.cfg` records a
  finished staging for the game version, driver and effects; later starts skip
  the view and the staging, because from the cache the whole compile fits in
  one frame of about 4 s and spreading it slowed the loads more than it saved.
  The warm-up sweep keeps the player's soft-shadow filter, because changing it
  makes Forward+ discard every compiled pipeline.
- The RX 7600 60 FPS target at 1440p still needs measurement on that hardware;
  see `PERFORMANCE.md` for the integrated-GPU results and
  `docs/render-benchmark.md` for the steps a friend with the card can follow.

Brightness, dust density, cloud density, streak length, flare strength and explosion
intensity remain visual playtesting settings. `tests/visual_gallery.gd` renders a fixed set of in-flight
review screenshots to `build/validation/gallery`.

## Development milestones

### Milestone 1: Flight and one complete combat encounter

Create the Godot project in `D:\Dorbit` with one small sector, a placeholder station, one player ship, and one alien encounter.

Completion criteria:

1. Launch a playable Windows build.
2. Fly freely around the station using the agreed controls and camera.
3. Select an alien and fight it using automatically tracking lasers.
4. Take shield and hull damage.
5. Destroy the alien and receive a reward.
6. Return to the station and repair.
7. Support player destruction and respawning.

Use simple art and temporary balancing values. Save persistence is not required for this milestone. Record initial performance and evaluate flight, camera comfort, and target selection.

### Milestone 2: Shared multiplayer encounter

Connect two Windows computers over the internet and run the encounter in a shared sector. Establish server-controlled combat and rewards, then test with the full friend group.

Implementation steps:

1. Shared flight: host/join by address using ENet over UDP port 24567, up to 10 players, host-simulated movement and boost, replicated ships, and recoverable joins/disconnects. Accepted after the user verified multiple local instances and two physical PCs on the same network.
2. Shared combat: the host simulates one alien and validates damage, destruction, repairs, and rewards. Health and encounter state replicate to clients, while visual effects remain separate. The original solo encounter remains available.
3. Test two Windows PCs over the internet, tune prediction/interpolation under latency, and measure a representative friend-group encounter.

The initial transport works with LAN or VPN addresses, or a publicly reachable host with UDP port forwarding. It does not provide automatic NAT traversal, matchmaking, or host migration. The user successfully tested cross-network play; the exact connection method was not recorded. Opening a menu stops that player's movement and fire commands but leaves the shared world, including incoming damage, running.

Initial cooperative rules for playtesting:

- The alien attacks the nearest living player outside the station's protected 120 m radius, within its existing detection and leash ranges.
- A kill splits the 75-credit pool equally among currently connected players who damaged that alien during its current life, including contributors awaiting rescue. Integer remainders are distributed in ascending peer-ID order; shares differ by at most one credit. Disconnected players lose eligibility. Each eligible player receives one kill toward the encounter objective.
- Each player has a host-owned session wallet starting at zero. Shared credits are separate from solo credits and reset when that player leaves/rejoins. No persistent identities or saves are introduced here.
- The host validates repairs against that player's position, speed, time since damage, hull, and balance. Existing repair prices and the up-to-10-credit rescue fee remain provisional.
- Players respawn individually after three seconds at the station without resetting the alien for other players. The alien respawns once after 12 seconds. Old fire commands cannot carry into a new player or alien life.
- No PvP damage is enabled. Ships can block weapon line of sight but cannot push each other.

Completion criteria:

- Players see each other and interact with the same aliens.
- Damage, destruction, and rewards remain consistent across clients.
- Joining, leaving, and ordinary network latency are handled sensibly.
- A representative group encounter is checked for performance.

### Milestone 3: Repeatable progression

The original scope was saved progression, equipment purchases, a second ship, a few alien types, and simple missions. These systems are implemented, with twelve purchasable hulls, hunting contracts, persistent Foundry and research. The connected-map foundation described below is also implemented. Completion still depends on repeat-session progression and representative group playtesting against the criteria below.

Historical implementation order after the agreed server architecture change:

1. Dedicated Linux server, normal Windows clients, WSL2 connection and shared-encounter validation.
   Deployment uses a dedicated-server export with visual resources stripped to
   placeholders, retaining the shared protocol, hull data and collision geometry.
   CI prepares the pack; VPS startup does not import the client asset roster.
2. Stable pilot identities, private-group access and server-owned saves, including restart recovery and backups.
3. Equipment purchases, a second ship, additional alien types and simple missions, with provisional prices tuned through playtesting.

Completion criteria:

- Players can hunt, earn rewards, repair, and buy meaningful upgrades.
- Progress survives restarting the server.
- Repeated sessions support frequent small upgrades and longer-term goals.
- Group reward rules and death penalties can be evaluated through playtesting.

### First station hunting contracts

Each pilot can run the Scout, Sentinel and Heavy hunting contracts together, with one active run per offer. Press C anywhere to accept hunts or abandon individual contracts while the ship is alive. Opening the board stops local controls while the shared world continues. The flight HUD shows every active hunt.

The contract board follows the supplied Mission Control reference: hunting and active-contract tabs, a selectable hunt list beside the station uplink image, and a detail pane with briefing, objective progress and credit reward. Selecting a hunt previews it; a separate footer button accepts or abandons the selected run. The footer shows remaining contract slots and explains blocked station actions. The existing three hunts, concurrent acceptance and automatic payouts remain the scope.

| Alien | Required kills | Fixed contract reward |
| --- | --- | --- |
| Scout | 3 | 900 credits + 1 research point |
| Sentinel | 2 | 4,500 credits + 2 research points |
| Heavy | 1 | 30,000 credits + 4 research points |

Counts and rewards are provisional values for short hunting trips. Accepted contracts retain their original terms if later updates tune the offers. Research points fund the [research skill tree](#research-skill-tree).

Only qualifying kills after acceptance count. The existing encounter contribution rules decide eligibility, including connected contributors awaiting rescue. Every eligible pilot with a matching contract earns one full kill of progress, independently of the split kill-credit pool. Death preserves all contracts and progress. The final qualifying kill automatically grants the fixed hunting reward once and clears that run, wherever the pilot is. Other hunts remain active.

A full wallet keeps the completed contract until it can receive the entire reward, then pays automatically when there is room. Abandonment clears only the selected run without charging credits. A cleared offer can be accepted again from anywhere. The server saves kill progress, kill-credit shares, automatic rewards and cleared runs together before publishing them. Contracts and pending rewards survive reconnects and server restarts. Stale abandonment requests identify their original accepted run. Existing single-contract saves migrate with their accepted terms and progress intact; completed legacy hunts pay automatically.

Hunting quests do not require returning to the station for payment. Future resource-collection or special-item quests may require station delivery; those quest types are outside this slice. This slice depends on persistent pilots and the multiple-alien sector. It adds no timers, daily limits, chains, party missions or mission scripting framework. Equipment and ship purchases are implemented separately, as described above.

### Milestone 4: Expansion and polish

Gradually add connected sectors, additional enemies and equipment, PvP rules, improved art and sound, and independent server hosting.

The order within this stage should follow playtesting feedback. A large universe, extensive ship roster, and public release are not prerequisites for a successful private game.

### First connected-map expansion

The user chose one shared four-map network: the existing home map at Outpost 01
plus three additional maps reached through gates placed in the sectors. All four are open to every pilot. Future maps may open through shared campaign progress and content releases.
Available maps have no individual level or equipment-upgrade requirements.

The foreground rocks and distant belts use seven mineral palettes across the
connected maps and gate arenas. The connected maps' planets share the surface
shader with map-specific cloud cover and tint, and the Outer Patrol has a dust
ring. Each galaxy gate opens onto its own landmark instead of a planet (see the
gate sections below). These landmarks lie outside the flight volume, have no
colliders and stand still under reduced motion.

Dorbit currently has no factions. This expansion adds no faction selection or
separate faction territories. Reconsider factions only if a larger player
population and the future PvP design give them a useful role.

The user approved the following connections, each with a gate at both ends for
travel in either direction:

| Map | Connected maps | Gate count |
| --- | --- | --- |
| Home: the existing Outpost 01 map | Map 2 | 1 |
| Map 2 | Home, Map 3, Map 4 | 3 |
| Map 3 | Map 2, Map 4 | 2 |
| Map 4 | Map 2, Map 3 | 2 |

Map 2 has two outward gates to Maps 3 and 4, plus its return gate to Home.
There are four paired connections and eight gates in total. Home has no direct
connection to Map 3 or Map 4.

The user requested additional distinct alien types for these maps, expanding
beyond the existing Scout, Sentinel and Heavy roster. Each additional map should
have a recognizable alien mix, with encounter strength increasing from Map 2 to
Map 3 to Map 4: Map 2 is the least difficult of the three new maps, Map 3 is
stronger, and Map 4 contains the strongest encounters. This combat progression
does not add travel unlocks; players can still reach every map without leveling
or upgrading their equipment.

The first implementation uses the following provisional names and populations:

| Map | Alien population | Hull / shield per type | Damage per shot | Credit pool per kill |
| --- | --- | --- | --- | --- |
| M1 / Outpost 01 | Existing two Scouts, two Sentinels and one Heavy | Existing tuning | Existing tuning | Existing tuning |
| M2 / Outer Patrol | Three Skirmishers, two Raiders | 2,500 / 1,200; 6,500 / 3,200 | 2,500; 6,500 | 900; 3,500 |
| M3 / Debris Fields | Three Marauders, two Wardens | 14,000 / 7,000; 24,000 / 12,000 | 14,000; 18,000 | 14,000; 22,000 |
| M4 / Frontier | Three Ravagers, two Overlords | 36,000 / 18,000; 60,000 / 30,000 | 24,000; 32,000 | 32,000; 50,000 |

The six outer-sector types now use reference-based Blender models with distinct
silhouettes, fitted colored armor, exposed hydraulic mounts and recessed drives.
The user approved the modeling references (`art/alien-review/concepts/outer-sectors/README.md` in the art archive)
and requested models and renders that follow them closely. Editable packed
sources, six construction views, three detail renders per model and comparisons
are in the model gallery (`art/alien-review/outer-sectors/README.md` in the art archive). Derived game
GLBs retain the previous bounding diameters and existing visual scale multipliers,
with shared 2K PBR maps and generated distance LODs. Gameplay collision and combat
tuning retain their settings. Servers record the visual bounds for effects
without loading the meshes. The three existing M1 models remain as authored.
Each has its own resource loot table, patrol/detection/leash settings and respawn
timer. All encounters on a higher new map have more health, shield, damage and
credits than those on the preceding new map. Travel remains unrestricted;
higher maps are intended to become combat goals for fitted ships or cooperative
groups. Exact balance, names, loot and population need playtesting.

Gates appear as labeled rings and navigation contacts. J jumps within 50 m,
with a two-second cooldown and a protected 75 m zone on both sides. Gate
protection prevents pilots firing lasers or rockets and aliens attacking them;
spawn homes stay outside detection distance of these zones. Transfers preserve
hull, shields, boost energy, ammunition, wallet, contracts, equipment and cargo.
Arrival stops movement, faces inward and clears targeting, automatic fire,
autopilot, steering and loaded launcher rounds. Spent rockets from the previous
flight cannot hit after transfer. Leaving a map removes its damage contributions.

M opens Local sector and Connected maps tabs. The first is headed by the sector's name. The local
chart's range rings measure from the pilot's ship and stop at the flight limit,
which stays centred on the sector. Contacts that would cover each other are drawn
apart with a leader to their true position. Inside a gate arena the contact list
is followed by that gate's boss, lives, reward and waves. The connections view highlights
the current map and shows all four bidirectional links and encounter tiers.
Clicking a different map selects its next gate by the shortest route; it sets a
waypoint without jumping. Local radar, markers, contacts, radiation and autopilot
use the current map. Station services remain exclusively on M1. Death, reconnect
and quitting to the station menu return pilots to the home map.

The user approved an industrial transit gate with segmented titanium and cobalt
armor, graphite service recesses, wrapped outer conduits, three illuminated power
modules and an animated cyan vortex. All eight gates use the same client-only
model with readable front and rear approaches. Their travel and protection rules
remain the rules above. The Connected maps tab shows each sector's captured plate
with its code, tier and alien types, routed bidirectional links, and markers for
the current sector, the objective and the next gate. Hover or keyboard focus
previews a route. An open galaxy gate or the current arena hangs off M1. Mouse selection and arrow keys with Enter set
the same next-gate waypoint. The four-map topology and unrestricted access remain
unchanged. Authoring files and visual review are in
`art/gate-review/README.md` in the art archive.

One persistent authoritative session simulates all four populations. Maps have
separate membership and distant origins in the existing physics world. Rendering,
snapshots, effects, loot collection, targeting and damage are scoped to map
membership; owner ammunition and inventory remain private. Player snapshots give
other pilots only public ship state (movement, health, fitting stats, effects and
repair state); credits, kills, objective stage, rescue countdown and contracts go
only to their owner (introduced in network schema 16; current is 33). Each transfer
increments the flight life and map-visit epoch, so delayed commands, world state
and effects cannot revive an earlier visit, including returning to the same map.
Map transfers were introduced in network schema 16; current schema 21 requires matching client/server builds. Save schema 8 is unchanged
because flight locations are temporary. Ordinary travel gates are separate from
the Galaxy Gates alien-wave challenges.

### Reclamation campaign background art

The user approved the campaign map concepts (`art/map-background-concepts/README.md` in the art archive) for implementation. Their history follows the reclamation story proposed in [PR #76](https://github.com/Timerk/Dorbit/pull/76): these were human sectors lost to an alien invasion, with Outpost 01 now supporting the return.

The first visual implementation gives M1 an inhabited planet with bombardment scars, a shattered orbital defense ring and distant human supply staging. M2 has an occupied desert planet with alien orbital collectors above a captured human quarry. M3 has alien salvage machinery attached to a human carrier wreck, with iron slag and the stripped engine banks of Ashfall Shipyards below it. M4 has a larger extraction complex attached to a captured human orbital ring and alien relay structures. Blue, amber, rust-red and ash-grey skies distinguish the maps.

The backgrounds are decorative client scenery outside the flight boundary. Planet surfaces show ruined settlement grids, scorched sites and terraced excavation areas. Alien collectors share segmented dark armor and teal seams; their extraction streams animate cosmetically. Existing gates, obstacle geometry, station services, enemy populations, progression and map access remain as implemented. The scenery depicts a fixed post-arrival home sector and occupied outer sectors. Campaign-driven restoration, mining interactions and station construction stages require separate implementation.

### Sector reclamation campaign and expanded quests

The user approved a reclamation campaign: these sectors once belonged to humanity
and fell during an alien invasion. Humanity is now returning to reclaim them.
Pilots establish a foothold, investigate the occupying aliens, restore abandoned
infrastructure, develop countermeasures and secure routes for reinforcements from
home. Outpost 01 is the large forward base brought into the area to support further
operations. The original Milestone 4 design below describes the longer-term direction. The implemented scope is recorded under Reclamation expansion.
The four-map connection layout remains the starting network, while shared campaign
milestones and future content releases can open further sectors over time. This
replaces the earlier blanket unrestricted-access commitment. Individual pilot
levels, equipment upgrades and research purchases are not map-access gates;
factions remain deferred. The first four maps remain open from the start.

The campaign loop is reconnoiter an occupied sector, clear enough resistance to
establish a foothold, rebuild defenses and supply links, bring in reinforcements,
hold against alien counterattacks, and prepare to advance deeper into alien-held
territory. Repeatable hunts remain available alongside story chains and other
contracts. Securing a sector means meeting operation objectives, not permanently
removing every alien or disabling ordinary repeatable encounters. New map releases
can continue the story with command authorizing the next advance after sufficient
clearance and preparation.

#### Prologue and pilot introduction

The proposed opening places a new pilot or group in the advance force preparing
the initial sector for Outpost 01's arrival. The station is to establish a forward
outpost, receive supplies and reinforcements from home, and support the wider
reclamation effort. Tutorial missions teach controls through those operations:

1. Learn movement, steering, boost and navigation while surveying the approach.
2. Learn target selection and automatic fire by clearing a small alien patrol.
3. Recover cargo or a recorder to introduce collection and the history of the
   lost sector.
4. Survey the staging area and restore an approach beacon or abandoned defense
   installation to prepare the station's arrival route.
5. Complete the local clearance operation; Outpost 01 arrives and becomes the
   operational base for supply, repairs, equipment and the next chapter.

Subsequent missions establish supply links and prepare for reinforcements from
home. Exact tutorial objectives, encounters and the station arrival presentation
remain proposals. The currently implemented game still starts with the station
present; a pre-arrival tutorial needs a separate implementation and must provide
appropriate starting services and rescue behavior.

Station arrival and sector reclamation are shared milestones, while tutorial
completion is personal. Late joiners must be able to learn the controls and story
without removing the live station or resetting group progress. A replayable
introductory scenario or adapted onboarding in the established sector are options;
the tutorial hosting/replay approach and repeat-reward rules remain open.

Quest objectives extend beyond kills to resource collection and delivery,
reconnaissance/scanning, wreck and black-box recovery, installation repair and
activation, supply-route preparation, prototype field tests, and defense
operations. Collection counts fresh qualifying pickups after acceptance, with the
required source/map stated.
Delivery consumes held resources and can use existing cargo or Foundry shipments.
Mission-item handling, scan interactions and multi-step quest progression still
need implementation. Moving escorts and more elaborate encounters can follow
the initial collection, scanning and recovery objectives.

Short briefings, in-flight messages and recovered logs carry the story through
recurring station contacts. An engineer, scientist and commander are proposed
roles, with names, dialogue and exact chapter scripts still open. A possible
investigation follows a lost shipment in Map 2, anomalous signals and receiver
repairs in Map 3, and a hidden alien relay in Map 4. Optional story choices can
initially affect personal dialogue and mission outcomes rather than imposing
conflicting permanent changes on the shared world.

#### Implemented prologue: Operation Foothold

On 2026-10-19 the user approved this prologue script and chose onboarding in the
live Home sector: the station is already present and Vance frames the operation
as Outpost 01's first hours. There is no private pre-arrival instance. Progress
is personal and sequential. Every pilot, including veterans, starts at step 1 and
can skip the chapter at the Quests board, receiving all remaining step rewards.
Kill steps use the hunting-contract contribution rules. The recorder pickup and
the lit approach beacon are personal, so no pilot consumes another's objective.

| # | Step | Contact | Objective | Reward |
| --- | --- | --- | --- | --- |
| 1 | Comms Check | Vance | Fly to the rendezvous ahead of the dock | 300 CR |
| 2 | Survey Run | Vance | Reach the survey point past the asteroids (map and autopilot) | 500 CR |
| 3 | Ring Scan | Sato | Stay 5 s within 45 m of the defense ring wreck | 800 CR |
| 4 | First Contact | Vance | Destroy 2 Scouts | 1,200 CR |
| 5 | Heavier Resistance | Vance | Destroy a Sentinel (rocket hint) | 2,500 CR |
| 6 | Black Box | Sato | Recover the garrison flight recorder; its log tells of the invasion | 1,500 CR + 1 RP |
| 7 | Field Salvage | Brell | Collect 10 units from fresh loot | 1,500 CR |
| 8 | Beacon Parts | Brell | Deliver 5 Cinderite at Outpost 01 | 2,000 CR |
| 9 | Light the Beacon | Brell | Stay 6 s at the approach beacon | 2,000 CR |
| 10 | Standing Orders | Vance | Hold any hunting contract | 5,000 CR + 3 RP |

The Comms Check rendezvous sits up and to the right of the launch heading, in
open sky beside the station. The launch view frames it well clear of the
reticle, so the first step asks the pilot to steer rather than only thrust, and
its locator beam clears the player's hull. A first-flight test keeps the gate
and the reticle apart at launch from 960 x 600 to 1920 x 1080.

The chapter totals 17,300 CR and 4 research points. The server checks positions,
kills, pickups and active contracts. It saves each step together with its reward;
delivery and skipping are station transactions that use the existing request
sequence. Clients present briefings and the contact's closing lines from the
synchronized step, alongside a flight-card objective, a gold marker and a map
contact. The flight HUD introduces each control in context as
described in the December 15 tutorial revision above. Sites, timings,
quantities, rewards and dialogue remain provisional
until playtested. Later chapters and
shared construction stages are still to be designed.

#### Implemented chapter 1: Operation Groundwork

After the prologue, pilots had research points but no introduction to research
or Foundry. On 2026-10-21 the user asked for quests that explain both, chose a
separate chapter after the prologue rather than a longer prologue, and chose to
have Brell grant the refined stock for a first research level rather than make
new pilots wait for their refineries. Chapters are consecutive runs of one step
list: pilots who finished or skipped the prologue, including existing pilots,
start chapter 1 automatically. The Story tab skips one chapter at a time and pays
that chapter's remaining rewards, including its lab stock.

| # | Step | Contact | Objective | Reward |
| --- | --- | --- | --- | --- |
| 1 | Industry Online | Brell | Start a Basic module upgrade in Foundry | 1,000 CR + 50 Emberglass + 50 Jadesteel in Foundry |
| 2 | Countermeasures | Sato | Learn any research level | 2,000 CR + 1 RP |
| 3 | Field Test | Vance | Destroy 3 Scouts | 2,500 CR |
| 4 | Raw Supply | Brell | Start an ore collector upgrade in Foundry | 1,500 CR |
| 5 | Supply Line | Brell | Dispatch a Foundry shipment to the active ship | 1,500 CR |
| 6 | Shield Samples | Sato | Destroy a Sentinel | 3,000 CR + 2 RP |

The chapter totals 11,500 CR, 3 research points and the starting stock. Brell
explains collectors, refineries, offline production and why Basic goes first:
no module can exceed Basic's level, so a new pilot's first collector upgrade
waits for the 120-second Basic job (or Finish now). Sato frames research as
countermeasures against adaptive alien shields that cost a point plus refined
stock, and names Sunsteel and Violetite as the inputs for later levels. Foundry and
research steps complete inside the successful Foundry command or station
transaction that satisfies them, with the reward saved in the same transaction;
the confirmation names the completed step. The stock grant stops at storage
capacity. Transmissions wait while a menu is open, so a step finished in Foundry
or Research is still announced. Pilots whose Basic core is already at the maximum level, or
who have reached the research cap, can skip the chapter. Network schema 21
requires matching builds; save schema 8 is unchanged. Rewards, the stock grant
and dialogue remain provisional until playtested.

#### Shared station construction

Outpost 01 development and sector reclamation are shared across the server.
Beyond the initial foothold, quest chains can rebuild abandoned defenses, restore
communications and prepare staging areas or supply facilities so reinforcements
from home can operate in each newly entered map. Restoration and reinforcement
milestones provide visible evidence of reclaiming territory; exact facilities and
reinforcement behavior remain to be designed. Quest chains and resource
contributions build Outpost 01 defenses and a research-and-defense wing. Each construction
quest produces visible progress, such as scaffolding, armor panels, antennae,
module sections or weapon mounts; chapter completion finishes a recognizable
addition. A mixture of shared resource totals and story operations is the
starting direction: materials build a stage, and an operation brings it online.

Suggested later stages include defense platforms, shield emitters, sensor arrays
and an expanded hangar. Turrets support combat, shields protect the outpost and
sensors give warning or reveal attack directions. Players retain a meaningful
role in winning assaults. The precise structures, visual increments, material
costs, activation requirements and defensive effects remain design/playtesting
settings. Construction art and functional defenses require separate work.

#### Personal research and multiplayer progression

Intelligence quests award personal research points. Pilots spend them on upgrades
and skills for weapons, shields and ship systems. Research supplements equipment
purchases with capabilities and specialization. Discoveries can unlock research
projects: recovering an alien shield core could reveal a countermeasure, research
points fund it, and a field-test quest completes it.

Proposed branches cover weapons, shields, ship systems and alien intelligence.
Examples include alien-shield countermeasures, rocket accuracy, shield recovery,
boost efficiency, salvage/scanning improvements, and enemy information. Temporary
weapon overcharge and emergency shielding are candidate active abilities. Start
with a small set of meaningful choices; one equipped active ability is the initial
proposal. Exact nodes, prerequisites, point costs, numeric effects, equipment
interactions, ability limits and respec rules remain open before implementation.

Station construction is shared, while chapter progress, research balances and
purchased research belong to each pilot. Late joiners can complete introductory
investigations and earn research after the group has built the corresponding
station addition. Cooperative scans and recoveries should credit eligible pilots
individually rather than making one player's pickup consume everyone else's
story opportunity. Eligibility and mission-item sharing need explicit rules.
The server owns and persists construction, contributions, personal progression,
research spending and rewards, including reconnect/restart recovery and protection
against duplicate contributions or payouts.

#### Recurring station-defense assaults

The user approved periodic alien counterattack events with increasingly strong
waves and a concluding boss fight. The first assault is a story milestone after the
initial defense wing is ready; recurring assaults follow, with stronger variants
introduced by later chapters. These are shared station-defense encounters,
separate from travel gates and Galaxy Gates challenges.

An assault starts with a visible early-warning countdown so pilots can resupply
and return. Marked attack directions lead into opening Scout waves, Sentinel
groups, Heavy-supported escalation and an invasion command ship with supporting
aliens. Some attackers engage pilots and others threaten station installations.
Destroying the boss ends the assault; the aftermath supplies rewards and alien
intelligence for further preparation. This sequence is a starting encounter
proposal, not a finalized wave roster or new enemy catalog.

Station expansions participate in defense through their completed functions.
A candidate first boss uses readable phases: shielded combat, destruction of
supporting shield drones, then an exposed command ship. Boss mechanics should
fit target selection and automatic weapon tracking.

Event operating rules agreed as the starting direction:

- Scale enemy numbers and boss durability to participating pilots, with a cap;
  lock each wave's difficulty when that wave starts.
- Reward useful contributions throughout the event rather than only the final
  boss hit. Provide personal research rewards alongside shared station progress;
  exact eligibility, reward types and amounts remain provisional.
- Defeat is recoverable: it can temporarily disable defenses or create repair
  objectives, while preserving completed construction and purchased research.
- Announce attacks predictably and leave room for ordinary quests. Start attacks
  only with enough pilots online; the station takes no invasion damage while
  everyone is offline.

**First playable version (2026-12-22).** The user asked to start building the
event. `StationAssault` runs it on the server; the values below settle the open
questions provisionally and need playtesting and the user's review.

- **Unlock.** Assaults begin once the M1 Aegis hub is commissioned, at the end of
  Chapter 2. Pilots past Chapter 1 (Operation Groundwork) are defenders. Earlier
  pilots are recruits: attackers ignore them unless they shoot first, they don't
  size waves, and they get one reassuring message instead of the event interface.
  A recruit who joins the fight earns ordinary kill bounties but no event reward,
  so first-upgrade pacing is unchanged.
- **Schedule.** The first warning comes after 20 minutes with a defender online,
  then 60 minutes after each assault. The warning lasts 180 seconds. No assault
  starts during an open gate run. A server restart resets the schedule.
- **Minimum pilots.** One defender flying within 1,500 m of Outpost 01 when the
  countdown ends. Otherwise the fleet waits 60 seconds and moves on, without a
  setback.
- **Attacks.** Scouts, Sentinels and Heavies also use their telegraphed attacks on
  pilots. These pass recruits who have not fired at that attacker.
- **Targets.** Attackers never enter the protected zone, so docking, repair,
  launch and the prologue are untouched. They bombard three temporary defense
  emitters, Alpha, Bravo and Charlie, 350 to 380 m from the outpost. Emitters
  have no collision. Standing emitters recover 25% after each wave.
- **Waves.** Scout Screen (3 Scouts), Sentinel Push (2 Sentinels, 2 Scouts on two
  lanes), Heavy Escalation (1 Heavy, 1 Sentinel, 2 Scouts on two lanes), then the
  Harbinger with 1 Sentinel. Counts grow by 50% and Harbinger durability by 75%
  of the base per additional nearby defender, capped at five pilots and locked at
  wave start. Waves are 15 seconds apart. Siege damage rises after a wave has
  stood for 240 seconds, so an ignored assault ends.
- **Harbinger.** An Overlord hull in crimson with 70,000 hull and 30,000 shield.
  Its shield doesn't recharge. It fires the committed volleys and sweeps of a gate
  boss, with a message for each new pattern, so pilots can dodge them. Pilots beyond
  its lasers draw two telegraphed lances instead. Breaking the
  shield raises an impenetrable barrier fed by three shield drones (six at most);
  destroying them leaves the hull exposed.
- **Victory and defeat.** Destroying every ship of the last wave wins. Losing all
  three emitters loses. Defeat jams the Outpost 01 local relay for 10 minutes, or
  until pilots hold within 70 m of each wreck for 6 seconds. Construction,
  research and gates are never affected.
- **Rewards.** A wave credits every pilot who dealt at least 25% of an even share
  of its health; the waves are worth 15%, 20%, 25% and 40%. A full victory pays
  60,000 CR, 4 RP and 5,000 Pulse IV per pilot, against 30,000 CR for a Heavy
  contract and 150,000 CR for the Vashar Gate, which costs 20 parts. Defeat or
  withdrawal pays 25% of the credited credits and nothing else. Ordinary kill
  bounties, 10,000 CR for the Harbinger, come on top.
- **Leaving.** Contribution belongs to the pilot identity, so reconnecting
  resumes it and an absent contributor is still paid. With no defender online the
  assault freezes and is called off after 120 seconds without a setback. A server
  restart drops the assault unpaid; nothing about it is saved.
- **Offline.** The same rules run for one pilot. The AI wingman fights but neither
  enlarges waves nor earns contribution, and it leaves the Harbinger for the
  drones while the barrier stands.
- **Testing.** Allowlisted preview pilots can start an assault with a 30-second
  warning from the Galaxy Gates page, whatever their story step.

Network schema 33 adds the assault state. Save schema 8 is unchanged. Not yet
built: recorded radio lines, alien-intelligence rewards, station expansions that
help in the defense, and stronger variants for later chapters.

#### Galaxy gates: the Vashar Gate

On 2026-10-21 the user approved galaxy gates as wave-challenge instances, separate
from travel gates and station-defense assaults. Gates are named after alien
factions rather than Greek letters, and use alien models that never appear on the
normal maps. The first implementation adds one gate so it can be playtested
before more are designed.

Story: the occupying aliens are ferrying gate parts through the reclaimed sectors
to build gates that summon allied factions. The first is the **Vashar**. Pilots
capture the parts, assemble the gate themselves and strike the Vashar staging
fleet before it can come through. Destroying its mothership sets the Vashar
invasion back, which keeps repeated runs consistent with the story. The same
premise supports a future event where the aliens manage to set up a gate on a
normal map and pilots must push the incoming invasion back.

**Parts.** A gate needs 20 parts, saved per pilot (at most 999). Pilots get them in
two ways:

- *Signal Anomaly* (Dr. Sato, accepted on the Galaxy Gates page): research
  picks up the courier traffic in M2. While it is active, every M2 kill the pilot
  contributes to guarantees a part in that alien's loot box. Recovering 8 parts
  decodes the courier cache for +4 parts, 10,000 CR and 2 research points. One
  operation is available per gate; assembling the gate makes the next available.
- Random drops: aliens beyond Outpost 01 sometimes carry a part (8–12% in M2,
  12–16% in M3, 16–20% in M4). Home-map and arena aliens carry none.

Parts sit in the normal loot box and take no cargo space. A living pilot within
pickup range collects a box's parts, even with a full hold. Each gate's parts go
first to pilots running that gate's operation when the box is on its operation map,
otherwise to the nearest pilot; a box holding several gates' parts splits them this
way. A pilot takes only what fits
under the 999-part limit; the rest passes to the next pilot in range or stays in the
box. Only parts recovered on
the operation's map advance it; boxes remain shared, as with resources. Gate runs
are announced by the builder's public pilot label, not the login identity.

**Opening a run.** At Outpost 01 a pilot with 20 parts presses *Assemble and open
gate*. The parts are consumed and the Vashar Gate opens near the station. Any pilot
can fly through it while it is open. One run exists on the server at a time.

**The run.** The arena (*Vashar Rift*) is a separate map outside the connected
network, with a protected return gate to M1. It opens onto a black hole that
bends the starlight around it, with Vashar crystal siphons turned towards it.
Seven waves follow:

| Wave | Base enemies |
| --- | --- |
| 1 | 3 Shardlings |
| 2 | 5 Shardlings |
| 3 | 4 Shardlings, 1 Spireguard |
| 4 | 5 Shardlings, 2 Spireguards |
| 5 | 6 Shardlings, 2 Spireguards |
| 6 | 5 Shardlings, 3 Spireguards |
| 7 | Vashar mothership, 4 Shardlings, 2 Spireguards |

The first wave starts 12 s after a pilot arrives, and later waves 8 s after the
previous one is cleared. A large centered countdown shows the time to the next
wave inside the rift and pauses while nobody is inside. The rift has no protected
zone: wave aliens always pursue the pilots, including at the return gate, which is
sealed while a wave is alive. Quitting to the station or disconnecting mid-wave costs a life (once; a pilot already destroyed pays only for the death), so
pilots cannot slip out to repair and return. Each additional pilot inside (up to four) adds half the
base count, capped by the arena pool of 8 Shardlings and 4 Spireguards; the size
locks when the wave starts. The mothership is fixed-strength and launches two
Shardlings from its hangar every 25 s while it survives; its wave always leaves
two Shardlings in reserve for this. Its 270 m weapons stay out-ranged by pilot
lasers, like every other alien.

| Type | Hull / shield | Damage / interval | Credit pool |
| --- | --- | --- | --- |
| Shardling | 4,000 / 2,000 | 2,200 / 0.85 s | 1,500 |
| Spireguard | 16,000 / 8,000 | 7,500 / 0.8 s | 7,000 |
| Mothership | 200,000 / 100,000 | 18,000 / 0.55 s, 270 m | 120,000 |

Kills share credit pools and leave resource boxes as usual. Each pilot has three
lives per run. Dying in the rift costs one, and the normal rescue returns the
pilot to Outpost 01; pilots with lives left can fly back in while the gate is open.
Destroying the final wave pays every participant still connected 150,000 CR,
6 research points and 15,000 Pulse IV shots; each also has a 20% chance of an Tern V
laser, delivered to storage. Victory closes the entrance and returns anyone still inside to M1
after 90 s. Closing a run clears any loot left in the arena. A run collapses, without refunding parts, when no pilot has been inside
for 120 s or every participant has used all their lives.

**Preview tools.** Allowlisted preview pilots see *Preview: open gate without
parts* on the Galaxy Gates page. It opens a run immediately for testing; ordinary
pilots and production servers cannot use it.

**Implementation notes.** Gate progress is an optional equipment field, so save
schema 8 is unchanged. Older builds reject saves that contain it, so rollback
needs a backup taken before the first gate parts are collected. The run itself is
session state: a server restart ends an open run and its parts are lost. Network
schema 21 adds the run summary. The user supplied concepts for the three Vashar
aliens; Blender models built from them (faceted obsidian crystal hulls, purple
armor, violet seams and hot-pink weapon and hangar glow) ship as 2K-textured GLBs.
Sources, renders and the build script are in `vashar-review/README.md` in the art
archive. All counts, chances, stats, lives,
timings and rewards above are provisional until playtested. Further gates,
other equipment rewards, personal gate instances and the on-map invasion event are future work.

#### Galaxy gates: the Korrath Gate

On 2026-10-22 the user asked for a second gate; final models and renders can
follow later. Each gate is now a data definition (`GalaxyGates.GATES`): faction,
arena map, Outpost 01 portal, part count and chances, parts operation, alien pool,
waves, boss, escorts and rewards. Saved progress is per gate. One gate run is open
on the server at a time, and only its portal appears near Outpost 01. Network schema 22
adds the Korrath arena and aliens.

The **Korrath** are siege engineers. The occupying aliens drag Korrath gate
segments through the deeper sectors; the gate leads into the *Korrath Bastion*,
where a Siegebreaker battlestation is being readied against Outpost 01. Siege
lances have already broken open the world beyond it, down to its molten core.

- **Parts:** 24. *Siege Manifest* (Chief Engineer Brell) guarantees a part for
  each contributed M3 kill; 10 parts complete it for +5 parts, 25,000 CR and 3 RP.
  Random drops come only from M3 and M4 (8–16%).
- **Waves:** eight, with Husks (fast) and Bulwarks (heavy). The final wave adds
  the slow Siegebreaker, which launches two Husks every 25 s; boss waves keep two
  escorts in reserve for this at every group size.

| Type | Hull / shield | Damage / interval | Credit pool |
| --- | --- | --- | --- |
| Husk | 8,000 / 4,000 | 4,000 / 0.8 s | 3,000 |
| Bulwark | 36,000 / 18,000 | 14,000 / 0.85 s | 15,000 |
| Siegebreaker | 500,000 / 250,000 | 30,000 / 0.5 s, 270 m | 300,000 |

- **Rewards:** 300,000 CR, 10 research points and 25,000 Pulse IV shots per
  participant, with a 20% chance of the shop-unavailable Ward IV shield.
- Lives, countdown, sealed exit, scaling, escorts, preview tools and collapse
  follow the Vashar rules. The arena is map 5 with a forge-orange backdrop.

The user approved the Korrath concepts and requested Blender models matching
them on 2026-10-22. Husk, Bulwark and Siegebreaker now use authored gunmetal and
copper siege hulls with orange furnace cores. The runtime GLBs share 2K PBR maps
and generate distance LODs on import; their visible diagonals are 12.35 m,
28.8 m and 108 m respectively. Combat statistics, colliders and waves are
unchanged. Editable Blender files with packed 4K maps, the concepts, build script,
construction views and Godot captures live in `korrath-review/README.md` in the
art archive. Fine details and hidden surfaces interpret the concepts for game
geometry. All values remain provisional until playtested.

#### Galaxy gates: the Sylith Gate

The third gate continues the hidden alien relay thread in M4. The **Sylith** are
a phase-shifting choir that speaks through alien relays; the occupiers route
Sylith gate cores through the Frontier relay network. The gate leads into the
*Sylith Hollow*, where the Ascendant, a relay-ark, gathers the choir around a
pulsar. Its two beams sweep a ring of ice, which glows after each pass, and the
choir's tuning-fork pylons answer them.

- **Parts:** 28. *Relay Intercept* (Commander Vance) guarantees a part for each
  contributed M4 kill; 12 parts complete it for +6 parts, 50,000 CR and 4 RP.
  Random drops come only from M4 (Ravager 10%, Overlord 14%).
- **Waves:** nine, with Wisps (fast) and Veilcasters (heavy). The final wave adds
  the nearly stationary Ascendant, which launches two Wisps every 25 s.

| Type | Hull / shield | Damage / interval | Credit pool |
| --- | --- | --- | --- |
| Wisp | 14,000 / 9,000 | 7,000 / 0.7 s | 6,000 |
| Veilcaster | 70,000 / 40,000 | 24,000 / 0.85 s | 30,000 |
| Ascendant | 1,000,000 / 500,000 | 50,000 / 0.5 s, 270 m | 600,000 |

- **Rewards:** 500,000 CR, 15 research points and 40,000 Pulse IV shots per
  participant, with a 35% chance of an Tern V laser.
- Shared gate rules apply, including the escort reserve in boss waves (pool:
  14 Wisps, 5 Veilcasters). The arena is map 6 with a cold teal nebula backdrop,
  and its portal sits beyond Outpost 01 toward the defense ring wreck. Network
  schema 23 adds the Sylith arena and aliens. All values are provisional.

Wisp, Veilcaster and Ascendant use authored hulls that follow the approved Sylith
concept sheets: ivory nacre scales over dark petrol titanium, champagne hoops, warm
gun bores and cyan drives. Their visible diagonals are 11.55 m, 29.9 m and 132 m.
Combat statistics, colliders and waves are unchanged. The Wisp has a 2K atlas; the
other two have 4K atlases. The GLBs carry a detail level per part, which
`tools/import_sylith_ships.gd` turns into distance LODs. `AlienDrive.NOZZLES` and
`Alien.MUZZLES` list the modelled drives and guns; the drives use the engine plumes'
format. Enemy beams start at those guns,
and the hull sparks fit the tall silhouettes; neither affects hit validation. The generator scripts, Blender files, textures and review renders are in
`Sylith - build 01/README.md` in the art archive, beside `Sylith - concept set 01`.

#### First campaign implementation scope

Begin with the pilot prologue and the clearance operation that establishes
Outpost 01. Follow with one short quest chapter that visibly builds the
research-and-defense wing, introduces collection/delivery, scanning and recovery,
and unlocks a small personal research tree. Then add the first milestone
counterattack and recurring defense events. Further sector advances, infrastructure
restoration, station additions and research branches follow playtesting and map
releases. The exact dependency breakdown remains implementation planning work;
a general mission scripting framework is not an agreed prerequisite.

Validation must cover personal/shared progress with multiple pilots, tutorial and
station-arrival behavior, late joiners, sector unlocks and reinforcement milestones,
delivery sources and cargo consumption, reconnect/restart recovery, duplicate
requests/rewards, construction visuals, research/equipment interactions, assault
scaling and recovery after defeat. Rendered gameplay review and representative
friend-group performance checks are required before accepting wave density and
effects budgets. Quest quantities, research balance, event cadence, difficulty,
rewards, boss design and station defenses remain provisional until playtested.

## Reclamation expansion · approved 2026-12-13

Develop all four connected sectors in depth before adding more. Keep these
routes open to everyone. Future sectors can require shared campaign milestones.
The three Galaxy Gate arenas keep their challenge rules and flight boundaries.
Start with an 8 km playable diameter for the connected sectors, a fast cruise
drive outside combat and local jumps unlocked through rebuilding infrastructure.
Retain normal combat speeds and close-range handling.

The four regions center on the remains of the colony's orbital defenses,
Kepler's occupied mines, Ashfall's naval shipyards and the captured Meridian
relay. Use physically approachable structures, changes in elevation, secondary
sites and signals a pilot can investigate without a quest. Continue the
defense-ring mystery from Foothold in serious science fiction with moments of
hope, morally difficult discoveries and unanswered questions. Give the player
a journal, intelligence rewards, optional investigations and repeatable field work.

Story, discoveries, research and reward eligibility belong to each pilot.
Construction is visible to the whole server. Completed structures provide useful
services. Temporary disruptions can create repair work and suspend services
without destroying construction or taking progress away from late joiners.
Offline pilots use the same rules in their own world.

Engineering upgrades individual equipment copies up to +10 with guaranteed
results, credits and refined Foundry materials. Exploration unlocks advanced
engineering. Pilots choose specializations, and upgrades stay with an item
through fitting, storage and player trades. Personal research stays separate.
Before committing, pilots can compare both paths in the Hangar and preview any
future rank, including locked ranks. The read-only plan summarizes item gains,
cumulative costs, shortages and survey locks. Pilots can open the details for
fitted ship effects and Foundry recipes. Each purchase advances one rank.
The current build has 46 story steps including the original 16. The four
restoration chapters have two construction milestones each. The finale crosses
the network. A pilot can encounter 16 discoveries independently of the campaign.
Two local records reveal a rough fix for one of four lost memories. These
hidden flight pickups tell a second story, Return Address. Recovering a memory
reduces personal Engineering credit fees by 5%, up to 20%.
After three records the pilot can engineer items beyond +5. The [player
guide](docs/PLAYING.md#reclamation-and-surveys) covers the journal, travel,
field assignments and specialization choices.

Campaign dialogue plays during flight without taking control away from the
pilot. Each client plays local English recordings for the 46 briefings and
closing messages, interceptor warnings, 16 field logs and four recovered
memories. Warnings interrupt routine traffic. Automatic messages wait during
menus and departures. Pilots can replay unlocked dialogue in Quests and the
Discovery Journal. Text stays available at every voice volume, including zero.
Radio volume is saved on the device. Scan, route and completion sounds follow
the effects volume. No online speech service, extra save fields or protocol
changes are needed.

Vance, Brell, Sato and the garrison pilot use original synthetic voices created
offline with [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS). Field logs and
memories retain their [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M)
narrators. Only the finished Ogg recordings ship. The local art archive holds
the authoring scripts in `art/audio/story/` and the selected voice references
in `art/audio/story/qwen/references/`. Each take is keyed to its speaker and text. A changed
line falls back to subtitles until its take is regenerated. The radio test
checks the complete recording catalog.

Each connected sector has a local relay pair. A commissioned Aegis increases
signal range. Other operational hubs supply refined materials for completing
survey circuits. Every second completed circuit at a facility triggers a
recoverable outage. The server derives construction levels from the furthest
saved chapter milestone and outages from completed circuits and repairs.
These fields are optional in schema 8. Older pilots start with factory equipment
and an empty field log. Use matching schema 33 clients and servers and back up
the complete ledger before upgrading. Restoring an older ledger also restores
the corresponding shared world state.

Following the December 15 playthrough, 13 existing missions in chapters 2–6
draw an alien response on approach. A radio warning gives the pilot time to
choose between clearing the approach and pressing on under fire. The server
can dispatch up to two additional ships per connected sector. Pilots on the
same objective share the fight. Each pilot can trigger a given encounter once
per server session. Interceptors withdraw on losing contact, use normal damage
and reward rules, and leave the original objective and save progression intact.
Silent reconnaissance remains quiet. Moving objectives follow the server orbit
continuously between snapshots on the client.

The December 15 follow-up brings Scouts to pilots during First Contact and
Field Test. Outside protection in M1, dispatch one at a time about 195 m away
with a clear line of sight. Favor the pilot's forward view, allow four seconds
before the first shot and pause three seconds between ships. Use the existing
shared Scout reinforcement slot. Ordinary patrol kills still count. A retreat
allows a fresh approach, while a paid encounter consumes that dispatch for
the current pilot and kill count.

Light the Beacon restores a navigation relay with a segmented reflector,
a suspended receiver and two solar wings. Its amber lights change to a
sweeping green signal after installation. Keep the centre of the 30 m
installation field clear and retain the original personal progress flag.

All quantities, timings and balance values are provisional until playtested.

### Roll Call side quests

At the user's request, optional side quests are separate from hunting
contracts. The first three cases follow a missing night shift through a
lifeboat search, a magnetic sling course and a coded bell sequence. They
are available in any order at Outpost 01. Tracking one takes priority in
flight guidance while campaign objectives and hunting contracts stay live.
The [player guide](docs/PLAYING.md#roll-call-side-quests) describes each activity.

The server checks flight conditions and saves each checkpoint per pilot.
At the station a permanent choice settles each case once, with two possible
credit and research payouts and a personal aftermath. All three decisions
shape the final log. In M3, the bells remain dark or light a memorial for
the crew.

Roll Call shares the campaign radio, volume and replay controls. The 31
recordings cover three briefings, eleven flight encounters, three decisions,
six outcomes and all eight final logs. Brell, Vance and Sato use their
campaign voice references. Kokoro voices Mara, the tug crew, the choir and
the archive narrator. The bells answer with knocks, breath, a whisper and
a layered roll call. The local archive holds the takes and production
scripts in `art/audio/story/roll_call/`.

The optional side_quests field in schema 8 uses the existing inventory and
station messages. Difficulty and payouts remain provisional.

## Last Light expansion · 2026-12-22

Last Light continues the campaign after Clear to Depart. Returning pilots at
step 46 resume at Night Shift. The 18 new missions bring the campaign to 64.
Passenger Twenty takes the pilot through the original sectors to meet port
controller Ana Vale. The Orchard investigates an evacuation ark and its
caretakers. First Rain brings water to the ark. In its final transmission the
pilot chooses who hears Vale first by facing the ark or the gate. The debrief
keeps the choice. Both outcomes pay the same reward. Fast routes require a
minimum crossing speed and keep each successful checkpoint.

M5 connects directly to the Frontier and is open to everyone. Its 8 km playable
diameter, protected transit gate and cruise drive follow the connected sectors.
Two Needles flank the approach, two Grafters work the lifeboat racks and one
Custodian guards the keel. The Custodian signals its three-shot burst with
an amber charge that pilots can interrupt by breaking sight or range.
Hunts now cover all twelve permanent patrol types with three concurrent slots.

Four new field recordings and a fifth lost memory bring the totals to 20
records and five memories. Each memory reduces Engineering fees by 5% up to
25%. The Orchard starts restoration at A Show of Hands. Cloudburst brings the
shared relay online and enables Seed exchange for pilots with the local chart.
The new radio performances use the existing offline production tools and a
new synthetic voice for Ana Vale. The two endings share the spoken sign-off
and have distinct written epilogues.

Network schema 31 introduced this: it keeps arena identities 4–6 and assigns Last Light map ID 7.
Survey bits and field counters use the fifth connected slot. Schema 8 reads
the original four counters and extends them on first field work in Last Light.
A completed First Rain stores the selected channel. Back up the entire ledger
before upgrading. Older builds cannot read the new progress. Economy, encounter
difficulty and performance with a full roster still require playtesting.

## Open decisions

The following remain tuning, acceptance or future-design work:

- Exact movement, camera, weapon, and alien tuning.
- Repair costs and whether destruction loses unbanked loot.
- PvP locations, safe-area rules, and PvP penalties.
- Equipment prices, reward amounts, ship roles, and progression limits.
- Detailed art direction and asset selection.
- Final performance budgets for aliens and effects.

The dedicated VPS and operator PCs use Tailscale, and repository-owned encrypted off-machine backup and restore-rehearsal tooling is implemented. Restricted friend-group grants, the backup destination, RPO, alert delivery and production schedule installation remain hosting work; see [dedicated server direction](#dedicated-server-direction) and [periodic recovery](docs/periodic-recovery.md).

Local and LAN dedicated-server play and initial two-client internet testing on the VPS have passed manual testing. Purchases, hunting contracts, Foundry industry, research and connected maps are implemented. Milestone 3 acceptance still requires repeat-session progression and representative friend-group playtesting, including ten-player performance, group rewards, death penalties and provisional combat/economy balance. The reclamation campaign adds five chapters after Groundwork and shares construction progress across the server.

Current save schema 8 pairs the full pilot snapshot with the combat journal,
preserving schema 7's combined laser/rocket ammunition inventory, per-ship
resource boost reserves and persistent Foundry industry. Versions 1–7 migrate
before admission; provisioning replays pending combat debits before checkpointing.
Back up the entire data directory, including both snapshot and journal, before upgrading.
The historical migrations remain relevant:

Schema 4 ammunition saves retain their rounds and receive empty boosts; schema 4
boost saves retain their reserves and receive the one-time starter ammunition.
Each fired laser volley commits ammunition and boost debits together before applying damage.
Schemas 1–6 without rocket inventory receive the one-time starter grant when
migrating to schema 7. Both independently deployed schema-7 layouts (rockets or
Foundry) migrate without replacing existing rounds, industry jobs or robots.
