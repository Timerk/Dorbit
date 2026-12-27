class_name FlightNavigation
extends Control
## Navigation display and autopilot status. Combat selection keeps its authoritative rules.

const RANGES: Array[float] = [250.0, 500.0, 1000.0, 2400.0, 8000.0]
const RADAR_RINGS := [21, 42]
const SCOPE := 62.0
const BLIP_LIMIT := SCOPE - 4.0
const HEADING_TIP := Vector2(0, -74)
## The scope is drawn RADAR_ZOOM times larger than its SCOPE units, so contact
## placement keeps its exact projection while the instrument reads at A's size.
const RADAR_SIZE := Vector2(300, 224)
const RADAR_ZOOM := 1.45
const RADAR_CENTER := Vector2(RADAR_SIZE.x - 104, RADAR_SIZE.y * 0.5)
const SWEEP_SECONDS := 3.2
const SWEEP_TRAIL := 1.1
var sector: Sector
var range_index: int = 1
var manual_waypoint := false
var waypoint_key := "station":
	set(value):
		waypoint_key = value
		# Map transitions and target loss can assign even the same gate again.
		manual_waypoint = false
var guided_step := -1
var last_target: SpaceShip
var overview: PanelContainer
var overview_shared: bool = false
var plot: SectorPlot
var contact_list: VBoxContainer
var contact_buttons: Dictionary[String, Button] = {}
var range_less: Button
var range_more: Button
var map_button: Button
var autopilot_status: Label
var reset_button: Button
var view_yaw: float = -0.55
var view_pitch: float = atan2(0.55, 0.7)
var view_zoom: float = 1.0
var view_offset := Vector2.ZERO
var font: Font = StationUi.FONT
var info: Label
var overview_title: Label
var overview_hint: Label
var overview_legend: Label
var back_button: Button
var sidebar: PanelContainer
var contact_heading: Label
var map_type_step := 0
var tabs: TabContainer
var network_plot: NetworkPlot
const FieldJournal := preload("res://scripts/field_journal.gd")
var journal: FieldJournal
var field_contacts := 0
var guided_side := -1
var survey_notice := ""
var survey_key := Vector3i(-1, -1, -1)
var survey_elapsed := 0.0
var contact_cache: Array[Dictionary] = []
var friend_labels: Dictionary[int, String] = {}
var contact_cache_map := -1
var contact_builds := 0
var contact_buttons_build := -1
var safe_contact := {"key": "safe", "name": "Safe space", "position": Vector3.ZERO, "color": FlightHud.RED, "ship": null}
var sector_style := StationUi.style(StationUi.SURFACE, FlightHud.LINE)
var radar_title := ""
var radar_title_state := Vector2i(-1, -1)
var blips: Dictionary[String, RadarBlip] = {}
var visible_blips: Array[RadarBlip] = []
var last_scan := -1.0
var guidance_name := ""
var guidance_title := ""
var overview_state := Vector3i(-1, -1, -1)
var info_color := Color.TRANSPARENT
var radar_buttons: Array[Button] = []
var range_buttons: Array[Button] = []
var drew_instruments := true
var plates: HudPlates
var sweep_points := PackedVector2Array()
var sweep_colors := PackedColorArray()
var icon_points := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
## The forward view cone: centre plus an arc of points.
var cone_points := PackedVector2Array()


class NetworkPlot extends Control:
	var navigation: FlightNavigation
	var hovered_map := -1
	var keyboard_map := -1
	const POINTS := {0: Vector2(0.128, 0.5), 1: Vector2(0.376, 0.5), 2: Vector2(0.624, 0.26),
		3: Vector2(0.624, 0.74), SectorMaps.LAST_LIGHT: Vector2(0.872, 0.74)}
	const PICTURES := {
		0: preload("res://assets/ui/maps/m1.png"), 1: preload("res://assets/ui/maps/m2.png"),
		2: preload("res://assets/ui/maps/m3.png"), 3: preload("res://assets/ui/maps/m4.png"),
		SectorMaps.LAST_LIGHT: preload("res://assets/ui/maps/m5.png"),
	}

	func _ready() -> void:
		focus_mode = Control.FOCUS_ALL
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mouse_exited.connect(func():
			hovered_map = -1
			tooltip_text = ""
			queue_redraw())
		focus_exited.connect(func():
			keyboard_map = -1
			queue_redraw())

	func map_rect(map: int) -> Rect2:
		var dimensions := Vector2(size.x * 0.208, minf(size.x * 0.17, (size.y - 76) * 0.46))
		return Rect2(size * POINTS[map] - dimensions * 0.5, dimensions)

	func link_points(source: int, destination: int) -> PackedVector2Array:
		var a := map_rect(source)
		var b := map_rect(destination)
		if source == 2 and destination == 3:
			return PackedVector2Array([Vector2(a.get_center().x, a.end.y), Vector2(b.get_center().x, b.position.y)])
		var start := Vector2(a.end.x, a.get_center().y)
		var end := Vector2(b.position.x, b.get_center().y)
		var rail := (start.x + end.x) * 0.5
		return PackedVector2Array([start, Vector2(rail, start.y), Vector2(rail, end.y), end])

	func route_edges(destination: int) -> Array[Vector2i]:
		var result: Array[Vector2i] = []
		var source := navigation.sector.map_id
		while destination >= 0 and source != destination:
			var hop := SectorMaps.first_hop(source, destination)
			if hop < 0:
				break
			result.append(Vector2i(mini(source, hop), maxi(source, hop)))
			source = hop
		return result

	func select_map(map: int) -> void:
		var hop := SectorMaps.first_hop(navigation.sector.map_id, map)
		if hop >= 0:
			navigation.choose_contact("gate%d" % hop)

	func _draw() -> void:
		var current := navigation.sector.map_id
		var selected := hovered_map if hovered_map >= 0 else keyboard_map
		var route := route_edges(selected)
		draw_rect(Rect2(Vector2.ZERO, size), Color("09131b"))
		for x in range(24, int(size.x), 32):
			for y in range(20, int(size.y), 32):
				draw_circle(Vector2(x,y), 0.7, Color("263944"))
		for source: int in SectorMaps.GATES:
			for destination: int in SectorMaps.GATES[source]:
				if source < destination:
					var points := link_points(source, destination)
					var highlighted := route.has(Vector2i(source, destination))
					var color := FlightHud.AMBER if highlighted else Color("657e8d")
					if highlighted:
						draw_polyline(points, Color(color, 0.12), 7, true)
					draw_polyline(points, color, 1.5, true)
					for port: Vector2 in [points[0], points[-1]]:
						draw_circle(port, 3.5, color)
		var step := navigation.map_type_step
		var footer := 40 + step * 2
		for map: int in SectorMaps.network_maps():
			var rect := map_rect(map)
			var color: Color = SectorMaps.MAPS[map]["color"]
			var border := FlightHud.AMBER if selected == map else color if map == current else Color("405767")
			draw_rect(Rect2(rect.position+Vector2(4,6), rect.size), Color(0,0,0,0.45))
			if map == current or map == selected:
				draw_rect(rect.grow(4), Color(border,0.12))
			draw_rect(rect, border)
			var picture := Rect2(rect.position+Vector2.ONE*2, rect.size-Vector2(4,footer + 2))
			# Crop, rather than stretch, the actual rendered sector view.
			var texture: Texture2D = PICTURES[map]
			var crop := texture.get_size()
			crop.y = minf(crop.y, crop.x*picture.size.y/picture.size.x)
			crop.x = minf(crop.x, crop.y*picture.size.x/picture.size.y)
			draw_texture_rect_region(texture, picture, Rect2((texture.get_size()-crop)*0.5,crop))
			draw_rect(Rect2(picture.position,Vector2(picture.size.x,27 + step * 2)), Color(0.015,0.03,0.045,0.75))
			navigation.label_at(self, picture.position+Vector2(9,19 + step * 1.5), SectorMaps.code(map), 18 + step, color)
			var status := "YOU ARE HERE" if map == current else "HOME / STATION" if map == 0 else "TIER %d" % ExpeditionSites.ledger_slot(map)
			if picture.size.x < 165:
				status = "HERE" if map == current else "HOME" if map == 0 else status
			var status_width := navigation.font.get_string_size(status,HORIZONTAL_ALIGNMENT_LEFT,-1,13 + step).x
			navigation.label_at(self, Vector2(picture.end.x-status_width-9,picture.position.y+18 + step * 1.5),status,13 + step,border if map == current else FlightHud.INK)
			draw_rect(Rect2(Vector2(rect.position.x+1,rect.end.y-footer),Vector2(rect.size.x-2,footer - 1)),Color("101e28"))
			var name: String = SectorMaps.MAPS[map]["name"].get_slice(" / ",1)
			navigation.label_at(self, Vector2(rect.position.x+10,rect.end.y-15 - step * 0.5),name,mini(20 + step, floori((rect.size.x - 19) * 20 / navigation.font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x)),FlightHud.INK)
			if map == current:
				draw_line(Vector2(rect.position.x,rect.end.y),rect.end,color,3)
		navigation.label_at(self, Vector2(18, size.y-14), "RECLAMATION SECTORS  /  5 OPEN MAPS",14 + step,FlightHud.MUTED)
		var legend := "CONNECTED GATES / TWO-WAY"
		var width := navigation.font.get_string_size(legend,HORIZONTAL_ALIGNMENT_LEFT,-1,14 + step).x
		navigation.label_at(self, Vector2(size.x-width-18,size.y-14),legend,14 + step,FlightHud.MUTED)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			hovered_map = -1
			for map: int in SectorMaps.network_maps():
				if map_rect(map).has_point(event.position):
					hovered_map = map
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hovered_map >= 0 and hovered_map != navigation.sector.map_id else Control.CURSOR_ARROW
			tooltip_text = ""
			if hovered_map >= 0:
				var hop := SectorMaps.first_hop(navigation.sector.map_id,hovered_map)
				tooltip_text = SectorMaps.MAPS[hovered_map]["description"]
				if hop >= 0:
					tooltip_text += "\nSet waypoint to " + SectorMaps.MAPS[hop]["name"]
			queue_redraw()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			for map: int in SectorMaps.network_maps():
				if map_rect(map).has_point(event.position):
					select_map(map)
					accept_event()
		elif event is InputEventKey and event.pressed:
			if event.keycode in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
				if keyboard_map < 0:
					keyboard_map = navigation.sector.map_id
				var maps := SectorMaps.network_maps()
				var direction := -1 if event.keycode in [KEY_LEFT, KEY_UP] else 1
				keyboard_map = maps[posmod(maps.find(keyboard_map) + direction, maps.size())]
				hovered_map = -1
				queue_redraw()
				accept_event()
			elif event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] and keyboard_map >= 0:
				select_map(keyboard_map)
				accept_event()


