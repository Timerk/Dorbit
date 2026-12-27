# Ashfall breaking yard

[BreakingYard](../../../scripts/breaking_yard.gd) places M3's client scenery
in flight metres. The M2 arrival looks past a rib arch to the two ends of a
carrier. The gap between them leaves room for the crossing to the relay.

- `forecastle.glb` and `stern.glb` contain the split decks, exposed rooms,
  salvage clamp, cut beams and drive section. The bow points down local X
  toward negative coordinates.
- Only the M2 approach has the socketed `ribs` arch. A quarter of a torn
  hangar (`scallop`) and a braced launch `gantry` flank the M4 run.
  These sections and `shell`, `deck`, `keel`, `bridge` and `bell` are single-surface wreck
  meshes. One MultiMesh places the smaller `shard.glb` pieces around their
  hosts. The wrecks crumble close to the camera and along the target sightline.
- `bank.glb` dresses the eight physical drives. Its long axis turns onto Z
  inside each 102 × 102 × 288 m box. These drives stay opaque at every range.
- `slag-0.glb` through `slag-2.glb` dress 24 physical asteroids. Their
  4,650-triangle meshes fit inside a unit sphere. Each matching `-far.glb`
  has 320 triangles and sharper split faces for the rotating orbital batches.

[Steel](../../../shaders/yard_alloy.gdshader) uses the square root of linear
paint in vertex colour. UV stores accessibility and edge exposure. UV2
stores dust, nozzle region and heat from nearby cuts. Geometry supplies
the rolled lips and bent plates. The [surface kit](../surfaces/README.md)
adds metre-scale seams, relief, hatches and wear. The drive nozzle uses
angular cooling channels and a heat tint around the throat.

[Slag](../../../shaders/yard_slag.gdshader) uses baked accessibility, edge
exposure and recess depth. Its grain comes from the existing M1 basalt colour
and normal maps, derived from [Dark Rock](https://polyhaven.com/a/dark_rock)
by Amal Kumar on Poly Haven, CC0. Dust sheets use M1's vapour texture.
See [lane sources](../lane/README.md). The collector over the planet uses
the [Outer Patrol claws](../patrol/README.md).

The original geometry and bakes were made in Blender 5.2. The archive folder
`M3 visual level - build 01` holds `yard.py`, `ashfall.blend`, `foundry.py`,
`foundry.blend`, `salvage.py`, `salvage.blend` and the review captures. Only runtime GLBs are needed here.

Run `tools/dev.ps1 verify breaking_yard_test` for the fit and placement checks.
The [gallery](../../../tests/m3_yard_gallery.gd) uses the same options as
the M2 gallery. Use `--gallery-timing=1.5` for the eight fixed benchmark poses
or `--gallery-motion` for the flight across the yard.
