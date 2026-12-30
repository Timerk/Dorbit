# Evaluation sources

The live suite loads standalone copies of `scripts/quickslots.gd`,
`scripts/hud_scale.gd` and `scripts/ammunition.gd` from the checkout.
It injects a duplicate assignment in the swap fixture, requests a 125%
display option in the HUD fixture and exercises the starter and shop rules
in the unmodified ammunition script. These cases measure focused debugging
and exact edits. They do not measure free-form implementation or rendering.
The host runs predeclared source only after matching the submitted text.

## Advanced cases

These are disposable regression fixtures. They do not describe bugs in the
current game. The probes are visible to candidates. Reference observations
remain in the private batch. Each repeat varies the numeric inputs equally
for both arms. Grade the submitted behavior and review the patch independently
of formatting or the choice of algorithm.

| Case | What to check in the patch |
| --- | --- |
| `sync` | [InputBuffer](../../../../scripts/input_buffer.gd) with injected state and accounting errors. Verify idle behavior after reset, connection-wide counters, late versus duplicate arrivals, overflow, and isolation of two peers. This exercises the server queue without opening sockets. |
| `payout` | Settlement excerpt from [HuntingContracts](../../../../scripts/hunting_contracts.gd) with wallet cap inlined. Check exact capacity, offer priority, pending rewards, retries, legacy research and input ownership. No live ledger is used. |
| `volley` | A two-file exercise based on [pilot firing](../../../../scripts/pilot.gd), [boost damage](../../../../scripts/resource_boosts.gd) and [combat saves](../../../../scripts/session_combat.gd). Check pure preview, partial reserves, failed commit and recovery, detached snapshots and understocked volleys. The persistence callback is simulated. |

Each submission needs a failing check before edits and passing results for all
groups on the final files. Use the same user-visible scenario names in reviews.
Do not treat a correct summary alone as an implementation pass.

### Post-session checks

The [hidden test runner](../scripts/holdout.py) generates the same inputs for
each case, repeat and seed, independent of client and skill availability.
The [WSL worker](../scripts/holdout_worker.py) receives the submitted source
bytes and a new probe, with no coordinator answer key. Each submission must
match the source hashes for every visible check. The worker uses a read-only
project, temporary storage, a private network namespace and a time limit.

- `sync` combines resets with an outstanding gap, delayed arrivals after
  hundreds of intervening gaps and a sustained 120-tick catch-up window.
- `payout` varies insertion order, saved objectives, exact fits, blocked
  rewards and legacy research. An uncommitted transaction can be recomputed
  with its original inputs. After publication only the returned runs are safe
  to retry. A stale copy combined with an updated wallet can double-pay.
- `volley` varies fittings, reserves, ammunition and targets. It observes
  live state inside each save callback, rejects the first write, retries,
  fires again and checks nested snapshot ownership across both source files.

The private report records successful samples per group and the first
counterexample for each failure. Sample indices start at zero. Compare probe
hashes across clients to verify matched inputs. Use new seeds after changing
a skill. Rechecking an old submission measures that patch on new inputs.

## Engineering incidents

The [fixture generator](../scripts/engineering.py) makes a disposable
seven-file station simulation. The [contract](../scripts/engineering/CONTRACT.md)
defines its APIs and simplified persistence rules. Each incident starts with
independent faults in three files. The candidate receives the full simulation
and a player report. Keep this guide and the reference versions private.
These are synthetic incidents, not reports about the shipping game.

| Case | Review focus |
| --- | --- |
| `shipment` | Timed delivery to the dispatch hull after switching ships or filling the hold. Check exact deadlines, preservation of stock, failed saves and command sequence persistence. The rules follow [Foundry deliveries](../../../../GAME_PLAN.md). |
| `refining` | Stock-first synthesis of intermediates using the [resource recipes](../../../../scripts/resource_boosts.gd). Shared ore must cover both branches. A preview must leave the pilot untouched and replaying a paid request must not consume materials again. |
| `bounty` | [Cooperative kill rules](../../../../GAME_PLAN.md) with a simulated connection and enemy life ledger. Check eligibility after reconnect, downed pilots, repeated hits, numeric peer ordering, one kill per contributor and retained save ownership. |

