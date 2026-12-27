# Dorbit · Map One flight trial

Fly the Waymark through M1 / Outpost 01 in Unreal Engine 5.9. This local Windows prototype uses the starting state of the sector. The launch pad, Twin Tidal Docks, hunting lane, Outer Patrol gate, survey sites and Aegis Array share the Godot map's coordinates. The Godot project ignores this directory.

## Play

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

The check command runs Unreal automation tests and a bounded game on a private Windows desktop. It checks 24 rock collisions, one kill, boost, braking, camera and HUD controls, a respawn, reset and five tour arrivals. It checks the dimensions and freshness of eleven 1920 × 1080 captures under `Unreal/Saved`. The flight test simulates the keyboard controls. Mouse handling and frame pacing need a hands-on playtest.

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

Run `prepare` again after changes to the exporter, mesh decoder or materials, including `Tools/sky.hlsl`, `Tools/waymark.hlsl` and `Tools/plate.hlsl`. Older Map One imports lack the vent and belt materials. The first launch after an import can take longer while Unreal compiles the shaders for the ship and sector before showing the launch pad.
