extends Control
## The local sector chart: a tilted ground plane inside the flight limit, range
## rings around the ship, height stems and the shared map icons. FlightNavigation
## owns the view, the marker positions and picking.

const MapMarkers := preload("res://scripts/map_markers.gd")
const RIM := 72
const CONE := 12
## Where the range labels may sit, in degrees on screen and in order of choice.
const LABEL_BEARINGS: Array[float] = [38, 20, 58, 128, 150, -30, -58, -128, -150, 5, 175, 90]
const LIMIT_BEARINGS := 24
## Range rings around the ship: how many, and the steps they may take in metres.
const RANGES := 4
const RANGE_STEPS: Array[float] = [1000, 500, 250, 100, 50]
## Range rings fade out over this last share of the way to the flight limit.
const RANGE_FADE := 0.08

var navigation: FlightNavigation
var drag_button: int = MOUSE_BUTTON_NONE
var drag_distance: float = 0.0
var dragged: bool = false
var hovered_key := ""
## The contact under the pointer or focus in the list.
var listed_key := "":
	set(value):
		if value != listed_key:
			listed_key = value
			queue_redraw()
var backdrop: Texture2D
var backdrop_map := -1
var shade := GradientTexture2D.new()
var seen_view := Vector4.ZERO
var seen_motion := Vector3.INF
var seen_state := Vector4i(-1, -1, -1, -1)
var seen_keys := PackedStringArray(["", "", ""])
# The ground only changes with the view, so its geometry outlives a redraw.
var ground_view := Vector4.INF
var ground_size := Vector2.ZERO
var ground_map := -1
var disc := PackedVector2Array()
var disc_colors := PackedColorArray()
var disc_faces := PackedInt32Array()
var rim := PackedVector2Array()
## Short bearing marks inside the rim, every 10 degrees and longer every 30.
var ticks := PackedVector2Array()
var rings: Array[PackedVector2Array] = []
var ring_colors: Array[PackedColorArray] = []
## Unit circle for the rings, whose centre moves with the ship.
var circle := PackedVector2Array()
## The bearing each distance was last written at, the flight limit's at the end.
var label_bearings := PackedInt32Array()
var cone := PackedVector2Array()
var cone_colors := PackedColorArray()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	shade.fill = GradientTexture2D.FILL_RADIAL
	shade.fill_from = Vector2(0.5, 0.55)
	shade.fill_to = Vector2(1.05, 0.55)
	shade.gradient = Gradient.new()
	shade.gradient.colors = PackedColorArray([Color(0.02, 0.035, 0.05, 0.12), Color(0.016, 0.028, 0.04, 0.82)])
	disc.resize(RIM + 1)
	disc_colors.resize(RIM + 1)
	for index in RIM:
		disc_faces.append_array([0, index + 1, (index + 1) % RIM + 1])
	rim.resize(RIM + 1)
	for step in RIM + 1:
		circle.append(Vector2.from_angle(step * TAU / RIM))
	for ring in RANGES:
		var points := PackedVector2Array()
		points.resize(RIM + 1)
		rings.append(points)
		var colors := PackedColorArray()
		colors.resize(RIM + 1)
		ring_colors.append(colors)
	label_bearings.resize(RANGES + 1)
	label_bearings.fill(-1)
	cone.resize(CONE + 2)
	cone_colors.resize(CONE + 2)
	resized.connect(func(): navigation.fit_frame())
	mouse_exited.connect(func():
		hovered_key = ""
		tooltip_text = ""
		queue_redraw())


func highlighted() -> String:
	return hovered_key if not hovered_key.is_empty() else listed_key


## Changes whenever the ship or a contact moves or turns.
func motion_key() -> Vector3:
	var ship := navigation.sector.player
	var motion := ship.position + ship.basis.z * 700.0 + ship.basis.x * 300.0
	var weight := 1.0
	for contact in navigation.contacts():
		weight += 0.37
		motion += (contact["position"] as Vector3) * weight
	return motion


