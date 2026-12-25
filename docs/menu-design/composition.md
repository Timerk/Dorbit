# Menu and map composition

How screens are composed on top of the [approved direction](README.md): its
colours, type, chamfers, glass and motion stay as they are. One idea leads:
**the console shows the place, then the decision, then the numbers.** The
Overview's lit hull and the Discovery journal's sector plates set the bar.

## Page anatomy

1. Header: kicker, title and accent rule (`StationUi.header`), with the page's
   one live figure at the right. The kicker names the group, never the title again.
2. One subject: the selected thing, shown large as a render, a sector plate or a
   live model. It takes at least a third of the content area.
3. One decision: a single amber `primary` action per screen, at the bottom right
   of the subject, with its price or blocker directly above it.
4. Supporting lists. They end where their content ends. Spread the space into the
   subject or the row height; never leave an empty panel or a half-empty page.

## Parts

| Part | Use |
| --- | --- |
| `UiKit.section` | Every group title: tracked capitals on a hairline, value at right |
| `UiKit.stat` | Name left in muted slate, figure right in ink. No "name / value" strings |
| `UiKit.chip` | State: LOCKED, FITTED, TIER 2, ACTIVE |
| `UiKit.meter` | Progress. Set `steps` when the units can be counted |
| `UiKit.plate` | Artwork with a kicker and title: sectors, gates, quests |
| `UiKit.empty` | An empty list: what is missing and what to do |
| `UiKit.number`, `credits` | Every figure from 1,000: `4,500 CR` |

- Buttons, tabs, chips, kickers and section titles are tracked capitals. Names,
  sentences and tooltips are sentence case.
- Type sizes at the 1440 × 900 base: title 40, subject 28–32, body and stats
  17–19, labels 14–15. Nothing below 14.
- Spacing steps are 4, 8, 12, 16, 24. Card padding is 16, or 20 on a subject.
- Amber means selected, primary or price. Cyan corners mean focus. Tier, sector
  and faction colours belong to their own subject. Red means loss or danger and
  green means gain, always beside a sign, word or shape.
- Every price shows whether it is affordable. Every disabled action says why.
- Artwork is cropped to fill, never stretched, and never sits on a visible square
  of its own backdrop.

## Map language

The radar, sector map, connected maps, destination card and legends share one
icon set, drawn by one function. Shape carries the meaning; colour supports it.

| Contact | Shape |
| --- | --- |
| You | White heading arrow |
| Outpost | Square |
| Gate | Ring in the destination's colour, labelled with its code |
| Alien | Filled diamond; larger with a second outline for heavy classes |
| Objective | Gold hollow diamond |
| Pilot, wingman | Cyan dot; the wingman dot sits in a square frame |
| Field site | Hexagon outline |
| Unsurveyed site, search area | Hexagon outline around a dot |
| Waypoint | Amber brackets around the icon and an amber line from you |

- The map is a full-screen console page rather than a small dialog. The chart is
  the subject; the contact list is grouped (places, objectives, hostiles, pilots).
- The sector map is a place: its plate art tints the ground, the flight limit and
  range rings carry real distances, and height stems reach the same plane.
- Connected maps answers four questions without hovering: where am I, where is my
  objective, what lives there and how dangerous is it, and which gate comes next.
- A jump always reads in three beats: an in-range prompt at the centre bottom
  naming the destination, the existing warp, then an arrival title with the
  sector's code, name and threat. The title never covers the aim point or blocks
  input, plays once per arrival and respects Reduce motion.

## Limits

Presentation only: prices, rewards, unlock rules, saves, network messages and
input bindings do not change. Layouts fit 960 × 600, 1440 × 900, 1920 × 1080 and
2560 × 1440 without clipping, and every action stays reachable by keyboard.
