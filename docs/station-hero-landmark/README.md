# Outpost 01 station review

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
