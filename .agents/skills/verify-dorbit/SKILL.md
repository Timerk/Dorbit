---
name: verify-dorbit
description: Reproduce Dorbit bugs and verify gameplay, progression, economy, combat balance, flight, inventory, saves, HUD, multiplayer or performance changes. Use for player reports, regression checks and first-upgrade playtests with baseline comparisons.
---

# Verify Dorbit

Work from the checkout root in PowerShell. Follow [AGENTS.md](../../../AGENTS.md).
For a verification-only request, leave tracked files unchanged. Use disposable
profiles and local test servers. Keep live pilots and deployments out of tests.

## Choose the proof

1. State the player action, expected result and what would disprove it. Use the
   reported build, mode, input, renderer, resolution and network conditions
   where relevant. Check [GAME_PLAN.md](../../../GAME_PLAN.md) for intent and
   distinguish accepted behavior from provisional tuning.
2. Find the closest journey in the [feature map](references/flows.md). Inspect
   the fixture's setup and assertions. Identify what it stages or skips. For an
   uncovered path, exercise it with a bounded local reproduction when possible.
3. For a fix, capture the failure before editing when possible. Rerun the same
   path after the change and check an adjacent case. On an already changed
   checkout, preserve the user's work and say if no baseline was available.

For first-upgrade playtests or changes to rewards, prices, loot, contracts,
combat balance, ship stats, movement, autopilot, saving or inventory, follow the
[progression checks](references/progression.md) alongside the focused groups.
Choose the run count before editing so you can measure a balance baseline.
Skip the long flight for purely visual, shader or unrelated UI changes.

## Run the smallest relevant check

Use `setup` once if the pinned engine is missing. List groups without starting
Godot, then substitute the relevant group names in the second command.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 verify --list
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 verify hunting_contracts_test economy_test
```

`verify` imports first and runs complete groups headlessly with disposable
profiles and separate ports. Keep restart sequences together. Use the printed
`Report:` path for this run, including failures. Check the output and metrics
against the fixture's assertions. The group stops at its first failing script.
Avoid overlapping runs of the same group or imports in the same checkout.

For visual or real viewport claims, use the matching script on the private
Windows desktop. Run `tools/dev.ps1 import` first in a fresh checkout if you
skipped `verify`. Use a bounded tool timeout and `++` before script arguments.
Run this example in a fresh PowerShell process so the environment changes are local.

```powershell
$env:DORBIT_DATA_DIR = $null
$env:DORBIT_PILOT_FILE = $null
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 background --script res://tests/autopilot_test.gd ++ --hud-only
```

Never fall back to a visible launch. Check exit status,
Godot errors and the script's completion message. Inspect fresh captures under
`build/validation/` at the relevant size. Preserve baseline files before the
next run overwrites them. A stale screenshot, timeout or missing capture
leaves the visual claim unverified.

For full client validation use `tools/dev.ps1 check`. For Linux server behavior
run `bash tools/server.sh check` in WSL with the same code under test and
its own writable `.godot`. Follow the [validation guide](../../../README.md#validation)
and repository checks for the affected scope. Label focused results separately.

## Report what happened

Give a verdict per claim, the observed result, reproduction command, build
and evidence paths. For intermittent failures include attempts and failures.
Distinguish a confirmed defect, a symptom you couldn't reproduce and a blocked
test. Explain missing coverage, including cases that still need human play.
Keep credentials and pilot records out of the report.
