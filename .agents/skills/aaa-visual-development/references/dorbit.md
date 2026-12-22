# Dorbit profile

Read the checkout's AGENTS.md and applicable game plan first. Use the specified shared Godot installation with an explicit project path. Keep tests headless or use the project's background launcher with an isolated profile for rendering. Preserve manual display, network, branch and deployment choices. Use the current project instructions if paths or versions move.

## Ship refits

When delegation is authorized, default to **high** reasoning for the coordinator, **medium** for each ship builder and **high** for independent review. Explicit user settings take priority. Apply these defaults to Dorbit ship models only. Set each role's effort explicitly when supported and check the returned settings. Report any unverified setting.

- Give each builder one hull, its preview and separate source files. Run independent hulls in parallel where capacity allows. The coordinator owns shared files, integration, performance checks and one PR for the batch. Each builder hands back the exact revision and evidence for the coordinator to monitor.
- Keep routine corrections with the builder. If a substantial problem persists after a targeted correction, escalate just that hull to high reasoning where permitted. Pass along the failing view, reference and constraints. Record the escalation separately.
- For each hull, have a fresh high-reasoning reviewer inspect the integrated build blind. Preserve their findings before showing the reference or original. Recheck affected hulls after fixes on the exact build to be delivered. Report sampled approval and continuous playback separately.
- When comparing runs, separate builder handoff, integration, review and correction time. Include hull count, import reuse, render queue delays and reasoning tokens when exposed. The two-hull trial passed sampled review with no further edits, but its smaller batch and warm cache limit conclusions about speed or cost.

## Windows worktree imports

Include this in the coordinator and every implementation owner's brief. Start the coordinator's headless import early, alongside concept work. On checkouts with the local cache command, run this from each fresh project root before any direct Godot checks or baseline capture.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 import
```

The first cold import populates a repository-specific snapshot. Other worktrees can issue the same command concurrently. Let the built-in lock coordinate them. Each worktree keeps its own writable imports. After replacing a model, use the same command for the ordinary incremental import. Record the reuse count and elapsed time separately from modeling and GPU work. A cache hit still requires a successful import and validation of the delivered asset.

For an older checkout, check the task list in its dev.ps1 first. If it lacks `import`, stagger cold imports while other owners work on art. Never run the CI cache preparation command against an active worktree, copy the entire editor state or link writable imports between projects. Leave the user's process priorities and running jobs alone.

## Where the local evidence lives

Use the archive locations supplied for this machine. On Windows, check the current user's desktop for **Dorbit art** and **dorbit-aaa-review** if no paths were supplied. Keep personal paths, captures, Blender sources and review outputs outside Git.

These archives are optional for a new gameplay inspection. With only a checkout, use the shipped assets and the project's background launcher, for example `powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 background --script res://tests/flight_playthrough.gd` after import. Choose a route that covers the subject and keep fresh evidence in a writable folder outside the checkout. Use the [portable ledger](ledger.md) if useful. If the approved reference is missing, leave fidelity unverified.

- **Twin Tidal Docks - concept set 01** in the art archive contains the precedence rules, original reference and locked return, launch and release art. Use only for that station.
- **visual-team-v2/creative/findings.md** contains historical lessons. The later playable inspection supersedes the older numerical target for asset sign-off. Earlier leads and automation schedules are historical.
- **inspection-trial-01/results/report.md**, **inspection-02/report.md** and **inspection-02-final/report.md** in the workflow archive distinguish retrospective misses, new discoveries and corrections. Some obsolete comparison media were retired. Check existence before citing.
- **visual-team-v2/inspection** is the external Twin Tidal Docks runner. Prefer it for that station when present. Its jobs, paths, scene assumptions, coordinates and thresholds do not apply to a new ship. Use [the portable ledger](ledger.md) for a new subject when useful.

## Sector materials

Use the [shared lighting check](inspection.md#shared-lighting) for new lit scenery. In Godot, inspect the material actually applied by the runtime, including overrides on MeshInstance3D and MultiMeshInstance3D. A custom shader can follow sun direction while ignoring energy, color, sky and reflections. Prefer spatial material outputs for opaque surfaces. Check both Forward+ and Compatibility for color conversion, nonuniformly scaled normals, depth during fades and lamp visibility.

The M2 quarry exposed this failure when the pilot ship changed under a lighting revision while the wheel stayed identical. The rendered `tests/sector_visuals_test.gd` isolates the wheel and cutter finishes under a switched light. Headless checks skip pixel assertions. Use the same idea for other assets with their own representative surfaces. Keep comparisons and local replay tools with your evidence outside Git.

## Station-only procedure

Read the local inspection README.md, docks.md and script prerequisites first. Keep the owner’s inspection map separate from the independent reviewer. Some runner scripts embed local paths. Inspect those paths before use, check free space, and pin the requested revision with all runtime files included. Never assume a historical PR is still current. Do not run captures for a read-only status request.

Use the following commands only when the external Twin Tidal Docks kit and its dependencies are available. Adjust the archive paths to match this machine. From a Dorbit checkout, verify the kit in a fresh PowerShell session.

```powershell
$desktop = [Environment]::GetFolderPath('Desktop')
$archive = Join-Path $desktop 'dorbit-aaa-review'
$kit = Join-Path $archive 'visual-team-v2/inspection'
$env:PYTHONPATH = Join-Path $desktop 'Dorbit art/Twin Tidal Docks - prototype 04/deps'
py -3 -B "$kit/test_inspection.py"
```

For an authorized full station run on a clean requested HEAD, use a unique destination. Substitute the correct local commit or tree for other cases.

```powershell
$revision = git rev-parse --verify HEAD
$run = Join-Path $archive ("inspection-" + [guid]::NewGuid().ToString('N'))
powershell -NoProfile -ExecutionPolicy Bypass -File "$kit/run.ps1" -Destination $run -Revision $revision
```

Inspect exit codes and logs. A completed capture with a pending assessment is expected to hold. A failed capture needs repair. Do not manufacture evidence. Follow the runner's review separation, recheck.py, compare.py, verify_revision.py and decision.py instructions. Preserve a new run for each candidate. The runner's highest decision is ready for human playtest.

Check the two unequal towers and sky gap, working lane, real service endpoint, rear supports, suspended modules, occupants, traffic and matched metal response. Inspect both Forward+ and Compatibility. A direct cut to a stationary surface after flight exposed bands that a longer route missed. Repeat the path and the pose. Use the specific measured regions only at their calibrated lens and resolution. Keep appearance, reachable flight paths and performance conclusions separate.
