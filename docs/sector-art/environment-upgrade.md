# Blender environment pass

The three asteroid families share a triplanar stone bake with dark basalt,
lighter regolith and narrow mineral seams. Local weathering, fractures and
different profile and size distributions give the belt depth. Playable rocks still follow the original
collider sizes and positions. The outer belts use separately built low-detail
meshes in the original three instanced batches. The derelict freighter has an
asymmetric radiator silhouette, seam and grime detail over its painted armor,
and recessed emergency lights. The reconstruction area has
a Blender-built cargo gantry with enclosed service towers, a suspended trolley,
weathered paint, diagonal safety markings, and recessed navigation and work lamps.
Broken deck sections and smaller fragments form a loose belt around the colony.

The planet shader retains the existing bombardment and extraction landmarks,
then adds offset cloud shadows, ocean glint, surviving settlement lights
and a brighter scattering rim with a warm terminator. Korrath Bastion
has volcanic fissures. The Outer Patrol and Sylith Hollow have planetary dust
rings. The sky uses the existing panorama for broad gas shapes and isolates fine
detail near emission fronts and dust lanes. Clustered stars and distant galaxies
preserve the open space between clouds.

The visual review used broad, soft haze and sparse bright edges from the
[Elite Dangerous nebula gallery](https://justabout.com/elite-dangerous/38673/the-best-elite-dangerous-screenshots-nebulae)
and restrained metallic highlights and small running lights from
[Star Citizen's Crusader screenshot set](https://robertsspaceindustries.com/community-hub/post/corvette-cruisin-over-crusader-clouds-qZHyjXnyyVHvr).

## Rendered comparisons

The gallery freezes the flight camera for matching Windows Compatibility views.
The integration comparison shows the inherited colony terrain filtered at close
range and the sky seam corrected at the panorama's longitude wrap. Foreground
and belt rocks both use the shared normal and packed mineral maps.

- [Asteroid close-up](environment-asteroid.webp)
- [Outer Patrol planet, rings and sky](environment-outer-patrol.webp)
- [Debris Fields freighter](environment-derelict.webp)
- [Colony terrain and sun-side sky detail](environment-integration-detail.webp)
- [Colony night side before and after in Compatibility and Forward+](environment-planet-night-parity.webp)
- [Colony terminator with settlement lights off and on](environment-colony-terminator.webp)
- [Cloud and city detail from matched 4K crops](environment-colony-4k-detail.webp)
- [Outpost 01 colony and orbital wreckage in Compatibility and Forward+](environment-outpost-belt.webp)
- [Supply gantry in Compatibility and Forward+](environment-supply-gantry.webp)

Outpost 01's sun lights the sky, scenery, and planets from the same
direction. From the spawn camera, 26% of the projected colony disk lies
past the twilight band where city lights begin to appear. The station
obscures much of the planet at launch, so the 2560 × 1440 gallery also
includes an unobstructed departure view and a centered lights-off and
lights-on comparison. The centered spherical disk measures 684 by 684 pixels.

The colony's surface and atmosphere use dimmer reflected light at night.
Shorelines and inland corridors guide the density of small, rounded light
clusters. The clusters fade into a faint glow at distance and across the
shadowed half of twilight. Smooth cloud octaves add wisps without sharpening
the baked surface. The colony uses high-quality VRAM compression, linear
mip sampling and longitude gradients that keep the mip level consistent
across the seam. The gantry's wider, staggered panel seams and chipped
edges use matching albedo and roughness maps.

To reproduce the views, run the gallery with a disposable profile.

```powershell
$env:APPDATA = Join-Path $PWD 'build/env-art-profile'
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/visual_gallery.gd -- --gallery-tag=review --gallery-environment
$env:APPDATA = Join-Path $PWD 'build/env-art-outpost-gl'
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --rendering-method gl_compatibility --script res://tests/visual_gallery.gd -- --gallery-tag=compat --gallery-outpost
$env:APPDATA = Join-Path $PWD 'build/env-art-outpost-vk'
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --rendering-method forward_plus --rendering-driver vulkan --script res://tests/visual_gallery.gd -- --gallery-tag=forward --gallery-outpost
```

Use `--gallery-outpost-4k` in place of `--gallery-outpost` for the
3840 × 2160 captures.

Editable Blender scenes, review renders and full-size Godot captures are in
`art/environment-upgrade/README.md` in the local art archive.

## Asset budgets

| Asset | Geometry and material budget |
| --- | --- |
| Foreground asteroids | 4,800 triangles and one surface per model, with Godot import LODs |
| Belt asteroids | 320 triangles per model, 480 instances in three batches per map |
| Derelict freighter | 4,768 triangles and two surfaces |
| Supply gantry | 3,200 triangles and four surfaces |

The eight GLBs and six 512 px material maps total 2.68 MB of source data.
They replace 5.59 MB of older meshes and textures. The six maps use VRAM
compression and mipmaps. The planet and nebula source textures stay at
1774 × 887 and the radiance cubemap stays at 512 px.
