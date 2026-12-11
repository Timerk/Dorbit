# Ship material review

## Hero finish

The twelve player hulls add beveled service covers, recessed cooling louvers,
painted hull numbers and red and green position lights. Chipped coating and
cavity grime are baked into the shared albedo, normal and ORM atlases. Cockpit
glazing has a low instrument glow alongside the existing drive lenses.

- [Waymark in the docked overview and from aft](feedback/ship-hero-waymark.webp)
- [Pinhole, Longwake, Driftward, Watchpost and Crosswind](feedback/ship-hero-early-roster.webp)
- [Ballast, Farreach, Breakline, Parallax, Longspan and Havenframe](feedback/ship-hero-late-roster.webp)

The images pair the same Compatibility-renderer camera and lighting before and
after the finish. The additional geometry is in the editable
`Hero finish | service access and position lights` collection. The art archive
contains the fitting script, Blender files, maps and Godot renders under
`ship-review/`. Use the export steps below with those Blender files to regenerate
the game assets.

Each GLB adds 312 triangles and still uses three shared 2048 × 2048 atlases.
Waymark has the largest mesh at 98,540 triangles. Ballast has the largest GLB at
11.7 MB. The twelve desktop GLBs total 126.2 MB, up from 81.4 MB for the original
material pass. The Web preset includes Waymark's GLB and downsamples its atlases
to 512 × 512.

In a fixed Compatibility scene with five Waymarks and five Longspans on the
RX 6800, near-view triangles rose from 218,700 to 219,640 and far-view
triangles rose from 131,890 to 132,940 with automatic LODs. Both views went from
100 to 140 draw calls. Godot reported 44.1 MB of texture memory in both builds.

## Original material review

All twelve playable ships now use the approved Waymark material treatment in
flight, the docked overview and their shop thumbnails. Each ship retains its
colors and geometry. Coated colored armor, exposed satin metal, dark structure
and copper fittings have distinct surface responses. Each fitted Blender
component gets a padded UV tile, with small roughness differences between panels
and subtle tangent-space normal-map grain.

Cockpit glazing uses dark, smooth dielectric glass, retaining blue, olive or
amber tints while contrasting with the armor and existing frames. Glowing reactor
lenses retain emission. Glass and lights have no brushed hull grain. The maps
contain no painted lighting or reflections.

[Actual Godot roster overview](feedback/ship-materials-overview.jpg)

Each ship's review files are in `art/ship-review/materials/<model-id>/` in the art archive.

| Ship | Model ID | Godot hangar | Six consistent game views | Surface settings |
| --- | --- | --- | --- | --- |
| Havenframe | `aegis` | `hangar.png` | `views.jpg` | `manifest.json` |
| Longspan | `goliath` | `hangar.png` | `views.jpg` | `manifest.json` |
| Ballast | `bigboy` | `hangar.png` | `views.jpg` | `manifest.json` |
| Watchpost | `defcom` | `hangar.png` | `views.jpg` | `manifest.json` |
| Farreach | `leonov` | `hangar.png` | `views.jpg` | `manifest.json` |
| Waymark | `liberator` | `hangar.png` | `views.jpg` | `manifest.json` |
| Crosswind | `nostromo` | `hangar.png` | `views.jpg` | `manifest.json` |
| Pinhole | `phoenix` | `hangar.png` | `views.jpg` | `manifest.json` |
| Longwake | `piranha` | `hangar.png` | `views.jpg` | `manifest.json` |
| Parallax | `spearhead` | `hangar.png` | `views.jpg` | `manifest.json` |
| Breakline | `vengeance` | `hangar.png` | `views.jpg` | `manifest.json` |
| Driftward | `yamato` | `hangar.png` | `views.jpg` | `manifest.json` |

The six views come from one actual game mesh, including its underside, with
studio fill lighting to reveal lower surfaces. Hangar views use the same camera,
lighting and scale across the roster. The original
[Waymark close view](feedback/liberator-material-detail.png),
[docked overview](feedback/liberator-material-menu.png) and
[flight capture](feedback/liberator-material-flight.png) show the accepted benchmark.