class SectorPlot extends Control:
	var navigation: FlightNavigation
	var drag_button: int = MOUSE_BUTTON_NONE
	var drag_distance: float = 0.0
	var dragged: bool = false
	var hovered_key := ""

	func _ready() -> void:
		mouse_exited.connect(func():
			hovered_key = ""
			tooltip_text = ""
			queue_redraw())

	func _draw() -> void:
		navigation.draw_sector(self)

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


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = StationUi.menu_theme()
	plates = HudPlates.new(self)
	sweep_points.resize(14)
	cone_points.resize(14)
	sweep_colors.resize(14)
	range_less = StationUi.button(self, "-", func(): change_range(-1))
	range_more = StationUi.button(self, "+", func(): change_range(1))
	map_button = StationUi.button(self, "Map [M]", open_overview)
	autopilot_status = Label.new()
	autopilot_status.text = "Autopilot enabled"
	autopilot_status.add_theme_font_size_override("font_size", 16)
	autopilot_status.add_theme_color_override("font_color", FlightHud.AMBER)
	autopilot_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(autopilot_status)
	range_buttons.assign([range_less, range_more])
	radar_buttons.assign([range_less, range_more, map_button])
	for button in radar_buttons:
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 16)
	# Open instrument keys: faint chamfered outlines that light on hover.
	for button in radar_buttons:
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			var fill := Color(0.016, 0.028, 0.038, 0.55 if state != "hover" else 0.8)
			var edge := Color(FlightHud.AMBER, 0.8) if state in ["hover", "pressed"] else Color(0.5, 0.58, 0.63, 0.4 if state == "disabled" else 0.6)
			var style := StationUi.chamfer(fill, edge, 6, 6)
			style.set_border_width_all(1)
			style.set_content_margin_all(2 if button in range_buttons else 6)
			button.add_theme_stylebox_override(state, style)
	for button in range_buttons:
		button.custom_minimum_size = Vector2(26, 26)
	build_overview()


func contacts() -> Array[Dictionary]:
	# Callers share one read-only list; it is rebuilt only when membership changes.
	if not contacts_current():
		contact_cache = build_contacts()
		contact_cache_map = sector.map_id
		contact_builds += 1
	return contact_cache


func contacts_current() -> bool:
	# Allocation-free check of the cached membership; refreshes moving positions.
	if contact_cache_map != sector.map_id:
		return false
	var index: int = SectorMaps.links(sector.map_id, sector.open_rift).size() + (1 if sector.map_id == 0 else 0)
	var site := sector.story_site()
	if not site.is_empty():
		if index >= contact_cache.size() or contact_cache[index]["key"] != "story_" + site["id"]:
			return false
		contact_cache[index]["position"] = Story.site_position(site)
		index += 1
	elif index < contact_cache.size() and str(contact_cache[index]["key"]).begins_with("story_"):
		return false
	for alien_id: int in sector.aliens:
		var enemy := sector.aliens[alien_id]
		if enemy.alive and enemy.visible:
			if index >= contact_cache.size() or contact_cache[index]["ship"] != enemy:
				return false
			contact_cache[index]["position"] = enemy.position
			index += 1
	if sector.session.active:
		for id: int in sector.session.ships:
			var ship := sector.session.ships[id]
			if ship != sector.player and ship.alive and ship.map_id == sector.map_id and not ship.get_meta("docked", false):
				if index >= contact_cache.size() or contact_cache[index]["ship"] != ship:
					return false
				contact_cache[index]["position"] = ship.position
				index += 1
	if sector.wingman != null and sector.wingman.ship.visible:
		if index >= contact_cache.size() or contact_cache[index]["ship"] != sector.wingman.ship:
			return false
		contact_cache[index]["position"] = sector.wingman.ship.position
		index += 1
	return index + field_contacts == contact_cache.size()


func has_contact(key: String) -> bool:
	for contact in contacts():
		if contact["key"] == key:
			return true
	return false


## Local to this HUD. Keep slots through docking and contact-list rebuilds.
func friend_label(id: int) -> String:
	if not friend_labels.has(id):
		for peer: int in friend_labels.keys():
			if not sector.session.ships.has(peer):
				friend_labels.erase(peer)
		var slot := 1
		while friend_labels.find_key("FRIEND %02d" % slot) != null:
			slot += 1
		friend_labels[id] = "FRIEND %02d" % slot
	return friend_labels[id]


func build_contacts() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if sector.map_id == 0:
		result.append({"key": "station", "name": "Outpost 01", "position": Sector.STATION_POSITION, "color": FlightHud.GREEN, "ship": null})
	for map: int in SectorMaps.links(sector.map_id, sector.open_rift):
		result.append({"key": "gate%d" % map, "name": SectorMaps.gate_label(map).capitalize() if GalaxyGates.is_arena(map) else "Gate to " + SectorMaps.code(map), "position": SectorMaps.gate_position(sector.map_id, map), "color": HudPalette.tint("base", SectorMaps.MAPS[map]["color"]), "ship": null})
	var site := sector.story_site()
	if not site.is_empty():
		result.append({"key": "story_" + site["id"], "name": "Objective: " + site["site"], "position": Story.site_position(site), "color": FlightHud.GOLD, "ship": null})
	for enemy: Alien in sector.aliens.values():
		if enemy.alive and enemy.visible:
			result.append({"key": "alien%d" % enemy.alien_id, "name": StationAssault.contact_name(enemy), "position": enemy.position, "color": FlightHud.RED, "ship": enemy})
	if sector.session.active:
		for id: int in sector.session.ships:
			var ship := sector.session.ships[id]
			if ship != sector.player and ship.alive and ship.map_id == sector.map_id and not ship.get_meta("docked", false):
				result.append({"key": "friend%d" % id, "name": friend_label(id), "position": ship.position, "color": FlightHud.CYAN, "ship": ship})
	if sector.wingman != null and sector.wingman.ship.visible:
		result.append({"key": "wingman", "name": OfflineWingman.RADAR_NAME, "position": sector.wingman.ship.position, "color": HudPalette.tint("friend", OfflineWingman.COLOR), "ship": sector.wingman.ship, "bot": true})
	field_contacts = FieldJournal.append_contacts(sector, result)
	field_contacts += preload("res://scripts/side_flight.gd").append_contacts(sector, result)
	field_contacts += AssaultHud.append_contacts(sector, result)
	return result


func sync_waypoint() -> void:
	var story := sector.story_state()
	var step := int(story.get("step", -1))
	var refresh := guided_step != step and not manual_waypoint and not sector.autopilot.enabled
	var tracked := int(SideQuests.state(sector.session.combat.inventory).tracked)
	if tracked != guided_side:
		guided_side = tracked
		refresh = not sector.autopilot.enabled
		manual_waypoint = false
	guided_step = step
	if sector.target != last_target:
		if sector.target is Alien and sector.target.alive:
			waypoint_key = "alien%d" % sector.target.alien_id
		elif waypoint_key.begins_with("alien"):
			refresh = true
		last_target = sector.target
	if not has_contact(waypoint_key) or (refresh and not is_instance_valid(sector.target)):
		if waypoint_key.begins_with("side"):
			manual_waypoint = false
		waypoint_key = suggested_waypoint(story)
	# A Scout can arrive after the mission update. Guide the pilot toward
	# the incoming contact without locking it or overriding a plotted route.
	if tracked < 0 and waypoint_key == "station" and not manual_waypoint and not sector.autopilot.enabled and sector.target == null:
		var mission := Story.current(story)
		if mission.get("type") == "kill" and mission.get("kind") == "Scout":
			for enemy: Alien in sector.aliens.values():
				if enemy.interceptor and enemy.kind == "Scout" and sector.target_available(enemy) and sector.player.position.distance_to(enemy.position) <= sector.player.laser_range:
					waypoint_key = "alien%d" % enemy.alien_id
					break


