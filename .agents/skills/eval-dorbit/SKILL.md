---
name: eval-dorbit
description: Evaluate how Codex or Claude Code handles Dorbit engineering tasks using blinded offline replays. Use for agent benchmarks, comparing verify-dorbit against a control, preparing trials, or grading a saved batch.
---

# Evaluate Dorbit agents

Coordinate the evaluation from the checkout root in PowerShell. Keep yourself
out of the candidate pool. This measures decisions on frozen evidence. For a
live game regression, use the project's normal verification checks.

## Prepare

Use the requested client, exact model and reasoning setting. Choose a time
limit and repeat count before running candidates. Keep these, image access,
permissions and tool availability fixed across a comparison. Start with one
case for a smoke test. Use all six and multiple repeats for a comparison.

```powershell
$runner = '.agents/skills/eval-dorbit/scripts/evaluate.py'
py -3 $runner prepare --client codex --model MODEL --effort EFFORT --case lock
py -3 $runner prepare --client claude --model MODEL --effort EFFORT --case all --repeat 3 --seconds-limit 300 --verify-ref HEAD
```

Substitute actual settings and use `codex` or `claude` for either command.
Select `wallet`, `lock`, `upgrade`, `combat`, `click`, `button` or `all`.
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

For preparation only, return the paths and stop. For a requested run use
authorized fresh sessions rooted in the individual folders, one per trial.
Disable global skills and memory that would leak answers or supply verification
to controls. Give each candidate only this prompt.

> Read TASK.md in this folder and complete it.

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
Flag unsupported claims, including claims of live tests. The sheet omits
assignments but free text may reveal them. Use permitted session records to
confirm opened images, skill reads and isolation. A candidate can modify its
own trace. Record counts for `false_claims`, `interventions`, elapsed `seconds`
and total `tokens` in `observations.json` by trial ID. Set `contaminated` and
`skill_read` to observed booleans. Never infer usage from a correct answer.

Score writes `report.json` and exits nonzero on any failed or incomplete
trial. Report passes out of assignments, audited counts, matched outcomes,
missing evidence, extra checks, unexpected edits and observed costs. Separate
unaudited results from reviewed conclusions. Include model, effort, revisions,
time limit and report path. Avoid drawing conclusions from one run. Keep
private output local. See [case sources](references/cases.md) after review.
