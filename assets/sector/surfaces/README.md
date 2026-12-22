# Structure surface kit

Shared surfaces for large built structures. A shader include lays plates out in
metres and draws each one from a small atlas, so big hulls get joints, hatches,
stains and wear without UV maps, extra geometry or visible tiling. Outpost 01
uses it first; see [station_operations.gdshader](../../../shaders/station_operations.gdshader).

## Files

- `surface_kit.gdshaderinc`: the layout and finishes.
- `plates_normal.png`, `plates_masks.png`: three stacked 2048 px sheets of
  4 x 4 plates, imported as texture arrays. Sheet 0 is calm armour, 1 is working
  hull and 2 is floor. Normals keep X in alpha and Y in green. Masks hold
  cavity, tone, stain and bare metal in RGBA.
- `web/`: the same sheets at half size. The browser build ships only these, and
  servers ship neither pair (`export_presets.cfg`).
- `weather.png`: tiling cloud, run-off, grain and spots in RGBA.
- `markings.png`: stencil sheet for the identity marks in
  [station_markings.gd](../../../scripts/station_markings.gd).

## Use it on another structure

1. Include the kit in a spatial shader:
   `#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"`.
2. In `vertex()`, store `VERTEX`, `NORMAL`, `kit_across(NORMAL)` and
   `kit_up(NORMAL)` in varyings. Make all but the position `flat`. The kit
   expects flat faces and a Y-up model.
3. In `fragment()`, project the position onto both axes, scale it to metres and
   call `kit_plate()`:

   ```glsl
   vec2 p = vec2(dot(local, axis_u), dot(local, axis_v)) * METRES;
   float footprint = max(length(dFdx(local)), length(dFdy(local))) * METRES;
   KitSurface s = kit_plate(p, vec2(6.4, 5.2), 0.34, KIT_HULL, KIT_PAINT,
       tint, footprint, p, abs(face.y) < 0.8);
   ALBEDO = s.albedo;
   METALLIC = s.metal;
   ROUGHNESS = s.rough;
   NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * (axis_u * s.slope.x + axis_v * s.slope.y));
   ```

   This assumes an unrotated model. Otherwise, take the axes to view space with
   `VIEW_MATRIX * MODEL_MATRIX`.
4. Call `SurfaceKit.apply(material)` from client-only code.

Colours are linear. Compatibility shades in sRGB, so convert `ALBEDO` when
`OUTPUT_IS_SRGB` is set. Keep pitches near these sizes, in metres:

| Surface | Atlas and finish | Pitch | Jitter |
| --- | --- | --- | --- |
| Tower armour | `KIT_ARMOUR`, `KIT_CERAMIC` | 8.4 x 9.6 | 0.34 |
| Working hull | `KIT_HULL`, `KIT_PAINT` or `KIT_ALLOY` | 6.4 x 5.2 | 0.34 |
| Decks | `KIT_DECK`, `KIT_WORN_DECK` | 4.6 x 4.0 | 0 |

Use smaller pitches on small craft. Multiply ambient fill and local reflections
by `s.cavity` so joints stay dark. Joint width is integrated over the pixel and
the atlas uses continuous derivatives. Keep both when changing the layout, or
distant joints will shimmer.

## Sources

Everything here is original procedural work made for Dorbit. No third-party
textures are used. The stencil lettering is drawn with Rajdhani Bold (SIL Open
Font License, `assets/ui/fonts`). The generators are in
`Station surfaces 01/README.md` in the art archive.
