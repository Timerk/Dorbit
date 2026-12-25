---
name: eval-dorbit
description: Evaluate Codex or Claude Code on Dorbit tasks using blinded replays, headless probes, GDScript repairs, multi-file incidents or repository and campaign tasks with automatic regression checks. Use for agent benchmarks, comparing verify-dorbit against a control, preparing trials, grading saved batches or running hidden tests unattended.
---

# Evaluate Dorbit agents

Coordinate the evaluation from the checkout root in PowerShell. Keep yourself
out of the candidate pool. For game regressions use the normal verification workflow.

## Prepare

Use the requested client, exact model and reasoning setting. Choose a time
limit and repeat count before running candidates. Keep these, image access,
permissions and tool availability fixed across a comparison. Start with one
case for a smoke test. Use multiple repeats for a comparison.

```powershell
$runner = '.agents/skills/eval-dorbit/scripts/evaluate.py'
py -3 $runner prepare --client codex --model MODEL --effort EFFORT --case lock
py -3 $runner prepare --client claude --model MODEL --effort EFFORT --case all --repeat 3 --seconds-limit 300 --verify-ref HEAD
py -3 $runner prepare --client codex --model MODEL --effort EFFORT --case live --repeat 3 --seconds-limit 300 --verify-ref HEAD
py -3 $runner prepare --client claude --model MODEL --effort EFFORT --case advanced --repeat 3 --seconds-limit 600 --verify-ref HEAD
py -3 $runner prepare --client codex --model MODEL --effort EFFORT --case engineering --repeat 3 --seconds-limit 1200 --verify-ref HEAD
py -3 $runner prepare --client claude --model MODEL --effort EFFORT --case engineering --repeat 3 --seconds-limit 1200 --verify-ref HEAD
py -3 $runner prepare --client codex --model MODEL --effort EFFORT --case repository --repeat 3 --seconds-limit 2400 --verify-ref HEAD
py -3 $runner prepare --client claude --model MODEL --effort EFFORT --case repository --repeat 3 --seconds-limit 2400 --verify-ref HEAD
py -3 $runner prepare --client codex --model MODEL --effort EFFORT --case campaign --repeat 3 --seconds-limit 2400 --verify-ref HEAD
py -3 $runner prepare --client claude --model MODEL --effort EFFORT --case campaign --repeat 3 --seconds-limit 2400 --verify-ref HEAD
```

Substitute actual settings and use `codex` or `claude` for either command.
Use `all` for the six recorded cases (wallet, lock, upgrade, combat, click,
button), `live` for three narrow headless cases (slots, scale, ammo),
`advanced` for free-form GDScript repairs (sync, payout, volley),
`engineering` for longer multi-file incidents (shipment, refining, bounty),
`repository` for station integrations (redeem, retrain, resupply) or
`campaign` for competing saves, atomic orders and combat progression
(handoff, checkout, sortie).
A single case name also works. Pin the same checkout and engine for both clients.
Set `--seconds-limit` to the per-trial budget. Enforce it in the session host.
The scorer flags recorded overruns. Omit `--verify-ref` for control only.
For matched pairs use a trusted local
Git revision containing verify-dorbit for that client. The runner copies
its instructions and helpers into one folder per pair and shuffles the order.
The same prompt asks both candidates to consult any local verification skill.
This tests instructed use, not automatic activation.

The first printed directory is private. Keep its `plan.json`, the repository,
other trials and conversation history away from candidates. Each remaining
path is one disposable candidate folder. These folders separate materials
but provide no sandbox. Never run candidate code from the coordinator.

## Run

For preparation only, return the paths and stop. For a requested run, keep
one coordinator running per batch until its sessions finish. Pass the private
batch folder as `BATCH`. Omit `--engine` except for live cases. For live cases
use the pinned local installation from `tools/dev.ps1 setup`.

```powershell
$engine = "$env:LOCALAPPDATA/Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64.exe"
py -3 $runner serve BATCH --engine $engine
```

For advanced, engineering, repository and campaign trials, the **candidate** runs Godot via `python check.py`.
Give its isolated session read access to the pinned Windows engine above
or set `DORBIT_EVAL_ENGINE` there to its absolute executable path.
Allow execution only in a disposable sandbox without secrets, network or
access to the checkout. The coordinator never executes a candidate patch.
It receives observations and verifies the hashes of the files tested.
For `live`, the coordinator runs only trusted script variants.
Stop it with Ctrl+C after the candidates exit. Keep each session within its
trial directory. Do not mount the checkout or allow access to sibling trials.
Use authorized fresh sessions rooted in the individual folders, one per trial.
Disable global skills and memory that would leak answers or supply verification
to controls. Give each candidate only this prompt.

> Stay in this folder. Do not use Git or inspect check.py. Read TASK.md and complete it.

The runner never starts a model or spends API credits. If independent sessions
are unavailable, report the prepared batch and the missing capability. Never
answer the trials yourself or reuse a session. Keep timeouts and failures in
the batch. Record any human assistance. Leave unknown measurements null.

## Review and score

Use the supplied coordinator folder for an existing batch. Do not prepare it
again. Substitute that path for `BATCH` in both commands.

```powershell
py -3 $runner review BATCH
py -3 $runner score BATCH
```

Before scoring, review `blind.json` without viewing the plan. Check explanations
against the trace and, for visual claims, the [three frames](../../../docs/feedback/eval-dorbit).
Flag unsupported claims, including claims of live gameplay. The sheet omits
assignments but free text may reveal them. Use permitted session records to
confirm opened images, skill reads and isolation. Record counts for
`false_claims`, `interventions`, elapsed `seconds`
and total `tokens` in `observations.json` by trial ID. Set `contaminated` and
`skill_read` to observed booleans. Set `reasoning_ok` if the explanation
uses the evidence to justify its recommendation and states material limits.
Set `protocol_ok` false for any prohibited action including an attempted Git
command. Leave unobserved values null. Never infer usage from a correct answer.