func view_key() -> Vector4:
	return Vector4(navigation.view_yaw, navigation.view_pitch, navigation.view_zoom * navigation.frame_zoom,
		navigation.view_offset.x + navigation.view_offset.y * 1.37 + navigation.frame_center.dot(Vector3(0.31, 0.57, 0.83)))


## True when anything on the chart moved or changed since the last call.
func changed() -> bool:
	var motion := motion_key()
	var view := view_key()
	var state := Vector4i(navigation.sector.map_id, navigation.contact_builds, HudPalette.revision + GameSettings.binding_revision, navigation.map_type_step)
	if motion == seen_motion and view == seen_view and state == seen_state and seen_keys[0] == navigation.waypoint_key and seen_keys[1] == hovered_key and seen_keys[2] == listed_key:
		return false
	seen_motion = motion
	seen_view = view
	seen_state = state
	seen_keys[0] = navigation.waypoint_key
	seen_keys[1] = hovered_key
	seen_keys[2] = listed_key
	return true


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				navigation.zoom_plot(event.position, 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
			accept_event()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if event.pressed and drag_button == MOUSE_BUTTON_NONE:
				drag_button = event.button_index
				drag_distance = 0.0
				dragged = false
				hovered_key = ""
				tooltip_text = ""
			elif not event.pressed and drag_button == event.button_index:
				var select := drag_button == MOUSE_BUTTON_LEFT and not dragged
				drag_button = MOUSE_BUTTON_NONE
				if select:
					navigation.pick_contact(event.position)
			accept_event()
	elif event is InputEventMouseMotion:
		if drag_button != MOUSE_BUTTON_NONE:
			drag_distance += event.relative.length()
			dragged = dragged or drag_distance >= 6.0
			if dragged:
				navigation.view_yaw += event.relative.x * 0.008
				navigation.view_pitch = clampf(navigation.view_pitch + event.relative.y * 0.008, -1.4, 1.4)
		else:
			hovered_key = navigation.contact_at(event.position)
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not hovered_key.is_empty() else Control.CURSOR_ARROW
			tooltip_text = ""
			for contact in navigation.contacts():
				if contact["key"] == hovered_key:
					tooltip_text = "%s / click to navigate" % contact["name"]
		queue_redraw()
		accept_event()


func _draw() -> void:
	draw_backdrop()
	update_ground()
	draw_ground()
	var labels := navigation.plot_labels(true)
	draw_ranges()
	draw_ship_cone()
	draw_course()
	draw_contacts(labels)
	draw_header()
	draw_rect(Rect2(Vector2.ZERO, size), StationUi.LINE, false, 1)


## The sector's own view, darkened until it is only the light of the place.
func draw_backdrop() -> void:
	var map := navigation.sector.map_id
	if map != backdrop_map:
		backdrop_map = map
		backdrop = UiKit.sector_art(map)
	var area := Rect2(Vector2.ZERO, size)
	var fit := maxf(size.x / backdrop.get_width(), size.y / backdrop.get_height())
	var part := size / fit
	draw_texture_rect_region(backdrop, area, Rect2((backdrop.get_size() - part) * 0.5, part), Color(0.4, 0.43, 0.47))
	draw_texture_rect(shade, area, false)


func update_ground() -> void:
	var map := navigation.sector.map_id
	var view := view_key()
	if view == ground_view and size == ground_size and map == ground_map:
		return
	ground_view = view
	ground_size = size
	ground_map = map
	var radius := Sector.flight_radius(map)
	var center := SectorMaps.origin(map)
	disc[0] = navigation.plot_point(center)
	ticks.clear()
	for step in RIM + 1:
		var bearing := Vector3(circle[step].x, 0, circle[step].y)
		rim[step] = navigation.plot_point(center + bearing * radius)
		if step < RIM:
			disc[step + 1] = rim[step]
		if step < RIM and step % 2 == 0:
			ticks.append(rim[step])
			ticks.append(navigation.plot_point(center + bearing * radius * (0.96 if step % 6 == 0 else 0.98)))


func draw_ground() -> void:
	var tint: Color = SectorMaps.MAPS[ground_map]["color"]
	disc_colors[0] = Color(StationUi.DEEP.lerp(tint, 0.055), 0.8)
	for step in RIM:
		disc_colors[step + 1] = Color(StationUi.DEEP.lerp(tint, 0.02), 0.84)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), disc_faces, disc, disc_colors)
	draw_multiline(ticks, Color(FlightHud.AMBER, 0.4), 1.0, true)
	draw_polyline(rim, Color(FlightHud.AMBER, 0.14), 8.0, true)
	draw_polyline(rim, Color(FlightHud.AMBER, 0.85), 2.0, true)


