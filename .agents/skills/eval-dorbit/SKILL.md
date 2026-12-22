---
name: eval-dorbit
description: Evaluate Codex or Claude Code on Dorbit engineering tasks using blinded replays, headless probes or open-ended GDScript repairs. Use for agent benchmarks, comparing verify-dorbit against a control, preparing trials, or grading a saved batch.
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
```

Substitute actual settings and use `codex` or `claude` for either command.
Use `all` for the six recorded cases (wallet, lock, upgrade, combat, click,
button), `live` for three narrow headless cases (slots, scale, ammo), or
`advanced` for free-form GDScript repairs (sync, payout, volley). A single
case name also works. Pin the same checkout and engine for both clients.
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
batch folder as `BATCH`. Omit `--engine` for recorded and advanced cases. For live cases
use the pinned local installation from `tools/dev.ps1 setup`.

```powershell
$engine = "$env:LOCALAPPDATA/Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64.exe"
py -3 $runner serve BATCH --engine $engine
```

For advanced trials, the **candidate** runs Godot via `python check.py`.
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

For advanced trials review the anonymized patch and probe results in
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