## A new objective should not direct a pilot back to the dock by default.
## This sets guidance only. The pilot still chooses whether to engage autopilot.
func suggested_waypoint(story: Dictionary) -> String:
	var side := SideQuests.state(sector.session.combat.inventory)
	if side.tracked >= 0:
		var destination_map := SideQuests.destination(side)
		if destination_map != sector.map_id:
			return "gate%d" % SectorMaps.first_hop(sector.map_id, destination_map)
		if side.steps[side.tracked] == SideQuests.LENGTH[side.tracked]:
			return "station"
		for contact in contacts():
			if str(contact.key).begins_with("side"):
				return contact.key
	var step := Story.current(story)
	if step.has("map") and step["map"] != sector.map_id:
		var hop := SectorMaps.first_hop(sector.map_id, step["map"])
		if hop >= 0:
			return "gate%d" % hop
	elif step.get("type") in Story.POSITIONAL:
		return "story_" + step["id"]
	elif step.get("type") == "kill" and sector.map_id == SectorMaps.LAST_LIGHT:
		for enemy: Alien in sector.aliens.values():
			if enemy.kind == step["kind"] and enemy.alive and enemy.visible:
				return "alien%d" % enemy.alien_id
	return contacts()[0]["key"]


func destination() -> Dictionary:
	var local := sector.player.position - SectorMaps.origin(sector.map_id)
	if local.length() > Sector.flight_radius(sector.map_id):
		safe_contact["color"] = FlightHud.RED
		safe_contact["position"] = SectorMaps.origin(sector.map_id) + local.normalized() * (Sector.flight_radius(sector.map_id) - 50)
		return safe_contact
	for contact in contacts():
		if contact["key"] == waypoint_key:
			return contact
	return contacts()[0]


func choose_contact(key: String) -> void:
	for contact in contacts():
		if contact["key"] != key:
			continue
		sector.autopilot.cancel()
		sector.select_target(contact["ship"] if contact["ship"] is Alien else null)
		last_target = sector.target
		waypoint_key = key
		manual_waypoint = true
		close_overview()
		return


func change_range(step: int) -> void:
	range_index = clampi(range_index + step, 0, RANGES.size() - 1)
	queue_redraw()


static func relative_position(pilot_transform: Transform3D, location: Vector3) -> Vector3:
	return pilot_transform.basis.inverse() * (location - pilot_transform.origin)


static func compass_point(relative: Vector3) -> Vector2:
	if relative.length_squared() < 0.01:
		return Vector2.ZERO
	var direction := relative.normalized()
	var bearing := Vector2(direction.x, -direction.y)
	if bearing.length_squared() < 0.00001:
		return Vector2.DOWN if direction.z > 0 else Vector2.ZERO
	var angle := acos(clampf(-direction.z, -1, 1))
	return bearing.normalized() * minf(angle / (PI * 0.5), 1.0)


static func turn_hint(relative: Vector3) -> String:
	var direction := relative.normalized()
	if direction.z > 0:
		return "TURN AROUND / BEHIND"
	var parts: Array[String] = []
	if absf(direction.x) > 0.08:
		parts.append("RIGHT" if direction.x > 0 else "LEFT")
	if absf(direction.y) > 0.08:
		parts.append("UP" if direction.y > 0 else "DOWN")
	return "TURN " + " + ".join(parts) if not parts.is_empty() else "ALIGNED / FLY FORWARD"


func build_overview() -> void:
	overview = PanelContainer.new()
	StationUi.frame(overview, Vector2(880, 550))
	add_child(overview)
	var rows := StationUi.rows(overview, 16)
	var header := HBoxContainer.new()
	rows.add_child(header)
	overview_title = StationUi.text(header, "SECTOR OVERVIEW / OUTPOST 01", 22, FlightHud.AMBER)
	overview_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_button = StationUi.button(header, "Reset view", reset_view)
	back_button = StationUi.button(header, "Back to flight [M / Esc]", close_overview)
	rows.add_child(HSeparator.new())
	overview_hint = StationUi.text(rows, "Click a contact to navigate. Drag to rotate / Scroll to zoom", 16, FlightHud.MUTED)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(tabs)
	body.name = "Local sector"
	tabs.add_child(body)
	network_plot = NetworkPlot.new()
	network_plot.name = "Connected maps"
	network_plot.navigation = self
	network_plot.custom_minimum_size = Vector2(810, 360)
	tabs.add_child(network_plot)
	journal = FieldJournal.new()
	journal.build(self)
	tabs.add_child(journal)
	sidebar = StationUi.card(body)
	# Leave room for the site, range and scrollbar at the smallest map size.
	sidebar.custom_minimum_size.x = 260
	var left := StationUi.rows(sidebar, 12)
	contact_heading = StationUi.text(left, "CONTACTS / SET WAYPOINT", 16, FlightHud.AMBER)
	left.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	contact_list = VBoxContainer.new()
	contact_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(contact_list)
	plot = SectorPlot.new()
	plot.navigation = self
	plot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plot.custom_minimum_size = Vector2(550, 280)
	plot.mouse_filter = Control.MOUSE_FILTER_STOP
	plot.clip_contents = true
	body.add_child(plot)
	info = StationUi.text(rows, "", 16, FlightHud.AMBER)
	overview_legend = StationUi.text(rows, "White: you / Colored: gates and aliens / Green: outpost / Gold: objective / Cyan: pilots", 14, FlightHud.MUTED)
	overview.hide()


func layout_overview() -> void:
	# Keep native text and pointer coordinates. Limit chart width on ultrawide displays.
	var screen := get_viewport_rect().size
	var preferred := Vector2(minf(screen.x * 0.8, screen.y * 1.5), screen.y * 0.84).round()
	var minimum := Vector2(1100, 700) if tabs.current_tab == 1 else Vector2(880, 550)
	if tabs.current_tab == 2:
		minimum = Vector2(1140, 688).min(screen - Vector2(32, 32))
	var step := clampi(roundi((minf(screen.x / 1.6, screen.y) - 600) / 200.0), 0, 6) * 2
	if step != map_type_step:
		map_type_step = step
		sidebar.custom_minimum_size.x = 260 + 18 * step
		overview_title.add_theme_font_size_override("font_size", 22 + 2 * step)
		overview_hint.add_theme_font_size_override("font_size", 16 + step)
		overview_legend.add_theme_font_size_override("font_size", 14 + step)
		contact_heading.add_theme_font_size_override("font_size", 16 + step)
		info.add_theme_font_size_override("font_size", 16 + 2 * step)
		tabs.get_tab_bar().add_theme_font_size_override("font_size", 17 + step)
		for button: Button in [back_button, reset_button]:
			button.add_theme_font_size_override("font_size", 18 + step)
		for button: Button in contact_buttons.values():
			size_contact(button)
	StationUi.centered(overview, preferred.max(minimum))


func size_contact(button: Button) -> void:
	button.add_theme_font_size_override("font_size", 16 + map_type_step)
	button.custom_minimum_size.y = 34 + map_type_step * 3


func open_overview(show_journal: bool = false) -> void:
	if sector.paused or not sector.player.alive or (sector.client_only and not sector.session.active):
		return
	sector.set_paused(true)
	plot.drag_button = MOUSE_BUTTON_NONE
	plot.hovered_key = ""
	overview_shared = sector.session.active
	if show_journal:
		journal.open_sector(sector.map_id)
		tabs.current_tab = 2
	elif tabs.current_tab == 2:
		tabs.current_tab = 0
	overview.show()
	layout_overview()
	update_contacts()
	if show_journal:
		journal.rows[Expedition.HUB].grab_focus()
	plot.queue_redraw()


func close_overview(resume: bool = true) -> void:
	if not overview.visible:
		return
	overview.hide()
	if resume:
		sector.set_paused(false)


