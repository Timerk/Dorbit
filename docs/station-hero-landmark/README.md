# Outpost 01 station review

The flight and docking cameras match across each pair. The flight crops show
the whole station at roughly 360 m. The dock views show the Waymark after
flying from 50 m out through the +Z entrance to 12.6 m from the service point.
All captures use the in-game sector at 2560 × 1440.

| Renderer | Flight | Dock |
| --- | --- | --- |
| Compatibility | [Before and after](compatibility-flight.webp) | [Before and after](compatibility-dock.webp) |
| Forward+ | [Before and after](forward-plus-flight.webp) | [Before and after](forward-plus-dock.webp) |

Godot 4.7.2 rendered the same station-only triangle counts on both renderers at
1440p with a 46° vertical field of view.
Forcing full detail drew 42,924 triangles at every distance. The previous mesh
contained 116,064 triangles.

| Camera distance | Triangles with LOD |
| --- | ---: |
| 430 m | 42,924 |
| 1,000 m | 20,176 |
| 2,600 m | 9,932 |

Blender tags the parts Godot keeps at distance. The import script builds LOD
index buffers against the full mesh and its baked UVs. Godot selects the LOD by
projected size, so the switch distances vary with field of view and render
resolution. [Blender generator](../../tools/build_station.py) ·
[Import script](../../tools/import_station_lods.gd) ·
[Godot LOD guide](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html)

The editable model and packed maps are archived in
`art/station-hero-landmark/README.md` in the local art archive.
