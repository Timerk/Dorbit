# Approved flight HUD design

![Approved flight HUD](flight-hud-top-aligned.png)

Use the [shared menu colors, typography and minimal-text rules](../menu-design/README.md#shared-direction).
This final user-approved concept removes the full-width header and aligns the
upper panels at a small shared top margin. It illustrates presentation, not
current game values or validated runtime layout.

## Layout and feedback requirements

- Top-left active-contract progress and top-right forward-up radar share a
  small top margin (approximately 24 pixels in the reference).
- Radar retains range controls, contact height arrows, Map and an active-only
  autopilot label below it.
- Ship status, destination compass and target status align along the bottom;
  configured control hints sit on a quiet bottom strip. Leave the center open.
- Omit the full-width header, logo, header outpost label, cargo/pilot counts and
  wallet. Do not add the docked sidebar or Start action.
- Preserve cyan shields, green healthy hull/friendly contacts and red hostile
  hull/danger, alongside the shared graphite and amber palette.
- Retain contextual solo objectives, repair/station actions, cargo FULL, firing
  blockers, contact selection, notifications, radiation/re-entry, rescue,
  disconnected state and optional performance feedback.
- Keep long labels and values readable at 960 x 600, 1440 x 900 and 1920 x 1080.
  Native implementation must validate layout and interactions at those sizes.

World details and example progression are illustrative. This concept requests
no new ship/environment art or gameplay tuning.

## Native finish

![Flight HUD in combat](flight-hud-combat.webp)

The native HUD keeps this layout and palette and adds a published-game finish
(December 2026):

- Panels sit on pooled instrument plates drawn by `shaders/hud_panel.gdshader`
  (December 2026 refit): deep graphite glass with very fine scanlines and grain,
  chamfered top-left and bottom-right corners, a quiet hairline rim with brighter
  corner ticks like an instrument bezel, a solid accent spine inside the left
  edge and a soft backdrop dim. The spine carries the card's state: amber at
  rest, cyan when shields are down, red for a hostile target or critical hull.
  Plate geometry is measured in UI units, so plates match their cards at every
  window size under the canvas_items stretch. Hits, low hull and new notices
  brighten the spine and light a glow around the plate, which stays dark at rest.
  The small speed readout has its own low plate, so it stays legible over bright
  station hulls at launch.
- Type has a clear hierarchy. Card titles are tracked Rajdhani Bold in ink, not
  amber, over a hairline rule; instrument labels are small tracked capitals.
  Changing values use Rajdhani Bold tabular figures. Amber is kept for
  selection, range, boost and attention. Cards share an 18 px inset and a 40 px
  header rule.
- Shield and hull show their share as a large percentage over a thick ten-step
  bar, with the exact value beside the label. Short cards (small windows and
  large HUD scales) keep the percentage and the exact value on one row. A
  surviving hull never rounds to 0% and a damaged one never shows 100%. Boost is
  a slim inline gauge. Losses show instantly with a pale damage trail that holds
  briefly and then drains. Regeneration and repairs fill smoothly. Bars flash on
  hits of at least 0.4% of the bar, at most every 0.25 s, so radiation drain
  does not strobe. An emptied shield flares and the ship card shows SHIELDS
  DOWN. Boost is spent rather than damaged, so its gauge has no trail or flash.
  Below 30% hull the card, bar and screen edges pulse red.
- The flight core flanks the aim point with a shield arc (left) and a hull arc
  (right), both filling upward with the same trails and flashes as the cards and
  a small percentage at each side. It shows at full strength in combat, after a
  hit and under the hull warning, at a lower strength while the ship is damaged
  in quiet flight, and not at all at full health out of combat. It keeps its
  radius when the pilot resizes the reticle and hides with it. The reticle keeps
  an open centre with a dot, four ticks whose tips turn amber during automatic
  fire, and two faint guard arcs.
- The target card puts the target's name on the left and its range, in amber,
  on the right; a lamp beside the fire status lights during automatic fire.
- The radar shows the chase camera's horizontal view as a faint amber cone.
  Quickslot tiles use the plate glass; the active slot has an amber frame with a
  lit top edge, and unassigned slots recede.
- Locking a target closes rotated brackets onto it, then holds them with a
  slow orbiting ring and compact shield/hull bars. Lasers are hit-scan, so there
  is no lead indicator. Hits on the locked target show a hit marker and floating
  damage numbers: amber for hull, cyan for shield-only hits. Other aliens'
  losses use smaller, dimmer numbers. Numbers use a condensed, emboldened
  Rajdhani Bold with tabular figures, a dark outline, a drop shadow and a faint
  tinted glow, so they stay legible over bright nebulae. They pop in at 1.45×
  and ease out, then fade gently. Hits worth more of the alien's health, and
  killing blows, draw larger and brighter. Hits on one alien within 0.25 s add to its
  newest number and replay its pop. Later numbers take another horizontal lane
  from their first frame and rise steadily, so they never overlap. Kills show a
  confirmation burst. Numbers come from a fixed pool of 24 and are read from
  authoritative health; damage during a pause does not arrive as one number.
- Off-screen priority contacts use filled edge chevrons with a halo and
  distance captions. Captions carry a colored edge marking contact type.
  Secondary brackets that would sit behind a card are omitted.
- The radar has a rotating sweep that briefly brightens contacts, bezel ticks,
  elevation stems with height arrows, and icons by type: diamonds for aliens and
  objectives, squares for the outpost, rings for gates and dots for pilots.
- On launch, rescue and every jump, panels slide in from their nearest edge in a
  staggered 1.2 s entrance. Notices slide in and settle, keyed by a stable id so
  changing text such as the wave countdown does not replay the entrance; disconnected, cargo
  FULL and sealed-exit alerts are red and pulse. Rescue uses a centered card
  with a countdown bar.

| Under fire | Entrance |
| --- | --- |
| ![Shields down with critical hull](flight-hud-critical.webp) | ![Panels sliding in on launch](flight-hud-entrance.webp) |

### Resolution and HUD scale

The HUD keeps the same share of the screen at every resolution. `HudScale`
derives its size from the window height: 1.0 at 1080p, 1.33 at 1440p and 2.0 at
2160p, relative to the 1080p look (1.2 screen pixels per UI unit on the
1440 x 900 base). On 16:9 screens the project's canvas_items stretch already
provides this, so the HUD layer adds no scale at Auto; on narrower windows the
layer makes up the difference. Settings > Graphics > HUD scale offers Auto, 80%,
90%, 115% and 130% of the automatic size. Larger steps stop where the HUD would
have less than 960 x 600 UI units of room. Only the flight HUD layer scales;
menus keep the window stretch. Text, meters, plates, damage numbers, quickslot
tiles and notices render at the final resolution, so they stay sharp.

![Flight HUD at 2560 x 1440](flight-hud-1440p.webp)

At 2560 x 1440 (above) the HUD draws at 1.6 pixels per unit. Captures that set
`content_scale_size` to the window turn the stretch off and show the HUD at 1:1
UI units; they look small at 1440p and above but are not what players see.

Captures come from `tests/hud_combat_gallery.gd` in a rendered window. With
`--hud-stretch` it keeps the 1440 x 900 UI base and checks on screen that the
target card's plate edge sits on the card edge, for example at 960 x 600,
2560 x 1440 and 3840 x 2160. `--hud-scale=1.3` applies a HUD scale step.
Animation state lives in `HudMeter` and `HudFeedback`. Steady flight creates no
additional engine objects per frame. The HUD editor shows every panel at full
opacity; plates follow saved positions and sizes.

## Generation provenance

Built-in ImageGen used [the existing flight screenshot](../feedback/autopilot-1440.png),
[the approved Overview](../menu-design/main-menu-approved.webp) and
[its native implementation capture](https://github.com/Timerk/Dorbit/blob/3a6f3f66cfcac6173a313b3e2a9254c87872c1b9/docs/menu-design/overview-implemented.png)
as references. The exact [generation prompt](flight-hud-generation-prompt.txt),
[header-removal edit](flight-hud-header-removal-prompt.txt) and
[top-alignment edit](flight-hud-top-alignment-prompt.txt) are preserved. The edits
supersede the original header and panel-position instructions.

Only the final approved concept image is retained alongside the native captures above. This directory is excluded from
Godot imports with `.gdignore`.