func update_contacts() -> void:
	var state := Vector3i(tabs.current_tab, sector.map_id, GameSettings.binding_revision + HudPalette.revision)
	if state != overview_state:
		# Header text depends only on the tab, current map and bindings.
		overview_state = state
		overview_title.text = ("STAR SYSTEM / " if tabs.current_tab == 1 else "SECTOR OVERVIEW / ") + SectorMaps.MAPS[sector.map_id]["name"]
		reset_button.visible = tabs.current_tab == 0
		overview_legend.text = "Hover to preview a route / Click a sector to navigate / Arrow keys + Enter also select" if tabs.current_tab == 1 else "White: you / Colored: gates and aliens / Green: outpost / Gold: objective / Cyan: pilots" + (" / Violet: AI wingman bot" if sector.wingman != null else "")
		overview_hint.text = "Select a sector to plot the next gate. Approach within 50 m to jump." if tabs.current_tab == 1 else "Click a contact to navigate. Drag to rotate / Scroll to zoom"
		if tabs.current_tab == 0 and not HudPalette.legend().is_empty():
			overview_legend.text = HudPalette.legend()
	network_plot.queue_redraw()
	if tabs.current_tab == 2:
		journal.refresh()
		overview_title.text = "DISCOVERY JOURNAL"
		overview_hint.text = "Choose a signal for sampling instructions. Two records in a sector reveal a search area."
		overview_legend.text = "%s  Cruise with thrust    /    %s  Autopilot    /    %s  Local relay    /    %s  Journal" % [GameSettings.binding_text("cruise"), GameSettings.binding_text("autopilot"), GameSettings.binding_text("relay_jump"), GameSettings.binding_text("field_journal")]
		var intel := int(journal.displayed["intel"])
		info.text = "%d / 20 records     ·     %s" % [intel, "Advanced engineering available" if intel >= 3 else "Survey three sites to unlock engineering beyond +5"]
		set_info_color(FlightHud.CYAN)
		return
	var current := contacts()
	if contact_builds != contact_buttons_build:
		for key: String in contact_buttons.keys():
			if not has_contact(key):
				contact_buttons[key].queue_free()
				contact_buttons.erase(key)
		contact_buttons_build = contact_builds
	for contact in current:
		var key: String = contact["key"]
		if not contact_buttons.has(key):
			var button := StationUi.button(contact_list, "", func(): choose_contact(key))
			StationUi.list_entry(button, false, 16)
			size_contact(button)
			# Long contact names trim instead of widening the fixed sidebar.
			button.remove_theme_font_override("font")
			button.clip_text = true
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.toggle_mode = true
			contact_buttons[key] = button
		if contact_buttons[key].get_theme_color("font_color") != contact["color"]:
			contact_buttons[key].add_theme_color_override("font_color", contact["color"])
		var distance := sector.player.position.distance_to(contact["position"])
		var caption := "%s / %.0f m" % [contact["name"], distance]
		contact_buttons[key].tooltip_text = caption
		# Gold already identifies the objective in the map legend.
		contact_buttons[key].text = caption.trim_prefix("Objective: ")
		contact_buttons[key].set_pressed_no_signal(key == waypoint_key)
	var selected := destination()
	info.text = "Waypoint: %s / %.0f m%s" % [selected["name"], sector.player.position.distance_to(selected["position"]), " / RADIATION: return to safety first" if selected["key"] == "safe" else ""]
	set_info_color(FlightHud.RED if selected["key"] == "safe" else FlightHud.AMBER)
	if tabs.current_tab == 1:
		info.text = SectorMaps.MAPS[sector.map_id]["description"]


func set_info_color(color: Color) -> void:
	if color != info_color:
		info_color = color
		info.add_theme_color_override("font_color", color)


func update_survey(delta: float) -> void:
	var map := sector.map_id
	var ship := sector.player
	survey_notice = ""
	var sites := sector.story_sites
	if not sector.session.active or sector.preflight or not ship.alive or GalaxyGates.is_arena(map):
		survey_elapsed = 0.0
		if is_instance_valid(sites):
			sites.survey.hide()
			sites.memory.hide()
		return
	var data := Expedition.state(sector.session.combat.inventory)
	var stage := int(sector.construction[map])
	var nearby := Expedition.next_scan(data, map, ship.position, stage, 480.0)
	var slot := nearby if nearby >= 0 and ship.position.distance_to(Expedition.location(map, nearby)) <= ExpeditionSites.SAMPLE_RANGE else -1
	var key := Vector3i(ship.map_visit, map, slot)
	if key != survey_key:
		survey_elapsed = 0.0
		survey_key = key
	if slot >= 0:
		if not Expedition.can_sample(ship, slot):
			survey_elapsed = 0.0
			survey_notice = "SIGNAL LOCK  /  " + Expedition.scan_hint(slot)
		else:
			survey_elapsed = minf(ExpeditionSites.SAMPLE_SECONDS, survey_elapsed + delta)
			var label := "RECALIBRATING" if slot == Expedition.BEACON else "SAMPLING"
			survey_notice = "%s  /  %.1f of 3 s  /  Hold within 42 m" % [label, survey_elapsed]
	elif stage == 2 and minf(ship.position.distance_to(ExpeditionSites.relay(map)), ship.position.distance_to(ExpeditionSites.hub(map))) <= ExpeditionSites.RELAY_RANGE:
		if ship.drive_available() and sector.session.transit_ready():
			survey_notice = "%s  /  LOCAL RELAY  /  Jump to %s" % [GameSettings.binding_text("relay_jump"), "beacon" if ship.position.distance_to(ExpeditionSites.hub(map)) < 100 else ExpeditionSites.NAMES[map]]
	elif stage == 3 and ship.position.distance_to(ExpeditionSites.hub(map)) <= 200:
		survey_notice = "LINK JAMMED  /  Recalibrate at the local beacon"
	if not is_instance_valid(sites):
		return
	var memory := ExpeditionSites.memory(map)
	var distance := ship.position.distance_to(memory)
	var within_range := distance < ExpeditionSites.RECEIVER_RANGE
	var found := ExpeditionSites.recovered(data, map)
	if sites.memory.visible and found and sites.memory.position == memory and distance < 80:
		sites.burst(memory, ExpeditionSites.MEMORY_RADIUS)
	sites.memory.visible = within_range and not found
	if sites.memory.visible:
		sites.memory.position = memory
		sites.memory.rotate(Vector3(0.35, 1.0, 0.2).normalized(), delta * 0.7)
		survey_notice = "LOST MEMORY  /  %d m  /  Fly through the gold fragments" % int(distance)
	sites.survey.visible = nearby >= 0
	if nearby >= 0:
		sites.survey.position = Expedition.location(map, nearby)
		(sites.survey.material_override as ShaderMaterial).set_shader_parameter("progress", survey_elapsed / ExpeditionSites.SAMPLE_SECONDS)


func _process(delta: float) -> void:
	sync_waypoint()
	update_survey(delta)
	if overview.visible:
		layout_overview()
		if not sector.session.active and (sector.client_only or overview_shared):
			close_overview(false)
		elif not sector.player.alive:
			close_overview()
		else:
			update_contacts()
			plot.queue_redraw()
	var layout := sector.hud.layout
	var radar := layout.rect_for("radar")
	var factor := radar.size.x / radar_rect().size.x
	var origin := radar.position
	range_less.position = origin + Vector2(4, 6) * factor
	range_more.position = origin + Vector2(34, 6) * factor
	for button in range_buttons:
		button.size = Vector2(26, 26)
		button.scale = Vector2.ONE * factor
	map_button.position = origin + Vector2(4, RADAR_SIZE.y - 40) * factor
	map_button.size = Vector2(84, 30)
	map_button.scale = Vector2.ONE * factor
	var status_rect := layout.rect_for("autopilot")
	autopilot_status.text = "Autopilot / preview" if layout.editing else "Autopilot enabled"
	autopilot_status.position = status_rect.position
	autopilot_status.scale = Vector2.ONE * (status_rect.size.x / layout.default_rect("autopilot").size.x)
	var flight := not sector.preflight and sector.player.alive and not sector.paused and (not sector.client_only or sector.session.active)
	autopilot_status.visible = (flight and sector.autopilot.enabled or layout.editing) and layout.shown("autopilot")
	var entrance := sector.hud.reveal("radar")
	for button in radar_buttons:
		button.visible = (flight or layout.editing) and layout.shown("radar")
		button.modulate.a = entrance
	autopilot_status.modulate.a = entrance
	range_less.disabled = range_index == 0
	range_more.disabled = range_index == RANGES.size() - 1
	# Moving contacts need a redraw every frame; hidden instruments need one clear.
	var drawing := draws_instruments()
	if drawing or drew_instruments:
		queue_redraw()
	drew_instruments = drawing


func label_at(canvas: Control, point: Vector2, content: String, pixels: int = 12, color: Color = FlightHud.INK) -> void:
	canvas.draw_string(font, point, content, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, sector.hud.tone(color))


## A freestanding round scope at the right, with a quiet column of controls,
## range and counts to its left.
func radar_rect() -> Rect2:
	return Rect2(size.x - FlightHud.DIAL_MARGIN - RADAR_SIZE.x, FlightHud.TOP_MARGIN, RADAR_SIZE.x, RADAR_SIZE.y)


func guidance_rect() -> Rect2:
	var short := sector.hud.compact_panel("guidance")
	return Rect2(size.x * 0.5 - 140, FlightHud.TOP_MARGIN, 280, 72 if short else 114)


func card(rect: Rect2, title: String, accent: Color = FlightHud.AMBER) -> void:
	var hud := sector.hud
	plates.add(hud.layout.to_screen(rect), accent, 0.5, hud.fade)
	var width := 174.0 if rect == radar_rect() else rect.size.x - 32
	var pixels := FlightHud.fit_font(FlightHud.title_font, title, 16, width)
	draw_string(FlightHud.title_font, rect.position + Vector2(18, 28), title, HORIZONTAL_ALIGNMENT_LEFT, width, pixels, hud.tone(FlightHud.INK))
	draw_line(rect.position + Vector2(18, 40), Vector2(rect.end.x - 14, rect.position.y + 40), hud.tone(Color(FlightHud.LINE, 0.9)))
	draw_line(rect.position + Vector2(18, 40), rect.position + Vector2(34, 40), hud.tone(Color(accent, 0.7)), 1.0)


