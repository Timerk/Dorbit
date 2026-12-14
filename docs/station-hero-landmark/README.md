# Outpost 01 station review

## Service bays and habitat

The dispatch windows and lift tracks set the scale for the launch shot.
At the threshold the cyan guides illuminate the jambs. A wider amber work
light reveals the cargo shutter above them. At approach distance the service
trunk separates banks of armour on the spine. Two inset observation decks
wrap the habitat, with lit and dark cabins behind projecting ribs.

The current mesh has 87,540 / 28,756 / 9,756 triangles and 15 material
surfaces. Cabin lighting shares a 512 × 128 emissive atlas. This pass keeps
all 47 collision boxes, including both open approaches, and the same bounds.
The editable source is in the art archive under
`art/station-hero-landmark/desktop-v6-architecture`.

## Primary massing pass

The upper frames give way to a solid pressure spine, offset machinery
shoulders and a 92 m octagonal habitat drum. The pearl upper belt, cobalt
spine and double row of warm windows distinguish the crown from the wings
at range. The lower launch and transfer bays retain their existing rooms,
openings and colliders.

| Renderer | Before and after |
| --- | --- |
| Forward+ | [Massing comparison](massing-forward-plus.webp) |
| Compatibility | [Massing comparison](massing-compatibility.webp) |

Both sheets use Ultra at 2560 × 1440. The left column shows the secondary
detail build, and the right column shows the new upper hull. The rows cover
START, about 200 m, about 900 m and about 1.5 km. The 900 m row uses matching
crops and the last row shows the full viewport.

The massing pass used 15 surfaces and 68,120 / 24,354 / 9,062 triangles across its
three LODs. The upper hull and octagonal drum use stepped box collision.
The station now has 47 boxes, down from 53. The collision change requires
matching schema 27 clients and servers. Overall bounds stay about 172 m
across and 285 m tall.

## Secondary detail and transfer bay

These comparisons show the START close-up, the station at about 200 m and
the silhouette at about 900 m. The left column uses the previous station
and the right column uses the secondary detail pass. Both renderers use
Ultra at 2560 × 1440. The long-range row uses matching crops.

| Renderer | Before and after |
| --- | --- |
| Forward+ | [Secondary detail comparison](secondary-detail-forward-plus.webp) |
| Compatibility | [Secondary detail comparison](secondary-detail-compatibility.webp) |

Dock clamps, cable runs, cargo modules, maintenance rails and tank fittings
break up the armor and deck surfaces. The transfer bay has overhead work
lights and cable feeds, with a warm pool on the cargo shutter. The 17.29 MB
mesh has 75,131 triangles at full detail, 29,417 at medium distance and
10,945 at long range. The 53 collision boxes match the previous station
byte for byte.

## Frame, wall and silhouette pass

The launch frame uses chamfered armor and one enamel atlas with separate wear
for the two jambs and the header. The header's geometric zero has a closed
counter. Sidewall ribs and recessed service panels add depth, with cyan and
warm falloff baked into the room-scale cladding to carry through on both
renderers. The opening rendezvous keeps its ring and HUD marker.

The upper structure has swept canopies, staggered buttresses and asymmetric
heat exchangers below a 48-sided command crown. The generator keeps visual
parts within 0.275 m of the existing 53 collision boxes. The GLB is 15.79 MB
with 68,303 triangles at full detail, 27,085 in the medium LOD and 10,425
in the far LOD.

Use the visual gallery with `--gallery-station` to capture the approach and
station silhouettes at roughly 400 m and 880 m.

## Previous tower and transfer-deck review

[Compare the second pass (left) with the finished tower (right)](tower-finish.webp).
The top row shows launch, the bottom row shows the upper bays. Both views use
Forward+ High on an RX 6800 at 2560 × 1440, scaled down for this sheet.

Raked supports break up the stacked decks. Cobalt tank jackets and lit transfer
lanes carry the launch bay colors up the tower. The existing lights cast a
wider pool over the approach, deck and service hatch. The 53 collision boxes
are unchanged. The new 14.95 MB model has 66,907 triangles at full detail,
26,249 at medium distance and 10,981 at long range.

## Previous launch bay finish

The top row of each comparison uses the launch camera from #186 on main at
`f37aa4a`, with the cinematic renderer and effects updates in place.
The lower row uses the same chase camera during the +Z service approach.
Each pair shows the first close-up pass on the left and the revised bay on the right.

