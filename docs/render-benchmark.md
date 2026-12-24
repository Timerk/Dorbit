# Run the render benchmark on your PC

Dorbit aims for 60 FPS at 2560 x 1440 on an AMD Radeon RX 7600, but nobody has
measured it on that card yet. If you have one, this takes about 15 minutes, most of it
downloading. Results from other graphics cards help too.

The benchmark flies a fixed loop past the station with lasers, explosions and an alien,
once for each graphics preset. It uses a temporary profile, so it neither reads nor
changes your settings, bindings or pilot, and it does not send anything.

## Before you start

- Windows 10 or 11, [Git](https://git-scm.com/downloads/win) and
  [Python 3](https://www.python.org/downloads/) (tick "Add python.exe to PATH").
- About 3 GB of free space.
- A current graphics driver. Plug in a laptop and choose its performance power plan.
- Close games, browsers, video, recording and overlays. Turn off driver features that
  change frame rates: Radeon Chill, frame limits, Anti-Lag, Fluid Motion Frames and
  upscaling, or their NVIDIA equivalents.

## Run it

Open PowerShell and paste these lines:

```powershell
git clone --depth 1 https://github.com/Timerk/Dorbit.git
cd Dorbit
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 setup
powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 import
```

`setup` downloads the pinned Godot editor and `import` prepares the art. Then paste this
in the same window. The profile settings last only until you close it:

```powershell
$env:APPDATA = "$env:TEMP\dorbit-benchmark"
New-Item -ItemType Directory -Force $env:APPDATA | Out-Null
$godot = "$env:LOCALAPPDATA\Programs\Godot\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe"
$bench = '--path', '.', '--audio-driver', 'Dummy', '--script', 'res://tests/render_benchmark.gd'
& $godot @bench '++' --bench-size=2560x1440 --bench-seconds=20
```

Leave the mouse and keyboard alone while the window is open. A run takes three to five
minutes. **Run the last line again and keep the second result**: the first run also
compiles shaders. To cover the other renderer, repeat it twice as:

```powershell
& $godot --rendering-method gl_compatibility @bench '++' --bench-size=2560x1440 --bench-seconds=20
```

The first printed line names the resolution. If it is not 2560x1440, for example because your
screen is smaller, use `--bench-size=1600x900 --bench-pixels=2560x1440` instead. That draws
the 3D view at 1440p inside a smaller window, and is a little slower than a real 1440p screen.

## Send the result

Send these to the person who asked, or attach them to a GitHub issue:

- `build\validation\render-benchmark-cinematic.json`, and `-compatibility.json` if you ran it.
- Your RAM size, graphics driver version, and whether the card is overclocked or a laptop model.
- The version you tested, from `git rev-parse --short HEAD`.

The files hold your processor and graphics card names, the resolution and the frame times.
They contain no user name, path or address.

## Read it

`avg_fps` is the average. `p95_ms` and `p99_ms` are the frame times that 95% and 99% of
frames stay under; 60 FPS needs 16.7 ms. A preset meets the target when both `avg_fps` is
above 60 and `p95_ms` is below 16.7 at 2560x1440. High is the preset the game picks
for an RX 7600, so that row decides whether the target holds. Differences of a few percent between
runs are normal. This measures one repeatable scene, not a session with ten players.

Maintainers: add new results to [PERFORMANCE.md](../PERFORMANCE.md) with the date, commit,
driver and both renderers, and update the RX 7600 notes in [GAME_PLAN.md](../GAME_PLAN.md).
Remove `%TEMP%\dorbit-benchmark` and the `Dorbit` folder when you are finished.
