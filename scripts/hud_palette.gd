class_name HudPalette
extends RefCounted
## Colours and shapes for information the flight HUD codes by colour. A palette
## swaps FlightHud's role colours, so everything drawn with them follows. The
## friendly palettes also give each role one colour: aliens, gates and pilots
## otherwise carry colours of their own that repeat across roles.
## tests/accessibility_test.gd simulates each deficiency to compare the roles.

const STANDARD := 0
const RED_GREEN := 1
const BLUE_YELLOW := 2
const PALETTES: Array[Dictionary] = [
	{"hostile": Color("ff8176"), "friend": Color("66e2ee"), "base": Color("6ae9bb"), "goal": StorySites.GOLD},
	# Vermilion against blue, white and pale yellow: blue-yellow and brightness only.
	{"hostile": Color("e5432d"), "friend": Color("5aa9ff"), "base": Color("e6f0ff"), "goal": Color("fff07a")},
	# Crimson against aqua, dark teal and cream: red-green and brightness only.
	{"hostile": Color("f2304c"), "friend": Color("46dcd6"), "base": Color("35a392"), "goal": Color("ffe6b0")},
]
const INSIDE := Color(0.02, 0.035, 0.045)

static var vision := STANDARD
## Whether shapes accompany colour on markers, bars, alerts and the sector map.
static var symbols := false
## Counts changes, for text that names the colours.
static var revision := 0


static func apply(options: AccessibilityOptions) -> void:
	vision = options.vision
	symbols = options.symbols
	revision += 1
	var palette := PALETTES[vision]
	FlightHud.RED = palette["hostile"]
	FlightHud.CYAN = palette["friend"]
	FlightHud.GREEN = palette["base"]
	FlightHud.GOLD = palette["goal"]


## The colour for something with a colour of its own, such as an alien type.
static func tint(role: String, own: Color) -> Color:
	return own if vision == STANDARD else PALETTES[vision][role]


## The toughest class in each sector, drawn as a heavy contact.
static var heavies: Dictionary[String, bool] = {}
## One reusable outline per number of sides, so drawing allocates nothing.
static var outlines: Dictionary[int, PackedVector2Array] = {}


## Which icon a navigation contact takes on the radar, the chart and its lists.
static func contact_kind(contact: Dictionary) -> String:
	var key: String = contact["key"]
	if contact["ship"] is Alien:
		var alien: String = (contact["ship"] as Alien).kind
		return "heavy" if alien == StationAssault.BOSS or heavy(alien) else "hostile"
	if key == "station":
		return "base"
	if key == "safe":
		return "warning"
	if key.begins_with("story_") or key.begins_with("side") or key.begins_with("emitter"):
		return "goal"
	if key.begins_with("field"):
		return "signal" if contact.get("unsurveyed", false) else "site"
	if contact.get("bot", false):
		return "wingman"
	return "friend" if contact["ship"] != null else "gate"


static func heavy(kind: String) -> bool:
	if heavies.is_empty():
		for map: int in SectorMaps.MAPS:
			var toughest := ""
			for name: String in SectorMaps.MAPS[map]["aliens"]:
				if toughest.is_empty() or Alien.TYPES[name]["hull"] > Alien.TYPES[toughest]["hull"]:
					toughest = name
			heavies[toughest] = true
	return heavies.has(kind)


static func marker_role(ship: SpaceShip, location: Vector3, color: Color) -> String:
	if ship != null:
		return "hostile" if ship is Alien else "friend"
	if color == FlightHud.RED:
		return "warning"
	if color == FlightHud.GOLD:
		return "goal"
	return "base" if location == Sector.STATION_POSITION else "gate"


