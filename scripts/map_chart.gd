extends Control
## The local sector chart: a tilted ground plane with real distances, height
## stems and the shared map icons. FlightNavigation owns the view and picking.

const RIM := 72
const CONE := 12
## Where the range labels may sit, in degrees on screen and in order of choice.
const LABEL_BEARINGS: Array[float] = [38, 20, 58, 128, 150, -30, -58, -128, -150]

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
var rings: Array[PackedVector2Array] = []
var grid := PackedVector2Array()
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
	for ring in 4:
		var points := PackedVector2Array()
		points.resize(RIM + 1)
		rings.append(points)
	cone.resize(CONE + 2)
	cone_colors.resize(CONE + 2)
	resized.connect(func(): navigation.fit_frame())
	mouse_exited.connect(func():
		hovered_key = ""
		tooltip_text = ""
		queue_redraw())


func highlighted() -> String:
	return hovered_key if not hovered_key.is_empty() else listed_key


## True when anything on the chart moved or changed since the last call.
func changed() -> bool:
	var ship := navigation.sector.player
	var motion := ship.position + ship.basis.z * 700.0 + ship.basis.x * 300.0
	var weight := 1.0
	for contact in navigation.contacts():
		weight += 0.37
		motion += (contact["position"] as Vector3) * weight
	var view := Vector4(navigation.view_yaw, navigation.view_pitch, navigation.view_zoom * navigation.frame_zoom,
		navigation.view_offset.x + navigation.view_offset.y * 1.37 + navigation.frame_center.dot(Vector3(0.31, 0.57, 0.83)))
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
	draw_course(labels)
	draw_ship_cone()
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
	var view := seen_view
	if view == ground_view and size == ground_size and map == ground_map:
		return
	ground_view = view
	ground_size = size
	ground_map = map
	var radius := Sector.flight_radius(map)
	var center := SectorMaps.origin(map)
	for ring in rings.size():
		var points := rings[ring]
		for step in RIM + 1:
			points[step] = navigation.plot_point(center + Vector3.RIGHT.rotated(Vector3.UP, step * TAU / RIM) * radius * (ring + 1) / rings.size())
	disc[0] = navigation.plot_point(center)
	for step in RIM:
		disc[step + 1] = rings[-1][step]
	# Lines every eighth of the radius, cut to the edge of the disc.
	grid.clear()
	for line in range(-7, 8):
		var across := radius * line / 8.0
		if line == 0:
			continue
		var reach := sqrt(radius * radius - across * across)
		for end: Vector3 in [Vector3(-reach, 0, across), Vector3(reach, 0, across), Vector3(across, 0, -reach), Vector3(across, 0, reach)]:
			grid.append(navigation.plot_point(center + end))
	for end: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		grid.append(navigation.plot_point(center + end * radius))


func draw_ground() -> void:
	var tint: Color = SectorMaps.MAPS[ground_map]["color"]
	disc_colors[0] = Color(StationUi.DEEP.lerp(tint, 0.055), 0.8)
	for step in RIM:
		disc_colors[step + 1] = Color(StationUi.DEEP.lerp(tint, 0.02), 0.84)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), disc_faces, disc, disc_colors)
	draw_multiline(grid, Color(tint.lerp(FlightHud.MUTED, 0.5), 0.13), 1.0)
	for ring in rings.size() - 1:
		draw_polyline(rings[ring], Color(tint.lerp(FlightHud.INK, 0.4), 0.26), 1.0, true)
	draw_polyline(rings[-1], Color(FlightHud.AMBER, 0.12), 7.0, true)
	draw_polyline(rings[-1], Color(FlightHud.AMBER, 0.75), 1.5, true)


## Distances sit on their rings, drawn before the contacts so those stay on top.
func draw_ranges(labels: Dictionary[String, Rect2]) -> void:
	var map := navigation.sector.map_id
	var radius := Sector.flight_radius(map)
	var pixels := navigation.map_pixels(14)
	var header := navigation.plot_header()
	var room := Rect2(0, header, size.x, size.y - header).grow(-4)
	var taken: Array[Rect2] = labels.values()
	for contact in navigation.contacts():
		taken.append(Rect2(navigation.plot_point(contact["position"]), Vector2.ZERO).grow(12))
	for ring in rings.size():
		var reach := radius * (ring + 1) / rings.size()
		var limit := ring == rings.size() - 1
		var caption := "%s km" % String.num(reach / 1000.0, 1).trim_suffix(".0") if reach >= 1000.0 else "%d m" % reach
		if limit:
			caption = "FLIGHT LIMIT  " + caption
		var width := StationUi.FONT.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		for degrees in LABEL_BEARINGS:
			var bearing := Vector3.RIGHT.rotated(Vector3.UP, -deg_to_rad(degrees) - navigation.view_yaw)
			var at := navigation.plot_point(SectorMaps.origin(map) + bearing * reach)
			var shift := -width * 0.5 if not limit else 12.0 if absf(degrees) < 90.0 else -width - 12.0
			var area := Rect2(at + Vector2(shift, -pixels * 0.6), Vector2(width, pixels * 1.2))
			if not room.encloses(area) or taken.any(func(other: Rect2): return other.intersects(area)):
				continue
			draw_string(StationUi.FONT, area.position + Vector2(0, pixels * 0.94), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels,
				Color(FlightHud.AMBER, 0.9) if limit else Color(FlightHud.LABEL, 0.75))
			break


