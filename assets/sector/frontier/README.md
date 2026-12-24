# Frontier art

[Frontier](../../../scripts/frontier.gd) assembles the M4 scenery on the client.
The glass banks, roots and severed ring span use flight metres. The planet and
its remaining ring sit in the scaled backdrop. [The gallery](../../../tests/m4_frontier_gallery.gd)
includes the approach, both faces of the break, the underside, Meridian Relay,
the survey sites and combat at 90 and 200 metres.

## Runtime kit

- `span.glb` and `orbit.glb` share a curved ivory hull profile with a recessed
  service channel and docking collars. The near span adds radiator fins, torn
  skin, exposed decks, pipes and railings. The [surface kit](../surfaces/README.md)
  supplies the plate detail. Vertex colour holds the square root of linear
  paint. UV.y selects ceramic, alloy, lamp or organic growth.
- `grip.glb` wraps both arcs. `reed.glb` grows from loose glass. `spindle.glb`
  fits the ten existing field boxes, the eight Meridian resonators and the
  survey instruments. UV.x describes the light between overlapping scales.
  The three extractors use the [Outer Patrol collector](../patrol/README.md)
  with a separate, dimmer channel material.
- `core.glb` and `nodule.glb` fit the 24 physical asteroid spheres at every
  rotation. Their solid finish never dissolves. `lancet.glb`, `shell.glb`
  and `flake.glb` provide the long blades, split shells and thin flakes.
  The five forms use imported mesh LODs. The separate `-far.glb` variants
  use 80 triangles each for distant shards. `chip.glb` uses 28 for local grit.
- Each `-relief.webp` holds object-space normals across six padded charts.
  The matching `-wear.webp` stores occlusion, edge wear and ash in RGB.
  [Lane basalt and vapour](../lane/README.md) supply metre-scale grain and
  drifting ash. `indigo.webp` is the silver ash panorama with faint indigo
  in the shadows. Compatibility keeps the usual luminance correction but
  drops the blue lift on Frontier. Web exports halve both texture dimensions.

## Sources

The models, panorama and bakes are original Dorbit art made with Blender 5.2,
NumPy and Pillow. The shared basalt derives from [Dark Rock](https://polyhaven.com/a/dark_rock)
by Amal Kumar on Poly Haven, released under CC0. Generator scripts, Blender
source and the review captures live in `M4 visual level - build 01/` in the
local art archive.
