# Dorbit · Map One flight trial

Fly the Waymark through M1 / Outpost 01 in Unreal Engine 5.9. This local Windows prototype uses the starting state of the sector. The launch pad, Twin Tidal Docks, hunting lane, Outer Patrol gate, survey sites and Aegis Array share the Godot map's coordinates. The Godot project ignores this directory.

The [migration plan](MIGRATION.md) tracks the full port. The Windows build
can now fly solo or join a dedicated Linux flight server. The solo trial
includes the Sentinel encounter. Connected sessions cover movement only.

## Standalone Windows build

Run the [first setup](#first-setup) once on the build PC, then use PowerShell
from the repository root.

```powershell
py -3 Unreal/trial.py package
py -3 Unreal/trial.py check-package
.\build\ue59\standalone\Windows\Dorbit.exe
```

Copy the **entire Windows directory** to a Windows x64 PC with DirectX 12 and
the Visual C++ runtime. The Development build starts at 1920 × 1080. The game
reads cooked content and packaged layout data without an editor, Python,
Godot or a source checkout. `check-package` copies the game outside the
checkout, launches the top-level executable on a private desktop and verifies
both combat encounters, the flight tour and 18 fresh Full HD captures.

## Dedicated Linux flight server

The server is a small Linux x86-64 C++ program. It compiles the same
[Waymark movement code](Source/Dorbit/FlightCore.h) as the Unreal client and
loads a compact collision file generated from the same sector data. It has
no graphics dependency. This first experiment uses a private TCP protocol.
Epic's [Unreal Server target](https://dev.epicgames.com/documentation/en-us/unreal-engine/setting-up-dedicated-servers-in-unreal-engine)
requires an engine source build and remains a separate option to evaluate.

After preparing the sector on Windows, choose one build path.

- In Linux or WSL2 with Python 3.10+ and a C++17 compiler, run
  `python3 Unreal/trial.py server` from the same checkout.
- To cross-compile a static binary on Windows, run
  `py -3 Unreal/trial.py server --zig C:\path\to\zig.exe` with Zig 0.14.1.
  The `server-map` task regenerates just the collision file.

Copy both files from `build/ue59/standalone/Linux` to the same folder on
Linux. Run them as an ordinary user from that folder.

```sh
chmod +x DorbitServer
./DorbitServer
```

The default listener is `127.0.0.1:7777`. For an isolated VM, bind its
private interface with `--bind` and forward a local TCP port to the guest.
Use `--port` to select a different listening port. Keep this on an isolated
test network. Sessions have no authentication, encryption or persistent
identities. Stop the server with Ctrl+C.

### Connect two pilots

Start the server and wait for `DORBIT_SERVER_READY`. For a **single PC** use
this command from the checkout. It opens one game window and connects a
second copy of the packaged client as an automatic wingman.

```powershell
py -3 Unreal/trial.py play-pair --endpoint 127.0.0.1:7777
```

The wingman uses Unreal's null renderer and skips the sector and mesh
loads. It follows the pilot through normal flight commands and can get
separated by obstacles. Close the game to stop both clients. The launcher
uses 1920 × 1080 output, 70% internal resolution, a 512 MB texture streaming
pool and reduced shadows, indirect lighting and reflections. These settings
apply only to the local pair. Solo graphics are unchanged.

For **two people**, run this command on each PC with the server's private
address. Each PC renders its own view.

```powershell
.\build\ue59\standalone\Windows\Dorbit.exe -FlightServer=127.0.0.1:7777 -windowed -ResX=1152 -ResY=648
```

The first two pilots launch side by side. Check the pilot number and online
count in the HUD. Move with WASD, Q/E, Shift and the right mouse button.
Reset, tour jumps and combat are disabled while connected. Close a client
to remove its ship. Relaunch to join with a new pilot number.

For automated checks, start with an empty server. The first command below
selects the endpoint for the wire tests. They cover fragmented commands,
invalid input, stopping after input loss and disconnects. The pair test
runs the same player and headless wingman on private desktops. It captures
the formation from the player's camera, checks that both clients observe
both ships travel at least 15 metres, then samples the player's frame rate
for ten seconds. Logs and `Formation.png` go under `Unreal/Saved/Pair-*`.

```powershell
$env:DORBIT_TEST_ENDPOINT = '127.0.0.1:7777'
py -3 -m unittest discover -s tests -p unreal_server_test.py
py -3 Unreal/trial.py check-pair --endpoint $env:DORBIT_TEST_ENDPOINT
```

The server accepts up to ten pilot connections. It simulates three 60 Hz
movement steps per 20 Hz snapshot, limits steering and resolves contact
with the station, solid rocks and other fixed obstacles. Ships can pass
through each other. On the first run, graphics pipeline compilation can
slow startup or delay shutdown. The client smooths the received positions. Prediction,
reconciliation, multiplayer combat and saving are future work. The server
does not read or write Godot accounts or saves.

## Play through the editor

After the first setup, run this from the checkout root in PowerShell.

```powershell
py -3 Unreal/trial.py play
```

The game starts at 1920 × 1080 in fullscreen. Use `py -3 Unreal/trial.py play --small` for a 1152 × 648 window. The Unreal Editor's **Play** button also starts the trial. The scene is built at play time, so the editor opens on an empty map.

| Action | Control |
| --- | --- |
| Thrust, reverse, strafe | W, S, A, D |
| Down, up | Q, E |
| Steer | Hold right mouse and move |
| Boost | Shift with thrust. When empty, the drive recharges to 15% before boosting again. |
| Select the visible Sentinel | Tab or left click |
| Toggle tracking lasers | Space |
| Hide or restore the HUD | H |
| Orbit the Waymark for a closer look | C, then C or right mouse to return |
| Cycle a navigation marker through nine destinations, then clear it | N |
| Jump to the docks, hunting lane, frigate wreck, M2 gate or Aegis Array | 1, 2, 3, 4, 5 |
| Return to the launch pad and reset combat and navigation | R |
| Close the standalone window | Alt+F4 |

## Tour

Press **H** for an unobstructed view. Each number places the ship at a new viewpoint with the drive stopped. You can fly away from any stop, orbit the ship with **C**, or follow a waypoint with the HUD on.

1. Follow the cyan runway lights toward the two towers. Ten sleds work the loading bays and twelve remain parked.
2. Follow the clear corridor between the basalt cliff and the wreck. The 24 physical asteroids use the original collision spheres. Decorative banks and chips dissolve close to the camera and around the pilot's line of fire.
3. Approach the broken frigate and look for the surviving deck lamps and coolant escaping through the hull.
4. Fly through the animated gate aperture. The M2 destination is scenery in this trial.
5. Inspect the Aegis Array before reconstruction. Use **N** to find the four survey records or the approach relay.

Press **R**, then **Tab** and **Space** to test shield hits, destruction and respawn. The opening Sentinel is the only combat target. The remaining two Scouts, one Heavy and second Sentinel fly decorative patrols. The trial uses unlimited ammunition and no return fire. A warning marks the 4 km radiation boundary. There is no radiation damage, docking, travel to other maps, mission state, audio, account, saving or networking.

## First setup

Use the Epic Games Launcher Windows build of Unreal Engine 5.9, Python 3.12 and Git. In Visual Studio 2022 Build Tools, install the C++ desktop workload, Windows SDK and .NET Framework 4.8 SDK. For a custom engine location, set `$env:UE_59_ROOT` to the directory containing `Engine`. Close the trial and its editor before preparing it.

```powershell
py -3 Unreal/trial.py prepare
py -3 Unreal/trial.py check
```

Preparation runs the existing Godot setup and import, exports the sector and flight meshes, material data, transforms and collision shapes, tests the exported data, builds the C++ editor target and runs the Unreal Python importer. Allow time for the first shader compilation. The importer overwrites its generated assets in `Content/Trial`. Keep manual work elsewhere. The ignored `build/ue59/scene` directory holds intermediate files. Run `export` separately to check the transfer without Unreal, or `build` after C++ changes.

The check command runs Unreal automation tests and a bounded game on a private Windows desktop. It checks 24 rock collisions, two kills, boost, braking, camera and HUD controls, a respawn, reset and five tour arrivals. It checks the dimensions and freshness of eighteen 1920 × 1080 captures under `Unreal/Saved`. The flight test simulates the keyboard controls. Mouse handling and frame pacing need a hands-on playtest.

Compare `Impact.png`, `ShieldBreak.png`, `HullHit.png`, `Destruction.png` and `Debris.png` with the [Godot combat gallery](../docs/combat-vfx/). The five additional `Close*.png` captures show the second encounter at close range with the HUD hidden. The two laser banks converge on one hit. Hexagonal cells lift off the last shield layer, then hits on the hull throw hot sparks. The explosion throws fin, wedge and keel fragments generated by Godot's `DestructionVfx.hull_fragment`. The prototype does not split the original hull into sections.

## Windows code signing

Signing is optional and never runs automatically. On a PC that requires signed DLLs, build first. If you have an approved code-signing certificate in the current user's Personal store, provide its public thumbprint to SignTool through the trial script.

```powershell
py -3 Unreal/trial.py build
py -3 Unreal/trial.py sign --certificate <thumbprint>
py -3 Unreal/trial.py prepare
py -3 Unreal/trial.py check
```

Replace `<thumbprint>` with the certificate's 40 hexadecimal digits. The sign command signs the two Development editor DLLs with SHA-256, then verifies each signature. Rebuilding a DLL replaces its signature. Keep private keys in the certificate provider. [Microsoft's Smart App Control guidance](https://learn.microsoft.com/en-us/windows/apps/develop/smart-app-control/code-signing-for-smart-app-control) explains the trusted-provider requirement. Signing these DLLs cannot fix a block on UnrealBuildTool's generated rules assembly before compilation.

## Asset transfer

- `Tools/export_scene.gd` reads the existing GLBs and packed docks and runs the map generators in headless Godot. DRB2 keeps positions in metres, split normals, material coordinates, vertex paint, lamp power and both workshop spill channels. The JSON layout groups repeated parts and records collision volumes, dust banks, orbital rates and sled routes.
- `DorbitEditor` converts each mesh into Unreal centimetres, with forward along +X. The docks, basalt and large wrecks use Nanite. The debris banks and orbital belt use the detailed rocks at the original proxy transforms. The orbiting rocks have opaque materials and keep their individual brightness. Collision comes from the same shapes used in Godot.
- `Tools/import_trial.py` builds materials and textures and duplicates two Niagara templates from the installed engine. Its shaders use the source colony, mineral moon, basalt relief, panel atlases and painted nebula. Lighting, atmosphere, moving dust and surface shading are Unreal interpretations of that art.
- `MapOne.cpp` places the scene relative to Godot's departure point at (0, 0, 45). `FlightSector` controls lighting and combat effects. `FlightDust` adds camera-relative grit and streaks. `FlightPilot` handles local flight, targeting, navigation and HUD.

Run `prepare` again after changes to the exporter, mesh decoder or materials, including the HLSL files in `Tools/`. Older Map One imports lack the shield cells and debris materials. The first launch after an import can take longer while Unreal compiles the shaders for the ship and sector before showing the launch pad.