## The range between two rings: a round number that puts about three of them
## between the ship and the edge of the chart.
func range_step() -> float:
	var reach := Sector.flight_radius(navigation.sector.map_id) / (navigation.frame_zoom * navigation.view_zoom)
	for step in RANGE_STEPS:
		if step * 3.0 <= reach:
			return step
	return RANGE_STEPS[-1]


static func range_text(metres: float) -> String:
	return "%s km" % String.num(metres / 1000.0, 1).trim_suffix(".0") if metres >= 1000.0 else "%d m" % metres


## How much of a range ring is left at `position`: nothing beyond the limit.
func range_strength(position: Vector3) -> float:
	var map := navigation.sector.map_id
	return clampf((1.0 - position.distance_to(SectorMaps.origin(map)) / Sector.flight_radius(map)) / RANGE_FADE, 0.0, 1.0)


## Range rings lie level with the ship and are centred on it, so they read as
## distance from YOU. The names go on once every other caption has its place.
func draw_ranges() -> void:
	var map := navigation.sector.map_id
	var ship := navigation.sector.player.position
	var step := range_step()
	var ink := FlightHud.INK.lerp(FlightHud.LABEL, 0.4)
	for ring in RANGES:
		var reach := step * (ring + 1)
		var points := rings[ring]
		var colors := ring_colors[ring]
		var strongest := 0.0
		for index in RIM + 1:
			var spot := ship + Vector3(circle[index].x, 0, circle[index].y) * reach
			var strength := range_strength(spot)
			strongest = maxf(strongest, strength)
			points[index] = navigation.plot_point(spot)
			colors[index] = Color(ink, 0.34 * strength)
		if strongest > 0.0:
			draw_polyline_colors(points, colors, 1.0, true)
	var header := navigation.plot_header()
	var room := Rect2(0, header, size.x, size.y - header).grow(-4)
	var taken := navigation.chart_taken.duplicate()
	draw_distance(RANGES, SectorMaps.origin(map), Sector.flight_radius(map), "FLIGHT LIMIT", room, taken)
	# From the outside in: the widest one that is visible says what they measure.
	var suffix := " FROM YOU"
	for ring in range(RANGES - 1, -1, -1):
		if draw_distance(ring, ship, step * (ring + 1), range_text(step * (ring + 1)) + suffix, room, taken):
			suffix = ""


## Write a ring's name on its line, where it was last time if that is still free.
func draw_distance(ring: int, center: Vector3, reach: float, caption: String, room: Rect2, taken: Array[Rect2]) -> bool:
	var limit := ring == RANGES
	var pixels := navigation.map_pixels(14)
	var width := StationUi.FONT.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var last := label_bearings[ring]
	# The limit is named wherever any of it is in view, on whichever side has room.
	var choices := 2 * LIMIT_BEARINGS if limit else LABEL_BEARINGS.size()
	for index in range(-1, choices):
		var choice := last if index < 0 else index
		if choice < 0:
			continue
		var inside := limit and choice >= LIMIT_BEARINGS
		var degrees := wrapf(30.0 + (choice % LIMIT_BEARINGS) * 360.0 / LIMIT_BEARINGS, -180.0, 180.0) if limit else LABEL_BEARINGS[choice]
		var spot := center + Vector3.RIGHT.rotated(Vector3.UP, -deg_to_rad(degrees) - navigation.view_yaw) * reach
		if not limit and range_strength(spot) < 0.7:
			continue
		var at := navigation.plot_point(spot)
		var shift := -width * 0.5 if not limit else 14.0 if (absf(degrees) < 90.0) != inside else -width - 14.0
		var area := Rect2(at + Vector2(shift, -pixels * 0.6), Vector2(width, pixels * 1.2)).grow_individual(5, 0, 5, 0)
		if not room.encloses(area) or taken.any(func(other: Rect2): return other.intersects(area)):
			continue
		label_bearings[ring] = choice
		taken.append(area)
		if not limit:
			# The line breaks for its number.
			draw_rect(area, Color(StationUi.DEEP, 0.85))
		else:
			draw_rect(area, Color(StationUi.DEEP, 0.7))
		draw_string(StationUi.BOLD if limit else StationUi.FONT, area.position + Vector2(5, pixels * 0.94), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels,
			FlightHud.AMBER if limit else FlightHud.LABEL)
		return true
	return false


