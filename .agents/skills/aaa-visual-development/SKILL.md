---
name: aaa-visual-development
description: Develop and inspect original 3D game assets against concept art, from multi-angle art direction and Blender prototypes through real-time integration, material and motion checks, independent critique and regression review. Use for concept fidelity, unfinished player-visible surfaces, or visual sign-off in gameplay. Skip routine code reviews, standalone illustration requests and unrelated engine fixes.
---

# AAA visual development

Start with the player’s experience. Name the subject, what the player should recognize or feel, and where the current build falls short. Preserve the user's approved design and scope. For a small fix or a review, enter at the relevant step. For a paused task, record the [handoff](references/production.md#ownership-and-speed) and stop. Respect limits on delegation, scheduling, publishing, cleanup and release.

For a full playable trial, the owner must arrange an independent visual review. Use one fresh reviewer subagent with no inherited conversation or production role when allowed. Carry this instruction into any owner brief. Honor requested reasoning settings and record what was used. If a separate permission is required and missing, resolve that early. A reviewer only reviews and never launches another reviewer.

Include [pull request follow-up](#pull-request-follow-up) in every implementation owner brief. The owner monitors each resulting PR, including follow-up pushes to an existing PR.

For Dorbit, consult [the project profile](references/dorbit.md) before assigning roles or importing. For ship refits, use its [builder and review defaults](references/dorbit.md#ship-refits). Include the shared import procedure in each worktree brief and follow the project's capture and validation conventions. Keep project details out of other engines. Use the user's approved art where supplied. A named game can inform qualities like readability and lighting.

## Create and integrate

1. **Choose the shots.** Identify the real lens, HUD, distance range, movement and lighting. For new art direction, use available image generation when appropriate. Start with one composition, then derive related player-scale views of the same subject. When the user wants art first, finish the agreed set before implementation. Preserve supplied images and the chosen direction. See [production guidance](references/production.md) for reference coverage, modeling and team handoffs.
2. **Lock what matters.** Record the reference hierarchy, silhouette, proportions, negative spaces, scale cues, materials, landmarks, motion and exclusions. Mark inferred details. Resolve apparent contradictions using the same geometry and lens first. If a consequential design decision still conflicts with the user's requirements, surface it before building the disputed part. Avoid renegotiating settled choices.
3. **Prove the big picture.** Block out one coherent scene in Blender or the target engine. Reproduce the key compositions and orbit the back, ends and underside. Test a representative material junction in the actual renderer early. For lit surfaces, [verify the response to shared lighting](references/inspection.md#shared-lighting) before repeating the finish across an asset family. If the defining silhouette cannot fit the current gameplay space, show the obstruction and scope options. Preserve a faithful isolated prototype when authorized. Never present it as playable.
4. **Refine with one owner.** Fix the largest visible discrepancy first. Split detail work only when interfaces are stable and delegation is authorized. Reassemble and judge the whole shot after each meaningful pass. If two attempts leave the same large problem, revisit geometry, lighting or framing before adding more trim.
5. **Verify in play.** Check the exported asset in the real level at ordinary speed and scale. Preserve agreed controls, camera, navigation, collision, accessibility and performance constraints. Separate authored camera shots, diagnostic poses and actual player input. Record exact revision, settings and reproducible route.

## Inspect and decide

6. **Run the independent review.** As soon as the candidate is stable, dispatch the reviewer with only the [neutral brief](references/blind-brief.md), controls, a neutral build or packet and a place to save results. Keep review open until the report returns. Preserve their first impression and self-chosen weak views before revealing references or previous work. Follow [inspection and correction](references/inspection.md) for playback, hidden faces, materials and retesting.
7. **Correct and recheck.** Reproduce reported defects, separate preferences and false alarms, and fix confirmed issues within scope. Rebuild and replay the affected route, nearby views and ordinary play. Obtain an independent decision on the revised build. Repeat for unresolved blockers. Never carry approval across revisions.
8. **Decide.** Use **Ready for human playtest** only for the exact build with saved independent approval, verified normal-speed motion or interactive play, and all required checks passing. A playable build, a prepared packet or an open PR alone leaves review pending. Continue outstanding work until approved, explicitly paused or genuinely blocked. On **HOLD**, state the specific missing evidence or blocker, what was tried and the smallest action that would unblock review. Keep prototype and self-review results clearly labeled. Use numerical scores only when requested, with consistent anchors and conditions.

For a full playable review without a project runner, use the optional [portable review ledger](references/ledger.md). It checks evidence bookkeeping, never visual quality. For narrow work, a few lines of findings and evidence suffice.

Report the result first, with the most revealing full view or clip, the largest remaining gap, limits of the evidence and the next experiment if needed. Record elapsed time, user-discovered misses and false alarms when comparing workflows. Keep reusable failure cases and compact evidence. Avoid accumulating duplicate captures or removing existing records without permission.

## Pull request follow-up

When the task produces or updates a PR, the owning thread automatically babysits it through CI and review. A delegated child hands the PR and exact head back to its parent for monitoring. Keep a single watcher per PR. This step does not authorize creating a PR for a review-only task.

1. Link the PR immediately. Read the current head, checks, conflicts, existing comments and review threads. Handle outstanding issues before waiting for new events.
2. Inspect failures and reproduce them where practical. Retry a likely transient failure only with supporting evidence. Address valid feedback and resolve safe conflicts on the same branch. Run affected tests, push permitted fixes and verify the new head. Recheck visual changes under steps 6–8. Report decisions that need the user.
3. Use the platform's event-driven PR watch. In T3, call `watch_pull_request` after current work and pushes, then end the turn. On wake, inspect the latest state and handle new failures, feedback or conflicts. The watch persists across pushes. Avoid polling or duplicate watches. If monitoring is unavailable, state that explicitly.
4. Report CI, review status, mergeability and visual sign-off separately. Stop monitoring on merge, closure, user cancellation or explicit handback. Unwatch before handback. Leave merging, auto-merge and deployment to the user unless explicitly requested.
