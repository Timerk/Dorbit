# Ship material review

## Chase view

[All twelve ships before and after the livery change](feedback/ship-chase.webp).
Each pair shows the previous hull on the left and the new hull on the right.
The images are native-size crops from 2560 × 1440 Forward+ High on an RX 6800.
Read across each row in hull number order, beginning with Waymark and Pinhole.

The exporter used to project large ID numbers across curved armor. The chase
camera saw them upside down and the seams split some of the digits. Each
number now sits on the top of a single fitted service cover, oriented for the
pilot looking forward. Paired ivory and amber chevrons follow the nose on
the larger armor panels. More saturated satin paint separates armor from
bare metal in shadow. The meshes, lights and chase camera are unchanged.
The livery pass totaled 84.09 MB. Its editable sources are in
`ship-review/chase-finish/` in the desktop art archive.

The aft finish gives the drive throats a bright core, a softer inner ring
and a dark edge inside the existing housings. The idle flare leaves the
nozzle detail visible and reaches its previous strength at cruise. Brighter
machined lips and Waymark fin edges help separate the hull from space.
[Compare Waymark's drive throats in Forward+ and Compatibility](feedback/waymark-drive-throats.webp).
The lens gradients share the mipmapped color atlas. The twelve GLBs total
84.10 MB, with the same triangle positions across the roster. See
`dorbit-ship-art-out-v3/README.md` on the desktop for the editable models
and renderer comparisons.

## Hero finish

The twelve player hulls use satin livery over primer and exposed metal.
Roughness varies between panels, with darker seams, rivets, chipped edges and
streaking around cooling and drive assemblies. In this earlier pass, dorsal hull IDs and safety bands
cross individual plates. Cockpit instrument strips, red and green running
lights, white tail lights and recessed engine throats are emissive.

- [Waymark in the game menus and in flight, Compatibility](feedback/ship-hero-waymark.webp)
- [Waymark in the game menus and in flight, Forward+](feedback/ship-hero-waymark-forward.webp)
- [Pinhole, Longwake, Driftward, Watchpost and Crosswind](feedback/ship-hero-early-roster.webp)
- [Ballast, Farreach, Breakline, Parallax, Longspan and Havenframe](feedback/ship-hero-late-roster.webp)

The Waymark images pair the live Overview, equipment Hangar and chase camera
before and after the second pass. The roster images compare the original
material pass with the final finish in Compatibility. The added service parts
are in the editable
`Hero finish | service access and position lights` collection. The art archive
contains the fitting script, Blender files, maps and Godot renders under
`ship-review/`. Use the export steps below with those Blender files to regenerate
the game assets.

Each GLB has 312 additional triangles and three shared 2048 × 2048 atlases.
Waymark is the largest at 98,540 triangles and 8.8 MB. The desktop roster totals
83.6 MB. The original roster was 81.4 MB and the first hero pass was 126.2 MB,
with 44.5 MB of growth in the three embedded PNG channels across the roster.
The second pass uses smoother masks, quantized channels and lossless PNG row
filters. Cockpit emission samples the same color atlas. The Web preset includes
Waymark's GLB and downsamples its atlases to 512 × 512.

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
"C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --factory-startup --python-exit-code 1 --python tools/export_ships.py
.tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --editor --import
.tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --script tools/render_ship_preview.gd -- --review
python tools/build_ship_material_review.py
.tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --editor --import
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