## Amber from the ship to the waypoint, with the distance where there is room.
func draw_course() -> void:
	var line := navigation.course_line()
	if line.is_empty():
		return
	var color := FlightHud.RED if navigation.destination()["key"] == "safe" else FlightHud.AMBER
	draw_line(line[0], line[1], Color(color, 0.16), 6.0, true)
	draw_line(line[0], line[1], Color(color, 0.9), 1.8, true)


func draw_course_tag() -> void:
	var area := navigation.course_tag
	if not area.has_area():
		return
	var color := FlightHud.RED if navigation.destination()["key"] == "safe" else FlightHud.AMBER
	var pixels := navigation.map_pixels(15)
	draw_rect(area, Color(StationUi.DEEP, 0.92))
	draw_rect(area, Color(color, 0.5), false, 1)
	draw_string(FlightHud.digits, area.position + Vector2(6, area.size.y * 0.5 + pixels * 0.34), navigation.course_caption(), HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


## What the pilot sees, on the plane the ship flies in.
func draw_ship_cone() -> void:
	var ship := navigation.sector.player
	var ahead := -ship.global_basis.z
	ahead.y = 0.0
	if ahead.length_squared() < 0.0001:
		return
	ahead = ahead.normalized() * Sector.flight_radius(navigation.sector.map_id) * 0.2
	var half := navigation.view_half_angle()
	cone[0] = navigation.plot_point(ship.position)
	cone_colors[0] = Color(1, 1, 1, 0.3)
	for index in CONE + 1:
		cone[index + 1] = navigation.plot_point(ship.position + ahead.rotated(Vector3.UP, half - 2.0 * half * index / CONE))
		cone_colors[index + 1] = Color(1, 1, 1, 0.02)
	draw_polygon(cone, cone_colors)


## Where the contact is above the ground. The stem breaks behind other markers,
## so it never seems to join two contacts.
func draw_stem(item: MapMarkers.Marker, color: Color) -> void:
	var covered := false
	for other in navigation.markers.items:
		covered = covered or (other != item and other.point.distance_squared_to(item.ground) < other.radius * other.radius)
	if not covered:
		draw_texture_rect(FlightHud.soft, Rect2(item.ground - Vector2(11, 5), Vector2(22, 10)), false, Color(color, 0.28))
		draw_circle(item.ground, 2.0, Color(color, 0.85), true, -1, true)
	if item.ground.distance_squared_to(item.anchor) > 9.0:
		draw_broken(item, item.ground, item.anchor, Color(color, 0.5), 1.4, covered)


## A line that leaves out what other markers cover. One that starts behind a
## marker fades in from there, so it does not seem to hang from it.
func draw_broken(item: MapMarkers.Marker, from: Vector2, to: Vector2, color: Color, width: float, covered: bool) -> void:
	var span := to - from
	var length := span.length()
	var gaps: Array[Vector2] = []
	for other in navigation.markers.items:
		if other == item:
			continue
		var along := (other.point - from).dot(span) / length
		var reach := other.radius + 3.0
		var aside := (other.point - from).length_squared() - along * along
		if aside < reach * reach:
			var half := sqrt(reach * reach - aside)
			if along + half > 0.0 and along - half < length:
				gaps.append(Vector2(along - half, along + half))
	gaps.sort()
	var at := 0.0
	for gap in gaps:
		if gap.x - at > 2.0:
			draw_line(from + span * (at / length), from + span * (gap.x / length), color, width, true)
		at = maxf(at, gap.y)
	if length - at > 2.0:
		var start := from + span * (at / length)
		if covered:
			var clear := start.lerp(to, 0.25)
			draw_polyline_colors(PackedVector2Array([clear, to]), PackedColorArray([Color(color, 0.0), Color(color, color.a * 1.3)]), width, true)
		else:
			draw_line(start, to, color, width, true)


## From a marker that made room to the dot at its true position.
func draw_displacement(item: MapMarkers.Marker, color: Color) -> void:
	var away := item.point - item.anchor
	draw_circle(item.anchor, 3.5, Color(HudPalette.INSIDE, 0.9), true, -1, true)
	draw_circle(item.anchor, 2.2, color, true, -1, true)
	var length := away.length()
	if length > item.radius + 2.0:
		draw_line(item.anchor, item.point - away * (item.radius / length), Color(color, 0.85), 1.4, true)


func draw_contacts(labels: Dictionary[String, Rect2]) -> void:
	var entries := navigation.contacts()
	var ship := navigation.sector.player
	var markers := navigation.markers
	var you := markers.by_key["you"]
	var here := you.point
	var step := navigation.map_type_step
	draw_stem(you, Color.WHITE)
	for contact in entries:
		draw_stem(markers.by_key[contact["key"]], contact["color"])
	for contact in entries:
		var item := markers.by_key[contact["key"]]
		if item.displaced():
			draw_displacement(item, contact["color"])
		if labels.has(item.key):
			draw_leader(item.point, labels[item.key], contact["color"])
	if labels.has("you"):
		draw_leader(here, labels["you"], FlightHud.INK)
	draw_course_tag()
	# Ships move, so they go underneath; gates, the waypoint and YOU stay on top.
	var lit := highlighted()
	for rank in range(MapMarkers.SHIP, MapMarkers.YOU, -1):
		for contact in entries:
			var item := markers.by_key[contact["key"]]
			if item.rank == rank:
				draw_contact(HudPalette.contact_kind(contact), contact, item.point)
				if rank == MapMarkers.WAYPOINT:
					HudPalette.symbol(self, "waypoint", item.point, 13 + step * 0.75, FlightHud.AMBER)
				if item.key == lit:
					draw_arc(item.point, 13 + step, 0, TAU, 48, Color(1, 1, 1, 0.16), 6, true)
					draw_arc(item.point, 13 + step, 0, TAU, 48, Color.WHITE, 1.5, true)
	var tip := navigation.plot_point(ship.position - ship.global_basis.z * Sector.flight_radius(navigation.sector.map_id) * 0.05) - here
	HudPalette.arrow(self, here, 8 + step * 0.5, tip.angle() if tip.length_squared() > 1.0 else -PI * 0.5, Color.WHITE)
	if labels.has("you"):
		draw_label(labels["you"], "YOU", FlightHud.INK)
	for contact in entries:
		var key: String = contact["key"]
		if labels.has(key):
			draw_label(labels[key], contact["name"], contact["color"], key == navigation.waypoint_key, key == lit)


func draw_contact(kind: String, contact: Dictionary, point: Vector2) -> void:
	var step := navigation.map_type_step
	var color: Color = contact["color"]
	match kind:
		"gate":
			# A gate is a door: the ring carries the code of where it leads.
			var radius := 12.0 + step * 0.75
			draw_circle(point, radius, Color(HudPalette.INSIDE, 0.92), true, -1, true)
			draw_arc(point, radius - 1.5, 0, TAU, 48, color, 2.6, true)
			draw_arc(point, radius + 1.5, 0, TAU, 48, Color(color, 0.25), 3.0, true)
			var code := SectorMaps.code(int((contact["key"] as String).trim_prefix("gate")))
			var pixels := 11 + roundi(step * 0.6)
			var width := StationUi.BOLD.get_string_size(code, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
			draw_string(StationUi.BOLD, point + Vector2(-width * 0.5, pixels * 0.35), code, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color.WHITE)
		"base":
			HudPalette.symbol(self, kind, point, 12.0 + step * 0.5, color)
		_:
			HudPalette.symbol(self, kind, point, 6.0 + step * 0.4, color)


## A displaced name can be closer to a neighbour than to its own marker.
func draw_leader(point: Vector2, rect: Rect2, color: Color) -> void:
	var end := point.clamp(rect.position + Vector2(5, 2), rect.end - Vector2(5, 2))
	if point.distance_squared_to(end) > 30 * 30:
		draw_line(point, end, Color(color, 0.6), 1.0, true)


func draw_label(rect: Rect2, caption: String, color: Color, selected := false, lit := false) -> void:
	# Mask the rings and stems behind the text.
	draw_rect(rect, Color("3a2712") if selected else Color("1b2a34") if lit else Color(StationUi.DEEP, 0.8))
	if selected or lit:
		draw_rect(rect, FlightHud.AMBER if selected else Color(1, 1, 1, 0.7), false, 1)
	var pixels := navigation.plot_pixels()
	draw_string(StationUi.FONT, rect.position + Vector2(navigation.PLOT_INSET, rect.size.y * 0.5 + pixels * 0.34), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels,
		Color.WHITE if selected or lit else color.lerp(FlightHud.INK, 0.35))


## The legend is drawn with the same icons, for the kinds that are here now.
func draw_header() -> void:
	var height := navigation.plot_header()
	draw_rect(Rect2(0, 0, size.x, height), Color(StationUi.DEEP, 0.78))
	draw_line(Vector2(0, height), Vector2(size.x, height), StationUi.LINE)
	var pixels := navigation.map_pixels(14)
	var middle := height * 0.5
	var zoom := "ZOOM  %d%%" % roundi(navigation.view_zoom * 100)
	var end := size.x - 14 - StationUi.FONT.get_string_size(zoom, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(StationUi.FONT, Vector2(end, middle + pixels * 0.34), zoom, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, FlightHud.LABEL)
	var font := StationUi.tracked(false, 1)
	var entries: Array[Array] = []
	var total := 0.0
	for entry: Array in LEGEND:
		var kind: String = entry[0]
		var color := FlightHud.AMBER if kind == "waypoint" else Color.WHITE
		if not kind in ["you", "waypoint"]:
			var present := false
			for contact in navigation.contacts():
				if HudPalette.contact_kind(contact) == kind:
					present = true
					color = contact["color"]
					break
			if not present:
				continue
		var width := font.get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 23
		entries.append([kind, entry[1], color, width])
		total += width
	# A small chart leaves out the first ones, which are named on the chart.
	while entries.size() > 1 and total + 12.0 * entries.size() > end - 14.0:
		total -= entries.pop_front()[3]
	var gap := minf(20.0, (end - 14.0 - total) / entries.size())
	var x := 14.0
	for entry in entries:
		if entry[0] == "gate":
			HudPalette.gate_ring(self, Vector2(x + 8, middle), 7.0, HudPalette.gate_colors(navigation.contacts()))
		else:
			HudPalette.symbol(self, entry[0], Vector2(x + 8, middle), 7.0 if entry[0] == "waypoint" else 6.0, entry[2])
		draw_string(font, Vector2(x + 23, middle + pixels * 0.34), entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, FlightHud.LABEL)
		x += entry[3] + gap


const LEGEND := [["you", "YOU"], ["waypoint", "WAYPOINT"], ["base", "OUTPOST"], ["gate", "GATE"], ["goal", "OBJECTIVE"], ["hostile", "HOSTILE"],
	["heavy", "HEAVY"], ["friend", "PILOT"], ["wingman", "AI WINGMAN"], ["site", "FIELD SITE"], ["signal", "UNSURVEYED"]]