| Renderer | Launch and service approach |
| --- | --- |
| Compatibility | [Bay before and after](compatibility-bay-finish.webp) |
| Forward+ | [Bay before and after](forward-plus-bay-finish.webp) |

Room-scale wall and deck maps carry staggered plate widths, variations in tone
and roughness, runoff, worn seams, safety markings and maintenance stencils.
The existing second UV set carries the rebaked recess occlusion. Baked corner
shading and fixture spill support the warm hatch light, cool wall guides and
the soft landing-pad downlight on both renderers.
The updated GLB is 14.29 MB and contains 61,227 full-detail triangles,
24,261 in the medium LOD and 10,481 in the far LOD.

## First close-up pass

The comparison sheets show the first launch pose, a look up the station on
departure, and a wider view of the silhouette, in that order. The 1440 × 900
captures use the game's chase camera and sector lighting. The camera sheets
compare the finished station on the branch with the same station after merging
PR #186 at `afe5182` into a local review branch.

| Renderer | Before (left) and after (right) | Finished station with PR #186 (right) |
| --- | --- | --- |
| Compatibility | [Finish comparison](compatibility-close-up.webp) | [Camera comparison](compatibility-close-up-pr186.webp) |
| Forward+ | [Finish comparison](forward-plus-close-up.webp) | [Camera comparison](forward-plus-close-up-pr186.webp) |

The bay has layered ceramic jambs, fitted wall cassettes, floor treads and
transfer-deck soffits. The opaque surfaces use a 6.4 m tile with 512 px PBR
maps, with a second UV set for baked occlusion. The “01” is painted geometry.
The cyan and warm lenses have metal housings, dim edges and short-range work
lighting. Pressure tanks, command caps and the lower hub have more segments
and smooth side normals.

The GLB is 9.46 MB. The Blender export has 62,813 triangles at full detail,
26,317 in the medium LOD and 10,473 in the far LOD. The collision manifest
matches the hero rebuild byte for byte.
The scripted +Z approach reached station services 12.5–12.6 m from the
service point in all four renderer and camera combinations.

The authoring archive for this pass is `art/station-hero-landmark/`. The
editable model was regenerated with the checked-in Blender generator because
the previous pass's Blender file was absent from the laptop archive.

## Original hero rebuild

The flight and docking cameras match across each pair. The flight crops show
the whole station at roughly 360 m. The dock views show the Waymark after
flying from 50 m out through the +Z entrance to 12.6 m from the service point.
All captures use the in-game sector at 2560 × 1440.

| Renderer | Flight | Dock |
| --- | --- | --- |
| Compatibility | [Before and after](compatibility-flight.webp) | [Before and after](compatibility-dock.webp) |
| Forward+ | [Before and after](forward-plus-flight.webp) | [Before and after](forward-plus-dock.webp) |

[Quarter view with the dish and wing panels](quarter-view.webp) ·
[Night-side lighting](night-side.webp) ·
[Collision envelope overlay](collision-envelope.webp)

The overlay draws the 53 live Godot collision boxes. The manifest is byte for
byte identical to main. The four occupied decks use the existing rear
bulkheads, leaving the volumes ahead of them open for flight. Blender checks
each visual part against an individual collision box. The largest projection
past a box is 0.25 m, at a window fixture.

Godot 4.7.2 rendered the same station-only triangle counts on both renderers at
1440p with a 46° vertical field of view.
Forcing full detail drew 22,600 triangles at every distance. The original mesh
contained 116,064 triangles, and the first pass contained 42,924.

| Camera distance | Triangles with LOD |
| --- | ---: |
| 430 m | 22,600 |
| 1,000 m | 15,252 |
| 2,600 m | 9,864 |

Blender tags the parts Godot keeps at distance. The import script builds LOD
index buffers against the full mesh and its baked UVs. Godot selects the LOD by
projected size, so the switch distances vary with field of view and render
resolution. [Blender generator](../../tools/build_station.py) ·
[Import script](../../tools/import_station_lods.gd) ·
[Godot LOD guide](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html)

The reconciliation test aims at the solid lower hub so the pilot reaches
sustained contact even when lined up with the open service entrance. Ten
Windows runs recorded 25, 26, 25, 24, 26, 24, 28, 26, 22 and 24 colliding
ticks. Each cleared the contact threshold, and nine passed the full test.
The first run exceeded the existing 1.5 m collision replay error limit
with a 2.77 m maximum.

The editable model and packed maps are archived in
`art/station-hero-landmark/README.md` in the local art archive.
