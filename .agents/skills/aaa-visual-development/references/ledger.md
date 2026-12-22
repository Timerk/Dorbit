# Optional portable playable review

Use this Python 3.9+ helper for full reviews without a project-specific runner. For a concept, prototype, paused handoff or single question, answer that narrower request directly. The helper does not run the game, interpret a frame, verify authorship or authorize a release.

From the checkout root, resolve [review.py](../scripts/review.py) with `$tool = (Resolve-Path '.agents/skills/aaa-visual-development/scripts/review.py').Path`. Then change to a writable evidence folder outside the checkout. Set `$first` and `$second` to the immutable identifiers of the original and corrected builds. Choose views that matter for this subject.

```powershell
py -3 $tool init pass01 --build $first --view "belly in shadow" --view "bank past sun" --view "exhaust at low settings"
py -3 $tool check pass01 --build $first
py -3 $tool init pass02 --build $second --previous pass01
py -3 $tool check pass02 --build $second
```

Initialization creates a fresh directory with plan.json and review.json. Leave the plan intact. Keep this ledger with the owner, outside the blind packet. Specify each required backend or combination as its own view. Add new review rows when an unscripted view matters. Include new required views with --view on subsequent runs.

Fill review.json after actually examining evidence.

- **conditions** records the source snapshot, build recipe, controls, camera, route, displays, renderers, lighting, limitations and any cuts.
- **playback** stays unverified for stills or frame sampling alone. Set it to normal-speed after viewing normal-speed motion, or interactive after actual play. Save a motion record with the observed interval and viewing method.
- **checks** covers the saved first impression, reference fidelity, unseen surfaces, materials, movement, runtime integration and each extra view. Give each row a result, note and array of relative evidence paths inside this run. Use direct paths without parent traversal. Only pass meets a required check. Pending, unreadable or failed views hold.
- **findings** maps stable IDs to issues. Add the observation, impact, owner, replay and expected correction. Use open until a recheck supports resolved or a documented false alarm supports dismissed. Save new evidence for every carried finding. Preserve previous records separately.
- **reviewer**, **independent**, **verdict** and **report** record the actual reviewer, independence from production, explicit decision and relative report file. Record an independent hold with independent set to true and verdict set to hold. Use approve only when warranted. Disclose a non-blind recheck. Keep an owner's self-review identified as such.
- Include the original first impression as a separate Markdown, text or JSON file in the first-look evidence, alongside any media. Preserve the owner’s assessment separately. For the same candidate, retain a snapshot of the pending record before updating the evidence and running check again. After any build change, use a fresh run with --previous.

Example finding within findings, after reinspection

```json
{
  "A1": {
    "issue": "Port wing root shows sky during a roll. Owner is hull artist. The join must stay closed.",
    "result": "resolved",
    "note": "Replayed the original roll at 12 s and a lower pass. Both stay closed.",
    "evidence": ["replay/roll.mp4", "replay/low.png"]
  }
}
```

The check returns 0 for complete records, 1 for pending evidence and 2 for invalid inputs or missing records. Validate the content, build identity and actual reviewer decision separately. A typed ID and file presence cannot prove provenance. A new review inherits planned views and finding descriptions, never previous outcomes or files. Archive or resume existing runs without overwriting them.