## Amber from the ship to the waypoint, with the distance where there is room.
func draw_course(labels: Dictionary[String, Rect2]) -> void:
	draw_ranges(labels)
	var target := navigation.destination()
	var ship := navigation.sector.player.position
	var start := navigation.plot_point(ship)
	var finish := navigation.plot_point(target["position"])
	var course := finish - start
	var length := course.length()
	var clear := 26.0 + navigation.map_type_step
	if length < clear * 2.0:
		return
	var along := course / length
	var color := FlightHud.RED if target["key"] == "safe" else FlightHud.AMBER
	start += along * clear * 0.7
	finish -= along * clear * 0.7
	draw_line(start, finish, Color(color, 0.16), 6.0, true)
	draw_line(start, finish, Color(color, 0.9), 1.8, true)
	var caption := FlightHud.number(ship.distance_to(target["position"])) + " m"
	var pixels := navigation.map_pixels(15)
	var extent := Vector2(FlightHud.digits.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 12, pixels + 6)
	for share: float in [0.5, 0.38, 0.62, 0.26, 0.74]:
		var area := Rect2(start.lerp(finish, share) - extent * 0.5, extent)
		if length < extent.x + clear * 1.6 or labels.values().any(func(label: Rect2): return label.intersects(area)) \
				or navigation.contacts().any(func(contact: Dictionary): return area.grow(9).has_point(navigation.plot_point(contact["position"]))):
			continue
		draw_rect(area, Color(StationUi.DEEP, 0.92))
		draw_rect(area, Color(color, 0.5), false, 1)
		draw_string(FlightHud.digits, area.position + Vector2(6, extent.y * 0.5 + pixels * 0.34), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
		break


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


func draw_stem(position: Vector3, color: Color) -> void:
	var ground := navigation.plot_floor(position)
	var point := navigation.plot_point(position)
	draw_texture_rect(FlightHud.soft, Rect2(ground - Vector2(11, 5), Vector2(22, 10)), false, Color(color, 0.28))
	draw_circle(ground, 2.0, Color(color, 0.85), true, -1, true)
	if ground.distance_squared_to(point) > 9.0:
		draw_line(ground, point, Color(color, 0.5), 1.4, true)


func draw_contacts(labels: Dictionary[String, Rect2]) -> void:
	var entries := navigation.contacts()
	var ship := navigation.sector.player
	var here := navigation.plot_point(ship.position)
	var step := navigation.map_type_step
	draw_stem(ship.position, Color.WHITE)
	for contact in entries:
		draw_stem(contact["position"], contact["color"])
	if labels.has("you"):
		draw_leader(here, labels["you"], FlightHud.INK)
	for contact in entries:
		if labels.has(contact["key"]):
			draw_leader(navigation.plot_point(contact["position"]), labels[contact["key"]], contact["color"])
	# Moving contacts can sit right on a place, so places go underneath.
	for places: bool in [true, false]:
		for contact in entries:
			var kind := HudPalette.contact_kind(contact)
			if (kind in ["base", "gate"]) == places:
				draw_contact(kind, contact)
	var tip := navigation.plot_point(ship.position - ship.global_basis.z * Sector.flight_radius(navigation.sector.map_id) * 0.05) - here
	HudPalette.arrow(self, here, 8 + step * 0.5, tip.angle() if tip.length_squared() > 1.0 else -PI * 0.5, Color.WHITE)
	if labels.has("you"):
		draw_label(labels["you"], "YOU", FlightHud.INK)
	var lit := highlighted()
	for contact in entries:
		var key: String = contact["key"]
		var point := navigation.plot_point(contact["position"])
		var selected := key == navigation.waypoint_key
		if selected:
			# The chosen waypoint stays readable when another contact crosses it.
			draw_contact(HudPalette.contact_kind(contact), contact)
			HudPalette.symbol(self, "waypoint", point, 13 + step * 0.75, FlightHud.AMBER)
		if key == lit:
			draw_arc(point, 13 + step, 0, TAU, 48, Color(1, 1, 1, 0.16), 6, true)
			draw_arc(point, 13 + step, 0, TAU, 48, Color.WHITE, 1.5, true)
		if labels.has(key):
			draw_label(labels[key], contact["name"], contact["color"], selected, key == lit)


func draw_contact(kind: String, contact: Dictionary) -> void:
	var step := navigation.map_type_step
	var point := navigation.plot_point(contact["position"])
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
	# Mask the grid and stems behind the text.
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
					color = FlightHud.GREEN if kind == "gate" else contact["color"]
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
		HudPalette.symbol(self, entry[0], Vector2(x + 8, middle), 7.0 if entry[0] == "waypoint" else 6.0, entry[2])
		draw_string(font, Vector2(x + 23, middle + pixels * 0.34), entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, FlightHud.LABEL)
		x += entry[3] + gap


const LEGEND := [["you", "YOU"], ["waypoint", "WAYPOINT"], ["base", "OUTPOST"], ["gate", "GATE"], ["goal", "OBJECTIVE"], ["hostile", "HOSTILE"],
	["heavy", "HEAVY"], ["friend", "PILOT"], ["wingman", "AI WINGMAN"], ["site", "FIELD SITE"], ["signal", "UNSURVEYED"]]