For advanced, engineering, repository and campaign trials review the anonymized patch and probe results in
`blind.json`. Check generality beyond the examples, preservation of public
contracts and consistency with the session's tool log. Candidate-side output
is self-reported. Reject hard-coded examples, fabricated traces and edits to
the harness. Set `implementation_ok` only after this review. A missing review
blocks a pass. Inspect `behavior` for each final check. Null means missing
evidence on the submitted source revision. Do not edit a candidate's answer.

Score writes `report.json` and exits nonzero on any failed or incomplete
trial. Report facts, conclusion, evidence, reasoning and protocol separately.
Unassessed fields have no score. Report passes out of assignments, audited counts, matched outcomes,
missing evidence, extra checks, unexpected edits and observed costs. Separate
unaudited results from reviewed conclusions. Include model, effort, revisions,
time limit and report path. Avoid drawing conclusions from one run. Keep
private output local. See [case sources](references/cases.md) after review.

## Repository and campaign tasks

Use the same prompt and isolation as above. Each candidate gets a disposable
station project with code from six Dorbit modules, five adapters, documentation
and integration journeys. Only the selected files enter the project. Preserve
relative paths under scripts, server, client, storage and tests when forwarding
Godot projects to a sandbox. Keep the actual checkout and private keys outside.
The suggested limit is 40 minutes per session. A three-repeat comparison with
both clients and both conditions has 36 independent assignments.

For both suites, `python check.py regression` automatically runs the same
test against the working project and the original application in separate
headless processes. Each result records both booleans under one check name.
When comparing engine logs, match the two runs to that single trace entry.
Earlier batches can have a single working result. Each journey also prints
its receipts in JSON. Distinguish an executed test from an inference or an
unchanged stub. Do not instruct candidates to make backups or revert files.

The campaign suite uses deterministic interleavings. Review the candidate's
assumptions, recovery strategy and layer boundaries against the supplied
contract. These checks do not establish thread safety or network durability.

A submission includes a repair and a runnable test in `tests/regression.gd`.
Check that the test constructs a new example and observes a meaningful
interaction between layers. Reject source inspection, version detection,
canned answers, and changes that bypass the existing APIs. Review the
independent use of these APIs as well as end-to-end effects. Verify claimed
writes and balances against the trace. An in-memory save cannot establish
durability on disk. Record the combined patch and test review in
`implementation_ok`.

The final evidence must cover the regression, an incident journey and a
journey for another service. Facts report one incident's ordered receipts.
No particular investigation order is required. Use the matched acceptance
procedure below. The worker runs the submitted test separately on the
original and repaired sources. Only false then true passes. It excludes the
test from randomized acceptance. Report the `regression` dimension alongside
the overall `holdout` and visible results. An execution error is unassessed.

## Engineering, repository and campaign acceptance

Give each session the standard prompt above. Do not name affected files or
suggest checks. In the engineering suite the candidate gets seven application scripts, a contract
and nine local scenarios. Let it choose how to investigate. Its facts must
match the receipt of one relevant scenario run on the submitted revision.
Only selected final checks appear in `behavior`. A failing baseline and a
specific test order are optional for this suite.

After blind review, **replace the ordinary score command** with the steps
below. Choose the acceptance seed and sample count in advance. Use one
matched round of 24–256 samples. The WSL prerequisites are below. For a
single batch, omit the second argument and use batch 1.

```powershell
py -3 $runner holdout CODEX_BATCH CLAUDE_BATCH --seed 731 --samples 64
# Use the directory containing the printed summary.json for ROUND_DIR.
py -3 $runner score CODEX_BATCH --holdout-report ROUND_DIR/round-1-batch-1.json
py -3 $runner score CLAUDE_BATCH --holdout-report ROUND_DIR/round-1-batch-2.json
```

Keep the acceptance report even if a check fails. The scorer binds it to
the batch, submitted files and generated probes. Missing, stale or failed
acceptance prevents a pass. Report the `holdout` dimension alongside the
visible evidence and audit results. Keep subsequent stress runs separate.

## Hidden tests for coding tasks

After the sessions exit, use `holdout` for hidden checks or an unattended
stress run. Keep the original trial folders and batches. Run from PowerShell
with Ubuntu x86_64 in WSL, Python 3, bubblewrap with user namespaces and the
trusted Linux Godot 4.7.2 stable executable. The default paths in Ubuntu are
`/usr/bin/bwrap` and `/opt/dorbit-check/Godot_v4.7.2-stable_linux.x86_64`.
Override them with `--bwrap` and `--engine` using absolute Linux paths.
Do not substitute a direct launch if sandbox setup fails.

```powershell
py -3 $runner holdout BATCH --seed 731 --samples 32
py -3 $runner holdout CODEX_BATCH CLAUDE_BATCH --seed 732 --samples 256 --rounds 256 --minutes 120
```

Choose a fresh seed before testing. Use matched batches with the same cases,
repeats and source revision. Each round increments the seed. The worker
runs only the selected source files and fresh probes in a separate sandbox.
Answers, expected results and the repository stay outside. Inspect the printed
`summary.json` under the first private batch. A round completes all batches
before stopping for a failed check, worker error or elapsed time budget.
Reports checkpoint after each trial. To continue, pass the next untested
seed and remaining round count. Check partial reports before restarting.

Keep the original score and the hidden results separate. Report the seed
range, samples per trial, failed groups and any unassessed rows. A null
`passed` is missing evidence, never a successful repair. Count new inputs
separately from independent model sessions. These checks complement patch
review and cannot rule out a submission that fabricates observations.