func draws_instruments() -> bool:
	return not (sector.preflight or not sector.player.alive or (sector.paused and not sector.hud.layout.editing) or (sector.client_only and not sector.session.active))


func _draw() -> void:
	plates.begin()
	draw_instruments()
	plates.finish()


func _exit_tree() -> void:
	plates.release()


func draw_instruments() -> void:
	var layout := sector.hud.layout
	if not draws_instruments():
		return
	var selected := destination()
	var local_goal := relative_position(sector.player.global_transform, selected["position"])
	if layout.begin_draw(self, "radar"):
		draw_radar()
		layout.end_draw(self)
	if (layout.editing or not AssaultHud.showing(sector)) and not fold_guidance(selected) and layout.begin_draw(self, "guidance"):
		draw_guidance(selected, local_goal)
		layout.end_draw(self)


# An automatic return gate remains on the map and radar. Avoid issuing
# turn commands against a hunt until the pilot requests a course.
func quiet_return_gate(selected: Dictionary) -> bool:
	if manual_waypoint or not selected["key"].begins_with("gate"):
		return false
	if sector.autopilot.enabled or sector.hud.layout.editing or GalaxyGates.is_arena(sector.map_id):
		return false
	if sector.player.position.distance_to(selected["position"]) <= SectorMaps.JUMP_RADIUS:
		return false
	# The offline lesson asks for any local enemy. Session contracts can
	# require travelling back to M1, so leave their route guidance intact.
	return not sector.session.active and sector.objective_stage in [1, 2, 4]


## Turning away resets the timer, but the ship is still in the transmitter.
## Avoid steering toward either answer until the pilot leaves the field.
func guiding_call(selected: Dictionary) -> bool:
	if manual_waypoint or sector.autopilot.enabled or sector.map_id != SectorMaps.LAST_LIGHT:
		return false
	return (selected.key.begins_with("gate") or selected.key.begins_with("story_")) \
			and sector.hud.inside_call_field(sector.story_site())


func fold_guidance(selected: Dictionary) -> bool:
	# Don't steer back to the transponder during a search or pick a puzzle
	# answer for the pilot. An explicitly plotted contact keeps its compass.
	if not manual_waypoint and not sector.autopilot.enabled:
		if selected.get("unguided", false):
			return true
		if is_instance_valid(sector.story_sites) and sector.story_sites.scan_seconds > 0.0 and guiding_call(selected):
			return true
	if quiet_return_gate(selected):
		return true
	var hud := sector.hud
	if not hud.combat_focus() or hud.layout.entries.has("guidance") or not compact_guidance(selected):
		return false
	# The bracket clips against instruments. Keep the compass when the
	# target crosses behind one, even inside the tracking rectangle.
	var point := hud.project(sector.target.global_position)
	for id: String in FlightHud.CARDS:
		if id != "guidance" and hud.layout.shown(id) and hud.layout.rect_for(id).has_point(point):
			return false
	return true


## Expand the inner part of the scope so a dogfight doesn't collapse into
## the pilot icon. Bearing and the range cutoff remain exact at every zoom.
static func radar_offset(planar: Vector2, span: float) -> Vector2:
	var distance := planar.length()
	# Each doubling occupies about ten pixels outside the immediate vicinity.
	return planar.normalized() * (BLIP_LIMIT * log(1.0 + 63.0 * distance / span) / log(64.0))


## Keep the projection exact for navigation. Only the ink on the scope moves.
class RadarBlip:
	var contact: Dictionary
	var base: Vector2
	var anchor: Vector2
	var point: Vector2
	var radius: float
	var ink_radius: float
	var height: float
	var selected: bool

	func place(projected: Vector2, retain: float) -> void:
		var offset := (point - anchor) * retain
		anchor = projected
		point = anchor if offset.length_squared() < 0.01 else anchor + offset


## Resolve just the local clusters. Give the lock less travel so its ring
## still encloses the bearing. The pilot arrow and rim take precedence.
static func separate_blips(items: Array[RadarBlip]) -> void:
	# Only unresolved clusters reach the last six passes. Let the icons use
	# their padding so a tight crossing needn't push ink into the lock ring.
	for iteration in 16:
		var settled := true
		for i in items.size():
			var a := items[i]
			for j in i:
				var b := items[j]
				var gap := a.radius + b.radius
				if iteration >= 10:
					gap = minf(gap, a.ink_radius + b.ink_radius + 1.25)
				var diff := a.point - b.point
				if diff.length_squared() >= gap * gap:
					continue
				var distance := diff.length()
				var normal := diff / distance if distance > 0.01 else Vector2.from_angle(i * 2.4 + j)
				if distance < 0.01 and a.point.length() > BLIP_LIMIT - gap:
					# With no sideways room on an axis at the rim, peel
					# the unselected symbol inward instead of pushing it out.
					normal = a.point.normalized() * (1.0 if a.selected else -1.0)
				var push := normal * (gap - distance)
				var share := 0.25 if a.selected else (0.75 if b.selected else 0.5)
				a.point += push * share
				b.point -= push * (1.0 - share)
				if gap - distance > 0.1:
					settled = false
		for i in items.size():
			var item := items[i]
			var before := item.point
			var inner := 7.0 + item.radius
			item.point = item.anchor + (before - item.anchor).limit_length(4.0 if item.selected else 18.0)
			# Narrow the available shuffle near either axis. The interval
			# contracts continuously as a ship crosses the bow or beam.
			# Right over the arrow there is no useful left/right bearing.
			# Let coincident overhead contacts fan out with their leaders.
			if item.anchor.length_squared() >= 7.0 * 7.0:
				var near := item.anchor * 0.35
				var far := item.anchor * 2.0
				item.point = item.point.clamp(near.min(far), near.max(far))
			item.point = item.point.limit_length(BLIP_LIMIT)
			if item.selected and item.anchor.length_squared() < inner * inner:
				# At wide zoom, an entire flyby can fit under our own arrow.
				item.point = item.anchor
			elif item.point.length_squared() < inner * inner:
				var direction := item.point.normalized() if not item.point.is_zero_approx() else Vector2.from_angle(i * 2.4)
				item.point = direction * inner
			if before.distance_squared_to(item.point) > 0.01:
				settled = false
		if settled:
			break


func scan_radar(selected_key: String, clock: float) -> void:
	var retain := exp(-9.0 * (clock - last_scan))
	last_scan = clock
	visible_blips.clear()
	var span := RANGES[range_index]
	for contact in contacts():
		var key: String = contact["key"]
		var local := relative_position(sector.player.global_transform, contact["position"])
		if local.length_squared() > span * span:
			blips.erase(key)
			continue
		if not blips.has(key):
			blips[key] = RadarBlip.new()
		var item := blips[key]
		item.contact = contact
		item.selected = key == selected_key
		item.radius = 9.0 if item.selected else (7.5 if contact.get("bot", false) else 4.2)
		item.ink_radius = item.radius
		if item.selected:
			item.ink_radius = 8.75 # Outer edge at the peak of the pulse.
		elif contact["ship"] is Alien:
			item.ink_radius = 3.0
		elif contact["ship"] != null and not contact.get("bot", false):
			item.ink_radius = 2.5
		item.base = radar_offset(Vector2(local.x, local.z), span)
		item.height = local.y
		var lift := clampf(-local.y / span * BLIP_LIMIT, -16.0, 16.0)
		item.place((item.base + Vector2(0, lift)).limit_length(BLIP_LIMIT), retain)
		visible_blips.append(item)
	if blips.size() != visible_blips.size():
		for key in blips.keys():
			if not has_contact(key):
				blips.erase(key)
	separate_blips(visible_blips)


