# Outer Patrol art

Quarried sandstone, stranded machinery and alien collectors for M2.
[outer_patrol.gd](../../../scripts/outer_patrol.gd) places everything here. Only
clients load it, and none of it collides. The haul roads, bucket wheel and silos
stay in [patrol-quarry.glb](../patrol-quarry.glb).

- `terraces`: the pit wall behind the bucket wheel, mirrored at the depot.
- `bench`, `ledge`, `fin` and `boulder-a/b/c` (`.glb`): the rock kit, with imported
  LODs, finished on every side. The three boulders also dress M2's 24 physical
  asteroids, the mineral vein and Kepler's ore bodies. They stay inside their
  collision spheres at any angle.
- `*-far.glb`: 179 to 299 triangles, for instanced rubble and the distant belt.
  `chip.glb` is the 82-triangle sliver that drifts past the hull.
- `*-normal.webp`, `*-mask.webp`: relief and finish baked per rock. The mask holds
  occlusion (red), worn edges (green) and sand in crevices (blue).
- `sandstone-albedo`, `sandstone-normal`, `sandstone-mask` (`.webp`): the stone
  detail, projected in flight metres on every rock. The mask holds occlusion,
  roughness and height. The coloured beds come from the shader.
- `collector.glb`: 40,000 triangles, the alien claws over the planet. Vertex colour
  holds the square root of linear paint and baked occlusion.
- `cutter.glb` and `hauler.glb`: 18,500 and 27,000 triangles, finished with the
  shared [surface kit](../surfaces/README.md).

Dust sheets, beds and stains read the cloud noise in
[lane/vapour.webp](../lane/README.md).

The browser export stores these textures at half size.

## Sources

The models and bakes are original work, built headless in Blender 5.2 for
Dorbit from the approved concept `M2 Outer Patrol - environment trial 01` in the
art archive. The three `sandstone-*` textures derive from
[Cliff Side](https://polyhaven.com/a/cliff_side) on Poly Haven (photography by
James Ray Cock and Dario Barresi, processing by Jenelle van Heerden), released
under CC0. The colour was neutralised so that the shader's beds can tint it, and
occlusion, roughness and height were repacked.

Generator scripts, Blender files, the downloaded scan and before/after captures are
in `M2 visual level - build 01/README.md` in the art archive.
