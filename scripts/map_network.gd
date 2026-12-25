extends Control
## The connected maps: every sector as its own view, the gates between them and
## the route to wherever the pilot is looking.

## Left to right in flying order. M3 and M4 share a column, and an open gate
## arena sits under M1.
const COLUMN := {0: 0, 1: 1, 2: 2, 3: 2, SectorMaps.LAST_LIGHT: 3}
## Where a plate's subject sits across its width, when that is off centre.
const FOCUS := {SectorMaps.LAST_LIGHT: 0.82}

var navigation: FlightNavigation
var hovered_map := -1
var keyboard_map := -1
var art: Dictionary[int, Texture2D] = {}
var floor_scrim := GradientTexture2D.new()
var seen := PackedInt64Array([-9, 0, 0, 0, 0])


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	floor_scrim.gradient = Gradient.new()
	floor_scrim.gradient.offsets = PackedFloat32Array([0.0, 0.4, 0.8])
	floor_scrim.gradient.colors = PackedColorArray([Color("040a10f2"), Color("040a1096"), Color("040a1000")])
	floor_scrim.fill_from = Vector2(0, 1)
	floor_scrim.fill_to = Vector2.ZERO
	mouse_exited.connect(func():
		hovered_map = -1
		tooltip_text = ""
		queue_redraw())
	focus_exited.connect(func():
		keyboard_map = -1
		queue_redraw())


## "Marauder x3, Warden x2", as stationed in the sector.
static func enemies(map: int) -> String:
	var counts := {}
	for kind: String in SectorMaps.MAPS[map]["aliens"]:
		counts[kind] = int(counts.get(kind, 0)) + 1
	return ", ".join(counts.keys().map(func(kind: String): return kind if counts[kind] == 1 else "%s ×%d" % [kind, counts[kind]]))


static func threat(map: int) -> String:
	return "Gate boss" if GalaxyGates.is_arena(map) else "Home" if map == 0 else "Tier %d" % ExpeditionSites.ledger_slot(map)


## The arena worth showing: the one the pilot is in, or the open portal's.
func arena_map() -> int:
	return navigation.sector.map_id if GalaxyGates.is_arena(navigation.sector.map_id) else navigation.sector.open_rift


func nodes() -> Array[int]:
	var result := SectorMaps.network_maps()
	if arena_map() >= 0:
		result.append(arena_map())
	return result


func links() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for source: int in SectorMaps.GATES:
		for destination: int in SectorMaps.GATES[source]:
			if source < destination:
				result.append(Vector2i(source, destination))
	if arena_map() >= 0:
		result.append(Vector2i(0, arena_map()))
	return result


func shown_map() -> int:
	if hovered_map >= 0 or keyboard_map >= 0:
		return hovered_map if hovered_map >= 0 else keyboard_map
	var goal := navigation.objective_map()
	return goal if goal >= 0 else navigation.sector.map_id


func map_rect(map: int) -> Rect2:
	var arena := GalaxyGates.is_arena(map)
	var gap := 60.0
	var dimensions := Vector2(size.x * 0.205, minf(size.x * 0.19, (size.y - gap - 24) * 0.5))
	var row := 0.0
	if arena or map == 3:
		row = 0.5
	elif map == 2 or (map == 0 and arena_map() >= 0):
		row = -0.5
	if row == 0.0:
		# A sector alone in its column has the height for a larger view.
		dimensions.y = minf(dimensions.y * 1.4, size.y - 24)
	var column: int = 0 if arena else COLUMN[map]
	return Rect2(Vector2(size.x * (0.1145 + 0.257 * column), size.y * 0.5 + row * (dimensions.y + gap)) - dimensions * 0.5, dimensions)


func link_points(source: int, destination: int) -> PackedVector2Array:
	var a := map_rect(source)
	var b := map_rect(destination)
	if absf(a.get_center().x - b.get_center().x) < 1.0:
		return PackedVector2Array([Vector2(a.get_center().x, a.end.y), Vector2(b.get_center().x, b.position.y)])
	var start := Vector2(a.end.x, a.get_center().y)
	var end := Vector2(b.position.x, b.get_center().y)
	if absf(start.y - end.y) < 1.0:
		return PackedVector2Array([start, end])
	# Links leaving the same side each get their own gate.
	var side := signf(end.y - start.y) * 18.0
	if a.size.y > b.size.y:
		start.y += side
	else:
		end.y -= side
	var rail := (start.x + end.x) * 0.5
	var bevel := minf(16.0, absf(end.y - start.y) * 0.5)
	var turn := signf(end.y - start.y) * bevel
	return PackedVector2Array([start, Vector2(rail - bevel, start.y), Vector2(rail, start.y + turn), Vector2(rail, end.y - turn), Vector2(rail + bevel, end.y), end])


## The next map on the way, through an open portal or an arena's exit too.
func hop(map: int) -> int:
	return next_map(navigation.sector.map_id, map)