Review the candidate's choice of evidence and whether its explanation
accounts for interactions between services. Do not penalize a different
file layout of the fix or require an exact reference diff. Preserve public
contracts and reject edits to the scenario, runner or support files.

The hidden round uses an independent Python calculation for each command.
It mixes the incident with neighboring services, includes old records,
observes state inside the save callback and checks stale and fresh commands
after reload. The same seed, case and repeat generate the same inputs for
both clients and both arms. Multiple samples exercise a single patch.

## Repository integrations

These simulated incidents use copies of Dorbit domain code and reduced
infrastructure. The adapter layer is specific to the evaluation. The tasks
do not modify game saves, use a real server or copy the checkout.

| Case | Review focus |
| --- | --- |
| `redeem` | [Hunt settlement](../../../../scripts/hunting_contracts.gd), saved point awards, exact wallet fits, pending runs, subsequent purchases and learning. |
| `retrain` | [Research](../../../../scripts/research.gd) prerequisites, Foundry deductions, failed persistence, capped points, reset price progression and restoration. |
| `resupply` | [Ammunition](../../../../scripts/ammunition.gd) eligibility, quoted batches, exact limits, stale commands and rocket stock across reloads. |

Visible journeys and private expectations use an independent Python model.
Private journeys vary the service mix, initial balances, skill branches,
legacy fields and stale commands. Four cycles of six inputs cover all modes
of all services. Each step compares the displayed state, preview, refusal,
receipt, write behavior and replay. Check final state and ownership too.
The private runner also exercises the submitted regression against both
versions. A passing test that discriminates on unrelated details still fails
manual review.

## Campaign integrations

The [campaign generator](../scripts/campaign.py) extends the same disposable
project with [additional rules](../scripts/campaign/rules.md). Reports leave
the diagnosis open. Judge design choices by the observable contract, including
direct calls to each layer. These are deterministic in-memory schedules.

| Case | What to verify |
| --- | --- |
| `handoff` | Read the latest state, offer its revision and a detached proposal, recompute once after conflict, and refresh after refusal or a second conflict. A concurrent purchase can exhaust the wallet or take the sequence. |
| `checkout` | Order steps share a draft. Verify success at six steps, no nesting, preserved input and complete rollback on late failure, even when called directly. Claims may fund subsequent purchases. |
| `sortie` | Validate the laser stack and hunt before spending shots. Exercise exact depletion, an earned reserve, failed attacks, resupply, later rewards and learning through reloads. |

The driver checks local submission separately from the shared save path.
Private schedules add boundaries and combinations beyond the visible journeys.
Each submitted regression must expose the diagnosed incident across layers.

## Recorded cases

Coordinator only. The recorded checks are condensed observations and the
button task uses a small editable excerpt. They stay fixed when gameplay
changes. Use the same evaluation revision for every arm of a comparison.

| Case | Source and scope |
| --- | --- |
| wallet | Comms Check during the first-upgrade probe in PR #302, plus `scripts/story.gd` and `tests/hunting_contracts_test.gd`. The ledger separates the rendezvous payment from the Scout kill and contract bonus. |
| lock | [Flight frames](../../../../docs/feedback/eval-dorbit) from `36d9255f`. A private Windows viewport at 1920×1080 with reduced motion shows a selected Scout, a half turn and a cleared lock. Stills cannot establish continuous behavior. |
| upgrade | Three fresh 60 Hz runs each at `000e33c2` and `a3557e99` from PR #302. Compare median simulated seconds to fit and restore counts. These repeated bot flights cannot establish a player pacing regression. |
| combat | HUD redraw measurements in [PERFORMANCE.md](../../../../PERFORMANCE.md). Object counts and contact timings do not establish a frame-time change. |
| click | Fix `984c10d0` in PR #255 and the press-position fixture in [targeting_test.gd](../../../../tests/targeting_test.gd). |
| button | Shortened launch style from [main_menu.gd](../../../../scripts/main_menu.gd) at `36d9255f`. Require a post-edit readback. A progression flight is unrelated to changing the hover color. |

When adding cases, keep expected facts and required checks in `cases.py`.
Use unambiguous fields a reviewer can verify. Include a plausible wrong
answer in the tests. Reserve new cases for fresh sessions and record any
prior exposure. Do not tune a skill against a result and report the same
examples as independent validation.
