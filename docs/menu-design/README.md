# Approved UI design references

The menus and [flight HUD](../hud-design/README.md) share one approved visual
direction. Use these rules for future UI work. The generated images illustrate
layouts, not playable screens or current game data; [GAME_PLAN.md](../../GAME_PLAN.md)
and the implementation define ownership, prices and configured controls.

## Shared direction

- Graphite `#0c1217` surfaces, slate `#34434b` borders, amber `#ff880b` accents,
  muted `#93a5b5` labels and Rajdhani typography. Preserve semantic status colors.
- Keep short functional labels, necessary values, actions and contextual feedback.
  Omit slogans, clocks, decorative numbering, repeated headings and permanent
  preparation instructions.
- Menus use persistent left navigation and a top bar with credits and a small
  wallet icon at the far right. Omit the outpost/docked label and green status dot.
- Start appears only on the preflight Overview. Flight browsing uses Resume flight.
- Ship specifications appear only on Overview and Hangar. Hangar's strip spans
  the content width; every other page keeps only its relevant product, cargo or
  quest information.
- The flight HUD leaves the central view open, without the menu sidebar,
  full-width header or Start action. See its [layout and feedback requirements](../hud-design/README.md).
- Preserve existing functionality and accessible alternatives to dragging.
  Do not introduce equipment, settings or progression systems through mockups.

## Front-end finish

Motion and surfaces give the console a published-game feel without changing
layouts, actions or input. They follow these rules:

- Motion is short, eased and never blocks input. Pages cross-fade and slide in
  about 0.25 s while their cards enter in a quick top-to-bottom stagger, and an
  amber line sweeps down the content area. Controls stay clickable throughout,
  because only modulation and the slide offset change.
- The rail's amber edge glow glides between entries. Menu buttons, cards, tiles
  and tabs share one hover or focus glow: an amber outline with a soft halo and
  a lit bottom-right chamfer. It glides between items for mouse, keyboard and
  controller alike and flashes briefly on press.
- Cyan inset corners mark keyboard focus on the sidebar, Shop offers,
  Hangar ship selector and equipment tiles. Amber marks the selection.
  Right enters the Shop catalog, Enter selects the focused offer and
  Left at the first column returns to the sidebar.
- Wheel scrolling in menu lists eases rather than jumping.
- The header wallet always holds the exact balance. A ticker counts toward a new
  balance, and the wallet chip pulses amber on spending and green on income.
  A station reply that changes saved state chimes. Replies carry no success
  flag, so the console never guesses a refusal from one; the low buzz marks
  refusals the client knows, such as a page blocked by station checks.
- Buying, selling, refining and researching keep the page still. The reply
  sits in the header above the page summary, where it cannot push content, and
  controls lock with "Waiting for server..." only when a reply takes longer
  than 0.4 seconds. Changing blocks reserve their tallest state.
  `tests/station_steady_test.gd` watches every control for each frame.
- Cards use a shared glass material (`shaders/menu_glass.gdshader`): drifting
  scanlines, faint grain and an occasional sheen, matching the flight HUD's
  glass plates. The hangar backdrop drifts slowly with a slight pointer
  parallax under a soft edge vignette, at the original exposure. On Overview
  the live hull orbits slowly and
  floats, pausing for five seconds after the player rotates or zooms it.
- The hero hull stands in the room. Overview and Hangar both show the live
  hull, lit to match the painted hangar: a cool window key high on the right,
  amber rim light from the wall lights behind on the left, a soft front fill
  and a warm bounce off the deck. The lights turn with the view, so they keep
  agreeing with the painting as the hull orbits. A shadow catcher, a soft
  contact-occlusion pool and a faint mirrored reflection
  (`shaders/hangar_contact.gdshader`, `shaders/hangar_reflection.gdshader`)
  tie it to the deck. Hangar uses a service lift with supports fitted to
  each hull. Its deck and room use `shaders/hangar_pool.gdshader` and
  `shaders/ship_service_berth.gdshader` independently of the flight scene.
- Desktop windows open on a boot screen over a deeply dimmed hangar with a slow
  light sweep: the brand reveal, a progress bar that
  follows real start-up (menu built, pilot session, Start available) with
  rotating tips, and a fade into the console. Any key or click skips it and
  still reaches the console. The browser keeps its page loading screen.
  A sector whose console is hidden, such as a rendered review script, ends the
  boot screen at once.
  When the graphics warm-up compiles each preset on a cold profile, the boot
  screen shows that sweep as `PREPARING GRAPHICS... n/N` in place of the
  warm-up's own label, and waits for it past the usual 12 s limit while it
  progresses. A warm-up that reports nothing for 6 s of responsive frames
  releases the screen, and any key still skips it.
- Start opens hangar doors with a flash of light over the live flight view. The
  flight view is already running underneath, so launch never waits on it.
