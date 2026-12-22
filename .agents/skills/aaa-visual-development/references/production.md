# From art to a playable asset

## Decide what the player should see

Write the brief in a few lines. Name the gameplay moment, approved source and its priority, camera and viewing distance, invariants, open design questions, what may change and the stopping point. Keep source images, generation instructions and rejected alternatives separate. Never send the owner’s answers to a first-impression reviewer.

Use a wide shot to establish recognition, a normal play view for scale and an interaction view for construction. For a strict reference match, select one authoritative silhouette. Supply that same anchor when generating related views. Keep orientation, component count, asymmetry, light direction and occupied versus open space consistent. Reject variations that silently add wings, mirror an entrance or close a gap. Do not select a new design when the task is to reproduce an approved one.

| Subject | Essential coverage | Unseen structure to resolve |
|---|---|---|
| Ship | Bow three-quarter, ordinary chase, side under thrust, banking close pass | Belly, keel, nozzle interiors, wing roots, landing supports, how moving parts clear one another |
| Station | Long approach, ground-level launch, departure and inbound endpoint | Outer ends, rear walls, underslung machinery, deck joins, route behind towers |
| Environment | Arrival, route midpoint, interaction, reverse traversal | Repetition across distance, boundaries, occlusion of landmarks and changes of scale |

For missing sides, turn the actual blockout first. When a structural decision remains open, use that render as a guide for supplemental concept art. Check shared edges and dimensions in both views. Never disguise inconsistencies with camera-specific models, concept-image overlays or a narrower gameplay lens.

## Prototype and transfer

- Match units, origin, forward axis, scale object, lens and relative framing. Get broad masses, focal hierarchy and negative space right in flat shading. Verify that changes hold off-axis. For fixed design work, protect the original controls and isolate geometry experiments.
- Build one small representative assembly with painted and bare metal, seams, bevels, contact shadows and an emissive element as relevant. Check it in the runtime renderer under the intended environment. Compare against a nearby successful material before detailing the entire mesh.
- Show a cause for visible detail. A joint should carry a load, a service opening should reveal depth, and a working area needs evidence of how it operates. Vary scale and spacing. Leave quiet panels where they clarify the form. Distinguish intentional rest from undifferentiated filler.
- Give moving parts a plausible route, cycle, stops and clearances. Distinguish actual travel from idle bobbing or cycling lights. Preserve reduced-motion behavior.
- Check export scale, normals, tangents, texture color spaces, material assignments, instance data, animated nodes, bounds, culling and distances. Compare matched prototype and runtime views before accepting simplifications. Measure gameplay costs with capture disabled, on the same settings and hardware. Report unknown devices separately.

## Ownership and speed

One owner keeps the scene, reference hierarchy, integration and final route. Work alone while the large shapes are changing. If authorized and helpful, give independent contributors disjoint files or collections, shared dimensions, contact locations, protected regions, a cost budget and one test camera each. Keep global lighting, transforms and asset packing under a single owner. Review only the assembled result for acceptance. Measure elapsed time including coordination, waiting, rework and rerenders.

For a handoff, record the approved target, pinned source and build, decisions, working files, failed attempts, evidence, blockers, owner, next concrete experiment and whether work is paused. Never resume a paused run based on an old assignment or timer. When a limited experiment fails, preserve it and explain what it rules out. Do not launch an open-ended polishing loop.
