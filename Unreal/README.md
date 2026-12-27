# Dorbit · Outpost 01 flight trial

Fly the Waymark past the Twin Tidal Docks, track a Sentinel and fire a laser volley. This Windows trial runs locally in Unreal Engine 5.9. It has no login, saves, networking, rewards, audio or campaign. The Godot project ignores this directory.

## Play

After the first setup, run this from the checkout root in PowerShell.

```powershell
py -3 Unreal/trial.py play
```

The game opens in a 1440 × 810 window. For a smaller 1152 × 648 window on slower GPUs, use `py -3 Unreal/trial.py play --small`. The Unreal Editor's **Play** button also starts the trial. The scene is built at play time, so the editor opens on an empty map.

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
| Return to the approach and reset combat | R |
| Close the standalone window | Alt+F4 |

Try the opening view with the HUD hidden. Turn right to inspect the towers and metal reflections, or left to pass through the inclined belt. Press R to return, then Tab and Space to watch shield strikes, hull hits and destruction. The Sentinel returns after 12 seconds. It moves along a fixed patrol and does not shoot back. This test uses shield-first damage, unlimited ammunition and reduced scenery. The planet is distant scenery and the freight sleds stay parked.

## First setup

Use the Epic Games Launcher Windows build of Unreal Engine 5.9, Python 3.12 and Git. In Visual Studio 2022 Build Tools, install the C++ desktop workload, Windows SDK and .NET Framework 4.8 SDK. For a custom engine location, set `$env:UE_59_ROOT` to the directory containing `Engine`. Close the trial and its editor before preparing it.

```powershell
py -3 Unreal/trial.py prepare
py -3 Unreal/trial.py check
```

Preparation runs the existing Godot setup and import, extracts the six meshes and their textures, tests the exported data, builds the C++ editor target and runs the Unreal Python importer. Allow time for the first shader compilation. The importer overwrites its generated assets in `Content/Trial`. Keep manual work elsewhere. The ignored `build/ue59/scene` directory holds intermediate files. Run `export` separately to check the transfer without Unreal, or `build` after C++ changes.

The check command runs Unreal automation tests and a bounded game on a private Windows desktop. It checks rock collision, one kill, boost, braking, camera and HUD controls, a respawn and reset. It saves six captures plus logs under `Unreal/Saved`. The flight test simulates the keyboard controls. Mouse handling and frame pacing need a hands-on playtest.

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

- `Tools/export_scene.gd` reads the existing GLBs and packed station. It keeps Godot coordinates in metres and the station's encoded UV and lamp data.
- `DorbitEditor` converts to centimetres with forward along +X, imports split normals and material slots, and builds Nanite data for the docks and rock meshes. Rock instances share their source mesh's fallback triangles for collision.
- `Tools/import_trial.py` creates the materials, copies the collision manifest and duplicates two Niagara templates from the installed engine. The sky material shades the existing war-damaged colony texture and panorama with a moving viewpoint.
- `FlightSector` constructs the scene, collision, lighting, drive plumes and hit effects. `FlightPilot` handles local flight, targeting, combat, camera and HUD.

The comparison uses a different approach angle, rock distribution and station surface treatment from Godot. Revisit those choices before attributing differences in the scene to the renderer.