static func next_map(source: int, map: int) -> int:
	if GalaxyGates.is_arena(map) and source != map:
		return map if source == 0 else SectorMaps.first_hop(source, 0)
	return SectorMaps.first_hop(source, map)


## Every map from here to `destination`, both included.
func path(destination: int) -> Array[int]:
	var result: Array[int] = [navigation.sector.map_id]
	while destination >= 0 and result[-1] != destination and result.size() <= SectorMaps.MAPS.size():
		var next := next_map(result[-1], destination)
		if next < 0:
			break
		result.append(next)
	return result


func route_edges(destination: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var maps := path(destination)
	for index in maps.size() - 1:
		result.append(Vector2i(mini(maps[index], maps[index + 1]), maxi(maps[index], maps[index + 1])))
	return result


func select_map(map: int) -> void:
	var next := hop(map)
	if next >= 0:
		navigation.choose_contact("gate%d" % next)


## True when the network or what it highlights changed since the last call.
func changed() -> bool:
	var state := [navigation.sector.map_id * 100 + navigation.sector.open_rift, hovered_map * 100 + keyboard_map,
		navigation.objective_map(), HudPalette.revision + GameSettings.binding_revision, navigation.map_type_step]
	var different := false
	for index in state.size():
		if seen[index] != state[index]:
			seen[index] = state[index]
			different = true
	return different


func _draw() -> void:
	var here := navigation.sector.map_id
	var goal := navigation.objective_map()
	var picked := hovered_map if hovered_map >= 0 else keyboard_map
	var route := path(picked if picked >= 0 else goal)
	draw_rect(Rect2(Vector2.ZERO, size), Color(StationUi.DEEP, 0.9))
	for x in range(20, int(size.x), 40):
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(StationUi.LINE, 0.16))
	for y in range(20, int(size.y), 40):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(StationUi.LINE, 0.16))
	draw_rect(Rect2(Vector2.ZERO, size), StationUi.LINE, false, 1)
	for link in links():
		draw_link(link.x, link.y, route)
	for map in nodes():
		draw_sector(map, map == here, map == goal, map == picked, route.size() > 1 and route[1] == map)
	for link in links():
		draw_ports(link.x, link.y)


## Links run both ways, so only a route shows a direction.
func draw_link(source: int, destination: int, route: Array[int]) -> void:
	var points := link_points(source, destination)
	var forward := route.find(source) >= 0 and route.find(destination) == route.find(source) + 1
	var backward := route.find(destination) >= 0 and route.find(source) == route.find(destination) + 1
	var active := forward or backward
	if backward:
		points.reverse()
	draw_polyline(points, Color(StationUi.DEEP, 0.9), 9, true)
	if active:
		draw_polyline(points, Color(FlightHud.AMBER, 0.2), 11, true)
	draw_polyline(points, FlightHud.AMBER if active else Color("5d7d8e"), 4.0 if active else 3.0, true)
	if active:
		var from := points[points.size() / 2 - 1]
		var to := points[points.size() / 2]
		var along := from.direction_to(to)
		var tip := (from + to) * 0.5 + along * 9
		draw_colored_polygon(PackedVector2Array([tip, tip - along * 17 + along.orthogonal() * 10, tip - along * 17 - along.orthogonal() * 10]), FlightHud.AMBER)


## A gate at each end, in the colour of the sector it leads to.
func draw_ports(source: int, destination: int) -> void:
	var points := link_points(source, destination)
	for index in 2:
		var color := HudPalette.tint("base", SectorMaps.MAPS[destination if index == 0 else source]["color"])
		draw_circle(points[-index], 13, StationUi.DEEP, true, -1, true)
		HudPalette.symbol(self, "gate", points[-index], 10, color)


