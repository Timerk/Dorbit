# Dorbit feature map

Use the group names below with `tools/dev.ps1 verify`. Pick only the relevant
groups. For other features, `verify --list` maps script names to Windows groups.
The [suite manifest](../../../../tools/check-suites.json) also lists Linux coverage.
Rendered scripts below live in `res://tests/` and run through `background`.

## Flight and targeting

- **Hunt and repair.** Use `flight_playthrough` for Tab lock, Space auto-fire,
  a kill, reward, return and R repair. Render `flight_playthrough.gd` for
  `01-departure.png` through `04-repaired.png` and the blocked-fire feedback.
  The replay moves an alien closer. For weapon rules use `targeting_test`,
  `ammo_test` or `rocket_test` and verify actual damage and spent rounds.
- **Autopilot.** Use `autopilot_test` for routes, arrival, manual cancellation
  and server movement. Render `autopilot_test.gd ++ --hud-only` to exercise the rebound key
  and P through the viewport. Inspect `autopilot-960.png` and
  `autopilot-1440.png` for the status below the radar. The script also checks
  it hides on toggle-off. Headless runs skip that keyboard and capture path.
- **Map and gates.** Use `map_layout_playthrough` for M, waypoint selection,
  radiation override and return to safety. Use `connected_maps_playthrough`
  for the route preview, J at a gate and the destination sector. Render the
  matching `.gd` script for chart clipping and gate appearance.

## HUD and graphics

- **Missing target readout.** `hud_customization_test` includes
  `first_flight_test.gd`. With room next to the lock, first flight attaches
  the readout there. Turn away to dock it, then clear the target to hide it.
  Check all three states before calling an empty corner a bug.
- **Layout.** `hud_playthrough` checks multiple sizes. Render
  `hud_playthrough.gd` for `hud-flight-*.png` and `hud-alerts-*.png`.
  It freezes simulation and sets up the HUD directly. A first-flight visual
  report needs the actual early lock state at the reported resolution.
- **Settings and effects.** `settings` includes restarts. Render
  `graphics_playthrough.gd` for the graphics tabs and effect levels, or
  `combat_effects_playthrough.gd` for shield, hull and destruction feedback.
  Pair `combat_effects_test` with a damage check if gameplay might be affected.

## Progression and recovery

- **Duplicate payout.** Use `hunting_contracts_test`. Track the contract run,
  contributors, final kill, wallet and cleared hunt. Separate kill shares
  from the contract bonus. Check the next kill, reconnect, restart and stale
  requests. For an offline save use `offline_economy_test`.
- **First upgrade.** Use the [progression checks](progression.md) for a fresh
  pilot's time to earn and fit a second Tern I and verify it after restart.
  `economy_test` stages kills and minimum loot, `balance_test` measures
  stationary fights and `contracts_playthrough.gd` starts with upgrade funds.
  Keep those results separate from measured progression time.
- **Missing save or ammunition.** `pilot_persistence_test` includes
  `combat_journal_test.gd`. Compare the wallet, inventory, ammo and boosts
  before a debit, after it and on reload. Check the durable snapshot and
  journal together. Use disposable fixtures even for recovery tests.

## Multiplayer and performance

- **Rubber-banding or shared rewards.** `degraded_network_playthrough` flies
  three clients under loss. Inspect `DEGRADED_NETWORK` in the report for the
  actual workload. Compare the authority, contributors and observer. Narrow
  movement issues with `netcode_reconciliation` or `snapshot_interpolation`,
  and owner-only fields with `private_snapshot_test`.
- **Stutter.** Separate server tick time from client frame time. Follow
  [PERFORMANCE.md](../../../../PERFORMANCE.md). Render `render_benchmark.gd`
  for `render-benchmark-<renderer>.json` or `hud_redraw_benchmark.gd` for
  HUD object counts against its hidden control. Check actual renderer,
  adapter, resolution, quality, warm-up and frame cap. Repeat the same
  workload without competing GPU jobs. For server load use the Linux
  [ten-client benchmark](../../../../tools/benchmark_server.py) with disposable
  data. Report variation and flag differences inside the noise as inconclusive.
