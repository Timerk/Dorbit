# Dorbit migration to Unreal Engine 5.9

The full port is agreed. This is the proposed order of work. The
[game plan](../GAME_PLAN.md) defines the game. The [Map One trial](README.md)
sets the starting point for the in-flight visuals at 1920 × 1080.

## What we can start now

Keep the Godot client, server and browser game playable while the port grows.
Use Godot at [d2e62c3](https://github.com/Timerk/Dorbit/commit/d2e62c33b3f6ff66159a295b38cb09b634ea7774)
as the first comparison build. Track changes as they land on main, then pin
the release we intend to match once the remaining game PRs ship.

| Work in progress | What to bring across after merge |
| --- | --- |
| [Menus, HUD and navigation](https://github.com/Timerk/Dorbit/pull/342), merged in `1496c223` | Screen flows, information, saved layouts and navigation behavior |
| [Gamepad support](https://github.com/Timerk/Dorbit/pull/318) | Bindings, focus, prompts and flight controls |
| [Station assault](https://github.com/Timerk/Dorbit/pull/325) | Event timing, participation, rewards and persistence |

Build the first features with simple, usable controls. Preserve the trial's
lighting, materials and effects where they work. Keep collision, camera,
target visibility, attack warnings, input response and frame pacing under
test now because they affect how the game plays.

## Pass 1 — A complete playable game

### First milestone — Earn and keep an upgrade on Map One

Split this milestone into small PRs. Each step should leave a runnable build.

1. **Ship a test build.** Package the Windows client with the Map One assets
   and layout. Start it outside the checkout without the editor, Python or
   Godot installed. Run a headless Linux server in WSL2 and connect two
   Windows clients. Verify both pilots can see each other move. Record the
   build commands and a repeatable connection test.
2. **Fly the same ship offline and online.** Run the same gameplay rules
   locally for a guest and on the server for connected pilots. Clients send
   inputs. The authority owns movement, combat and inventory. Test prediction
   and correction under delay and packet loss. Keep offline and server saves
   separate from the first write.
3. **Win a real fight.** Launch from Outpost 01, target a Sentinel, dodge
   a telegraphed attack, use cover, spend ammunition and collect a drop.
   Verify both clients agree on the kill, each eligible pilot gets the
   correct reward once and a rejected volley costs no rounds.
4. **Bring the reward home.** Dock, sell cargo, buy and fit an upgrade and
   launch again. Use a known starting balance if one hunt cannot fund it.
   Restart the server and reconnect. Verify the balance, loadout, ammo and
   cargo, including a disconnect during a purchase. Repeat the loop offline,
   restart the client and confirm the guest's progress stays independent.

The [first dedicated server](README.md#dedicated-linux-flight-server) uses
Linux C++ and the Unreal client's shared movement code. We tested the
packaged Windows game with two pilots on a disposable Debian VM. WSL2
and Epic's source-built Unreal Server target remain untested. Evaluate
latency, deployment and hosting cost before committing the full game to a
networking approach. Keep Godot players on the existing service and decide
separately whether players on different engines ever need to share a session.

**Step 1 passed locally.** The original two-window run showed the two
Waymarks side by side at 1920 × 1080. Rendering both windows overloaded
the test laptop's 4 GB GPU. The local test now renders one view with a
headless wingman and checks that both clients observe both ships moving
more than 15 metres.
The server loaded 166 collision shapes. This verifies a local connection
and basic flight. A clean second Windows PC, internet latency and a
ten-pilot session still need testing. For step 2, compare the boost case
below, test delayed inputs and exercise reconnection before adding rewards.

### First comparison cases

The trial at `91b00f0` runs through the editor. Its four automation tests pass
for map placement, flight, the Sentinel and mesh decoding. The following
differences remain.

| Case | Expected Godot behavior | Unreal trial |
| --- | --- | --- |
| Hold thrust and boost after depletion | Boost resumes on step 5 at 60 steps/s, starting that step with 1.2 energy | The drive waits for 15 energy and stays off for at least 50 steps |
| Fire four fitted lasers with only three rounds | No volley, no charge | Ammunition is unlimited |
| Stay on course during a Sentinel attack | The pilot can take damage, evade or use solid cover | The Sentinel takes fire but cannot shoot back |
| Return to the docks with a reward | Sell cargo, fit equipment and retain progress | Docks are scenery and there is no save |

To reproduce the boost check, start at 48 energy, apply two seconds of
forward boost to reach zero, then keep holding both inputs in 1/60 s steps.
Compare [Pilot.simulate_input](../scripts/pilot.gd) with the
[Waymark test](Source/Dorbit/FlightTests.cpp). Match Godot by default and
record intentional changes separately so a port does not silently rebalance
the game.

### Expand one playable feature at a time

Use the [Godot tests](../tests/) as examples of inputs and expected results.
For each row, add Unreal tests and run the player journey on a packaged build.
Reuse stable item, map, pilot and mission IDs. Export catalog data where
possible so balance values have one source during the transition.

| Journey | Coverage | Example Godot checks |
| --- | --- | --- |
| Survive a hunt | All ships and enemies, drive and navigation, rockets, shields, radiation, death, rescue and repairs | `alien_attacks_test.gd`, `ammo_test.gd`, `network_combat_test.gd` |
| Develop a pilot | Shipyard, fitting, contracts, trade, refining, boosts, Foundry, research and offline wingmen | `equipment_test.gd`, `player_trading_test.gd`, `skylab_test.gd`, `offline_wingman_test.gd` |
| Explore the network | Four maps, travel, shared world state, gate arenas and reconnecting away from home | `connected_maps_test.gd`, `galaxy_gates_test.gd` |
| Finish the story | Onboarding, Reclamation, Roll Call, Last Light, all 64 campaign missions, choices, radio and returning pilots | `first_flight_test.gd`, `campaign_test.gd`, `story_test.gd`, `story_radio_test.gd` |
| Play a full session with friends | Account access, menus, HUD, controls, settings, audio, feedback and recovery from network disruption | `dedicated_server_test.gd`, `reconciliation_test.gd`, `degraded_network_playthrough.gd` |

### Before calling gameplay complete

- Import **copies** of existing server and offline saves into separate test
  stores. Check old and new pilots, inventory, mission choices, timed jobs
  and combat records. Repeat the import to detect duplicate grants. Rehearse
  restoring the original saves and server before switching live players.
- Play from a fresh install and as a returning pilot. Compare both engines
  on the same scenarios. Record remaining differences and their disposition.
- Measure 1080p frame times, hitches and server tick times from the first
  build. Repeat on the same flight path during combat and with approximately
  ten pilots. Keep build and import jobs off the test machine during captures.
- Keep the offline Godot browser build available until we decide how to
  deliver that experience. Verify installation, updates and rollback before
  replacing the Windows release or Linux service.

## Pass 2 — AAA visual quality

Use the same flight paths and combat scenarios for before-and-after captures.
Finish one representative route from the docks through the asteroid field
into combat, then apply that standard to every sector, ship and encounter.
Review exhaust against Godot, surface detail, lighting, damage, destruction,
animations and the final HUD and menus. Judge them in motion at 1080p with
normal gameplay information visible. Recheck frame pacing, readable attacks
and targeting after each change.