func draw_radar() -> void:
	var hud := sector.hud
	var layout := hud.layout
	var origin := radar_rect().position
	var title_state := Vector2i(sector.map_id, range_index)
	if title_state != radar_title_state:
		blips.clear()
		radar_title_state = title_state
		radar_title = "%s / RADAR / %s m" % [SectorMaps.code(sector.map_id), FlightHud.number(RANGES[range_index])]
	var center := origin + RADAR_CENTER
	var face := SCOPE * RADAR_ZOOM
	var rim := face + 6.0
	FlightHud.backing(self, Rect2(center - Vector2.ONE * rim * 1.28, Vector2.ONE * rim * 2.56), 0.7 * hud.fade)
	FlightHud.backing(self, Rect2(origin + Vector2(-14, -6), Vector2(112, RADAR_SIZE.y + 12)), 0.5 * hud.fade)
	# The left column: sector and range, then counts in a fight or the legend at rest.
	label_at(self, origin + Vector2(6, 50), "%s  RADAR" % SectorMaps.code(sector.map_id), 12, FlightHud.LABEL)
	canvas_value(origin + Vector2(6, 70), "%s m" % FlightHud.number(RANGES[range_index]), 16, FlightHud.INK)
	draw_line(origin + Vector2(6, 77), origin + Vector2(86, 77), hud.tone(Color(FlightHud.MUTED, 0.45)))
	# Slim calibrated metal rim, amber index tabs and a quiet dark face.
	draw_circle(center, rim, hud.tone(Color(0.012, 0.024, 0.032, 0.82)))
	draw_arc(center, rim, 0, TAU, 96, hud.tone(Color(0.62, 0.69, 0.74, 0.6)), 1.4, true)
	draw_arc(center, rim, PI * 1.05, PI * 1.45, 24, hud.tone(Color(0.9, 0.95, 1.0, 0.5)), 1.6, true)
	draw_arc(center, rim + 4.0, 0, TAU, 96, hud.tone(Color(FlightHud.MUTED, 0.22)), 1.0, true)
	for index in 4:
		var middle := PI * 0.25 + index * PI * 0.5
		draw_arc(center, rim + 4.0, middle - 0.16, middle + 0.16, 10, hud.tone(FlightHud.AMBER), 3.0, true)
	for angle: float in [PI * 0.5]:
		var tab := center + Vector2.from_angle(angle) * (rim + 1.0)
		draw_colored_polygon(PackedVector2Array([tab + Vector2(-5, 5), tab + Vector2(5, 5), tab + Vector2(0, -2)]), hud.tone(FlightHud.AMBER))
	# Range label inside the bottom of the face.
	var range_text := "%s m" % FlightHud.number(RANGES[range_index])
	var range_width := FlightHud.digits.get_string_size(range_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	canvas_value(center + Vector2(-range_width * 0.5, face - 12.0), range_text, 13, Color(FlightHud.INK, 0.85))
	# Everything inside the scope keeps its SCOPE units, drawn larger about the centre.
	var zoom := RADAR_ZOOM
	draw_set_transform(layout.draw_origin + center * layout.draw_factor * (1.0 - zoom), 0, Vector2.ONE * layout.draw_factor * zoom)
	var hair := 1.0 / zoom
	# Bezel ticks every 15 degrees, longer every 90, just inside the rim.
	for index in 24:
		var angle := index * TAU / 24.0
		var direction := Vector2(cos(angle), sin(angle))
		var length := 4.0 if index % 6 == 0 else 2.0
		draw_line(center + direction * (SCOPE - length), center + direction * SCOPE, hud.tone(Color(FlightHud.MUTED, 0.6 if index % 6 == 0 else 0.3)), hair)
	# Rotating sweep: a faint fan whose leading edge is brightest.
	var sweep := fmod(hud.clock * TAU / SWEEP_SECONDS, TAU)
	sweep_points[0] = center
	sweep_colors[0] = hud.tone(Color(FlightHud.CYAN, 0.02))
	for index in range(1, sweep_points.size()):
		var share := float(index - 1) / (sweep_points.size() - 2)
		var angle := sweep - share * SWEEP_TRAIL
		sweep_points[index] = center + Vector2(cos(angle), sin(angle)) * SCOPE
		sweep_colors[index] = hud.tone(Color(FlightHud.CYAN, 0.12 * (1.0 - share) * (1.0 - share)))
	draw_polygon(sweep_points, sweep_colors)
	draw_line(center, center + Vector2(cos(sweep), sin(sweep)) * SCOPE, hud.tone(Color(FlightHud.CYAN, 0.3)), hair, true)
	for radius: int in RADAR_RINGS:
		draw_arc(center, radius, 0, TAU, 48, hud.tone(Color(FlightHud.MUTED, 0.2)), hair, true)
	var view := view_half_angle()
	cone_points[0] = center
	for index in range(1, cone_points.size()):
		var angle := -PI * 0.5 - view + 2.0 * view * (index - 1) / (cone_points.size() - 2)
		cone_points[index] = center + Vector2(cos(angle), sin(angle)) * SCOPE
	draw_colored_polygon(cone_points, hud.tone(Color(FlightHud.AMBER, 0.09)))
	draw_line(center - Vector2(SCOPE, 0), center + Vector2(SCOPE, 0), hud.tone(Color(FlightHud.MUTED, 0.14)), hair)
	draw_line(center - Vector2(0, SCOPE), center + Vector2(0, SCOPE), hud.tone(Color(FlightHud.MUTED, 0.14)), hair)
	# Keep the forward cue outside even an elevated contact's selection ring.
	var tip_forward := center + HEADING_TIP
	draw_polyline(PackedVector2Array([tip_forward + Vector2(-5, 4), tip_forward, tip_forward + Vector2(5, 4)]), hud.tone(Color.WHITE), 1.6 * hair, true)
	var selected := destination()
	var pulse := 0.5 + 0.5 * sin(hud.clock * TAU * 1.2)
	var selected_point := Vector2.INF
	var foes := 0
	var allies := 0
	scan_radar(selected["key"], hud.clock)
	# Stems and short leaders end at the true bearing, below all icons.
	for item in visible_blips:
		var floor_point := center + item.base
		var anchor := center + item.anchor
		var color: Color = item.contact["color"]
		if absf(item.base.y - item.anchor.y) > 2.0:
			draw_line(floor_point, anchor, hud.tone(Color(color, 0.55)), hair)
			draw_line(floor_point - Vector2(2, 0), floor_point + Vector2(2, 0), hud.tone(Color(color, 0.7)), hair)
		if item.point.distance_squared_to(item.anchor) > 16.0:
			draw_line(anchor, center + item.point, hud.tone(Color(color, 0.40)), hair)
	for item in visible_blips:
		var contact := item.contact
		var point := center + item.point
		var color: Color = contact["color"]
		var bearing := item.base.angle()
		var lit := exp(-wrapf(sweep - bearing, 0.0, TAU) * 1.4)
		if absf(item.height) > 15:
			# Height arrow on the far end of the stem, pointing up or down.
			var sign_y := -1.0 if item.height > 0 else 1.0
			var tip := point + Vector2(0, sign_y * 7)
			draw_line(tip, tip + Vector2(-2.5, -sign_y * 2.5), hud.tone(color), hair)
			draw_line(tip, tip + Vector2(2.5, -sign_y * 2.5), hud.tone(color), hair)
		if lit > 0.05:
			draw_circle(point, 4.0 + 4.0 * lit, hud.tone(Color(color, 0.24 * lit)))
		if contact["ship"] is Alien:
			foes += 1
		elif contact["ship"] != null:
			allies += 1
		if item.selected:
			selected_point = point
		else:
			# A dark keyline keeps each contact shape crisp on the sweep and cone.
			draw_circle(point, 3.6, hud.tone(Color(0.01, 0.02, 0.03, 0.55)))
			contact_icon(point, contact, hud.tone(color.lerp(Color.WHITE, lit * 0.35)))
	var local_goal := relative_position(sector.player.global_transform, selected["position"])
	if local_goal.length() > RANGES[range_index] or selected["key"] == "safe":
		var direction := Vector2(local_goal.x, local_goal.z).normalized()
		if direction.length_squared() > 0.01:
			var tip := center + direction * (SCOPE - 3.0)
			var side := direction.orthogonal() * 4
			draw_colored_polygon(PackedVector2Array([tip, tip - direction * 8 + side, tip - direction * 8 - side]), hud.tone(selected["color"]))
	icon_points[0] = center + Vector2(0, -7)
	icon_points[1] = center + Vector2(5, 5)
	icon_points[2] = center + Vector2(0, 3)
	icon_points[3] = center + Vector2(-5, 5)
	draw_colored_polygon(icon_points, hud.tone(Color.WHITE))
	if selected_point != Vector2.INF:
		if selected_point.distance_squared_to(center) < 16 * 16:
			draw_circle(selected_point, 4.0, hud.tone(Color("0b1821")))
		contact_icon(selected_point, selected, hud.tone(selected["color"]))
		draw_arc(selected_point, 7.0 + pulse, 0, TAU, 24, hud.tone(FlightHud.AMBER), 1.5 * hair, true)
	draw_set_transform(layout.draw_origin, 0, Vector2.ONE * layout.draw_factor)
	if hud.combat_focus():
		# Exact counts stay legible even when multiple blips share a bearing.
		diamond(origin + Vector2(12, 101), 4.5, hud.tone(FlightHud.RED))
		label_at(self, origin + Vector2(24, 107), "HOSTILES", 12, FlightHud.RED)
		canvas_value(origin + Vector2(24, 128), str(foes), 18, FlightHud.RED.lerp(FlightHud.INK, 0.2))
		draw_circle(origin + Vector2(12, 144), 3.5, hud.tone(FlightHud.CYAN))
		label_at(self, origin + Vector2(24, 150), "ALLIES", 12, FlightHud.CYAN)
		canvas_value(origin + Vector2(24, 171), str(allies), 18, FlightHud.CYAN.lerp(FlightHud.INK, 0.2))
		return
	label_at(self, origin + Vector2(6, 100), "↑↓  HEIGHT", 12, FlightHud.MUTED)
	draw_arc(origin + Vector2(11, 115), 4, 0, TAU, 20, hud.tone(FlightHud.AMBER), 1.5, true)
	label_at(self, origin + Vector2(22, 119), "WAYPOINT", 12, FlightHud.MUTED)
	draw_rect(Rect2(origin + Vector2(8, 131), Vector2(6, 6)), hud.tone(FlightHud.GREEN))
	label_at(self, origin + Vector2(22, 138), "GATE / BASE", 12, FlightHud.MUTED)
	diamond(origin + Vector2(11, 153), 4.0, hud.tone(FlightHud.RED))
	label_at(self, origin + Vector2(22, 157), "HOSTILE", 12, FlightHud.MUTED)


## Radar icons: diamonds for aliens and objectives, squares for the outpost,
## rings for gates, dots for pilots and a framed square for the AI wingman.
## Half the chase camera's horizontal field of view, for the radar's view cone.
func view_half_angle() -> float:
	var camera := sector.player.camera
	var view := get_viewport().get_visible_rect().size
	var aspect := view.x / maxf(view.y, 1.0)
	return clampf(atan(tan(deg_to_rad(camera.fov) * 0.5) * aspect), 0.3, 1.3)


func contact_icon(point: Vector2, contact: Dictionary, color: Color) -> void:
	var key: String = contact["key"]
	if key.begins_with("alien"):
		diamond(point, 3.0, color)
	elif key == "station":
		draw_rect(Rect2(point - Vector2(3, 3), Vector2(6, 6)), color)
	elif key.begins_with("gate"):
		draw_arc(point, 3.5, 0, TAU, 16, color, 1.5, true)
	elif key.begins_with("field"):
		draw_arc(point, 4, 0, TAU, 6, color, 1.5, true)
	elif key.begins_with("story_"):
		diamond(point, 5.0, color)
		diamond(point, 2.0, Color(0.02, 0.035, 0.045, color.a))
	else:
		draw_circle(point, 2.5, color)
	if contact.get("bot", false):
		# A square frame sets the AI wingman apart from human pilots.
		draw_rect(Rect2(point - Vector2(5, 5), Vector2(10, 10)), color, false, 1.5)


func diamond(point: Vector2, radius: float, color: Color) -> void:
	icon_points[0] = point + Vector2(0, -radius)
	icon_points[1] = point + Vector2(radius, 0)
	icon_points[2] = point + Vector2(0, radius)
	icon_points[3] = point + Vector2(-radius, 0)
	draw_colored_polygon(icon_points, color)


## A visible lock already carries its identity and range. Retain the compass,
## turn instruction and relative height. Edge arrows still get the full card.
func compact_guidance(selected: Dictionary) -> bool:
	var target := sector.target
	if not is_instance_valid(target) or selected["ship"] != target or not target.alive:
		return false
	var hud := sector.hud
	if hud.layout.editing or sector.autopilot.enabled:
		return false
	var behind := sector.player.camera.is_position_behind(target.global_position)
	return not hud.update_lock_edge(hud.project(target.global_position), behind)


## Crossing a hoop and holding a moving sample require different inputs,
## even when both targets are centered on the compass.
func objective_hint(site: Dictionary, local: Vector3) -> String:
	if site.get("drift", false) and local.length() <= site["radius"]:
		var seconds := mini(floori(sector.story_sites.scan_seconds), int(site["required"]))
		return "MATCH DRIFT  %d/%d S" % [seconds, site["required"]]
	# Off-centre approaches can still clear a speed gate. A last-metre
	# correction can steer a pilot out of an otherwise valid pass.
	if site.has("speed") and local.z <= 0.0 and Vector2(local.x, local.y).length() < float(site["radius"]) * 0.85:
		return "HOLD COURSE" if sector.player.velocity.length() >= float(site["speed"]) else "REACH %d M/S" % site["speed"]
	return turn_hint(local)


func draw_guidance(selected: Dictionary, local: Vector3) -> void:
	var hud := sector.hud
	var rect := guidance_rect()
	if guiding_call(selected):
		rect.size.y = 72
		card(rect, "HOME CHANNEL", FlightHud.GOLD)
		var hint := "Stop and face the ark or gate for %d s" % sector.story_site()["required"]
		label_at(self, rect.position + Vector2(18, 61), hint, FlightHud.fit_pixels(hint, 16, 244), FlightHud.GOLD)
		return
	var compact := compact_guidance(selected)
	var short := hud.compact_panel("guidance")
	var color := FlightHud.RED if selected["key"] == "safe" else FlightHud.AMBER
	if compact:
		rect.size.y = 72
		plates.add(hud.layout.to_screen(rect), FlightHud.MUTED, 0.2, hud.fade)
	elif short:
		# Keep the compass fixed through target changes. Put the destination
		# beside it so the tip rows below stay clear of the rotating lock.
		plates.add(hud.layout.to_screen(rect), color, 0.5, hud.fade)
		var title: String = selected["name"].to_upper()
		label_at(self, rect.position + Vector2(82, 20), title, FlightHud.fit_pixels(title, 15, 186), FlightHud.INK)
	else:
		if selected["name"] != guidance_name:
			guidance_name = selected["name"]
			guidance_title = guidance_name.to_upper() if guidance_name.begins_with("Objective: ") else "DESTINATION / " + guidance_name.to_upper()
		card(rect, guidance_title, color)
	var center := rect.position + Vector2(43, 36 if compact or short else 70)
	draw_circle(center, 27, hud.tone(Color(0.02, 0.035, 0.045, 0.9)))
	draw_arc(center, 26, 0, TAU, 48, hud.tone(Color(FlightHud.MUTED, 0.6)), 1, true)
	draw_arc(center, 13, 0, TAU, 32, hud.tone(Color(FlightHud.MUTED, 0.2)), 1, true)
	for index in 8:
		var direction := Vector2.RIGHT.rotated(index * TAU / 8.0)
		draw_line(center + direction * 26.0, center + direction * (21.0 if index % 2 == 0 else 23.5), hud.tone(Color(FlightHud.MUTED, 0.5)), 1.0)
	var dot := center + compass_point(local) * 22
	draw_line(center, dot, hud.tone(Color(color, 0.35)), 1.0)
	if local.z > 0:
		draw_arc(dot, 4, 0, TAU, 20, hud.tone(color), 2, true)
	else:
		draw_circle(dot, 6, hud.tone(Color(color, 0.2)))
		draw_circle(dot, 3.5, hud.tone(color))
	var hint := turn_hint(local)
	if selected["key"].begins_with("story_"):
		hint = objective_hint(sector.story_site(), local)
	elif selected["key"] == "station" and local.length() <= Sector.REPAIR_RADIUS:
		hint = "AT OUTPOST 01"
	elif selected["key"].begins_with("gate") and local.length() <= SectorMaps.JUMP_RADIUS:
		# The context panel owns the binding. Keep a fallback for custom HUDs.
		hint = "AT GATE"
		if not hud.layout.shown("context"):
			var prompt := hud.gate_prompt(int(selected["key"].trim_prefix("gate")), true)
			if not prompt.is_empty():
				hint = prompt
	label_at(self, center + Vector2(39, 5 if short and not compact else -4), hint, FlightHud.fit_pixels(hint, 16, 186), FlightHud.INK if compact else color)
	var detail := center + Vector2(39, 18 if compact else 24)
	if not compact:
		var distance := "%.0f m" % local.length()
		canvas_value(detail, distance, 18, FlightHud.INK)
		detail.x += 6 + FlightHud.digits.get_string_size(distance, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	label_at(self, detail, "%+.0f m HEIGHT" % local.y, 13, FlightHud.MUTED)


func canvas_value(point: Vector2, text: String, pixels: int, color: Color) -> void:
	draw_string(FlightHud.digits, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, sector.hud.tone(color))


func plot_point(location: Vector3) -> Vector2:
	var rotated := Basis(Vector3.RIGHT, view_pitch) * Basis(Vector3.UP, view_yaw) * (location - SectorMaps.origin(sector.map_id))
	var scale := plot_radius() / Sector.flight_radius(sector.map_id) * view_zoom
	return plot.size * 0.5 + view_offset + Vector2(rotated.x, -rotated.y * 0.89) * scale


func zoom_plot(point: Vector2, factor: float) -> void:
	var next_zoom := clampf(view_zoom * factor, 0.6, 3.0)
	# Keep the position under the cursor stable while zooming.
	view_offset = point - plot.size * 0.5 - (point - plot.size * 0.5 - view_offset) * (next_zoom / view_zoom)
	view_zoom = next_zoom
	plot.queue_redraw()


func reset_view() -> void:
	view_yaw = -0.55
	view_pitch = atan2(0.55, 0.7)
	view_zoom = 1.0
	view_offset = Vector2.ZERO
	plot.queue_redraw()


# Reserve the full pick radius even before hover so the highlight never moves a label.
const PLOT_PICK_RADIUS := 16.0


func plot_radius() -> float:
	if map_type_step == 0:
		return minf(plot.size.x, plot.size.y) * 0.44
	# Keep the sector origin centered and the upper pole below the chart title.
	return minf(plot.size.x * 0.46, (plot.size.y * 0.5 - 42 - map_type_step * 2) / 0.89)


func plot_floor(position: Vector3) -> Vector2:
	return plot_point(Vector3(position.x, 0, position.z))


func place_plot_label(point: Vector2, caption: String, occupied: Array[Rect2]) -> Rect2:
	var top := 43 + map_type_step * 2
	var bounds := Rect2(Vector2(3, top), plot.size - Vector2(6, top + 3))
	if not Rect2(Vector2.ZERO, plot.size).has_point(point):
		return Rect2()
	var width := ceilf(font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 + map_type_step).x) + 4 + map_type_step
	var height := 18.0 + map_type_step * 1.5
	var gap := PLOT_PICK_RADIUS + map_type_step + 1
	if width > bounds.size.x:
		return Rect2()
	var center := point.round()
	var half := floorf(width * 0.5)
	# Try beside the marker first, then rows above and below a crowded cluster.
	# Clamp horizontally so even a corner marker can use the inward-facing row.
	for lane: int in [0, -1, 1, -2, 2, -3, 3]:
		var row := signi(lane) * (gap + height * 0.5 + (absi(lane) - 1) * (height + 2))
		for offset: float in [-half, gap, -width - gap]:
			var x := clampf(center.x + offset, bounds.position.x, bounds.end.x - width)
			var rect := Rect2(x, center.y + row - height * 0.5, width, height)
			if bounds.encloses(rect) and not occupied.any(func(other: Rect2): return rect.intersects(other)):
				occupied.append(rect)
				return rect
	return Rect2()


func plot_labels(include_player: bool = false) -> Dictionary[String, Rect2]:
	var labels: Dictionary[String, Rect2] = {}
	var player := plot_point(sector.player.position)
	var occupied: Array[Rect2] = [Rect2(player, Vector2.ZERO).grow(7 + map_type_step)]
	var entries := contacts()
	for contact in entries:
		var position: Vector3 = contact["position"]
		occupied.append(Rect2(plot_point(position), Vector2.ZERO).grow(PLOT_PICK_RADIUS + map_type_step))
		occupied.append(Rect2(plot_floor(position), Vector2.ZERO).grow(3))
	# Keep the shared list in its original order (station and gates before ships).
	for waypoint_pass: bool in [true, false]:
		for contact in entries:
			if (contact["key"] == waypoint_key) != waypoint_pass:
				continue
			var rect := place_plot_label(plot_point(contact["position"]), contact["name"], occupied)
			if rect.has_area():
				labels[contact["key"]] = rect
		if waypoint_pass:
			var you := place_plot_label(player, "YOU", occupied)
			if include_player and you.has_area():
				labels["you"] = you
	return labels


func draw_plot_label(canvas: Control, rect: Rect2, caption: String, color: Color, selected := false) -> void:
	# Mask grid and height lines behind the text.
	canvas.draw_rect(rect, Color("352619") if selected else StationUi.SURFACE)
	if selected:
		canvas.draw_rect(rect, FlightHud.AMBER, false, 1)
	var inset := Vector2(2 + map_type_step * 0.5, 13 + map_type_step)
	label_at(canvas, rect.position + inset, caption, 12 + map_type_step, FlightHud.INK if selected else color)


func plot_leader(canvas: Control, point: Vector2, rect: Rect2, color: Color) -> void:
	# A displaced name can be closer to a neighbour than to its own marker.
	var end := point.clamp(rect.position + Vector2(5, 2), rect.end - Vector2(5, 2))
	if point.distance_squared_to(end) > 24 * 24:
		canvas.draw_line(point, end, Color(color, 0.74), 1.0, true)


func draw_sector(canvas: Control) -> void:
	canvas.draw_style_box(sector_style, Rect2(Vector2.ZERO, canvas.size))
	var header := 40 + map_type_step * 2
	var radius := 6 + map_type_step * 0.5
	canvas.draw_line(Vector2(2, 2), Vector2(2, header - 2), FlightHud.AMBER, 3)
	canvas.draw_line(Vector2(14, header), Vector2(canvas.size.x - 14, header), FlightHud.LINE)
	var ring := PackedVector2Array()
	for step in range(65):
		var angle := step * TAU / 64
		ring.append(plot_point(SectorMaps.origin(sector.map_id) + Vector3(cos(angle), 0, sin(angle)) * Sector.flight_radius(sector.map_id)))
	canvas.draw_polyline(ring, Color(FlightHud.AMBER, 0.48), 1.5, true)
	for axis in [Vector3.RIGHT, Vector3.FORWARD]:
		var meridian := PackedVector2Array()
		for step in range(65):
			var angle := step * TAU / 64
			meridian.append(plot_point(SectorMaps.origin(sector.map_id) + (axis * cos(angle) + Vector3.UP * sin(angle)) * Sector.flight_radius(sector.map_id)))
		canvas.draw_polyline(meridian, Color(FlightHud.MUTED, 0.24), 1, true)
	for fraction in [-0.5, 0.0, 0.5]:
		var extent := sqrt(1 - fraction * fraction) * Sector.flight_radius(sector.map_id)
		var center := SectorMaps.origin(sector.map_id)
		canvas.draw_line(plot_point(center + Vector3(-extent, 0, fraction * Sector.flight_radius(sector.map_id))), plot_point(center + Vector3(extent, 0, fraction * Sector.flight_radius(sector.map_id))), Color(FlightHud.MUTED, 0.15))
		canvas.draw_line(plot_point(center + Vector3(fraction * Sector.flight_radius(sector.map_id), 0, -extent)), plot_point(center + Vector3(fraction * Sector.flight_radius(sector.map_id), 0, extent)), Color(FlightHud.MUTED, 0.15))
	var player := plot_point(sector.player.position)
	var labels := plot_labels(true)
	var entries := contacts()
	if labels.has("you"):
		plot_leader(canvas, player, labels["you"], FlightHud.INK)
	for contact in entries:
		var floor_point := plot_floor(contact["position"])
		var point := plot_point(contact["position"])
		var color: Color = contact["color"]
		canvas.draw_line(floor_point, point, Color(color, 0.6), 1.5)
		canvas.draw_circle(floor_point, 2, Color(color, 0.4))
		if labels.has(contact["key"]):
			plot_leader(canvas, point, labels[contact["key"]], color)
	for contact in entries:
		var point := plot_point(contact["position"])
		canvas.draw_circle(point, radius + 1, StationUi.SURFACE, true, -1, true)
		if HudPalette.symbols:
			HudPalette.symbol(canvas, HudPalette.contact_role(contact), point, radius, contact["color"])
			continue
		canvas.draw_circle(point, radius, contact["color"], true, -1, true)
	# The wingman and Outpost can be closer than one marker width on launch.
	canvas.draw_circle(player, radius - 1, StationUi.SURFACE, true, -1, true)
	canvas.draw_circle(player, radius - 3, Color.WHITE, true, -1, true)
	# A nearby marker must not paint over the selection or hover ring.
	if labels.has("you"):
		draw_plot_label(canvas, labels["you"], "YOU", FlightHud.INK)
	for contact in entries:
		var point := plot_point(contact["position"])
		var color: Color = contact["color"]
		var selected: bool = contact["key"] == waypoint_key
		if selected:
			canvas.draw_arc(point, 10 + map_type_step, 0, TAU, 48, Color(FlightHud.AMBER, 0.18), 6, true)
			canvas.draw_arc(point, 10 + map_type_step, 0, TAU, 48, FlightHud.AMBER, 2, true)
		if contact["key"] == plot.hovered_key:
			canvas.draw_arc(point, 13 + map_type_step, 0, TAU, 48, FlightHud.INK, 1.5, true)
		if labels.has(contact["key"]):
			draw_plot_label(canvas, labels[contact["key"]], contact["name"], color, selected)
	var baseline := 27 + map_type_step * 1.5
	label_at(canvas, Vector2(14, baseline), "2.4 km SECTOR / HEIGHT VIEW", 16 + map_type_step, FlightHud.AMBER)
	var zoom := "ZOOM  %d%%" % roundi(view_zoom * 100)
	var width := font.get_string_size(zoom, HORIZONTAL_ALIGNMENT_LEFT, -1, 16 + map_type_step).x
	label_at(canvas, Vector2(canvas.size.x - 14 - width, baseline), zoom, 16 + map_type_step, FlightHud.MUTED)


func contact_at(point: Vector2) -> String:
	if not Rect2(Vector2.ZERO, plot.size).has_point(point):
		return ""
	var nearest := PLOT_PICK_RADIUS + map_type_step
	var key := ""
	for contact in contacts():
		var distance := plot_point(contact["position"]).distance_to(point)
		if distance < nearest:
			nearest = distance
			key = contact["key"]
	if not key.is_empty():
		return key
	var labels := plot_labels(true)
	for label_key: String in labels:
		if labels[label_key].has_point(point):
			return "" if label_key == "you" else label_key
	for contact in contacts():
		var position: Vector3 = contact["position"]
		var floor_point := plot_floor(position)
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, floor_point, plot_point(position))) <= 5:
			return contact["key"]
	return ""


func pick_contact(point: Vector2) -> void:
	var key := contact_at(point)
	if not key.is_empty():
		choose_contact(key)
