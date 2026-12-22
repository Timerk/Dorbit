# Inspect what the player can actually see

## Run the handoff

For full playable work include this in the owner's brief when delegation is authorized.

> Assign one fresh independent reviewer subagent with a clean context. Save their blind observations before comparison. Address confirmed findings, repeat the affected tests and obtain an independent decision on the final revision. Keep review open until approval or a specific blocker. Report the reviewer settings and playback method.

Keep the owner’s log and the unmasked build key separately. Verify that packet files match the pinned candidate. Record what each clip represents. Two renderers of one build support a compatibility check, not an old-versus-new preference test.

1. Send only the neutral material. Have the reviewer freeze a separate first-look note before revealing the concept or comparisons. Supply requested extra views without suggesting a diagnosis. A reviewer who inherited the owner's findings can only provide a prompted assessment.
2. Obtain a written decision with evidence and uncertainties. Check the coverage yourself. If only frame tools are available, use them to find defects and seek an available real-time viewing path. When blocked, name the exact clip, interval, backend and question for a viewer. A sampled first look still counts as a stills observation. It cannot certify playback.
3. Keep the owner responsible for reproducing and correcting issues. Preserve rejected findings with reasons. After a fix, pin the new candidate and send it for independent recheck. Label targeted rechecks as prompted. With a new blind reviewer, save the first impression before giving them the failed routes. Stop iterating on preferences once the agreed target holds.

## Protect the experiment

Choose the player-visible question before opening a comparison. Pin the source revision or content digest, delivered asset, version of the review instructions, scene, route, starting state, camera, field of view, HUD, settings, rendering backend and resolution. A source commit alone cannot identify uncommitted changes or external assets. Keep a reproducible snapshot or manifest. Do not mix evidence across revisions.

Begin with [the neutral brief](blind-brief.md). Keep known defects, reference art, prior comparisons, opinions, scoring rules and filenames revealing the preferred build outside the blind packet. A neutral clip cannot show places outside its route. If a reviewer cannot play, let them request additional angles without steering their choice. Preserve their original notes before showing the target or older build.

For A/B review, mask identities, match starting state, route, encounter phase, renderer and frame timing. Ask which version better serves the stated goal and why, allowing tie or inconclusive. Record preference separately from completeness. If a one-frame event falls at different phases, recapture or limit the claim. Recheck a held-out route. Do not combine the best shots or scores from incompatible builds.

## Coverage after the blind observation

Sketch a table with one row per reachable region or motion. For each, record the intended reading, ordinary full view, nearest and oblique views, viewing conditions, result and evidence. Treat blocked, unlit or postage-stamp views as unverified. Confirm reachability with gameplay. A diagnostic camera inside geometry cannot establish a player-facing defect.

| Check | What to do | Typical failure |
|---|---|---|
| Overall read | Watch the entire approach, interaction and exit with the real HUD. Revisit the final stopping point. | Beautiful launch but an unfinished arrival, or a marker covering the main landmark |
| Unseen faces | Orbit high and low, reverse, cross both ends, follow joints into shadow. Try routes beyond the painted views. | Flat workshop backs, detached supports, unfinished undersides |
| Materials | Match a successful nearby material under the same light. Move from front to grazing in sun and shadow. Inspect normal scale, roughness, reflection response, edge highlights, painted versus exposed metal and grounding. | Hard plastic shine, uniformly dark metal, bright seams, missing contact shadows |
| Occupancy and motion | Observe a full relevant cycle, normal-speed pass and stationary hold. Inspect movement relative to fixed landmarks, throughput, spacing and contact. | Every vehicle parked, repeating room occupants, intersecting traffic |
| Stability | Repeat a slow strafe and a stationary hold. Check transitions in both directions. Recreate entry history, aspect ratio, direct camera cuts and resize where relevant. Compare required backends. | Flicker, view-dependent striping, disappearing instances, popping or transparency order |
| Runtime behavior | Verify interaction, safe clearance, accessibility, HUD legibility and performance under comparable uncaptured conditions. | A cinematic framing fix obscures navigation or makes normal play impractical |

Start with normal playback, then inspect selected native frames and crops. Static screenshots, decoded frame counts and transform telemetry cannot establish temporal quality. When playback is unavailable, state which judgments remain open. Use numerical anomaly detectors to find frames to inspect. Confirm visually and isolate UI, lighting, surface overlap and motion before assigning a cause.

## Shared lighting

For surfaces intended to belong to the same scene, check the exported materials at both gameplay and close range. Trace each distinct shading path, including distant substitutes and instanced parts. Prefer the renderer's sun, fill, environment reflections and exposure. Keep local emission, baked detail and deliberate unlit effects separate. Record the intended exceptions.

1. Hold pose, lens, exposure, simulation time and quality settings fixed. Vary one real light or environment input. Include a known responsive neighbor and, when available, a self-lit control. Check a diffuse face, grazing metal, shadow detail and practical lights.
2. If the neighbor responds but the subject stays fixed, isolate the material before tuning global lights. Check for baked highlights, a private sun or sky, missing normals, incorrect color space or an inactive variant. Verify the input can actually reach the sampled surface. Exclude HUD, moving silhouettes, effects and clipped highlights. A pixel difference alone cannot establish quality.
3. For concurrent asset and lighting changes, compare the same route on the common base, each change separately and both together. Pin revisions and verify camera and actor alignment. Test the fallback renderer when its material path differs. Check motion for glare hiding cues, disappearing edges and shimmer. Add a small rendered regression check for confirmed failures where practical.

## Decide and retest

Record each finding with ID, build, region, route into the view, frame or timestamp, observation, intended result, impact, confidence, owner and reproducible resolution test. Separate confirmed defects, fidelity gaps, preferences and missing evidence. Example of a useful observation — on return the large scale reference vanishes behind the HUD for the entire approach. “Needs more detail” gives no resolution test.

Prioritize issues that affect the ordinary experience, hard reference constraints or movement. Do not hold a successful composition hostage to a tiny preference. When a single regression is visible, isolate the smallest change that reproduces it. Carry unresolved findings forward. On a new revision repeat each failed view, the same path into it, an adjacent view, ordinary play and an unfamiliar approach. Include new defects revealed by the fix. Never carry forward an approval. A targeted recheck by a reviewer who knows the old issues is useful. Label it accurately.

Keep the reference set, representative full frames, a short clip, small failed examples, replay instructions and decisions. Budget storage before high-resolution sweeps. Prefer short targeted runs, avoid duplicate source exports and keep disposable recordings separate from worktrees. If media are retired with permission, mark the evidence unavailable. A missing recording cannot support a new verdict.

## Evaluate transfer

For a new asset family, record time to first playable, time to decision, rework, genuine defects caught before the user, false alarms, and issues first found by the user afterward. Keep unknowns unknown. Compare similar scope and separate model time from export, rendering and review. For a known historical failure, score unprompted findings separately from issues detected only after supplying the missed views. One retrospective recovery cannot establish a general detection rate.
