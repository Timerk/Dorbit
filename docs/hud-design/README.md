# Approved flight HUD design

![Approved flight HUD](flight-hud-top-aligned.png)

Use the [shared menu colors, typography and minimal-text rules](../menu-design/README.md#shared-direction).
This final user-approved concept removes the full-width header and aligns the
upper panels at a small shared top margin. It illustrates presentation, not
current game values or validated runtime layout. The [Orbital layout](#orbital-layout)
below replaces its card composition; the requirements that follow still apply.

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

## Orbital layout

![Flight HUD in combat](flight-hud-combat.webp)

In December 2026 the native HUD moved to the "Orbital" art direction, a generated
concept kept in the art archive at `Flight HUD - trial opus 02/A - Orbital.png`. It
sets composition only; values, contacts and rules come from the game. The default
view has no rectangular cards. Open instruments sit on a soft local shade
(`FlightHud.backing`), and HUD text carries a faint dark halo, so pearl text stays
legible over the bright station. The mission, ship, speed and target figures also
sit on a quiet graphite pane without an outline (`FlightHud.glass`), which only
appears with its text. No instrument text is smaller than 12 UI units.

- Ship (lower left): a dial with the equipped ship's hangar art, fine radial ticks
  and a slim metal rim. Three separate segmented sweeps show shield (left, cyan),
  hull (right, green, red under 30%) and boost (bottom, amber), each named by a
  glyph in the gap where it starts. Beside the dial, the ship's name sits on a
  leader from the rim, then aligned shield and hull percentages with their exact
  values and the boost figure. SHIELDS DOWN, HULL CRITICAL and SHIELD REGEN take
  the name's place. Losses show instantly with a pale damage trail that holds
  briefly and then drains; bars flash on hits of at least 0.4% of the bar, at
  most every 0.25 s. A surviving hull never rounds to 0% and a damaged one never
  shows 100%. Boost is spent rather than damaged, so it has no trail or flash.
  Short canvases use a smaller dial that is as tall as the room below the aim
  lane allows: 112 units at 960 × 600, about 160 at the 130% HUD step.
- Speed nests in the dial's lower-right corner: an italic figure with its unit,
  a slanted rule with an amber lead and the assist or boost state below.
- Mission (upper left): an amber insignia, the tracked title and objective
  count on a fine open underline. In combat the card folds to this single line.
  Long tasks and stacked notices continue below it.
- Radar (upper right): a freestanding round scope with a calibrated metal rim,
  amber index tabs and a quiet dark face. Contacts keep their exact projection
  (`RADAR_ZOOM` only enlarges the drawing) and their icons by type. A quiet
  column beside it holds the zoom keys, sector code and range, the hostile and
  ally counts, and Map. A legend replaces the counts out of combat during the
  introductory chapters. The range is written only in this column, where no
  contact can cover it.
- Destination: heights that round to zero read LEVEL. At a gate, PROTECTED always
  sits beside the sector's name in the jump prompt. The gate's own billboard shows
  only while its text is large enough to read.
- Centre: the aim point is unchanged. Shield (left) and hull (right) arcs flank
  it, filling upward, each marked by the same glyph as on the dial. They show at
  full strength in combat, after a hit and under the hull warning, more quietly
  while damaged in calm flight, and not at all at full health out of combat.
  Captions and the target readout keep clear of them.
- Target: the readout follows the locked ship on an angled amber leader: name,
  range, shield and hull bars with their glyphs and percentages, and the fire
  status with its lamp, wrapping to four lines for long translations. It searches beside the bracket for a clear spot, nearest
  first, and keeps its side and offset while they stay clear, so it does not flip
  every frame. When the lock is at the screen edge, crowded out or placed by the
  pilot, the same readout docks in the lower right. Enemy hull stays red, apart
  from the player's green hull.
- Quickslots: individually chamfered dark keys on a shallow arc with a fine
  guide line. Slanted key numbers, names, quantities, cooldowns and hit areas
  are unchanged. The active key warms to amber, and the active laser's name sits
  on a short leader above its key. A slot without ammunition is dim with a muted red
  zero and never glows, even while selected. Launcher and Unload have line icons
  when no artwork applies. Unassigned slots appear only while assigning and in the
  HUD editor. The small tiles of short windows drop their names and keep the key,
  the picture and the count.
- Customization: every instrument stays independently movable, resizable and
  hideable. The editor previews unplaced panels exactly where flight draws them,
  in the short layout too, and their frames never overlap. Speed owns the corner
  it nests in, so the ship's frame stops beside it. Placing a panel gives it its
  full-size form. Saved positions are never rewritten. If a saved layout covers the
  dial (such as an enlarged ship card over the quickslots), the aim-point arcs
  stay visible and add their percentages, with boost below them.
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
layer makes up the difference. Auto also never draws a unit smaller than one screen
pixel: a 960 x 600 window gets the short layout with readable text rather than a
shrunken 1440 x 900 one. Settings > Graphics > HUD scale offers Auto, 80%,
90%, 115% and 130% of the automatic size. Larger steps stop where the HUD would
have less than 960 x 600 UI units of room. Only the flight HUD layer scales;
menus keep the window stretch. Text, meters, plates, damage numbers, quickslot
tiles and notices render at the final resolution, so they stay sharp.

![Flight HUD at 2560 x 1440](flight-hud-1440p.webp)

At 2560 x 1440 (above) the HUD draws at 1.6 pixels per unit. Captures that set
`content_scale_size` to the window turn the stretch off and show the HUD at 1:1
UI units; they look small at 1440p and above but are not what players see.

Captures come from `tests/hud_combat_gallery.gd` in a rendered window. With
`--hud-stretch` it keeps the 1440 x 900 UI base and checks on screen that a
notice plate's edge sits on its rect edge, for example at 960 x 600,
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
