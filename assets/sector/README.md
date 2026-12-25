# Outpost 01 sector art

Original models and textures generated for Dorbit by
[tools/generate_sector_assets.py](../../tools/generate_sector_assets.py).

- `asteroid-0/1/2.glb`: three fractured, cratered families at up to 4,800 triangles
  each with imported LODs. A maximum radius of 0.98 keeps them inside the
  existing spherical collision envelopes.
- `asteroid-belt-0/1/2.glb`: 320-triangle distant versions of the same families.
- `lane/`: the basalt kit and torn frigate of the M1 hunting lane, which replace
  the rocks above at Outpost 01. See [its sources](lane/README.md).
- `patrol/`: the sandstone kit, stranded machinery and collectors of Outer Patrol,
  which replace the rocks above in M2. See [its sources](patrol/README.md).
- `yard/` holds M3's broken carrier, loose wrecks, drive banks and iron slag.
  See [the yard's sources](yard/README.md).
- `frontier/` contains M4's fractured glass, captured ring and Meridian Relay
  growths. See [Frontier art and sources](frontier/README.md).
- `patrol-quarry.glb`: M2's bucket wheel, headworks, haul roads and depot.
- `rock-albedo.png`, `rock-normal.png` and `rock-orm.png`: 512 px triplanar
  bakes shared by the gate arenas. The packed map uses red for cavity occlusion,
  green for perceptual roughness and blue for mineral reflectivity.
- `outpost-01.glb`: Outpost 01's solid pressure spine, machinery shoulders,
  octagonal habitat, service hangar, dish and panel wings. Dock hardware
  and lighting details share its 15 material surfaces and distance LODs.
  Built by [tools/build_station.py](../../tools/build_station.py), also called by
  the sector generator. Editable source and engine renders live in
  `art/station-hero-landmark/README.md` in the art archive.
- `outpost-01-collision.json`: the station's 47 gameplay collision boxes,
  loaded identically by clients and dedicated servers, included in both packs.
- `outpost-01_*.png`: Godot extracts the station's mipmapped albedo, normal and
  roughness/metallic maps from the GLB. The room-scale hangar and jamb maps
  reach 1,024 px. Source textures are packed in the `.blend`.
- `outpost-01_occlusion.png`: geometry-derived ambient occlusion in a separate
  UV set, baked by Blender for readable recesses even with runtime shadows off.
- `tidal/docks.scn`: the Twin Tidal Docks, with reflectance, lamp power, finish
  and baked spill stored per vertex. `tidal/dust.webp` is its filtered sky.
- `tidal/mirror.png`: two orthographic exposures of the lit docks, the workshop
  front below and the towers above. The apron traces its reflections against
  them in both renderers. Re-bake it with `bake_mirror.gd` from
  `Station surfaces 01` in the art archive after changing the docks' look.
- `surfaces/`: the [structure surface kit](surfaces/README.md), reusable plates,
  weathering and markings.
- `station-panels.png`, `outpost-01_station-panels.png`: legacy ring-station maps,
  retained for existing references; the new station does not use them.
- `derelict.glb`: damaged freighter with exposed ribs, detached hull fragments
  and a sheared radiator. Panel colors are baked into the lit surface, under
  the 512 px `freighter-panel-albedo.png` weathering tile. Recessed windows and
  running lights use the emissive surface.
- `outpost-supply-stage.glb`: cobalt and graphite cargo gantry with hazard
  markings, a transfer trolley, and three emissive lamp surfaces. Its painted
  surface uses matching `gantry-panel-albedo.png` and `gantry-roughness.png`
  triplanar maps. Its source, the freighter and the rocks are in
  `art/environment-upgrade/README.md` in the art archive.

From the repository root in PowerShell:

```powershell
'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe' -b --factory-startup --python-exit-code 1 --python tools/generate_sector_assets.py -- --render
powershell -ExecutionPolicy Bypass -File tools/dev.ps1 check
```

Blender 5.2.2 LTS was used. The script uses Blender's bundled Python/NumPy.
Commit regenerated GLBs, textures and Godot `.import` metadata. Runtime scripts
load render resources only on clients; server obstacle generation consumes the
original fixed random sequence for asteroids and the shared station box manifest.

The [sky shader](../../shaders/space.gdshader) shades the panorama at screen
resolution with dust lanes, stars, galaxies and a solar corona. The reflection
cubemap keeps a lower-frequency lighting pass. The [planet shader](../../shaders/planet.gdshader)
adds ocean glint, layered clouds, settlement lights and a
terminator to the existing surface maps. A thin atmosphere shell extends beyond
the solid limb. See the [original texture sources](campaign-textures.md).

The [campaign backdrop builder](../../scripts/sector_backdrop.gd) composes all
seven maps and arenas from procedural geometry and the Blender meshes. The
three gate arenas get their landmarks from [arena_scenery.gd](../../scripts/arena_scenery.gd);
see [gate arena landmarks](../../docs/sector-art/gate-arenas.md). Only
`broken-world.glb` is a stored mesh. `python tools/build_broken_world.py`
(Python with NumPy, no Blender) rebuilds it.
Beveled human modules, broken defense rings,
segmented alien collectors, salvage arms and relay pylons merge by material
instead of creating a draw call for each component. Distant belts use three
MultiMeshes per map, with 480 rocks of varied sizes. Planets have detailed terrain,
ruined settlements, bombardment scars and mines. Broken carrier decks and ribs,
layered ring modules and debris fields reinforce the invasion history. Each map
has its own sky palette and stellar lighting. The narrow [mining stream shader](../../shaders/mining_stream.gdshader)
animates resource flow without particles or simulation nodes.

These landmarks are outside the flight boundary, except the M1 hunting lane, the
M2 quarry's rocks and machines, M3's carrier and wrecks, and the shattered ring
and glass banks in M4. These backdrops have no colliders or navigation contacts.
Only the current map's backdrop is visible. Dedicated servers create none of it.
Foreground rocks use the map's mineral palette
inside the existing spherical physics envelopes. See the
approved concepts (`art/map-background-concepts/README.md` in the art archive) and
[rendered campaign review](../../docs/sector-art/campaign-backgrounds.md).

The composition research is recorded under `docs/research`.

The review covered the industrial station, layered scenery and planet/nebula
composition. Reference images are not distributed with Dorbit.
