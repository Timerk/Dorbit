# Playable ships

All twelve base hulls from [PR 14](https://github.com/Timerk/Dorbit/pull/14)
are playable. Buy a hull under **B > Ships**, then choose it in **I > Ship
equipment** and press **Activate selected ship** at the station. Each model can
be owned once. Pinhole is free; the starter Waymark already counts as owned.
Purchased hulls have empty fittings and cargo. Equipment and cargo stay with
their hull when switching; move equipment through storage or fit another hull.
Switching is free and uses the normal station range, speed, damage and alive
checks. It preserves current absolute hull, shield charge, boost energy and
weapon cooldown, clamping hull/shields to the new maximum. Use station repairs
to fill the larger hull after upgrading. Old flight/fire commands cannot cross
a switch.

All hull prices are in credits. Driftward and Watchpost each cost 150,000 CR. Boost adds 42 m/s to base cruise, and fitted engines add to both speeds.

| Hull | HP | Base cruise (m/s) | Lasers | Shared generators | Extras | Cargo | Price (CR) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pinhole | 104,000 | 32 | 1 | 1 | 1 | 100 | 0 |
| Waymark | 116,000 | 33 | 4 | 6 | 2 | 400 | 40,000 (starter owned) |
| Longwake | 164,000 | 36 | 6 | 8 | 2 | 600 | 100,000 |
| Crosswind | 220,000 | 34 | 7 | 10 | 3 | 700 | 195,000 |
| Ballast | 260,000 | 26 | 8 | 15 | 3 | 700 | 285,000 |
| Farreach | 164,000 | 36 | 6 | 6 | 1 | 1,000 | 1,500,000 |
| Breakline | 280,000 | 38 | 10 | 10 | 2 | 1,000 | 3,000,000 |
| Parallax | 200,000 | 37 | 5 | 12 | 2 | 500 | 4,500,000 |
| Longspan | 356,000 | 30 | 15 | 15 | 3 | 1,500 | 8,000,000 |
| Havenframe | 375,000 | 30 | 10 | 15 | 3 | 2,000 | 8,000,000 |
| Watchpost | 250,000 | 34 | 12 | 8 | 2 | 800 | 150,000 |
| Driftward | 260,000 | 26 | 8 | 12 | 2 | 1,000 | 150,000 |

The fitted starter cruises at 41 m/s and boosts at 83 m/s with its Ion engine.
Hulls get laser damage and shield capacity from their fittings. Every hull has
a dedicated launcher slot in addition to the slots listed above.

## Assets and compatibility

`assets/ships/catalog.json` is the shared runtime and provisioning source for
hull stats, prices and display names. Existing `pathfinder` saves resolve to
Waymark and retain their ship instances, fittings, wallet, contracts and cargo.
Catalog keys also address the existing art files. The label change uses
save schema 8 and the existing network protocol.

The Dorbit concept refinement (`art/ship-review/concepts/README.md` in the art archive) supplies
new multi-angle design references and updated editable models, guided by the
user's Waymark hangar image. Six actual mesh renders per ship provide consistent
angles; generated sheets are design guidance and can disagree in small details.

Following user review, Crosswind's forebody is longer and tapers to a sharper bow.
Its length relative to wing span increases by about 30%. Armor, cockpit and
cheek fittings follow the hull, while the paired rear turbines retain their
round shape. See the revised model views (`art/ship-review/previews/nostromo-views.jpg` in the art archive)
and Crosswind game-material views (`art/ship-review/materials/nostromo/views.jpg` in the art archive).

`tools/export_ships.py` exports the saved `.blend` files without changing
them. Run Blender in background mode with `--python tools/export_ships.py`.
The exporter removes the studio and references, consolidates each hull into
one mesh with material surfaces, reduces bevel subdivisions, retains evaluated
normals and PBR colors, and normalizes the bounding diameter to the catalog's
`visual_diameter` (7 m by default). Pinhole uses 3.5 m so it is visibly the
smallest ship in flight, hangar previews and shop thumbnails. Godot's
imported nose points -Z with +Y up. The [ship material finish](ship-materials.md)
adds portable surface maps and shared texture resources to every hull, with a
live docked hangar preview. All shop thumbnails and material review views are
rendered in Godot using the actual game finishes. The existing simple collision
sphere and chase camera remain shared across hulls; these are approximate game
sizes, since PR 14 supplied no physical scale. Godot generates mesh LODs on
import. The dedicated server never instantiates hull render meshes.

Each catalog entry lists `exhausts` as `[x, y, z, radius]` in exported model
space, taken from the ion emitter of each engine column
(Havenframe uses the aft faces of its green reactor pods). Re-measure these after
re-exporting a hull whose engines move or change size. The
[Waymark airframe](ship-materials.md#waymark-airframe) keeps its original
exhaust anchors. The exhaust test checks them against both imported lenses.

## Validation

Ship visual refinement checked on 7 October 2026 with Blender 5.2.2 LTS and
Godot 4.7.2 on Windows: all twelve saved files reopen with finite, nondegenerate
geometry, packed concepts and six final 1600 x 1440 renders each. Review sheets
pass the render-boundary check. All twelve GLB exports load with one centered
hull mesh (3.5 m bounding diameter for Pinhole, 7 m for the others), materials,
finite vertices, shop previews and no studio nodes. The packaged asset check
also requires Pinhole to be smallest by bounding diameter and longest dimension.
The rendered authenticated ship replay passed 211 checks with no failures or
stderr errors. See the October [flight capture](feedback/liberator-material-flight.png)
and [roster material review](ship-materials.md).

The full roster's base export triangle total rose from 689,638 to 762,142.
Waymark was then the largest hull at 98,228 triangles. Godot still generates LODs
on import. These checks establish loading and presentation compatibility, not
ten-player performance on the reference hardware or final art acceptance.
The exported Windows client and Linux checks passed in
[PR CI](https://github.com/Timerk/Dorbit/actions/runs/37663762598).

`tests/ships_test.gd` covers authenticated purchases of the roster, exact prices,
empty fittings, final valid and first invalid slots, switching, station
restrictions, command life invalidation, owner/observer/late-join replication,
cargo isolation, rescue, duplicate request handling and restart persistence.
It also captures flight, shop and fitting views when run with a renderer.
Windows and Linux check runners include it. The Python provisioning test covers
all hull capacities/slots and credential rotation with a populated hangar.

Local validation on 6 October 2026: the complete Windows headless check passed;
the rendered ship replay passed 209 assertions, including Buy/Activate controls
and layouts at 960×600 and 1440×900. Five Python provisioning tests passed. The
Windows export passed, matched the source protocol fingerprint, and loaded all
twelve meshes, previews and the catalog from its packaged assets. Linux
execution is left to PR CI because WSL is not installed on this machine. These
checks do not establish ten-player frame-rate performance or economy pacing.

Review the [minimum-size ship shop](feedback/ships-shop-960.png),
[larger ship shop](feedback/ships-shop-1440.png),
[Longspan fitting screen](feedback/ships-goliath-equipment-960.png), and
[Longspan in flight](feedback/ships-goliath-flight.png).

## Historical balance research

The original balance and art review used the names in these references.

Values checked on 6 October 2026 against individual DarkOrbit Wiki ship pages:
[Phoenix](https://darkorbit.fandom.com/wiki/Phoenix),
[Liberator](https://darkorbit.fandom.com/wiki/Liberator),
[Piranha](https://darkorbit.fandom.com/wiki/Piranha),
[Nostromo](https://darkorbit.fandom.com/wiki/Nostromo),
[Bigboy](https://darkorbit.fandom.com/wiki/BigBoy),
[Leonov](https://darkorbit.fandom.com/wiki/Leonov),
[Vengeance](https://darkorbit.fandom.com/wiki/Vengeance),
[Spearhead](https://darkorbit.fandom.com/wiki/Spearhead),
[Goliath](https://darkorbit.fandom.com/wiki/Goliath),
[Aegis](https://darkorbit.fandom.com/wiki/Aegis),
[Defcom](https://darkorbit.fandom.com/wiki/Defcom), and
[Yamato](https://darkorbit.fandom.com/wiki/Yamato).
Earlier values are shown in the official forum's
[ship exhibition](https://board-en.darkorbit.com/threads/ship-exhibition.119074/).
