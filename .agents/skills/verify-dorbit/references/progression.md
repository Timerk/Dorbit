# First combat upgrade

Choose by affected behavior. Combine the relevant `tools/dev.ps1 verify`
groups and use the largest applicable pilot count once per build. Respect
an explicit request for a shorter check or a specific number of pilots.

| What changed | Focused groups | Fresh pilots |
|---|---|---|
| Rewards, prices, loot, contracts or first-upgrade pacing | `economy_test` and `hunting_contracts_test`, plus `shop_test` for prices | 3 |
| Combat balance or ship stats | `balance_test`, plus `equipment_stats_test` for fittings | 3 |
| Autopilot or movement | `autopilot_test` and `flight_playthrough` | 1 |
| Saving, recovery or inventory | `offline_economy_test`, plus `pilot_persistence_test` for saves or `equipment_test` for inventory | 1 |
| Visuals, shaders, unrelated UI or other unaffected behavior | Use the [feature map](flows.md) | 0 |

Use three pilots for a balance comparison even if the change also affects
movement or saves. For a direct request to verify the journey, use one pilot
unless measuring pacing. Keep the specific reproduction for a narrow bug
report. A solo flight cannot verify shared rewards or Linux saves.

## Run from the checkout root

For balance work, capture a baseline before changing the game, then repeat
on the changed build. An existing report is usable when its revision and any
local edits identify the intended baseline. Check the same route, machine,
engine, worker count, time cap and number of pilots. Keep both report paths.
If the checkout is already modified, preserve the edits. Report a missing or
incompatible baseline and give the current result without claiming a trend.

Run the selected focused groups first. They import the project. If skipping
those groups, run `tools/dev.ps1 import` first. Check that
`tools/progression_playtest.py` and `tests/progression_playthrough.gd` exist.
If absent, report the flight as unavailable and retain the focused results.
Never substitute staged kills for a timed run.

```powershell
# Economy example. Use the table for other changes.
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 verify economy_test hunting_contracts_test
$runs = 3
py -3 tools/progression_playtest.py --runs $runs
```

Allow 45 minutes per pilot plus startup and reload. The runner defaults to
one worker. Let it finish and retain its exit status and exact `Report:`
path, including failed attempts. Read the report after exit since the file
also exists during the run. Each headless pilot starts at zero CR, flies
solo, hunts Scouts, collects drops, sells and repairs, then buys and fits
the second Tern I. The clock stops at fitting. Reopening the offline
authority checks persistence separately.

## Read the evidence

Set `$current` to the printed `report.json` path. For a comparison set
`$before` to the baseline path. Run the applicable command once.

```powershell
$summary = '.agents/skills/verify-dorbit/scripts/progression_report.py'
py -3 $summary $current --runs $runs
py -3 $summary $current --runs $runs --baseline $before
```

If the summary returns `comparison_unavailable`, report the reason alongside
the current evidence. Check the revision and dirty flag against the intended
changes. The helper can check run settings but cannot identify local edits.

- **Fail the check** on a failed command, timeout, missing pilot, missed
  fitting, lost progress, duplicate reward, incorrect charge or restart
  mismatch. Identify the first unexpected event, stage, timestamp and pilot
  log. Separate a blocked run from a confirmed game defect. Keep failures
  visible even when the runner reports a median for surviving pilots.
- **Flag balance changes for review.** Give the verified count, time range,
  median time to fit, deaths, earnings, repair and recovery costs. Compare
  current minus baseline. Use approach, combat, pickup and return times,
  kill counts and sales to explain where the difference arose. Check wall
  time against simulation time and the spread across pilots before inferring
  a cause. Random spawns and loot can change a small sample.
- **Leave tuning unchanged.** A timing difference alone is a finding for
  human review. The bot knows the station actions and skips discovery.
  Treat the 15–30 minute target as provisional. Never automatically adjust
  prices, rewards or ship stats to meet it.
