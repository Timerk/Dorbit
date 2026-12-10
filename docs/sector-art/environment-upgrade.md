# Blender environment pass

The three asteroid families share a triplanar stone bake, with iron, copper,
slate and other tints set per map. Playable rocks still follow the original
collider sizes and positions. The outer belts use separately built low-detail
meshes in the original three instanced batches. The derelict freighter has an
asymmetric radiator silhouette and loose panels. The reconstruction area has
a Blender-built cargo gantry with navigation lamps.

The planet shader retains the existing bombardment and extraction landmarks,
then adds clouds, ocean glint and a more defined atmosphere. Korrath Bastion
has volcanic fissures. The Outer Patrol and Sylith Hollow have planetary dust
rings. The sky adds filament detail, dark dust lanes, clustered stars and
distant galaxies at screen resolution.

## Rendered comparisons

The gallery freezes the flight camera for matching Windows Compatibility views.

- [Asteroid close-up](environment-asteroid.webp)
- [Outer Patrol planet, rings and sky](environment-outer-patrol.webp)
- [Debris Fields freighter](environment-derelict.webp)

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
| Derelict freighter | 3,620 triangles and two surfaces |
| Supply gantry | 1,648 triangles and two surfaces |

The eight GLBs and three 512 px stone maps total 1.71 MB of source data.
They replace 5.59 MB of older meshes and textures, including a separate belt
albedo. The three stone maps use VRAM compression and mipmaps. The planet and
nebula source textures stay at 1774 × 887 and the radiance cubemap stays at 512 px.
