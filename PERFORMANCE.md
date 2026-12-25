# Performance and asset budgets

## Client asset budgets

Use these targets for new runtime assets; the existing detailed models are
grandfathered until a separate art pass. Exceptions need a rendered comparison
and a same-scene texture-memory / primitive-count measurement. Keep high-resolution
authoring sources in the art archive, outside the repository (see AGENTS.md).

| Use | Imported size target (longest side) | Import policy |
| --- | --- | --- |
| Ship / alien PBR atlases | 2048 px per shared albedo, normal and ORM set | VRAM Compressed, mipmaps; share the set across surfaces |
| Tiling station, gate, rock and repair-bot detail | 256–512 px; unique station AO up to 2048 px | VRAM Compressed, mipmaps |
| Planet and panorama backgrounds | Up to 2048 px | VRAM Compressed, mipmaps; check smooth gradients before accepting |
| Quickslot-only art at about 66 px | 128–256 px | Lossless; include the largest supported HUD scale |
| Art shared by quickslots and shop/detail panels | Up to 512 px | Lossless, mipmaps; size for the largest actual use, not just the bar |
| Equipment atlas (2 × 2 tiles) | 1024 px total / 512 px per tile | Lossless, mipmaps; region coordinates derive from imported dimensions |
| Ship card / large menu ship render | 400 / 800 px | Lossless; retain larger sources for future layouts |
| Full-page hangar and Foundry illustrations | Up to 2048 px | Lossless; preserve text, transparency and gradients |

Set `compress/mode=2` and `mipmaps/generate=true` on external 3D textures.
Normal maps additionally use `compress/normal_map=1` (Enabled / RGTC), rather
than color compression. UI remains `compress/mode=0`; use `process/size_limit`
to retain editable source pixels. Existing shared item pictures use 512 px
because shop and refining panels display them larger than the flight bar.

The current exports are native Windows and a stripped Linux dedicated server:
both select `texture_format/s3tc_bptc=true`, with ETC2/ASTC disabled.
Compatibility uses S3TC/RGTC for these SDR textures; its high-quality/BPTC option
is not a quality upgrade in this renderer. Embedded ship and alien GLB images
already use **Embed as Basis Universal** (`gltf/embedded_image_handling=2`),
which transcodes to a supported compressed runtime format; preserve their shared
atlases and mipmaps. Before adding mobile or web, explicitly enable the required
ETC2/ASTC import/export variants and repeat native-browser/device visual checks.
See Godot's [image import documentation](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html).

| Geometry | New-asset target at full detail | Distant target | Materials / draw surfaces |
| --- | ---: | ---: | ---: |
| Player ship or alien | 30k triangles; hero exception up to 60k | 5k at typical combat distance; 1k at marker distance | 4 preferred, 6 maximum; share texture sets |
| Transit gate | 50k triangles | 10k mid-distance, 2k far | 6 preferred, 8 maximum |
| Station | 150k triangles | 30k mid-distance, 10k far | 8 preferred, 12 maximum |
| Decorative rock / background prop | 5k triangles | 500–1k | 1–2 |

These are authoring targets, not a measured ten-player performance guarantee.
Keep imported automatic LOD generation enabled. Verify its effect with
`Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME` at fixed near/far cameras and
compare the far camera again with `Viewport.mesh_lod_threshold=0` (full detail).
Count every gate, pilot and alien in view; changes from frustum culling alone do
not prove LOD selection. If Compatibility does not reduce the same visible
geometry, propose separately authored/decimated gate LODs with visibility ranges;
do not silently replace accepted art. Godot describes the screen-space threshold
in its [mesh LOD guide](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html).

`tools/asset_review.gd` captures repeatable 1440 × 900 native Compatibility views,
texture/video/buffer memory monitors and a three-gate / ten-ship / five-alien
LOD comparison. Run it before and after reimporting with the same isolated
`APPDATA`, engine and graphics settings. Pass
`--review-output=res://build/asset-review/before` (then `after`) after `--`.
Run without `--headless`, with `--max-fps 60 --path . --script tools/asset_review.gd`.
The monitor's video-memory value is Godot's accounting, not the driver's total
physical VRAM allocation. The explicit all-PNG residency sample includes normally
on-demand menu artwork and must be reported separately from flight residency.
The [19 October measurements and paired screenshots](docs/asset-budgets-2026-10-19/README.md)
record a 32.6% texture-memory reduction in the controlled busy scene and confirm
that automatic LODs reduce submitted primitives in Compatibility.

## M1 hunting lane, 22 December 2026

The lane exceeds three targets above on purpose, because its rocks fill the view
at close range. Its shared stone set is 2048 px, the cliff has 15,000 triangles and
the wreck 58,000. All have imported LODs. Large rocks drop to a cheaper surface
beyond 1,350 m, and only rocks near the hull or the line of fire pay for the
material that can crumble.

`tests/m1_lane_gallery.gd -- --gallery-timing=2 --gallery-size=2560x1600` measures
fixed views. Before and after ran alternately, three times each, on an RX 6800 with
the Cinematic renderer and no combat. Values are GPU ms, 10th percentile. Repeats
agreed within 0.02 ms.

| View | Ultra before | Ultra after | Low before | Low after |
| --- | ---: | ---: | ---: | ---: |
| Lane, beside the cliff | 6.05 | 7.40 | 1.53 | 1.61 |
| Middle of the lane | 5.76 | 6.99 | 1.48 | 1.75 |
| Station and field | 7.00 | 7.74 | 1.73 | 2.03 |
| Wreck | 5.87 | 6.97 | 1.48 | 1.66 |

## M2 Outer Patrol, 22 December 2026

M2 exceeds three targets above on purpose, because its rocks fill the view at close
range. The shared stone set, the bench relief and the pit wall relief are 2048 px.
The collector has 40,000 triangles, the hauler 27,000 and the cutter 18,500, each in
one draw surface with imported LODs. Rocks beyond 1,350 m drop to a cheaper surface,
and only rocks near the hull or the line of fire pay for the material that can
crumble. The browser export halves every texture in `assets/sector/patrol/`.

`tests/m2_patrol_gallery.gd -- --gallery-timing=3 --gallery-preset=ultra` measures
fixed views at 2560 x 1440. Before and after ran alternately, twice each, on an
RX 6800 with the Cinematic renderer and no combat. Values are GPU ms, 10th percentile.
Other work shared the GPU; repeats agreed within 0.15 ms on Ultra and 0.05 ms on Low.

| View | Ultra before | Ultra after | Low before | Low after |
| --- | ---: | ---: | ---: | ---: |
| Arrival from M1 | 4.72 | 6.35 | 1.28 | 1.71 |
| Lane to the centre | 4.68 | 5.76 | 1.33 | 1.66 |
| Patrol area, towards the planet | 4.48 | 5.43 | 1.26 | 1.54 |
| Patrol area, west | 4.47 | 5.41 | 1.30 | 1.49 |
| Patrol area, east | 4.59 | 5.34 | 1.36 | 1.65 |
| Return to the M1 gate | 4.54 | 5.52 | 1.40 | 1.59 |
| Kepler Excavation | 4.84 | 5.16 | 1.04 | 1.10 |
| Mineral vein | 3.97 | 3.97 | 0.96 | 0.94 |

M2 also moves the camera's near plane from 0.05 to 0.3 m. Compatibility's 24-bit
depth buffer otherwise cannot separate plates a few metres apart on the quarry,
which then flicker in flight.

## Cinematic renderer, 10 December 2026

`tests/render_benchmark.gd` flies a fixed 8-second loop around the station and the
rock field while lasers fire and explosions go off every 2 seconds. It runs every preset
and the fresh-profile defaults ("Default") on the running renderer. Before sampling,
each preset waits for 30 steady frames, so that first-use pipeline compilation is
excluded. VSync was off and the frame rate uncapped. The figures are Time.get_ticks_usec
frame intervals.

The only available machine was an AMD Ryzen 7 5700U laptop with Radeon Vega 8
integrated graphics, 16 GB shared RAM, a 1920 × 1080 screen and Vulkan 1.3.260.
This is **not** the RX 7600 reference PC, so the 1440p, 60 FPS target remains
unverified; [docs/render-benchmark.md](docs/render-benchmark.md) explains how someone who
has one can measure it. Its window cannot exceed 1440 × 900, so the "1440p-class" rows render
the 3D view at 2560 × 1600 inside that window (3D render scale 1.78, bilinear).
That is 11% more 3D pixels than 2560 × 1440. FSR 2 cannot supersample, so Ultra
uses TAA in those rows.

| Preset | Cinematic 1440 × 900 | Compatibility 1440 × 900 | Cinematic 2560 × 1600 3D | Compatibility 2560 × 1600 3D |
| --- | ---: | ---: | ---: | ---: |
| Default (pre-preset profile values) | 92.8 fps (p99 12.5 ms) | 96.3 fps (p99 15.3 ms) | 41.8 fps (p99 27.3 ms) | 44.4 fps (p99 63.0 ms) |
| Low | 156.9 fps (p99 8.7 ms) | 220.4 fps (p99 7.0 ms) | 61.4 fps (p99 20.3 ms) | 76.7 fps (p99 16.5 ms) |
| Medium | 60.4 fps (p99 23.1 ms) | 95.0 fps (p99 12.4 ms) | 31.2 fps (p99 36.3 ms) | 43.1 fps (p99 28.8 ms) |
| High | 44.0 fps (p99 30.3 ms) | 95.7 fps (p99 12.1 ms) | 18.3 fps (p99 61.2 ms) | 43.5 fps (p99 26.3 ms) |
| Ultra | 22.3 fps (p99 47.1 ms) | 89.6 fps (p99 12.7 ms) | 11.7 fps (p99 93.5 ms) | 41.5 fps (p99 27.2 ms) |