Drag to orbit the docked overview, scroll to zoom, and double-click to reset.
Broad reflection strips, a key light, fill and warm rim light show curvature and
metal. The isolated preview caches its view after 12 settling frames, refreshes
after camera/model/size changes, and stops drawing when hidden or after launch.
Its lights never enter the sector. Flight retains the sector's existing lighting,
so its highlights differ.

## Source and rebuilding

[ship_surface_atlas.py](../tools/ship_surface_atlas.py) deterministically generates
three 2048 × 2048 maps per ship from its saved Blender components: albedo, ORM
and tangent-space normal. Source maps and per-part settings live under
`art/ship-review/materials/<model-id>/` in the art archive, outside the repository
(see [Art sources](../AGENTS.md#art-sources)). Each manifest records the material role,
tint, roughness and metallic response. ORM stores roughness in green and metallic
in blue; red is 1 because no ambient-occlusion bake is supplied.

Maps are embedded in each `assets/ships/<model-id>.glb`. The exporter shares three
image/sampler entries; the [Godot import hook](../tools/import_ship_materials.gd)
shares three compressed texture resources across all of that hull's material
surfaces and restores clearcoat for colored paints. Source maps and review
pictures stay in the art archive, so they never enter the game pack.
Individual angle PNGs are intermediate renders and are ignored by Git; the
hangar images, six-view sheets and surface maps are retained.

Every export retains one mesh, its existing material count and base triangles,
centered bounds and forward orientation. Pinhole has a 3.5 m visual bounding
diameter, half the other hulls' 7 m default, making it the smallest ship without
changing gameplay collision settings. Fixed preview cameras preserve these
relative sizes. The roster retains 762,142 base triangles. Maps and UVs add
download and texture-memory costs; Godot generates
mesh LODs and imports embedded maps with Basis Universal compression. Saved
Blender studies remain the editable geometry and studio finish source; runtime
surface maps are authored during export.

Combined GLB size grows from 22,559,412 to 81,352,708 bytes for this roster pass.
The accepted Waymark GLB is unchanged at 7,823,272 bytes. Other hulls receive
the maps and UVs without adding triangles or material surfaces.

From the repository root, using Blender 5.2.2 and Godot 4.7.2 (adjust paths):

```powershell
rtk proxy "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --factory-startup --python-exit-code 1 --python tools/export_ships.py
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --editor --import
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --script tools/render_ship_preview.gd -- --review
rtk proxy python tools/build_ship_material_review.py
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --editor --import
```

Without ship IDs the exporter and thumbnail renderer process the whole roster.
Pass lowercase IDs after `--` to select a subset; export statistics for other
ships are preserved. The renderer's `--review` flag adds hangar and six mesh
views; without it, only shop thumbnails are rebuilt. Rendering requires a
graphics display. The final import refreshes shop thumbnails for the game pack.

## Validation

Checked with Godot's Compatibility renderer on Windows:

- All twelve source and packaged hulls retain finite geometry, centered bounds,
  UVs, three shared maps, coated colored paint and smooth, dark cockpit glazing.
  Texture samples check that glass contrasts with paint and stays dielectric.
  Reactor and engine lenses retain emission.
- Twelve actual hangar views, 72 consistent mesh views and twelve transparent
  shop thumbnails are rendered in Godot. Review composition checks framing.
- Hangar replay: 15 rendered checks and 9 headless checks pass, including real
  mouse orbit/zoom, world isolation, hull replacement and rendering suspension.
- Main-menu replay: 105 checks pass, including layouts at 960 × 600 and
  1440 × 900, authoritative hull switching, preparation and launch.
- Offline main-menu replay: 28 checks pass.
- Ship replay: 211 checks pass with the roster loaded in flight.
- Windows PCK export, packaged asset checks and native render checks for all
  twelve packaged hulls pass. Python compilation, local document links and
  diff checks pass.

These checks establish import, packaging and interaction behavior. They do not
measure representative ten-player performance or establish final art acceptance
for the remaining ships. Complete Windows executable export and Linux execution
passed in [PR CI](https://github.com/Timerk/Dorbit/actions/runs/37663762598).
Generated concepts retain more modeled detail than these authored hulls.