## The shared icon set. Shape carries the meaning: a square for the outpost, a
## ring for gates, a filled diamond for hostiles with a second outline for heavy
## ones, a hollow diamond for objectives, a dot for pilots, a framed dot for the
## wingman, a hexagon for field sites, with a dot until surveyed, and corner
## brackets for the waypoint.
static func symbol(canvas: CanvasItem, role: String, at: Vector2, radius: float, color: Color) -> void:
	var inside := Color(INSIDE, color.a)
	var edge := minf(2.0, radius * 0.4)
	match role:
		"you":
			arrow(canvas, at, radius, -PI * 0.5, color)
		"hostile", "goal":
			polygon(canvas, at, radius * 1.25, 4, inside, edge)
			polygon(canvas, at, radius * 1.25, 4, color)
			if role == "goal":
				polygon(canvas, at, radius * 0.6, 4, inside)
		"heavy":
			polygon(canvas, at, radius * 1.75, 4, inside, edge)
			polygon(canvas, at, radius * 1.75, 4, color)
			polygon(canvas, at, radius * 1.4, 4, inside)
			polygon(canvas, at, radius, 4, color)
		"warning":
			polygon(canvas, at, radius * 1.3, 3, inside, edge)
			polygon(canvas, at, radius * 1.3, 3, color)
			canvas.draw_line(at - Vector2(0, radius * 0.6), at + Vector2(0, radius * 0.1), inside, maxf(1.5, radius * 0.25))
			canvas.draw_circle(at + Vector2(0, radius * 0.42), maxf(0.8, radius * 0.14), inside)
		"base":
			var square := Rect2(at, Vector2.ZERO).grow(radius * 0.85)
			canvas.draw_rect(square.grow(edge * 0.75), inside)
			canvas.draw_rect(square, color)
			if radius >= 9.0:
				# Large enough to read as a structure: a frame around its core.
				canvas.draw_rect(square.grow(-radius * 0.2), inside)
				canvas.draw_rect(square.grow(-radius * 0.42), color)
		"friend":
			canvas.draw_circle(at, radius + edge * 0.75, inside, true, -1, true)
			canvas.draw_circle(at, radius, color, true, -1, true)
		"wingman":
			var frame := Rect2(at, Vector2.ZERO).grow(radius * 1.05)
			canvas.draw_rect(frame.grow(edge * 0.75), inside)
			canvas.draw_rect(frame, color, false, maxf(1.0, radius * 0.24))
			canvas.draw_circle(at, radius * 0.55, color, true, -1, true)
		"site", "signal":
			polygon(canvas, at, radius * 1.1, 6, inside, edge)
			polygon(canvas, at, radius * 1.1, 6, color)
			polygon(canvas, at, radius * 0.78, 6, inside)
			if role == "signal":
				canvas.draw_circle(at, radius * 0.36, color, true, -1, true)
		"waypoint":
			var arm := radius * 0.5
			var width := maxf(1.0, radius * 0.15)
			for index in 4:
				var out := Vector2(1 if index % 2 else -1, 1 if index > 1 else -1)
				var corner := at + out * radius
				canvas.draw_line(corner + Vector2(out.x * width * 0.5, 0), corner - Vector2(out.x * arm, 0), color, width)
				canvas.draw_line(corner, corner - Vector2(0, out.y * arm), color, width)
		_:
			canvas.draw_circle(at, radius + edge * 0.75, inside, true, -1, true)
			canvas.draw_arc(at, radius * 0.85, 0, TAU, 32, color, maxf(1.0, radius * 0.3), true)


## The legend's gate ring. Gates take the colour of the sector behind them, so
## the ring is divided between the colours that are on show.
static func gate_ring(canvas: CanvasItem, at: Vector2, radius: float, colors: PackedColorArray) -> void:
	symbol(canvas, "gate", at, radius, colors[0])
	for index in range(1, colors.size()):
		var from := -PI * 0.5 + TAU * index / colors.size()
		canvas.draw_arc(at, radius * 0.85, from, from + TAU / colors.size(), 16, colors[index], maxf(1.0, radius * 0.3), true)


## The distinct colours of the gates among `contacts`.
static func gate_colors(contacts: Array[Dictionary]) -> PackedColorArray:
	var colors := PackedColorArray()
	for contact in contacts:
		if contact_kind(contact) == "gate" and not colors.has(contact["color"]):
			colors.append(contact["color"])
	return colors


## The pilot's own heading arrow; `angle` is the direction it points on screen.
static func arrow(canvas: CanvasItem, at: Vector2, radius: float, angle: float, color: Color) -> void:
	for layer in 2:
		var size := radius * 1.35 if layer == 0 else radius
		var points := outline(4)
		points[0] = at + Vector2(size * 1.25, 0).rotated(angle)
		points[1] = at + Vector2(-size * 0.95, size * 0.9).rotated(angle)
		points[2] = at + Vector2(-size * 0.45, 0).rotated(angle)
		points[3] = at + Vector2(-size * 0.95, -size * 0.9).rotated(angle)
		canvas.draw_colored_polygon(points, Color(INSIDE, color.a) if layer == 0 else color)


static func outline(sides: int) -> PackedVector2Array:
	if not outlines.has(sides):
		var points := PackedVector2Array()
		points.resize(sides)
		outlines[sides] = points
	return outlines[sides]


static func polygon(canvas: CanvasItem, at: Vector2, radius: float, sides: int, color: Color, margin: float = 0.0) -> void:
	var points := outline(sides)
	for index in sides:
		points[index] = at + Vector2.from_angle(-PI * 0.5 + index * TAU / sides) * (radius + margin)
	canvas.draw_colored_polygon(points, color)