Compatibility presets differ little, because it ignores the Cinematic-only options
(temporal AA, SSIL, SSR and volumetric fog). With identical settings ("Default"),
Forward+ costs 4–6% on this iGPU. Medium is the recommended first-start preset for
integrated GPUs and holds 60 fps at 1440 × 900 here. High (SSIL, TAA, 4x-filtered
shadows) and Ultra (at the time full-size SSAO/SSIL, SSR, volumetric light, FSR 2;
trimmed on 12 December, below) are meant for dedicated GPUs. The RX 7600 has roughly five to six times this iGPU's shader
throughput. Scaling the 2560 × 1600 rows by that factor suggests High near or above
60 fps and Ultra below it, but this is an estimate, not a measurement. Measure on
the reference PC before treating High as the 1440p default there.

Forward+ compiles each preset's effect pipelines on first use. In the first benchmark
run, a cold switch from Low to Medium stalled for about 20 seconds on this iGPU.
Rendered desktop clients now draw the flight view once behind the opening menu,
reusing the browser warm-up pass, and again after menu graphics changes. Each run
below used a fresh profile with High saved and pressed START once the menu was ready:

| Run | Longest frame behind the opening menu | Longest frame in the 4 s after START |
| --- | ---: | ---: |
| Desktop warm-up (first, cold caches) | 6,097 ms | 50 ms |
| Warm-up removed (afterwards; the GPU driver's own cache was warm) | 614 ms | 5,630 ms |

The compile cost therefore moves from flight into loading. The opening menu still
shows one multi-second frame on a cold start on this iGPU. Later runs reuse Godot's
and the driver's shader caches.

### RX 6800 findings and the 12 December changes

A benchmark of the merged build on an RX 6800 at 2560 × 1440 (VSync off, warm
cache, median of two 10 s runs) held 60 fps on every preset: Cinematic Default 416,
Low 607, Medium 320, High 235 and Ultra 134 fps; Compatibility 411, 650, 344, 342 and
333 fps. It found two problems, addressed below. **An RX 6800 re-check of these
changes is still pending**; the numbers below are from the Vega 8 laptop.

**Ultra trimmed.** Ultra cost about 75% more frame time than High there with no
visible difference. It now uses TAA with 2x MSAA instead of FSR 2 at native
scale, and the same half-size SSAO/SSIL as High; it keeps four-split 4096 shadows,
SSR and volumetric dust. `render_benchmark.gd` at 1440 × 900, Cinematic, same laptop
(other agents' headless tests were running, so Default and Low varied between runs):

| Preset | Before | After |
| --- | ---: | ---: |
| High | 44.4 fps (p95 24.1 ms) | 43.2 fps (p95 29.7 ms) |
| Ultra | 24.5 fps (p95 46.9 ms) | 35.5 fps (p95 32.2 ms) |

Ultra's extra frame time over High fell from about 82% to about 22%.

**Preset pipelines compiled at the first start.** A cold switch to a preset first
compiled its effect pipelines mid-flight (5.4 s on the RX 6800's first Ultra). The
first start for a game version, renderer and driver now also draws one frame of
every preset, and FSR 2 on Cinematic, behind the opening menu. A harness started
from a profile saved on Low, waited for the menu, pressed START, then switched to
Medium, High, Ultra and FSR 2 in flight, 3 s each. Worst frame / p95 in ms; "cold"
is a fresh temporary profile and shader cache, "warm" a second start on it. The
GPU driver's own cache could not be cleared, so every run after the first had it warm.

| Cinematic | Longest menu frame | START | Medium | High | Ultra | FSR 2 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Before, cold | 760 | 60 / 43 | 448 / 35 | 6,431 / 6,431 | 956 / 231 | 443 / 96 |
| Before, warm | 626 | 59 / 42 | 381 / 37 | 4,064 / 4,064 | 490 / 222 | 320 / 93 |
| After, cold, one frame per variant (two profiles) | 6,394 and 5,643 | 65 / 23 | 555 / 42 | 273 / 36 | 220 / 52 | 351 / 51 |
| After, cold, sweep split by material group (two profiles) | 6,235 and 5,062 | 58 / 14 | 457 / 25 | 189 / 31 | 206 / 38 | 381 / 46 |
| After, warm (no sweep) | 380 | 38 / 17 | 215 / 22 | 2,719 / 2,719 | 230 / 45 | 261 / 45 |

| Compatibility | Longest menu frame | START | Medium | High | Ultra |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before, cold | 909 | 95 / 10 | 569 / 88 | 21 / 17 | 494 / 20 |
| Before, warm | 230 | 136 / 30 | 202 / 147 | 49 / 27 | 203 / 55 |
| After, cold | 1,711 | 81 / 10 | 420 / 19 | 30 / 27 | 431 / 27 |
| After, warm | 244 | 54 / 9 | 59 / 18 | 28 / 23 | 102 / 41 |

- The multi-second High switch was TAA. Turning on TAA alone, mid-flight, cost
  4.9 s on this iGPU even on a warm Godot shader and pipeline cache: its
  motion-vector pipelines are rebuilt on every start here. The sweep therefore runs
  once per game version, renderer and driver (`user://shader-warmup.cfg`), not every
  start. On this iGPU a later start that switched to a TAA preset in flight still
  stalled (2.7 s above); the RX 6800's warm runs showed no such freeze. Presets
  are now chosen in Settings, which compiles them there (below).
- **Sweep split across frames.** The first version drew each variant in a single
  frame, and its longest menu frame was 6,394 ms. Each variant now hides the scene
  and reveals one material group per frame, and the progress label gets a frame
  on screen before each variant. Sweeping every preset then took 9.3 s cold, with
  every frame under 0.7 s except one of 5,062 ms (6,235 ms in another run). That
  frame is TAA's first, and it happens even with the scene hidden: Godot compiles
  its motion-vector ("advanced") shader group for every loaded shader at once,
  which a script cannot split. It sits at Windows' 5 s "Not responding" threshold.
- **Sweep limited to the machine's default.** A start therefore sweeps only the
  presets up to the recommended one (Medium on this iGPU, High with a dedicated
  GPU), or the player's own if higher, plus FSR 2 once TAA is included. A higher
  preset chosen later in Settings compiles there, while Settings stays open behind
  "Preparing graphics...". `user://shader-warmup.cfg` records every variant
  compiled either way. Measured on this laptop, Low saved, fresh profile and cache:

  | Step | Longest frame | Notes |
  | --- | ---: | --- |
  | First start, opening menu | 685 ms | Sweep of Low and Medium: 1.1 s (8.6–9.7 s after launch) |
  | Choose Medium in Settings, in flight | 272 ms | Then 33 ms worst in 3 s of flight |
  | Choose High in Settings, in flight | 5,894 ms | The TAA frame, with "Preparing graphics..." on screen; then 40 ms worst |
  | Choose Ultra in Settings, in flight | 281 ms | Then 53 ms worst |
  | Second start, now on Ultra | 3,378 ms | The player's own TAA preset, drawn by the main warm-up pass; the sweep added only FSR 2 (525 ms frame) |
  | Second start, choosing Medium, High, Ultra | 325, 178, 244 ms | All recorded; flight afterwards at most 59 ms |

  A player whose own preset uses TAA still pays that frame behind the opening menu
  on each start on this iGPU, as before this PR. Removing it would need an engine
  change or a separate render thread, which this PR does not attempt.
- Switches still cost 0.2–0.6 s in both versions, warm or cold: the render
  buffers, MSAA targets and shadow atlas are reallocated.
- Compatibility's cold compile was already paid behind the menu by the warm-up (the
  1.7 s menu frame); START stayed under 100 ms. The RX 6800's 1.8 s Compatibility
  freeze was not reproduced here. If it came from combat effects, #180's warm-up
  probe covers it.

### Desktop start-up, 12 December 2026

A cold boot of #181 merged with this branch showed a 7.5 s first frame on the
Vega 8 laptop, past Windows' 5 s "Not responding" threshold. A temporary
autoload probe (loaded through an untracked `override.cfg`) timed launch to the
first drawn frame, and the longest frame in the 25 s after it. Each case used a
fresh temporary profile and then a second, warm start on it. The AMD driver's
own pipeline cache under LocalAppData could not be cleared. Other agents' tests
were running, so absolute times varied between rounds by up to a third.

| Build | Launch to first frame, cold / warm | Longest later frame, cold / warm |
| --- | ---: | ---: |
| `main`, Compatibility | 13.9 s / 10.5 s (12.7 / 7.7 in an earlier round) | 64 / 64 ms |
| This branch before, Compatibility | 14.6 s / 10.5 s | 95 / 56 ms |
| This branch before, Cinematic | 15.3 s / 13.3 s | 123 / 38 ms |
| This branch now, Compatibility | 1.2 s / 1.0 s | 3,739 / 1,181 ms |
| This branch now, Cinematic | 2.2 s / 1.2 s | 3,259 / 2,930 ms |

`main` already had the stall on Compatibility; Forward+ added about 2–3 s. Timing
`Sector._ready` showed where it went (warm, Cinematic): the engine reached the
main scene after about 3 s (loading `sector.tscn` and the scripts it preloads),
then the sector's setup took 6 s, 3.9 s of it creating every map's aliens.
Loading their 15 GLB models was 3.6 s of that; instantiating them with the models
cached took 0.12 s.

The main scene is now `scenes/boot.tscn` (`GameBoot`). Its first frame is the
menu's boot screen with the reveal finished (brand, hangar backdrop, progress bar
and a tip), built from two fonts, one image and the glass shader, so it needs no
game scripts. It loads `sector.tscn` and the alien, station, backdrop and
console art (`assets/aliens`, `assets/sector`, `assets/ui`) on worker threads with
`ResourceLoader.load_threaded_request` while frames keep running, then adds the
sector and keeps the art referenced for ten frames. The sector's setup and first
frame (environment 0.8 s, consoles 0.8 s, shader compiles) remain one block of
1.2–3.7 s, under the threshold but still a hitch; see the staged setup below.
The browser and dedicated servers
still load the sector directly; headless runs preload only the scene, because
the placeholder renderer cannot create textures on worker threads.

After merging `main` at 3d66a79 (#180's combat effects and their warm-up probe, and
the #183/#184 assets), cold offline starts on Cinematic still drew the boot frame in
2.1–2.2 s. The preset sweep finished 10.7–20.8 s after launch. Three of four
fresh-profile runs had no frame over 3.5 s; that frame is the sector's setup, as
above. The first run after the merge had one 5.5 s frame during the warm-up pass,
most likely #180's new shaders meeting a cold GPU driver cache. Later fresh profiles
found that driver cache warm and could not reproduce it, so the frame could not
be attributed to a group. A cold Compatibility start peaked at 1.0 s.

On 13 December, after #177 rebuilt the sector art, a laptop review saw about 10 s
without frames on a cold Compatibility start. The probe on a fresh profile showed
two frames of the warm-up pass, revealing the colony planet and the distant moon,
taking 8.7 s and 6.6 s. They were not shader compiles: a trivial planet shader
still took 5 s, and a standalone scene drew the same material in 0.36 s. The cost
came from the planet maps (VRAM-compressed `assets/sector` textures) having been
loaded on worker threads, which the Compatibility renderer cannot upload from.
Leaving only that folder to the main thread on Compatibility removed it. Loading
nothing ahead brought back a 7.3 s block, because the alien models then load
during the sector's setup.

| Cold Compatibility start | Longest later frame | Planet / moon reveal |
| --- | ---: | ---: |
| Threaded preload of all three folders | 8,685 ms | 8,685 / 6,569 ms |
| Sector scene only | 7,335 ms | 1,289 / 959 ms |
| Aliens and console art only (now) | 1,460–2,471 ms | 930–1,471 / 674–1,144 ms |

The boot screen fills its bar to 20 % with the threaded loads, then hands its
progress and tip to the menu's boot screen, which continues it without replaying
its reveal.

### Staged sector setup, 13 December 2026

`GameBoot` now marks the sector it adds as `staged_setup`. `Sector._ready` runs
only the first of its setup steps; the rest run one per frame from
`SceneTree.process_frame` while the boot screen stays up: settings, sky and
lights, the distant backdrop's bodies, its structures, the near rocks, the
station, the pilot, each map's aliens, the roster, HUD and session, two groups
of station menus, Settings, the console and the session start. Until the last
step the sector is `PROCESS_MODE_DISABLED` (nothing below it processes or takes
input, as when `_ready` ran in one frame), the 3D view is off and the HUD's
layer is hidden. `setup_done` and `setup_finished` mark the end. The boot bar
fills to 12 % with the threaded loads and to 20 % with the steps, then hands
over to the menu's boot screen as before. The starter ship's model is now
loaded ahead with the other art: it cost 0.3–0.4 s inside the pilot step.
Dedicated servers, the browser and tests that add a sector themselves still set
it up in `_ready`, through the same steps.

Measured on the Vega 8 laptop with the temporary autoload probe and `--offline`,
alternating `main` at 261b1c2 and this change, each renderer on a fresh profile
(cold) and then again on it (warm). Other agents' Godot tests were running.
Longest frame is the longest gap between drawn frames before the console takes
over; console is the time from engine start until the boot screen finishes.

| Renderer, profile | First frame, main / staged | Longest frame, main / staged | Console, main / staged |
| --- | ---: | ---: | ---: |
| Compatibility, cold | 3.3 s / 3.2 s | 1,196 ms / 835 ms | 12.8 s / 12.4 s |
| Compatibility, warm | 3.0 s / 3.0 s | 1,141 ms / 193 ms | 6.8 s / 6.8 s |
| Cinematic, cold | 4.0 s / 4.1 s | 3,334 ms / 493 ms | 12.1 s / 12.4 s |
| Cinematic, warm | 3.3 s / 3.3 s | 2,468 ms / 266 ms | 8.5 s / 8.4 s |

The slowest steps (the station menus, Settings and the backdrop's two parts)
took 0.2–0.35 s in traced runs, so frames while the sector sets up stay under
0.5 s; the stretch goal of 250 ms holds warm but not on a cold profile. The 835 ms cold
Compatibility frame comes later, in the warm-up pass revealing the planets (`main`
had 838 and 911 ms frames there too, after its 1,196 ms setup frame). The time to
the console is unchanged: the steps add about 20 frames.

Reproduce one rendered process at a time. Test scripts refuse to run against the
real profile, so point it at a disposable one first:

```
export APPDATA="$(mktemp -d)" XDG_DATA_HOME="$APPDATA" DORBIT_TEST_PROFILE=isolated
godot --path . --rendering-method forward_plus --script res://tests/render_benchmark.gd
godot --path . --rendering-method forward_plus --script res://tests/render_benchmark.gd -- --bench-pixels=2560x1440
godot --path . --rendering-method gl_compatibility --script res://tests/render_benchmark.gd
```

Results go to `build/validation/render-benchmark-<renderer>.json`. Visual comparisons
are in [docs/cinematic-rendering](docs/cinematic-rendering/README.md).

## Ledger saves and per-frame trims, 17 December 2026

The server ledger keeps every registered pilot, and each economy save (kill
rewards, contracts, story steps, extras, trades, Foundry) deep-copied all of
them and wrote tab-indented JSON. Saves now deep-copy only the pilots they
change (`PilotStore.staged`) and write compact JSON; a rejected save still
leaves every record unchanged. `tests/ledger_commit_benchmark.gd` times a
one-pilot `commit()` against fresh ledgers on this Windows desktop (40 samples):

| Pilots in ledger | Snapshot bytes, before / after | Median commit, before / after |
| ---: | ---: | ---: |
| 10 | 35,259 / 22,967 | 2.73 / 2.66 ms |
| 100 | 351,609 / 228,887 | 9.55 / 6.95 ms |
| 500 | 1,758,009 / 1,144,487 | 40.4 / 28.1 ms |

At 500 pilots the whole-ledger deep copy took 8.8 ms and a one-pilot copy
0.08 ms. The remainder is mostly `JSON.stringify` of the full ledger (22 ms at
500 pilots), so save cost still grows with the ledger; encoding only changed
pilots would need per-record caching or per-pilot files and was not attempted.
At the private group's current size the saving is small.

The same change removes avoidable per-tick and per-frame work, which was not
benchmarked separately:

- Contract settlement copied each pilot's contracts every 60 Hz tick, even
  with none ready to pay.
- Automatic extras deep-copied the full pilot record every second; they now
  copy only ammunition, cargo and boosts.
- Alien relocation searched the whole sector tree for colliders on each of up
  to 256 attempts; it now collects them once per relocation.
- Hidden ships (other maps, docked, destroyed) rebuilt their engine trails
  every frame.
- Each loot box fetched the explosion group and found its halo by name every
  frame.
- Every rocket built new body and nose meshes and materials; they are shared.

Run it in a disposable profile, as the test guard requires:

```
export APPDATA="$(mktemp -d)" XDG_DATA_HOME="$APPDATA" DORBIT_TEST_PROFILE=isolated
godot --headless --path . --script res://tests/ledger_commit_benchmark.gd
```

## Dedicated server performance workload

The current workload measures one Linux dedicated server with ten independent headless clients, either spread over M1–M4 as 3/3/2/2 pilots or together on M1. Both simulate four maps and twenty aliens, with lasers, single rockets, launcher, rewards, loot collection, extras automation, Foundry and the schema-8 combat journal. September results remain below as historical evidence and do not describe this content.

These measurements do not validate rendered client FPS, internet transport or VPS capacity. The VPS SSH connection timed out on 14 October 2026; no live service, release, credentials or saves were changed. The Linux runs use WSL2 instead.

## Batched snapshots, 15 October 2026

Network schema 18 replaces per-entity snapshot, ammunition and boost RPCs with one binary world packet per viewer and tick; rarely changing fields are sent reliably only on change, and each entry names the profile revision it was packed with. `tests/snapshot_traffic_benchmark.gd` connects ten in-process headless clients to a dedicated server on Windows, keeps all ten pilots and five aliens on M1 moving, and reads the server's ENet host counters over 100 steady-state snapshots. ENet bytes include ENet/Godot headers but not IP/UDP headers.

| Build | ENet bytes per client per snapshot | Datagrams per client per snapshot | Per client at 20 Hz | Server outbound at 20 Hz |
|---|---|---|---|---|
| `main` at `ec9ecfb` | 6,881 | 15.9 | 1.10 Mbit/s | 11.0 Mbit/s |
| Batched snapshots | 913 | 0.9 | 0.15 Mbit/s | 1.5 Mbit/s |

That is 7.5 times less traffic and about 18 instead of 318 datagrams per client per second. `tests/snapshot_codec_test.gd` also reports the serialized payload for one viewer with ten pilots and five aliens (8,360 bytes before, 1,104 after) and checks that the packet stays below 1,200 bytes. The Linux workload tables below predate this change and were not rerun.

Run the comparison with `--headless --path . --script res://tests/snapshot_traffic_benchmark.gd`; copy the script into an older checkout to measure it with identical steps.

## Flight HUD redraw caching, 19 October 2026

The flight HUD and radar still redraw every frame, but they no longer rebuild their inputs each time. Navigation contacts are one shared list that is rebuilt only when a contact enters or leaves; moving contacts update their cached positions. Panel styles, fitted font sizes, radar/destination titles, key-binding labels and binding phrases are cached. Bindings invalidate through `GameSettings.binding_revision`, which every binding install advances. Overview header text and the waypoint colour override change only when their state changes, and the radar stops requesting redraws while it draws nothing.

`tests/hud_redraw_benchmark.gd` holds a rendered 1440 x 900 flight scene with a locked target and three contracts, turning the ship each frame. It counts engine objects created per frame from ObjectDB IDs and times the shared navigation helpers. The same script runs on older builds. Three runs each on Windows:

| Build | Objects created per frame, flight / overview | `contacts()` | `destination()` | `binding_text()` |
|---|---|---|---|---|
| `main` at `ac731dd` | 2.00 / 2.00 | 20–21 µs | 21–24 µs | 1.8–2.0 µs |
| HUD caching | 1.00 / 1.00 | 5 µs | 6–8 µs | 0.6–1.2 µs |

Each frame of the benchmark loop itself creates one object for its `await`; the HUD-hidden run also measures 1.00. The HUD therefore no longer creates objects in steady flight or with the overview open. Call timings include the benchmark's Callable overhead. Median whole-process frame time varied from 3 to 33 ms between identical runs on this desktop, so it does not resolve the HUD's share and is not reported as a result. Dictionaries and strings are not engine objects and are not counted. Dynamic text (distances, health values) is still formatted each frame.

Run it with a visible window: `--path . --script res://tests/hud_redraw_benchmark.gd`.

## Browser shader compilation, 1 December 2026

On first load, the browser build froze for about 35 s on "Starting the engine" and again for over a minute after START. Nearly all of that was WebGL program linking. Chrome and Edge on Windows translate WebGL through ANGLE to Direct3D 11, whose shader compiler handles Godot 4.7's scene shader slowly. Godot's Compatibility renderer links every material shader's default specialization on its first use. That variant enables every light type, including the new area lights, and linking its colour pass took 2–7 s per program. Disabling only the area-light code cut one such program from 5.3 s to 0.44 s, and disabling all lighting cut it to 0.07 s. Godot draws with that variant only for objects an area light reaches. Dorbit has none, so every variant Dorbit draws already disables area lights and linked in 40–360 ms.

`web/shell.html` therefore compiles exactly that default colour variant of Godot 4.7.2's scene shader without lighting. It recognises the variant by the header `ShaderGLES3::_build_variant_code` writes for the default specializations and by a line of the 4.7.2 scene template in each stage. Every other shader reaches WebGL unchanged. `tests/web_shader_hook_test.py` runs the shipped hook against variants modelled on the engine's output, including drawn colour, depth, shadow and motion-vector variants and valued defines. `tests/web_build_test.gd` pins the engine to 4.7.2, and checks that no script, scene or model creates an area light.

The browser build also draws the flight view once behind the opening menu, while the loading screen is still up. It returns to the menu-only draw after `RenderingServer.frame_post_draw` confirms a drawn frame. This covers the opening graphics settings: changing, for example, shadows in the menu can still compile new variants at START.

Measurements used Chrome 158 with a fresh profile for each run (no cached shaders), on the Ryzen 7 5700U laptop with integrated Radeon graphics. Chrome ran headless on the real GPU (ANGLE Direct3D 11), at 1600 × 900, with release exports served locally. Frame gaps come from `requestAnimationFrame`, and link time is the blocking `getProgramParameter(LINK_STATUS)` wait. The steady-frame check samples once a second.

| Build | Navigation to steady menu | Programs and link time before START | START to steady flight | Programs and link time after START |
|---|---:|---:|---:|---:|
| `main` at `c860ca2` | 35.8 s | 49 programs, 28.4 s | 81.5 s (79.6 s frame) | 136 programs, 77.7 s |
| This change | 19.0 s | 184 programs, 10.3 s | 1.7 s (no frame over 0.2 s) | 1 program, 0.01 s |

Navigation to flight fell from about 117 s to about 21 s. An earlier windowed run of a first version measured the same pattern, about 108 s before and 18 s after. The live site adds its download time; it took 48 s to reach the menu before this change.

The opening frame still blocks for about 16 s. About 10 s of that is linking: 54 rewritten default colour variants (3.4 s), 54 unchanged default depth variants (2.0 s), 52 drawn variants (4.5 s) and 25 others (0.5 s). Engine startup and shader compile status checks make up most of the rest. Flight runs at 60 fps. Screenshots match `main`: the menu is pixel-identical, and the flight view differs only where asteroids tumble and aliens spawn at random. Not measured: first visits to other maps and hangar previews of other ships, which still compile their new materials on first use.

## Browser first-visit preparation, 9 December 2026

That opening block was still 16 s on a first visit, and the page could not even repaint its loading bar during it. About 11 s of it was Godot linking the programs for the flight view it draws behind the menu. Three changes remove most of the wait and spread the rest across frames.

**Background compile on the page.** Godot 4.7.2's Compatibility renderer compiles and links each program synchronously: `ShaderGLES3::_compile_specialization` reads `COMPILE_STATUS` and `LINK_STATUS` straight after each call. The engine therefore cannot use `KHR_parallel_shader_compile` without engine changes. Chrome's GPU process, however, caches linked programs for every WebGL context of a page, in memory and in Incognito too. The cache keys on the shader sources and on the context's enabled extensions. `web/shell.html` therefore links the same programs in a second WebGL 2 context while the game downloads. It enables the extension and polls `COMPLETION_STATUS_KHR` on the oldest link, so the main thread never waits for a compile. Each frame, it hands over programs and collects finished links within 12 ms, and keeps at most 16 links in flight. The context enables exactly the extensions Godot's context enables. A first attempt without that set gave no cache hits.

With a matching record, Godot's link waits before START fell from 10.9 s to 0.35 s (medians). Godot still waits on each shader's compile status: about 1.6 s over 402 compiles, against 1.4 s over 372–388 compiles on `main`.

Without the cap, finished links were collected with no time limit, and submissions outran the GPU process. Single page frames then held for 0.7–1.8 s while about 70 links finished at once, in half of the runs.

**Recording the programs.** The page needs the exact sources ahead of time, so the `web` task (and the Pages workflow) runs `tools/web_shaders.mjs` after exporting. It serves the build, opens it in headless Chrome with SwiftShader, waits for Play, presses START, and records every program Godot linked, into the gzip file `index.shaders.bin` (about 72 KB for 203 programs). The engine generates the same sources on SwiftShader as on the Radeon: a SwiftShader record left no program unmatched on the GPU.

- **Three plays per record.** Which lights reach a ship's hull varies from load to load, and with it the variants drawn. A single play missed up to seven of them.
- **No record while recording.** The recorder serves no record to the page it plays, so that page skips the background compile.
- **Small window.** It plays at 320 × 180, which records the same 203 programs as 1600 × 900. A play takes about 45 s, against 263 s at 1600 × 900.
- **Flight check.** It presses START only once the game reports START can launch, and accepts a play only after the game reports flight.
- **Retries.** At 640 × 360 every SwiftShader frame took about 0.5 s, and in about half the plays the offline save missed the storage bridge's 10 s time limit, which stops the offline server, so the game never flew. At 320 × 180 that still happened in about one play in four, so a play that does not reach or stay in flight is reloaded, up to three attempts. On the Radeon five of five plays flew.
- **Fresh storage.** Plays after the first found the previous play's save, which the game reloads from IndexedDB under the save lock. On the Ubuntu runner that reload missed the time limit in all three attempts of the second play, so the first PR dry run failed. Each play now leaves the page and clears the origin's IndexedDB, local storage and caches first, as on a first visit. Locally, two recordings then needed one retry in six plays, and both recorded the same 203 programs. Earlier recordings pressed START once and never checked; their records matched only because the warm-up draws the same view.
- **Tests.** `tests/web_shader_hook_test.py` runs the page's compile against a fake WebGL context. It checks for no waits, frame budgets and the cap on links in flight, cancellation, malformed records, failures inside a frame, and settling without WebGL, the extension or a record. It also runs the recorder against stand-in browsers that exit, stay silent or are missing.

**Warm-up in frames.** `BrowserWarmup` replaces the single full draw. It hides the flight view and reveals one group of instances sharing their materials per frame, then draws everything once. It also draws one model of each alien kind on the map, because random spawns otherwise decided whether their shaders were covered. It reports `n / N` to the page, and says when it is ready once the offline session's first snapshot has been drawn too, waiting up to 15 s for it. The page offers Play only then. Readiness used to count as soon as the session was not yet local, which happened while the browser was still answering about the save. START could then launch without the offline server's ships, and their shaders compiled in flight.

Revealing several groups per frame, sized from the cost of earlier frames, measured worse. After cheap groups, a batch could include the station model, whose group alone costs about 0.4 s, and frames reached 0.7–0.9 s. One group per frame took 2.9 s for the pass against 2.8 s batched, with a worst frame of about 0.4 s.

**Order of work.** The page waits for the background compile, up to 30 s, before starting the engine, and shows "Compiling shaders n / N" meanwhile. At the limit it stops the compile: every way out (finished, failed, timed out or not possible) schedules no more frames, aborts the record's download, releases the second context and settles, and a malformed record is rejected before any frame. Starting both together measured a longer start-up block in an A/B of three runs each: 5.9–8.3 s against 4.8–5.6 s, with Play shown at about the same time. During the start-up block itself, the page shows "Starting the engine" with a bar that sweeps on the compositor, so it keeps moving while the main thread is busy.

Measurements used Chrome 158 headless on the real GPU (ANGLE Direct3D 11, Ryzen 7 5700U with Radeon graphics), at 1600 × 900. Each run used Incognito with a fresh profile, and runs alternated between release exports of `main` at `95926a0` and this branch, served locally with `python -m http.server`. Frame gaps come from `requestAnimationFrame`. The longest main-thread block is the longest renderer task in the trace, which matched the largest frame gap within 0.15 s in every run. Link waits are Godot's blocking `LINK_STATUS` reads.

| Run | Play shown | Longest main-thread block | Frames over 0.5 s | Godot link waits before START | Worst frame after START | Flight fps |
| --- | ---: | ---: | --- | ---: | ---: | ---: |
| `main` 1 | 17.1 s | 16.29 s | 16.29, 1.36 s | 195 programs, 11.38 s | 126 ms | 57.2 |
| `main` 2 | 17.1 s | 16.45 s | 16.45, 0.69 s | 187 programs, 10.99 s | 124 ms | 60.0 |
| `main` 3 | 17.0 s | 16.27 s | 16.27, 0.67 s | 187 programs, 10.84 s | 131 ms | 59.5 |
| `main` 4 | 16.8 s | 15.97 s | 15.97, 0.72 s | 187 programs, 10.69 s | 119 ms | 60.0 |
| `main` 5 | 17.0 s | 16.25 s | 16.25, 1.36 s | 195 programs, 11.40 s | 124 ms | 60.0 |
| `main` 6 | 16.7 s | 15.86 s | 15.86, 0.79 s | 187 programs, 10.52 s | 123 ms | 58.3 |
| This change 1 | 12.0 s | 4.50 s | 4.50 s | 202 programs, 0.36 s | 114 ms | 59.9 |
| This change 2 | 12.4 s | 4.75 s | 4.75 s | 202 programs, 0.34 s | 121 ms | 60.0 |
| This change 3 | 12.2 s | 4.76 s | 4.76 s | 202 programs, 0.32 s | 102 ms | 60.0 |
| This change 4 | 12.4 s | 4.76 s | 4.76 s | 202 programs, 0.36 s | 124 ms | 60.0 |
| This change 5 | 12.3 s | 4.60 s | 4.60 s | 202 programs, 0.33 s | 112 ms | 59.7 |
| This change 6 | 13.5 s | 5.03 s | 5.03 s | 202 programs, 0.38 s | 113 ms | 59.9 |

Play appeared after a median of 12.3 s instead of 17.0 s. On `main` a further frame of 0.7–1.4 s followed, and the menu was steady after a median of 18.0 s. With this change the menu is steady once Play appears. The longest block fell from 16.3 s to 4.8 s (medians). On `main` the page did not repaint during that block, so its last visible state was a download percentage. After START, the worst frame stayed at 102–124 ms, and flight ran at 60 fps.

The slowest run of this change (6) traced as follows:

- 0.05 s: parsing and evaluating the page, 0.51 s. This is before the page's first frame, so the frame columns above do not include it.
- 0.7–5.2 s: the background compile, at "Compiling shaders", with no frame over 0.3 s.
- 5.21 s: engine start-up in one task, 5.03 s. It covers Godot's `callMain` and its first frame, run from a microtask. Inside it, Godot linked 49 programs, with only 0.13 s of link waits.
- From 10.4 s: the warm-up, with tasks of 0.29, 0.29 and 0.42 s. The largest came at group 30 of 40; a build that logged each group measured the outpost station's group at 0.4 s. Play appeared at 13.5 s.

Remaining limits:

- **Engine start-up block.** It is still about 4.5–5 s. Most of it is engine and main-scene start-up in WebAssembly, plus compile-status waits that the program cache does not remove. Splitting it would mean restructuring `Sector._ready`'s start-up, which this change leaves alone. The animated bar is the mitigation.
- **Coverage.** The record covers the opening map's flight view with the default graphics settings. Other maps, hangar previews of other ships and changed settings still compile on first use, as before.
- **Other browsers.** Firefox and Safari were not measured. Without `KHR_parallel_shader_compile` or `DecompressionStream`, the page skips the background compile and behaves as `main` did, apart from the spread-out warm-up.
- **CI capture.** The Pages workflow records on pull requests without deploying; there a failed recording fails the check. On `main` it is best effort and bounded: a failure warns, drops the record and deploys a page that compiles on first use.

## Current-content results, 14 October 2026

The qualifying runs both completed with exit 0 at `9ece26e1738324ca8bc504fb99b670be13dfb1dd`. [Spread raw data](docs/performance-spread-2026-10-14.json) and [single-map raw data](docs/performance-single-map-2026-10-14.json) retain source SHA-256 hashes, exact invocation, process samples, persistence events, industry inventories and every over-budget callback. The captured dirty status consists of documentation/result archival work. No gameplay source changed between the two measurements.

The only gameplay fix in this branch changes alien orientation to use a local direction, avoiding approximate global point equality on distant maps. The four-map attempt exposed that error; a focused regression check passed before the qualifying runs. Combat tuning, save/protocol schemas and persistence semantics are unchanged.

| Environment | Value |
| --- | --- |
| Host | AMD Ryzen 7 9800X3D, 8 physical cores / 16 logical CPUs; 32 GiB installed RAM, 31.1 GiB visible to Windows |
| Host OS | Windows 11 Home, build 26200 |
| Linux | Ubuntu 24.04.4 LTS under WSL2, kernel 6.6.87.2-microsoft-standard-WSL2 |
| Linux resources | 16 logical CPUs, 15.18 GiB RAM, 4 GiB swap; no swap use in the recorded end-of-run snapshots |
| Engine | Official Godot 4.7.2 editor, ed1daf0bf, Linux x86-64, headless, max FPS 60 |
| Content | Four maps, twenty aliens; rockets/launcher, extras, level-1 Foundries and schema-8 journal; fittings detailed below |
| Topology | One dedicated server plus ten separate headless clients on IPv4 loopback ENet UDP 24683 |
| Filesystem | Source under Windows `/mnt/c`; engine and disposable profiles/saves on Linux ext4 `/dev/sdd` |
| Isolation | Shared desktop; no concurrent game tests/builds during qualifying windows, no CPU pinning, root for local raw capture |
| Release form | Source/editor workload with dedicated-server mode; not the stripped exported VPS runtime |

Each scenario used 15 seconds of warmup and a requested 120 seconds of measurement. The server retained ten pilots throughout. The spread pilot-ticks were exactly 3/3/2/2 on M1–M4 for the whole window. All ten were on M1 in the single-map window. RSS includes instrumentation; two-minute flat RSS does not establish long-session stability.

| Measured server metric | Spread across M1–M4 | Ten on M1 |
| --- | ---: | ---: |
| Godot / system window, seconds | 120.004 / 120.008 | 120.012 / 119.985 |
| External raw-clock window, seconds | 119.979 | 119.998 |
| Ticks / ticks per system second | 7200 / 59.996 | 7201 / 60.016 |
| Session callback, mean / p95 / max ms | 1.171 / 3.430 / 28.443 | 1.168 / 3.289 / 11.328 |
| Engine physics monitor, mean / p95 / max ms | 5.049 / 7.798 / 28.623 | 4.641 / 7.539 / 11.471 |
| Callbacks above 16.667 ms | 1 | 0 |
| CPU, mean / p95 / max, one logical CPU = 100% | 8.28% / 10.98% / 17.92% | 8.73% / 14.02% / 15.98% |
| RSS mean / max / lifetime HWM, MiB | 180.53 / 180.53 / 180.53 | 180.62 / 180.62 / 180.62 |
| Outbound UDP datagrams/s, total | 1972.99 | 3456.06 |
| Outbound IP bytes/s, total | 891,290 | 1,846,197 |
| Capture dropped frames | 0 | 0 |
| Ledger / journal bytes at end | 72,739 / 1,862 | 62,438 / 1,860 |
| Clean shutdown, ms | 5.044 | 3.369 |

The Godot, system and external raw clocks agree closely in these windows. The September 10% clock discrepancy was not reproduced. CPU is server-process utilization, not a percentage of all sixteen logical CPUs. Callback timing excludes outer engine work and most multiplayer polling. The physics monitor refreshes periodically, so its repeated samples are not independent per-tick measurements. Neither metric is rendered FPS or complete engine-frame CPU time.

| Measured persistence operation | Spread count; mean / p95 / max ms | M1 count; mean / p95 / max ms |
| --- | ---: | ---: |
| Combat journal debit | 124; 0.264 / 0.361 / 0.915 | 279; 0.214 / 0.320 / 0.665 |
| All full checkpoints | 72; 2.972 / 4.622 / 5.009 | 60; 2.220 / 3.159 / 3.821 |
| Economy/reward checkpoint | 45; 3.313 / 4.667 / 5.009 | 25; 2.617 / 3.634 / 3.821 |
| Loot checkpoint | 15; 2.493 / 4.488 / 4.488 | 23; 1.914 / 2.558 / 2.710 |
| Extras checkpoint | 10; 2.343 / 3.087 / 3.087 | 10; 1.887 / 3.150 / 3.150 |
| Industry checkpoint | 2; 2.021 / 2.051 / 2.051 | 2; 2.430 / 2.451 / 2.451 |
| Backup replacement | 72; 0.449 / 0.644 / 0.679 | 60; 0.259 / 0.354 / 0.518 |
| Primary replacement | 72; 0.264 / 0.422 / 0.492 | 60; 0.158 / 0.260 / 0.301 |
| Journal replacement | 49; 0.093 / 0.152 / 0.273 | 34; 0.082 / 0.135 / 0.149 |

Checkpoint categories partition the full-checkpoint samples; replacement samples are nested suboperations and must not be added to checkpoint totals. Only two industry events per run were observed, so their p95 equals their maximum. The diagnostic stall below remains evidence of a much larger tail even when a qualifying run's checkpoint maximum is smaller.

| Measured activity | Spread | Ten on M1 |
| --- | ---: | ---: |
| Successful laser volleys | 90 | 213 |
| Damage signals from pilots, including rocket hits | 95 | 256 |
| Kite I / Rook S projectiles launched | 4 / 30 | 23 / 95 |
| Rocket hits | 5 | 43 |
| Alien deaths / distinct killed slots | 45 / 10 | 25 / 5 |
| Alien laser shots | 43 | 53 |
| Collected cargo units | 596 | 645 |
| Ticks with at least two engaged aliens | 7.18% | 6.71% |

All pilots fired lasers and dealt damage. Each Foundry advanced and changed its resource inventory; ten automatic supply checkpoints occurred in each window. Combat was intermittent hunting with normal travel, protection and respawn delays, not continuous maximum weapon throughput. The different fittings and difficulty prevent attributing all timing differences to map partitioning.

Per-client outbound traffic below is measured across the capture window. Bytes/s means IP bytes including IPv4/UDP headers; raw files also retain UDP payload bytes/s. M1 means the home map, not the internal zero-based map identifier.

| Pilot | Spread map | Spread packets/s | Spread bytes/s | Ten-on-M1 packets/s | Ten-on-M1 bytes/s |
| --- | --- | ---: | ---: | ---: | ---: |
| pilot0 | M1 | 205.07 | 94,273 | 349.38 | 186,695 |
| pilot1 | M2 | 205.42 | 94,580 | 343.16 | 183,280 |
| pilot2 | M3 | 185.37 | 81,196 | 339.66 | 181,373 |
| pilot3 | M4 | 185.75 | 81,292 | 346.20 | 184,954 |
| pilot4 | M1 | 205.03 | 94,285 | 349.43 | 186,691 |
| pilot5 | M2 | 205.01 | 94,426 | 349.16 | 186,589 |
| pilot6 | M3 | 185.45 | 81,216 | 343.06 | 183,231 |
| pilot7 | M4 | 185.75 | 81,288 | 343.54 | 183,467 |
| pilot8 | M1 | 205.08 | 94,328 | 346.23 | 184,951 |
| pilot9 | M2 | 205.06 | 94,404 | 346.24 | 184,966 |

### Inferred snapshot load

With network schema 16 and earlier, before batched snapshots, at exactly 20 Hz, the RPC loops implied `20 × [sum(n_map²) + 5 × 10 + 2 × 10]` calls/s for player snapshots, five local aliens per pilot, ammo and boost. That gives **1,920 RPC calls/s** at 3/3/2/2 and **3,400 RPC calls/s** with all ten on M1. This is a code-derived estimate. Measured UDP datagrams above include additional events, acknowledgements and fragmentation, and may also reflect RPC coalescing. The ten-on-M1 measurement tests the user's approximate 3,400 packets/s estimate; it does not turn the RPC formula into a wire-level count. Internet/Tailscale bytes and VPS capacity remain unmeasured.

## Reproduce

Use a Linux x86-64 checkout with Python 3, curl and the pinned Godot editor. Packet capture requires root or `CAP_NET_RAW`. After setup, run both scenarios sequentially:

```sh
bash tools/server.sh setup
sudo python3 tools/benchmark_server.py --scenario spread --seconds 120 --warmup 15 --output /var/tmp/dorbit-spread-01
sudo python3 tools/benchmark_server.py --scenario single-map --seconds 120 --warmup 15 --output /var/tmp/dorbit-single-01
python3 tests/benchmark_server_test.py
```

For a Windows-owned Git worktree under WSL2, run from PowerShell:

```powershell
wsl -d Ubuntu -u root -e python3 /mnt/c/path/to/Dorbit/tools/benchmark_server.py --engine /home/USER/dorbit-tools/godot --git git.exe --scenario spread --seconds 120 --warmup 15 --output /home/USER/dorbit-runs/spread-01
```

Change the paths to your checkout and engine. Copy the pinned editor to Linux storage and make it executable first. Repeat with `--scenario single-map` and a new output directory. Add `--map 3` to put all ten single-map pilots on M4; `--map` takes a zero-based map and defaults to M1. `git.exe` handles Windows paths in the worktree's `.git` file. Use default `git` in a Linux-owned checkout. Use a Linux-native output directory to measure Linux save I/O. UDP port 24683 must be free; `DORBIT_TEST_PORT_OFFSET` can isolate another port. Run one benchmark at a time and avoid tests or builds alongside measurement. Never use live saves or run alongside the live VPS service without operator approval.

The runner imports the project, starts one server process, then ten independent client processes. It waits up to 30 seconds for all pilots, warms up for 15 engine seconds and measures 120 seconds by default. `--seconds` must be at least 30 and `--warmup` at least 1. Use at least 60 seconds to include a real UTC industry boundary. It enforces a completion timeout and cleans up only its own processes. Each process has its own `XDG_DATA_HOME` under the run directory. Logs, CPU/RSS samples, source hashes, environment, activity, traffic and timings remain there. A nonzero exit means checks failed; those measurements are diagnostic only. Successful runs close the disposable store cleanly and record shutdown timing.

## What runs

`tests/server_workload.gd` extends the existing ENet test fixture in `tests/network_test.gd`, also used by `tests/dedicated_server_test.gd`. Each process creates one sector with the same multiplayer root path and its own physics world. The dedicated sector contains no local pilot or render meshes. A physics-frame callback calls its existing `Sector._physics_process` at nominal 60 Hz. The benchmark does not accelerate ticks or override gameplay rules during measurement.

Each client receives normal roster, health, reward, snapshot and effect RPCs. At nominal 20 Hz it sends normal flight and fire intent using replicated positions and life/encounter identifiers. Pilots orbit about 65 m from their assigned living alien, steer toward loot within 100 m, and retreat toward the closest protected gate while their target is unavailable. Single-rocket requests occur every 2.1 seconds; launcher load/fire requests every 6.2 seconds. Rejected requests retain ordinary validation. Boost flight is off. All twenty aliens retain normal collision, targeting, damage, death and respawn delays, including populations on empty maps.

Before warmup, the fixture equips ten Longspan hulls with ten Ward VI shields, five Vector VI engines, Rook II, Junction Slot Expander, Quartermaster Ammo Controller, Regulator Boost Controller, Mender II and Watchdog Repair Controller. The spread scenario and single-map runs away from M1 fit fifteen Tern IV lasers with Pulse III; the M1 single-map scenario fits four Tern I lasers with Pulse I so home-map aliens survive long enough for both pilots and rockets to contribute. Each starts with 10 million disposable credits, 1,000 Kite I rockets, 1,000 Rook S rockets and ten Jadesteel. CPUs are enabled; the ammo CPU buys the scenario's laser type. Initial map placement is a fixture teleport before warmup, followed by the normal map-change announcement. Immediately before measurement, selected ammo is set to 990 and checkpointed outside the window to exercise automatic resupply. No forced damage, accelerated industry clock or shortened cooldowns run during measurement. Starter level-1 Foundries advance at real UTC minute boundaries. This is an upgraded hunting workload, not starter progression or continuous combat by all twenty aliens. Because fittings and encounter difficulty differ, the scenarios are not a controlled test of map partitioning alone.

The drivers replace human input and the normal client prediction loop. They still instantiate client scenes and receive effect RPCs, but `--headless` uses dummy rendering and the workload sets combat effects to Off on those clients. Client CPU and memory are excluded from server measurements, although all eleven processes compete for the same machine. This is a server load test, not rendered-client performance validation. The earlier effects-enabled spread run exposed a cosmetic `RocketEffect.look_at` precision error on M4; that presentation issue remains uncorrected and is outside these effects-Off measurements.

Checks require ten pilots to remain; each moves over 100 m, fires lasers and damages an alien. Aliens must fire and die with overlapping encounters; single rockets and launcher must launch, rockets hit, pickups add cargo, industry checkpoint and change every lab's inventory, and extras commit supplies. Map membership is checked across the window. Distance includes rescue teleports; pickup units are positive cargo deltas. Results retain per-peer and per-alien activity, map pilot-ticks and industry inventories. Spawn locations and timing vary between runs.

## Measurement definitions

- CPU is Linux `/proc/PID/stat` user plus system CPU time divided by `CLOCK_MONOTONIC_RAW` elapsed time. 100% means one logical CPU fully occupied. Samples occur about once per second. September runs instead used monotonic time.
- RSS is `/proc/PID/status` resident memory in MiB. HWM is the process lifetime resident high-water mark, including startup and warmup. RSS includes engine and benchmark instrumentation allocations. It is not Godot's allocator-only memory counter.
- Session tick time wraps the server's existing physics callback with `Time.get_ticks_usec`. It includes flight, combat and periodic snapshot construction/sending. It excludes outer engine work and most multiplayer polling. The separate living-alien distribution selects ticks where the alien was alive before the callback, including the killing tick.
- Optional phase timers in `FlightSession` and `SessionCombat` record industry, flight, combat, snapshots and combat subpasses. They are disabled in normal sessions. Over-budget callback records retain the phases for that exact tick. These are elapsed times and can include OS scheduling pauses; a long phase alone does not establish its CPU cost.
- Tick interval uses the same Godot clock between callback starts. Catch-up ticks and scheduling jitter can affect it. `ticks_per_second` uses Godot elapsed time; `ticks_per_system_second` uses system Unix time over the same measurement window. The external sampler records both Linux monotonic and monotonic-raw clocks as another clock comparison. None of these rates are rendered FPS.
- Engine physics time is Godot's `Performance.TIME_PHYSICS_PROCESS`, read each tick. This monitor refreshes periodically, so repeated values are not independent per-tick timings. Its percentiles describe the sampled monitor values.

- Outbound traffic is actual IPv4 UDP datagrams captured on loopback with `AF_PACKET`, filtered by server source port and pilot destination port. Only the outgoing copy counts. Traffic includes ENet control/acknowledgements, gameplay RPCs and reliable fragmentation. IP bytes include IPv4/UDP headers; UDP payload bytes include ENet/Godot overhead. Neither includes Ethernet, Tailscale or internet overhead. ENet combines RPCs into datagrams, so RPC counts differ from packet counts. Dropped-frame captures fail validation.
- The server also records ENet host outbound bytes and packets, reset after warmup and read when measurement ends. They need no packet capture and include ENet retransmissions and fragmentation, but exclude IP/UDP headers. They cover the Godot measurement window and can cross-check the captured UDP payload.
- The test-only `benchmark_store.gd` adapter times unchanged `PilotStore.commit_combat` and `persist` calls. Journal timing includes debit validation, flush and verification. Checkpoints include serialization, backup, primary replacement and journal compaction, categorized as industry, loot, extras or economy. Economy includes rewards. Start timestamps permit comparison with callback stalls. Rocket-request persistence occurs in multiplayer polling and may fall outside the physics callback. Shutdown timing covers disconnect, boost flush and store close.

Percentiles use nearest rank. The server window excludes warmup. External samples and packet counter boundaries detect JSON markers with 0.1-second polling. Result serialization and scheduling can extend the external window; its raw-clock duration is recorded. Instrumentation, timing arrays and persistence events contribute memory and runtime overhead. There is no baseline subtraction. Compare system Unix and monotonic clocks before interpreting rates. The historical clock discrepancy below applies to those runs.

## Checks and attempts on 14 October

The two qualifying runs used the same engine and benchmark revision, sequentially. Both passed the workload activity checks, clean shutdown, all server/client log error checks and zero-drop packet capture. Startup collinear-up-vector warnings from alien patrol orientation still occurred; they were warnings, not failed calls in these runs.

| Run directory under `/home/linuxmossi/dorbit-benchmark-runs/` | Requested measurement | Outcome |
| --- | ---: | --- |
| `smoke-single-01` | 60 s | Startup failed before measurement because fixture rocket IDs were invalid; corrected and validation added |
| `smoke-single-02` | 60 s | Failed pilot/combat/rocket activity checks; capture also dropped two frames |
| `smoke-single-03` | 60 s | Passed the earlier fixture's activity, logs and capture checks; used for harness validation, not the final tables |
| `spread-01` | 120 s | Failed map membership after rescues; also exposed distant-map alien orientation error |
| `spread-02` | 120 s | Failed map membership before the window; retained diagnostic checkpoint stall |
| `spread-03` | 120 s | Passed activity/map/capture checks; runner rejected a client cosmetic rocket look-at error |
| `spread-04` | 120 s | Qualified; current spread tables and raw artifact |
| `single-map-01` | 120 s | Qualified; current M1 tables and raw artifact |
| `single-m4-01` | 120 s | 15 October validation of `--map 3` and ENet host counters from an uncommitted tree; passed all checks with ten pilots on M4. ENet bytes/packets matched captured UDP payload/datagrams within 0.05%. Not used in the tables |

Linux checks run with the same Godot executable passed: `tests/dedicated_server_test.gd` 44 assertions, `tests/connected_maps_test.gd` 440 assertions, `tests/combat_journal_test.gd` 34 assertions, and `tests/benchmark_server_test.py` three Python tests. Headless asset import, workload parse checks, Python compilation, JSON/source-hash validation, local document-link checks and `git diff --check` were also completed. The packet accounting tests are included in the Linux check suite.

VPS SSH used `BatchMode=yes` and an eight-second connection timeout to `dorbit-vps`; connection failed before any remote command ran. No service restart, production connection, deployment or save access occurred. Full Windows/Linux correctness suites, an exported-runtime performance run, rendered clients, injected internet conditions and longer sessions were not run. The VPS and isolated bare-metal Linux measurements could not be collected in this session. Local logs and disposable test saves remain in the run directories; public JSONs contain measurement summaries, not the pilot ledger or its credential verifiers.

## Diagnostic checkpoint stall

The [19 October checkpoint follow-up](docs/checkpoint-tail-latency.md) adds optional
replacement substep tracing, simultaneous resupply evidence and a checked report
tool. Its Linux capture is blocked by the local environment; it provides no new
performance measurement or claim that this historical risk is solved.

An earlier 120-second four-map attempt at `56be979` failed the intended map-membership check because a frontier pilot was rescued to M1 before measurement. Its [diagnostic raw result](docs/performance-diagnostic-spread-2026-10-14.json) is retained separately and is not a qualifying 3/3/2/2 capacity result. It captured a real synchronous save stall on the same WSL ext4 filesystem:

| Correlated operation | Duration |
| --- | ---: |
| Physics callback starting at Godot 153,324,068 µs | 102.784 ms |
| Loot/boost-flush phase in that callback | 102.431 ms |
| Loot checkpoint starting at 153,325,074 µs | 101.604 ms |
| Maximum backup replacement in this run | 99.535 ms |
| Checkpoint p95 over 103 commits | 3.513 ms |
| Maximum primary / journal replacement | 0.504 / 0.204 ms |

The callback exceeded the 16.7 ms budget by 6.2 times. The checkpoint occupied almost the entire callback; ordinary snapshot work did not run in that tick. Timings localize the delay to the backup replacement call, which includes write, flush, readback, close and rename. They do not distinguish slow storage from a scheduling pause during that call. No VPS conclusion follows from this WSL observation.

The 20 October mitigation combines simultaneous extras supply changes into one
verified full checkpoint per combat pass. Pilot timers, rescue and repair run
first; all due supplies are prepared on copies, committed together, then applied
before any pilot fires. Ammo, credits, cargo, boosts, stats and owner notifications
remain behind that durability boundary. Full checkpoints invalidate the shared
journal integrity check, so later ammo/boost debits verify the new snapshot/journal
pair. Loot collection already batches and runs afterward against committed cargo.
Pending contract payouts now also share one checkpoint before supplies and firing;
kill rewards retain their immediate commit-before-publication ordering.

This removes repeated extras backup/primary replacements within a pass, but cannot
eliminate a slow individual replacement. No before/after Linux capture was measured:
this Windows host has no installed WSL distribution. Historical timings above
predate batching. Follow up with isolated Linux source and exported-runtime
captures; any VPS measurement requires explicit operator approval. No live VPS or
production saves were accessed. See the [checkpoint follow-up](docs/checkpoint-tail-latency.md)
for reproduction and correctness coverage.

The qualifying spread run also exceeded the tick budget without persistence. Its callback at Godot 129,023,480 µs took 28.443 ms, of which snapshot work took 27.531 ms; no timed save overlapped it. Snapshot p95 was 2.657 ms across all ticks, including ticks without a snapshot. Elapsed timing cannot separate snapshot CPU work, UDP-send delay and OS preemption. The smallest serialization change to test next is to build each alien's packed state once per snapshot and reuse it for viewers on that map. At 3/3/2/2, this would reduce `pack_alien` calls from 50 to 20 per snapshot while preserving the existing RPC format and owner packets. This is a candidate optimization, not a measured speedup or a guarantee that the outlier disappears. Profile construction and send time separately before pursuing broader packet batching.

## Historical baselines, September 2026

The sections below preserve the measurements and validation claims from their original revisions. Their workloads predate connected maps, rockets, industry, extras and the combat journal. Commands and source hashes here describe those revisions; the current runner above has a different workload.

### Single-alien results, 12 September 2026

Measured on 12 September 2026, from an independent Windows-owned worktree based on `origin/codex/dedicated-server` at `236f52437426b38a363acf608d51d20401c65b1b`. The committed [raw results](docs/performance-results.json) include the exact workload source hashes, environment and process samples. The captured dirty status records the benchmark files being developed on that base.

| Environment | Value |
| --- | --- |
| Host | Intel Core i7-13800H, 14 physical cores, 20 logical CPUs, about 64 GiB RAM |
| Host OS | Windows 11 Enterprise, build 26200 |
| Linux | Ubuntu 24.04.2 LTS, WSL2 kernel 5.15.167.4 |
| Linux resources | 20 logical CPUs visible, 31.2 GiB RAM, 8 GiB swap, no observed swap use |
| Engine | Official Godot 4.7.2 editor, `ed1daf0bf`, Linux x86-64, headless, max FPS 60 |
| Topology | One server plus ten clients in the same WSL instance, IPv4 loopback ENet UDP |
| Filesystem | Windows D: drive mounted at `/mnt/d`; source run, not an exported release server |
| Other activity | Normal Windows desktop and development tools remained running; no concurrent game tests/builds, CPU pinning or isolated host |

The completed smoke run and initial two-minute run passed the activity checks. The final two-minute run adds living-alien timing and clock comparison instrumentation; its measurements are reported below.

| Final run measurement | Result |
| --- | --- |
| Measurement window | 120.011 Godot seconds; 119.798 system Unix seconds |
| External sample window | 132.518 monotonic seconds; 120.471 monotonic-raw seconds |
| Server CPU, one logical CPU = 100% | Mean 3.49%; p95 4.98%; max 5.97%, using monotonic time |
| Server resident memory | Mean 110.55 MiB; sampled max and lifetime HWM 111.50 MiB |
| Simulation ticks | 7,201; 60.003 per Godot second; 60.109 per system Unix second |
| Session callback | Mean 0.399 ms; p95 1.120 ms; p99 1.641 ms; max 2.755 ms |
| Living-alien callbacks | 279 samples; mean 0.606 ms; p95 1.554 ms; p99 2.554 ms; max 2.755 ms |
| Callback interval, Godot clock | Mean 16.665 ms; p95 17.615 ms; p99 18.115 ms; max 19.217 ms |
| Engine physics monitor | Mean 1.603 ms; p95 2.372 ms; max 2.897 ms |
| Activity | Minimum roster 10; each pilot travelled 2,126 to 2,183 m and landed 9 to 18 hits |
| Combat | 153 player hits, 9 alien deaths, 9 alien shots; alien alive for 3.87% of ticks |

The clock discrepancy matters. Linux monotonic time advanced approximately 10% faster than monotonic-raw in both the workload and a separate two-second probe. In the final run, system Unix time was much closer to Godot elapsed time. Dividing the tick count by the slightly broader external monotonic window gives approximately 54.3 ticks/s. The same CPU-time delta divided by monotonic-raw time would give approximately 10% higher CPU utilization. These observations do not establish which clock matches physical elapsed time on this host, and the underlying cause was not investigated further. Do not interpret the nominal 60 Hz result as a validated wall-clock cadence or compare these timings directly with results from a different clock environment.

The benchmark and all ten client logs were free of Godot errors. The runner retained logs and intermediate data under `build/performance-run-2`; `docs/performance-results.json` preserves the final measurements and environment for review. `bash tools/server.sh check` passed all 43 dedicated-server checks. Python syntax, result JSON and source-hash checks passed. The runner rejected an invalid duration and an existing output directory before launching processes.

### Limits of the single-alien baseline

Ten pilots rapidly kill the current single alien, followed by its normal respawn delay. Whole-window averages therefore describe movement, replication and brief combat bursts. The living-alien timing distribution helps expose those bursts, but this is not sustained combat with many aliens.

These short local runs cannot establish VPS sizing, long-term memory stability, internet behavior, or performance for ten rendered Windows clients. No latency, loss or bandwidth constraints are injected. The host differs from the game's Ryzen 7 5800X reference PC. A separate rendered measurement on reference hardware at 1440p and a representative multi-machine encounter are still needed.

No optimizations are implemented here. Before changing code, profile snapshot serialization and replication separately from movement and combat, and compare a dedicated machine against this shared WSL host. If a future approved encounter adds more aliens, rerun with that content and sustained combat before choosing a server capacity target. The current results alone do not identify a production bottleneck.

### Five-alien results, 13 September 2026

The updated workload assigns two pilots to each of two Scouts, two Sentinels and one Heavy. Raw measurements and source hashes are in [alien-performance-results.json](docs/alien-performance-results.json). The host is the same i7-13800H Windows laptop and Ubuntu WSL2 environment as the baseline. This run uses the current persistent credit ledger and the normal per-type respawn delays.

| Measurement | Result |
| --- | --- |
| Window | 120.011 Godot seconds; 120.096 system seconds |
| Server callback | Mean 0.427 ms; p95 1.116 ms; p99 1.522 ms; max 10.745 ms |
| Server CPU, one core = 100% | Mean 3.44%; p95 4.98%; max 6.97%, using Linux monotonic time |
| Server RSS | Mean 114.74 MiB; max and lifetime HWM 115.94 MiB |
| Simulation | 7,201 ticks; 59.96 per system second |
| Activity | All ten pilots landed 39 to 114 hits; all five slots died and respawned |
| Combat | 611 player hits; 176 alien shots; 40 alien deaths |
| Overlap | At least two engaged living aliens on 31.44% of ticks; at least one living alien on 63.67% |

The WSL clock discrepancy persists: the external window was 130.217 monotonic seconds and 120.198 monotonic-raw seconds. CPU percentages use the former, so they understate utilization relative to the raw clock. Callback durations and simulation rate are separate measurements, not rendered FPS. These results do not establish VPS capacity or internet performance.

The executable on the Windows-mounted drive initially exceeded the runner's startup deadline. The completed run used the same Godot 4.7.2 executable copied to Linux storage, selected with the new optional --engine argument. The source project remained in the Windows worktree. The failed startup attempt produced no measurement.

#### Rendered client inspection

A separate Windows run uses tests/alien_sector_playthrough.gd for one visible client, plus nine headless tests/server_workload.gd clients and one headless dedicated workload server. All use port 24683, one shared new output directory, --seconds=60 and --warmup=15. Start the server with --role=server, then clients with --role=client and distinct --index=0 through --index=9. The rendered script replaces the workload script only for index 0; omit --headless on that process. Stop the owned processes after rendered-client.json and rendered-sector.png appear. This retains the ordinary server combat and replication but drives input automatically.

The rendered viewport is 1440 by 900 with 4x MSAA, GL Compatibility and default VSync. The GPU is NVIDIA RTX A500 Laptop GPU. This is not the Ryzen/Radeon reference hardware or a 1440p target validation. All eleven processes share the laptop. Godot viewport images were inspected directly because the native computer-use helper failed to connect after retries. A separate frozen lineup confirmed Scout, Sentinel and Heavy placeholder shapes, colors and markers; it is visual inspection, not gameplay or performance evidence.

The final rendered run averaged 60.04 FPS over 60.061 wall-clock seconds, with frame intervals of 17.405 ms at p95, 18.050 ms at p99 and 79.298 ms maximum. Frame intervals use Time.get_ticks_usec rather than Godot's supplied delta, which was fixed in the initial run. Sampling includes fixture overhead and one mid-run screenshot. Default VSync limits this result; the maximum shows that occasional stalls still occurred. The renderer consumes current alien and remote-pilot snapshots and receives ordinary laser effects. [Raw rendered results](docs/alien-rendered-results.json) also preserve the separate Windows server timings from this run. They are not the Linux server measurements above. All ten pilots hit aliens and all five slots died in the rendered run.

Departure and combat captures showed the current sector's alien markers, selected-target health, returning state and weapon effects. Crowded off-screen teammate labels can overlap. Provisional combat tuning still needs human starter-ship and upgraded/group playtesting. No internet latency or packet loss was injected.

### Validation for the alien slice

Godot 4.7.2 passed 265 checks across the new alien-sector suite and existing network, shared-combat, dedicated-server, pilot-persistence, offline encounter and connection-menu suites. The 54 new checks include independent live fire, separate contributions, equal rewards including rescue eligibility, stale/unknown target rejection, ordinary and blocked returns, death and empty-sector respawns, late joins, reordered snapshots, Tab cycling and ray selection. The Linux runner and rendered workload both enforce activity checks. The full Windows check command also passed the starter hunt-and-repair replay. The new 54-check suite passed on Linux. Source import, Windows release export, Python syntax and git diff checks passed.

The optional legacy two-process listen-host replay timed out before the two processes joined on this host. Its Scout steering and reward expectations were updated, but that end-to-end replay and the manual two-client Windows-to-Linux replay remain unverified. The required Windows check command, new real-ENet suites and separate-process dedicated workloads passed.
