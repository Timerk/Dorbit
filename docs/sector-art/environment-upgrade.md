# Blender environment pass

The three asteroid families share a triplanar stone bake with dark basalt,
lighter regolith and narrow mineral seams. Local weathering, fractures and
different profile and size distributions give the belt depth. Playable rocks still follow the original
collider sizes and positions. The outer belts use separately built low-detail
meshes in the original three instanced batches. The derelict freighter has an
asymmetric radiator silhouette, seam and grime detail over its painted armor,
and recessed emergency lights. The reconstruction area has
a Blender-built cargo gantry with navigation lamps.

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

The colony planet uses the same linear-space earthshine in both renderers.
The matched captures show faint terrain and cloud detail, visible city lights
and a continuous atmospheric rim through the terminator. The nearby sky
measured the same before and after within each renderer.

To reproduce the views, run the gallery with a disposable profile.

```powershell
$env:APPDATA = Join-Path $PWD 'build/env-art-profile'
rtk proxy .tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/visual_gallery.gd -- --gallery-tag=review --gallery-environment
```

Editable Blender scenes, review renders and full-size Godot captures are in
`art/environment-upgrade/README.md` in the local art archive.

## Asset budgets

| Asset | Geometry and material budget |
| --- | --- |
| Foreground asteroids | 4,800 triangles and one surface per model, with Godot import LODs |
| Belt asteroids | 320 triangles per model, 480 instances in three batches per map |
| Derelict freighter | 4,768 triangles and two surfaces |
| Supply gantry | 1,648 triangles and two surfaces |

The eight GLBs and four 512 px material maps total 2.14 MB of source data.
They replace 5.59 MB of older meshes and textures. The four maps use VRAM
compression and mipmaps. The planet and nebula source textures stay at
1774 × 887 and the radiance cubemap stays at 512 px.
