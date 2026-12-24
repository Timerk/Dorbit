# M1 hunting lane art

Basalt and a torn frigate for the stretch between Outpost 01 and the M2 gate.
[hunting_lane.gd](../../../scripts/hunting_lane.gd) places everything here. Only
clients load it, and none of it collides.

- `cliff`, `wedge`, `cleft`, `sail` and `fragment-a/b/c` (`.glb`): the rock kit,
  4,600 to 15,000 triangles with imported LODs, finished on every side. The three
  fragments also dress M1's 24 physical asteroids and stay inside their collision
  spheres at any angle.
- `*-far.glb`: 338 to 883 triangles, for instanced chips and the distant belt.
- `*-normal.webp`, `*-mask.webp`: relief and finish baked per rock. The mask holds
  occlusion (red), worn edges (green) and dust in crevices (blue).
- `basalt-albedo`, `basalt-normal`, `basalt-mask` (`.webp`): the stone detail,
  projected in flight metres on every rock. The mask holds occlusion, roughness
  and mineral veins.
- `vapour.webp`: tiling cloud noise for the dust sheets and for stains in the stone.
- `frigate-wreck.glb`: 58,000 triangles, about 312 m long, in four surfaces. Vertex
  colour holds baked occlusion and the wear of each plate.

## Sources

The models, bakes and noise are original work, built headless in Blender 5.2 for
Dorbit from the approved concept `M1 hunting lane - concept set 01` in the art
archive. The three `basalt-*` textures derive from
[Dark Rock](https://polyhaven.com/a/dark_rock) by Amal Kumar on Poly Haven,
released under CC0. The colour was neutralised, its light seams were moved to the
vein channel, and occlusion and roughness were repacked.

Blender files, generator scripts and the downloaded scan are in
`M1 hunting lane - build 01/README.md` in the art archive.