- Item thumbnails key out the navy studio backdrop of the icon art, so items
  sit straight on the card graphite. Lasers, shields and engines share one
  render per role, so their tier (the name's closing numeral) recolours the
  render's glow (II white, III green, IV cyan, V red, VI gold) and adds a rank
  badge of amber pips to shop cards.
- The shop's eight category filters sit in two even rows of four, so every
  label keeps its padding. The product pane shows the item beside its bonus
  and a comparison with what is fitted: the weakest fitted item of the same
  role (the one an upgrade replaces), or the active hull for ships, with green
  gains and red losses. A description of the item runs underneath. A shortfall
  shows once, as the red "Need N more CR" line, and a disabled primary button
  is graphite with slate text, legible at better than 4.5:1.
- The docked console never shows flight-key hints. A hint raised while docked
  (such as the sector map key) waits for launch and follows the launch notice;
  the first-flight tutorial, which teaches navigation itself, drops it.
- Counts take the right number ("1 SLOT", "2 SLOTS"), and the AI WINGMAN
  caption speaks to the player; its tooltip says it is a bot and that the
  online game has other pilots.
- Tooltips use one style: graphite glass, an amber edge, Rajdhani and a soft
  shadow.
- Interface sounds (hover, click, confirm, error and launch) are synthesized,
  quiet and follow the master, effects and mute settings.
- **Settings > Graphics > Interface > Reduce motion** turns off every
  animation: transitions, glides, count-ups, the idle orbit, backdrop drift,
  card shimmer, boot reveal and launch flash. Everything appears in its final
  state at once. Switching it on mid-animation ends running motion in its
  final state, with the wallet on the newest balance. Sounds and the static finish remain.

| Front end | Capture |
| --- | --- |
| Boot screen | [front-end-boot.webp](front-end-boot.webp) |
| Overview | [front-end-overview.webp](front-end-overview.webp) |
| Hangar | [front-end-hangar.webp](front-end-hangar.webp) |
| Shop: tier badges and Tern IV against the fitted Tern I | [front-end-shop.webp](front-end-shop.webp) |
| Settings: graphics and Reduce motion | [front-end-settings-interface.webp](front-end-settings-interface.webp) |

The original menu images retain an illustrative outpost header. The written
header and launch rules above take precedence over older images and prompts.

## Approved screens

| Screen | Reference |
| --- | --- |
| Overview | [main-menu-approved.webp](main-menu-approved.webp) |
| Hangar | [hangar-approved.png](hangar-approved.png) |
| Quests | [quests-approved.png](quests-approved.png) |
| Shop | [shop-approved.webp](shop-approved.webp) |
| Cargo Trade | [cargo-trade-approved.png](cargo-trade-approved.png) |
| Connection | [connection-approved.png](connection-approved.png) |
| Controls | [settings-controls-approved.png](settings-controls-approved.png) |
| Audio | [settings-audio-approved.png](settings-audio-approved.png) |
| Graphics | [settings-graphics-approved.png](settings-graphics-approved.png) |
| Foundry | [skylab-station-concept.webp](skylab-station-concept.webp) |
| Galaxy Gates | [galaxy-gates-approved.png](galaxy-gates-approved.png) |
| Flight HUD | [flight-hud-top-aligned.png](../hud-design/flight-hud-top-aligned.png) |

## Page requirements

- Hangar combines owned-ship selection, preview, real fitting slots and storage.
  Show current/proposed fitting values, activation and contextual removal.
  Fitting is immediate, without Save/Apply. Concept inventory is illustrative.
- Quests keeps existing offers, objectives, rewards, active progress and
  Accept/Abandon. Preview artwork does not replace gameplay models.
- Shop keeps categories, catalog selection, product stats, ownership, pricing
  and purchase validation. Cargo Trade keeps eight resource cards, quantities,
  per-resource Sell and Sell all. Example prices are not economy configuration.
- Controls, Audio and Graphics use one consistent settings container. Changes
  apply immediately; binding guidance and save failures appear contextually.
- Connection retains editable disconnected endpoints, locked connected fields,
  session status and Connect/Disconnect. Authentication uses operator credentials.
- Refining combines an ore recipe tree and an Update tab using Cargo Trade's
  resource renders. Show ingredient totals before refining, individual laser
  rounds and timed reserves, compatibility, and a confirmation warning before
  discarding a different boost. Rocket boosts remain Coming later.
- Foundry follows the approved station concept and [industry specification](../skylab.md).
  Galaxy Gates contains an icon and Coming soon.

## Approved Foundry station reference

The user approved the [Foundry station concept](skylab-station-concept.webp) for
the passive industry feature requested on 2026-10-08. It supersedes the older
Coming soon reference; [skylab-implemented.png](skylab-implemented.png) shows
the playable page with detailed concept-derived artwork and live clickable labels.
The later module-window references guide tables, recipe flows and bottom controls;
Drobit retains its graphite surfaces and amber highlights.

The concept uses the shared graphite/amber menu style with an original orbital
station: three collectors on the left, four refineries on the right, Solar above
the central spine, Basic below, Storage and Transport at lower left, and Xeno
beside Sunsteel. The eight-resource strip includes real Chalksalt inventory,
separate from the virtual catalyst supplied by Xeno.

Built-in ImageGen produced the image from the [exact prompt](skylab-station-concept-prompt.txt).
Labels, stocks and levels are illustrative; the user's Skylab specification is
authoritative for fixture values and mechanics. Generated mineral appearances
and station details guide the art direction, not balance data. See
[Foundry](../skylab.md) for implemented rules, custom development balance and
the separately maintained screenshot fixture.

## Generation provenance

Built-in ImageGen produced the selected tactical-amber Overview and its
[final edit](main-menu-final-edit-prompt.txt). Hangar used that style and
[the existing fitting screen](../feedback/main-menu-hangar.png), with
[generation](hangar-generation-prompt.txt) and
[slot-correction](hangar-correction-prompt.txt) prompts.

The remaining concepts used Hangar as the style reference. Each exact
`<screen>-generation-prompt.txt` is saved beside its image. The
[Hangar footer edit](hangar-footer-edit-prompt.txt) and
[other-menu footer edit](other-menus-footer-edit-prompt.txt) supersede the original
shared-footer instructions, restricting Start to Overview and specifications to
Overview/Hangar. Final images preserve the approved page actions.

Reference directories are excluded from Godot imports with `.gdignore`.
