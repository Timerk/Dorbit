# Twin Tidal Docks

These frames show the first playable revision before the exterior and
traffic pass. They come from the Home sector in Godot 4.7.2. The first
and third show the starter Waymark on a fresh offline pilot. The second shows
two clients connected to the same local dedicated server.

| Launch | Two pilots | Approach at 316 m |
| --- | --- | --- |
| [![Waymark lifting off the working deck](launch.webp)](launch.webp) | [![Two Waymarks leaving to starboard](two-pilots.webp)](two-pilots.webp) | [![Inbound HUD and open amber guide](approach.webp)](approach.webp) |

## Trying the station

1. Start a flight at Outpost 01. The desktop shot follows the equipped ship
   off the right edge of the deck and around to the assigned berth. Press a
   movement key during the shot to take control immediately. Reduce motion
   also skips the shot and freezes the carriers. With motion enabled, watch
   the rail-side carrier pull away while the ship lifts off.
2. Fly out over the open side and turn back toward the outpost. The full
   crossbeam is easiest to see from the keel side, 300 to 400 m from the
   service marker. The towers stand at the other end of the apron.
3. Choose Outpost 01 on the map for a return. Autopilot aims to stop 50 m
   from the service point. Manual arrivals may approach from any clear side.
   The amber opening is optional.
4. Stop within 120 m of the marker, at or below 8 m/s and at least five
   seconds after taking damage. B opens the shop, I opens equipment and R
   repairs the hull with default bindings. The first Operations lesson
   defers the shortcut card, but the bindings still work.

## Runtime asset

The local authoring archive is `art/Twin Tidal Docks - playable 05`, derived
from `art/Twin Tidal Docks - playable 04` and `art/Twin Tidal Docks - prototype 04`.
The client loads the packed Godot scene and mipmapped sky in
`assets/sector/tidal`. The authoring scene,
cameras, offline flight tracks and concept images stay in the archive.
The runtime transform scales source units by 0.4 and translates by
(0, -6, -282) metres relative to the service point.

The mesh has one surface per spatial batch. Its vertex colours encode
reflectance with baked contact shading and lamp intensity. UV selects the
surface finish and encodes metallic response and roughness. UV.x offsets
of 2, 4, 6 and 8 identify the apron, alloy, paint and ceramic respectively.
Offset 10 identifies the arrival covers. They use the apron finish with
smaller tread plates and worn lips inside each removable frame.
The three exterior finishes reflect the filtered dust sky and approximate
the planet and sun as broad highlights. Keep workshop walls and posts
below the roof skins. The asset test checks for one permanent surface
at each sampled joint across all detail bands. UV2 carries
local warm and cool light spill. Five work lights illuminate the
pad and moving hull. Each distance band drops complete fittings with
hysteresis. The permanent band keeps the tower profiles, amber guides,
crossbeam and keel.

The amber bends share cross sections along each sweep. The darker centre
coupling and the stepped marker supports stay in the permanent mesh. Keep
the tower floor runners clear of the supporting slab. The original 1 cm
separation produced alternating triangles in Compatibility when looking
down from the east tower. To reproduce, move sideways at (99, 95, -240) m
relative to the station while facing (54, 60, -280) m. The asset test
samples the floor and both sides of the arrival threshold. The floor
runners and the orange panels at the tower feet use satin metal with
authored roughness above 0.6. They retain the broad environment reflection
to avoid horizontal bands in the shadow of the towers on Forward+.

The outboard workshop shells retain recessed backs in the permanent band.
The next two bands add the service bays, cooling equipment, underdeck
housings and crossbeam returns. To inspect them, fly 100 m to port
of the station marker, face back toward the workshops and descend
below the hatch covers. Look to the right for the inner crossbeam.
Follow the stepped outer edge toward the towers and descend beneath
the apron to see the three suspended equipment tiers. Their recessed
backs remain when the smaller fittings drop out at distance.

The 22 cargo sleds use 12 instanced batches.
StationOperations identifies ten moving sleds by their original berth Z.
Each has an exclusive run with a loading stop at both ends. The other
twelve stay parked. Each moving batch's culling bounds cover its full
routes. Check the berth keys and swept bounds when repacking the scene.
The build needs a rendering backend to serialize the MultiMesh buffers.
Run the station asset test on a rendered client as well as headless to
verify the placement of the sleds.

Clients and servers read the same 83-box collision manifest. It approximates
the structure, including the flared sill and raised handling equipment.
Trim, individual rails and moving cargo are visual details. The server
reserves clear berths for launch and rescue. Network schema 28 requires
matching builds. Existing saves remain on schema 8.
