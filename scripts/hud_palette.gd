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


## Names the sector map's markers when they differ from its usual colours.
static func legend() -> String:
	if symbols:
		return "White: you / Diamond: aliens / Dot: pilots / Square: outpost / Ring: gates and sites / Hollow diamond: objective"
	return ["", "White: you / Red: aliens / Blue: pilots / Pale blue: outpost and gates / Yellow: objective",
		"White: you / Red: aliens / Aqua: pilots / Dark teal: outpost and gates / Cream: objective"][vision]


static func contact_role(contact: Dictionary) -> String:
	var key: String = contact["key"]
	if key.begins_with("alien"):
		return "hostile"
	if key == "station":
		return "base"
	if key.begins_with("story_"):
		return "goal"
	return "friend" if contact["ship"] != null else "gate"


static func marker_role(ship: SpaceShip, location: Vector3, color: Color) -> String:
	if ship != null:
		return "hostile" if ship is Alien else "friend"
	if color == FlightHud.RED:
		return "warning"
	if color == FlightHud.GOLD:
		return "goal"
	return "base" if location == Sector.STATION_POSITION else "gate"


## The radar's shapes: a diamond for hostiles, a dot for pilots, a square for
## the outpost, a ring for gates and sites, and a hollow diamond for objectives.
static func symbol(canvas: CanvasItem, role: String, at: Vector2, radius: float, color: Color) -> void:
	var inside := Color(INSIDE, color.a)
	match role:
		"hostile", "goal":
			polygon(canvas, at, radius * 1.25, 4, inside, 2.0)
			polygon(canvas, at, radius * 1.25, 4, color)
			if role == "goal":
				polygon(canvas, at, radius * 0.6, 4, inside)
		"warning":
			polygon(canvas, at, radius * 1.3, 3, inside, 2.0)
			polygon(canvas, at, radius * 1.3, 3, color)
			canvas.draw_line(at - Vector2(0, radius * 0.6), at + Vector2(0, radius * 0.1), inside, maxf(1.5, radius * 0.25))
			canvas.draw_circle(at + Vector2(0, radius * 0.42), maxf(0.8, radius * 0.14), inside)
		"base":
			var square := Rect2(at, Vector2.ZERO).grow(radius * 0.85)
			canvas.draw_rect(square.grow(1.5), inside)
			canvas.draw_rect(square, color)
		"friend":
			canvas.draw_circle(at, radius + 1.5, inside, true, -1, true)
			canvas.draw_circle(at, radius, color, true, -1, true)
		_:
			canvas.draw_circle(at, radius + 1.5, inside, true, -1, true)
			canvas.draw_arc(at, radius * 0.85, 0, TAU, 24, color, maxf(1.5, radius * 0.35), true)


static func polygon(canvas: CanvasItem, at: Vector2, radius: float, sides: int, color: Color, margin: float = 0.0) -> void:
	var points := PackedVector2Array()
	for index in sides:
		points.append(at + Vector2.from_angle(-PI * 0.5 + index * TAU / sides) * (radius + margin))
	canvas.draw_colored_polygon(points, color)