func draw_sector(map: int, here: bool, goal: bool, picked: bool, next: bool) -> void:
	var rect := map_rect(map)
	var color: Color = SectorMaps.MAPS[map]["color"]
	var border := FlightHud.AMBER if picked else Color.WHITE if here else color
	draw_rect(Rect2(rect.position + Vector2(5, 7), rect.size), Color(0, 0, 0, 0.45))
	if here or picked:
		draw_rect(rect.grow(6), Color(border, 0.12))
		draw_rect(rect.grow(3), Color(border, 0.22))
	if not art.has(map):
		art[map] = UiKit.sector_art(map)
	var texture := art[map]
	var fit := maxf(rect.size.x / texture.get_width(), rect.size.y / texture.get_height())
	var part := rect.size / fit
	draw_texture_rect_region(texture, rect, Rect2((texture.get_size() - part) * Vector2(FOCUS.get(map, 0.5), 0.5), part))
	draw_texture_rect(floor_scrim, rect, false)
	draw_rect(rect, Color(border, 1.0 if here or picked else 0.55), false, 2 if here or picked else 1)
	draw_rect(Rect2(rect.position.x, rect.end.y - 4, rect.size.x if here else 72.0, 4), color)
	var pad := 14.0
	var code := SectorMaps.code(map)
	var large := navigation.map_pixels(30)
	draw_texture_rect(FlightHud.soft, Rect2(rect.position, Vector2(large * 2.6, large * 1.9)), false, Color(0.016, 0.03, 0.045, 0.75))
	draw_text(StationUi.BOLD, rect.position + Vector2(pad, pad + large * 0.72), code, large, color)
	# Markers stack from the top right corner, away from the code.
	var y := rect.position.y + 10
	if here:
		y = draw_marker(rect.end.x - 10, y, "you", "YOU ARE HERE", Color.WHITE)
	if goal:
		y = draw_marker(rect.end.x - 10, y, "goal", "OBJECTIVE", FlightHud.GOLD)
	if next:
		draw_marker(rect.end.x - 10, y, "gate", "NEXT GATE", FlightHud.AMBER)
	var small := navigation.map_pixels(16)
	var base := draw_kinds(Vector2(rect.position.x + pad, rect.end.y - 18), map, small, rect.size.x - pad * 2) - small - 8
	draw_text(StationUi.BOLD, Vector2(rect.position.x + pad, base), SectorMaps.MAPS[map]["name"].get_slice(" / ", 1), navigation.map_pixels(25), Color.WHITE)
	draw_text(StationUi.tracked(true, 2), Vector2(rect.position.x + pad, base - navigation.map_pixels(25) - 2), threat(map).to_upper(),
		navigation.map_pixels(15), FlightHud.LABEL if map == 0 else FlightHud.RED)


## Which aliens live here: their icon and name. Narrow cards wrap, growing
## upwards from `at`. Returns the baseline of the top line.
func draw_kinds(at: Vector2, map: int, pixels: int, room: float) -> float:
	var lines: Array[Array] = [[]]
	var x := 0.0
	var listed: Array[String] = []
	for kind: String in SectorMaps.MAPS[map]["aliens"]:
		if kind in listed:
			continue
		listed.append(kind)
		var width := StationUi.FONT.get_string_size(kind, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 20
		if x > 0.0 and x + width > room:
			lines.append([])
			x = 0.0
		lines[-1].append([kind, x])
		x += width + 14
	var top := at.y - (lines.size() - 1) * (pixels + 5)
	for line in lines.size():
		for entry: Array in lines[line]:
			var spot := Vector2(at.x + entry[1], top + line * (pixels + 5))
			HudPalette.symbol(self, "heavy" if HudPalette.heavy(entry[0]) else "hostile", spot + Vector2(7, -pixels * 0.34), 5, FlightHud.RED)
			draw_text(StationUi.FONT, spot + Vector2(20, 0), entry[0], pixels, FlightHud.INK)
	return top


func draw_marker(right: float, top: float, kind: String, caption: String, color: Color) -> float:
	var pixels := navigation.map_pixels(14)
	var font := StationUi.tracked(true, 1)
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 38
	var area := Rect2(right - width, top, width, pixels + 11)
	draw_rect(area, Color(StationUi.DEEP, 0.92))
	draw_rect(area, Color(color, 0.85), false, 1)
	HudPalette.symbol(self, kind, Vector2(area.position.x + 14, area.get_center().y), 5.5, color)
	draw_string(font, Vector2(area.position.x + 28, area.get_center().y + pixels * 0.35), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
	return area.end.y + 5


func draw_text(font: Font, at: Vector2, content: String, pixels: int, color: Color) -> void:
	draw_string(font, at + Vector2(0, 2), content, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(0, 0, 0, 0.8))
	draw_string(font, at, content, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


func map_at(point: Vector2) -> int:
	for map in nodes():
		if map_rect(map).has_point(point):
			return map
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var map := map_at(event.position)
		if map == hovered_map:
			return
		hovered_map = map
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if map >= 0 and map != navigation.sector.map_id else Control.CURSOR_ARROW
		tooltip_text = ""
		if map >= 0:
			tooltip_text = SectorMaps.MAPS[map]["description"]
			if hop(map) >= 0:
				tooltip_text += "\nSet waypoint to " + SectorMaps.MAPS[hop(map)]["name"]
		queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var map := map_at(event.position)
		if map >= 0:
			select_map(map)
			accept_event()
	elif event is InputEventKey and event.pressed:
		if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			var maps := nodes()
			var index := maps.find(keyboard_map if keyboard_map >= 0 else navigation.sector.map_id)
			keyboard_map = maps[posmod(index + (-1 if event.keycode in [KEY_LEFT, KEY_UP] else 1), maps.size())]
			hovered_map = -1
			queue_redraw()
			accept_event()
		elif event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and keyboard_map >= 0:
			select_map(keyboard_map)
			accept_event()
