# Gate arena landmarks

The three galaxy gates used to open onto the same kind of planet and machinery in
different colors. Each now has a landmark of its own. All of them lie outside the
1.2 km flight volume, have no colliders and exist only on clients.

| Before | After |
| --- | --- |
| ![Vashar Rift before](gate-vashar-before.webp) | ![Vashar Rift after](gate-vashar.webp) |
| ![Korrath Bastion before](gate-korrath-before.webp) | ![Korrath Bastion after](gate-korrath.webp) |
| ![Sylith Hollow before](gate-sylith-before.webp) | ![Sylith Hollow after](gate-sylith.webp) |

## Vashar Rift

[singularity.gd](../../scripts/singularity.gd) integrates light paths around a
Schwarzschild black hole once and stores them in a 256 x 384 table. The
[sky shader](../../shaders/singularity.gdshaderinc) looks up where each view ray
crosses the accretion disc and which part of the sky it finally reaches. The arch
over the shadow, the thin photon ring and the brighter approaching side all come
from that calculation. Obsidian siphons, the Vashar's shard irises, face the hole.

## Korrath Bastion

[build_broken_world.py](../../tools/build_broken_world.py) splits a thick crust
into plates and stores them unbroken. Each vertex also carries its plate's
direction and its distance from the nearest fracture. The
[crust shader](../../shaders/broken_world.gdshader) throws the plates outwards,
turns them slowly and heats the edges nearest the breach. Siege lances aim at it.

## Sylith Hollow

A pulsar's two beams turn once every 17 seconds. The
[shared pulsar code](../../shaders/pulsar.gdshaderinc) tells the ring, the ice in
it and the choir pylons how long ago a beam passed, so all of them light up and
fade together.

## Motion

One clock drives each arena and stops with **Reduce motion**. The sky reads it
from a global shader value. A sky that used the built-in `TIME` would redraw its
reflections every frame.

## Review

`tools/dev.ps1 background --script res://tests/gate_arena_gallery.gd` renders all
three arenas to `build/validation/gate-arenas`.

GPU time at 2560 x 1440 on an RX 6800, median of 400 frames without a frame limit.
The camera is near the center of the map and faces the landmark. M1 and M4 are
unchanged maps for comparison.

| Map | Cinematic, Ultra | Cinematic, Medium | Compatibility, Medium |
| --- | --- | --- | --- |
| M1 Outpost 01 | 5.7 ms | 3.5 ms | 3.1 ms |
| M4 Frontier | 3.8 ms | 2.0 ms | 1.9 ms |
| Vashar Rift | 3.7 ms | 2.2 ms | 2.0 ms |
| Korrath Bastion | 4.5 ms | 3.1 ms | 2.7 ms |
| Sylith Hollow | 4.1 ms | 2.7 ms | 2.4 ms |
