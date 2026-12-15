class_name FlightNavigation
extends Control
## Navigation display and autopilot status. Combat selection keeps its authoritative rules.

const RANGES: Array[float] = [250.0, 500.0, 1000.0, 2400.0]
const RADAR_RINGS := [21, 42]
const SCOPE := 62.0
const BLIP_LIMIT := SCOPE - 4.0
const HEADING_TIP := Vector2(0, -74)
const SWEEP_SECONDS := 3.2
const SWEEP_TRAIL := 1.1
var sector: Sector
var range_index: int = 1
var waypoint_key := "station"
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
var info_alert := false
var radar_buttons: Array[Button] = []
var range_buttons: Array[Button] = []
var drew_instruments := true
var plates: HudPlates
var sweep_points := PackedVector2Array()
var sweep_colors := PackedColorArray()
var icon_points := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


class NetworkPlot extends Control:
	var navigation: FlightNavigation
	var hovered_map := -1
	var keyboard_map := -1
	const POINTS := [Vector2(0.155, 0.5), Vector2(0.47, 0.5), Vector2(0.8, 0.26), Vector2(0.8, 0.74)]
	const PICTURES := [preload("res://assets/ui/maps/m1.png"), preload("res://assets/ui/maps/m2.png"), preload("res://assets/ui/maps/m3.png"), preload("res://assets/ui/maps/m4.png")]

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
		var dimensions := Vector2(size.x * 0.245, minf(size.x * 0.17, (size.y - 76) * 0.46))
		return Rect2(size * POINTS[map] - dimensions * 0.5, dimensions)

	func link_points(source: int, destination: int) -> PackedVector2Array:
		var a := map_rect(source)
		var b := map_rect(destination)
		if source == 2 and destination == 3:
			var rail := a.end.x + 24
			return PackedVector2Array([Vector2(a.end.x, a.get_center().y), Vector2(rail, a.get_center().y), Vector2(rail, b.get_center().y), Vector2(b.end.x, b.get_center().y)])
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
			navigation.label_at(self, picture.position+Vector2(9,19 + step * 1.5), "M%d" % (map+1), 18 + step, color)
			var status := "YOU ARE HERE" if map == current else "HOME / STATION" if map == 0 else "TIER %d" % map
			var status_width := navigation.font.get_string_size(status,HORIZONTAL_ALIGNMENT_LEFT,-1,13 + step).x
			navigation.label_at(self, Vector2(picture.end.x-status_width-9,picture.position.y+18 + step * 1.5),status,13 + step,border if map == current else FlightHud.INK)
			draw_rect(Rect2(Vector2(rect.position.x+1,rect.end.y-footer),Vector2(rect.size.x-2,footer - 1)),Color("101e28"))
			var name: String = SectorMaps.MAPS[map]["name"].get_slice(" / ",1)
			navigation.label_at(self, Vector2(rect.position.x+10,rect.end.y-15 - step * 0.5),name,20 + step,FlightHud.INK)
			if map == current:
				draw_line(Vector2(rect.position.x,rect.end.y),rect.end,color,3)
		navigation.label_at(self, Vector2(18, size.y-14), "RECLAMATION SECTORS  /  4 OPEN MAPS",14 + step,FlightHud.MUTED)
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
				keyboard_map = posmod(keyboard_map + (-1 if event.keycode in [KEY_LEFT,KEY_UP] else 1),SectorMaps.network_maps().size())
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
	for button in range_buttons:
		button.custom_minimum_size = Vector2(26, 26)
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			var style := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			style.set_content_margin_all(2)
			button.add_theme_stylebox_override(state, style)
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
	var site := Story.site(sector.story_state(), sector.map_id)
	if not site.is_empty():
		if index >= contact_cache.size() or contact_cache[index]["key"] != "story_" + site["id"]:
			return false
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
	return index == contact_cache.size()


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
		result.append({"key": "gate%d" % map, "name": SectorMaps.gate_label(map).capitalize() if GalaxyGates.is_arena(map) else "Gate to " + SectorMaps.code(map), "position": SectorMaps.gate_position(sector.map_id, map), "color": SectorMaps.MAPS[map]["color"], "ship": null})
	var site := Story.site(sector.story_state(), sector.map_id)
	if not site.is_empty():
		result.append({"key": "story_" + site["id"], "name": "Objective: " + site["site"], "position": Story.site_position(site), "color": StorySites.GOLD, "ship": null})
	for enemy: Alien in sector.aliens.values():
		if enemy.alive and enemy.visible:
			result.append({"key": "alien%d" % enemy.alien_id, "name": "%s %d" % [enemy.kind, enemy.alien_id % 100 + 1], "position": enemy.position, "color": enemy.tuning()["color"], "ship": enemy})
	if sector.session.active:
		for id: int in sector.session.ships:
			var ship := sector.session.ships[id]
			if ship != sector.player and ship.alive and ship.map_id == sector.map_id and not ship.get_meta("docked", false):
				result.append({"key": "friend%d" % id, "name": friend_label(id), "position": ship.position, "color": FlightHud.CYAN, "ship": ship})
	if sector.wingman != null and sector.wingman.ship.visible:
		result.append({"key": "wingman", "name": OfflineWingman.RADAR_NAME, "position": sector.wingman.ship.position, "color": OfflineWingman.COLOR, "ship": sector.wingman.ship, "bot": true})
	return result


func sync_waypoint() -> void:
	if sector.target != last_target:
		if sector.target is Alien and sector.target.alive:
			waypoint_key = "alien%d" % sector.target.alien_id
		elif waypoint_key.begins_with("alien"):
			waypoint_key = contacts()[0]["key"]
		last_target = sector.target
	if not has_contact(waypoint_key):
		waypoint_key = contacts()[0]["key"]


func destination() -> Dictionary:
	var local := sector.player.position - SectorMaps.origin(sector.map_id)
	if local.length() > Sector.MAP_RADIUS:
		safe_contact["position"] = SectorMaps.origin(sector.map_id) + local.normalized() * (Sector.MAP_RADIUS - 50)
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


static func turn_hint(relative: Vector3, brief := false) -> String:
	var direction := relative.normalized()
	if direction.z > 0:
		return "TURN AROUND" if brief else "TURN AROUND / BEHIND"
	var parts: Array[String] = []
	if absf(direction.x) > 0.08:
		parts.append("RIGHT" if direction.x > 0 else "LEFT")
	if absf(direction.y) > 0.08:
		parts.append("UP" if direction.y > 0 else "DOWN")
	if parts.is_empty():
		return "FLY FORWARD" if brief else "ALIGNED / FLY FORWARD"
	return "TURN " + " + ".join(parts)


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
	var preferred := Vector2(minf(screen.x * 0.91, screen.y * 1.62), screen.y * 0.91).round()
	var minimum := Vector2(1100, 700) if tabs.current_tab == 1 else Vector2(880, 550)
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


func open_overview() -> void:
	if sector.paused or not sector.player.alive or (sector.client_only and not sector.session.active):
		return
	sector.set_paused(true)
	plot.drag_button = MOUSE_BUTTON_NONE
	plot.hovered_key = ""
	overview_shared = sector.session.active
	overview.show()
	layout_overview()
	update_contacts()
	plot.queue_redraw()


func close_overview(resume: bool = true) -> void:
	if not overview.visible:
		return
	overview.hide()
	if resume:
		sector.set_paused(false)


func update_contacts() -> void:
	var state := Vector3i(tabs.current_tab, sector.map_id, GameSettings.binding_revision)
	if state != overview_state:
		# Header text depends only on the tab, current map and bindings.
		overview_state = state
		overview_title.text = ("STAR SYSTEM / " if tabs.current_tab == 1 else "SECTOR OVERVIEW / ") + SectorMaps.MAPS[sector.map_id]["name"]
		reset_button.visible = tabs.current_tab == 0
		overview_legend.text = "Hover to preview a route / Click a sector to navigate / Arrow keys + Enter also select" if tabs.current_tab == 1 else "White: you / Colored: gates and aliens / Green: outpost / Gold: objective / Cyan: pilots" + (" / Violet: AI wingman bot" if sector.wingman != null else "")
		overview_hint.text = "Click a map to set the next gate on its route. Fly to the gate and press %s to jump." % GameSettings.binding_text("jump_gate") if tabs.current_tab == 1 else "Click a contact to navigate. Drag to rotate / Scroll to zoom"
	network_plot.queue_redraw()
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
			button.add_theme_color_override("font_color", contact["color"])
			contact_buttons[key] = button
		var caption := "%s / %d m" % [contact["name"], sector.hud.display_metres(contact["position"])]
		contact_buttons[key].tooltip_text = caption
		# Gold already identifies the objective in the map legend.
		contact_buttons[key].text = caption.trim_prefix("Objective: ")
		contact_buttons[key].set_pressed_no_signal(key == waypoint_key)
	var selected := destination()
	var delta: Vector3 = selected["position"] - sector.player.position
	var detail := "RADIATION: return to safety first" if selected["key"] == "safe" else "%+.0f m HEIGHT" % delta.y
	info.text = "Waypoint: %s / %d m / %s" % [selected["name"], sector.hud.display_metres(selected["position"]), detail]
	var alert: bool = selected["key"] == "safe"
	if alert != info_alert or not info.has_theme_color_override("font_color"):
		info_alert = alert
		info.add_theme_color_override("font_color", FlightHud.RED if alert else FlightHud.AMBER)
	if tabs.current_tab == 1:
		info.text = SectorMaps.MAPS[sector.map_id]["description"]


func _process(_delta: float) -> void:
	sync_waypoint()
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
	range_less.position = origin + Vector2(216, 8) * factor
	range_more.position = origin + Vector2(248, 8) * factor
	for button in range_buttons:
		button.size = Vector2(26, 26)
		button.scale = Vector2.ONE * factor
	map_button.position = origin + Vector2(164, 131) * factor
	map_button.size = Vector2(110, 34)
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


func radar_rect() -> Rect2:
	return Rect2(size.x - FlightHud.SIDE_MARGIN - 290, FlightHud.TOP_MARGIN, 290, 182)


func guidance_rect() -> Rect2:
	var short := sector.hud.compact_panel("guidance")
	return Rect2(size.x * 0.5 - 140, FlightHud.TOP_MARGIN, 280, 72 if short else 114)


func card(rect: Rect2, title: String, accent: Color = FlightHud.AMBER) -> void:
	var hud := sector.hud
	plates.add(hud.layout.to_screen(rect), accent, 0.5, hud.fade)
	var width := 174.0 if rect == radar_rect() else rect.size.x - 24
	label_at(self, rect.position + Vector2(14, 28), title, FlightHud.fit_pixels(title, 18, width), accent)
	draw_line(rect.position + Vector2(14, 40), Vector2(rect.end.x - 14, rect.position.y + 40), hud.tone(FlightHud.LINE))
	draw_line(rect.position + Vector2(14, 40), rect.position + Vector2(42, 40), hud.tone(accent), 2.0)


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
	if not fold_guidance(selected) and layout.begin_draw(self, "guidance"):
		draw_guidance(selected, local_goal)
		layout.end_draw(self)


func fold_guidance(selected: Dictionary) -> bool:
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


## Between locks the fallback waypoint is still useful for steering home.
## Give the rest of the destination panel back to contacts and the warning.
func route_strip(selected: Dictionary) -> bool:
	var hud := sector.hud
	if not hud.combat_focus() or hud.layout.entries.has("guidance") or sector.autopilot.enabled or is_instance_valid(sector.target):
		return false
	# Keep story names, emergency guidance and the full rebound jump
	# instruction. The automatic fallback is always a station or exit gate.
	return selected["key"] == "station" or (selected["key"].begins_with("gate") \
		and sector.player.global_position.distance_to(selected["position"]) > SectorMaps.JUMP_RADIUS)


func route_rect() -> Rect2:
	var rect := guidance_rect()
	rect.size.y = FlightHud.MISSION_HEADER
	return rect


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
	var origin := radar_rect().position
	var title_state := Vector2i(sector.map_id, range_index)
	if title_state != radar_title_state:
		blips.clear()
		radar_title_state = title_state
		radar_title = "%s / RADAR / %s m" % [SectorMaps.code(sector.map_id), FlightHud.number(RANGES[range_index])]
	if hud.combat_focus() and not is_instance_valid(sector.target) and not hud.layout.entries.has("radar"):
		hud.readout_shade(self, radar_rect())
		label_at(self, origin + Vector2(14, 28), radar_title, FlightHud.fit_pixels(radar_title, 17, 174), FlightHud.MUTED)
	else:
		card(radar_rect(), radar_title)
	var center := origin + Vector2(84, 110)
	draw_circle(center, SCOPE + 2.0, hud.tone(Color(0.02, 0.035, 0.045, 0.92)))
	# Rotating sweep: a fan whose leading edge is brightest.
	var sweep := fmod(hud.clock * TAU / SWEEP_SECONDS, TAU)
	sweep_points[0] = center
	sweep_colors[0] = hud.tone(Color(FlightHud.CYAN, 0.02))
	for index in range(1, sweep_points.size()):
		var share := float(index - 1) / (sweep_points.size() - 2)
		var angle := sweep - share * SWEEP_TRAIL
		sweep_points[index] = center + Vector2(cos(angle), sin(angle)) * SCOPE
		sweep_colors[index] = hud.tone(Color(FlightHud.CYAN, 0.2 * (1.0 - share) * (1.0 - share)))
	draw_polygon(sweep_points, sweep_colors)
	draw_line(center, center + Vector2(cos(sweep), sin(sweep)) * SCOPE, hud.tone(Color(FlightHud.CYAN, 0.45)), 1.0, true)
	for radius: int in RADAR_RINGS:
		draw_arc(center, radius, 0, TAU, 48, hud.tone(Color(FlightHud.MUTED, 0.22)), 1, true)
	draw_arc(center, SCOPE, 0, TAU, 64, hud.tone(Color(FlightHud.MUTED, 0.55)), 1.5, true)
	# Bezel ticks every 15 degrees, longer every 90.
	for index in 24:
		if index == 18:
			# The heading mark replaces the twelve o'clock tick.
			continue
		var angle := index * TAU / 24.0
		var direction := Vector2(cos(angle), sin(angle))
		var length := 5.0 if index % 6 == 0 else 2.5
		draw_line(center + direction * (SCOPE + 1.0), center + direction * (SCOPE + 1.0 + length), hud.tone(Color(FlightHud.MUTED, 0.6 if index % 6 == 0 else 0.3)), 1.0)
	draw_line(center - Vector2(SCOPE, 0), center + Vector2(SCOPE, 0), hud.tone(Color(FlightHud.MUTED, 0.12)))
	draw_line(center - Vector2(0, SCOPE), center + Vector2(0, SCOPE), hud.tone(Color(FlightHud.MUTED, 0.12)))
	# Keep the forward cue outside even an elevated contact's selection ring.
	var tip_forward := center + HEADING_TIP
	draw_polyline(PackedVector2Array([tip_forward + Vector2(-7, 5), tip_forward, tip_forward + Vector2(7, 5)]), hud.tone(Color.WHITE), 2.0, true)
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
			draw_line(floor_point, anchor, hud.tone(Color(color, 0.55)), 1.0)
			draw_line(floor_point - Vector2(2, 0), floor_point + Vector2(2, 0), hud.tone(Color(color, 0.7)), 1.0)
		if item.point.distance_squared_to(item.anchor) > 16.0:
			draw_line(anchor, center + item.point, hud.tone(Color(color, 0.40)), 1.0)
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
			draw_line(tip, tip + Vector2(-2.5, -sign_y * 2.5), hud.tone(color))
			draw_line(tip, tip + Vector2(2.5, -sign_y * 2.5), hud.tone(color))
		if lit > 0.05:
			draw_circle(point, 4.0 + 4.0 * lit, hud.tone(Color(color, 0.28 * lit)))
		if contact["ship"] is Alien:
			foes += 1
		elif contact["ship"] != null:
			allies += 1
		if item.selected:
			selected_point = point
		else:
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
		draw_arc(selected_point, 7.0 + pulse, 0, TAU, 24, hud.tone(FlightHud.AMBER), 1.5, true)
	if hud.combat_focus():
		# Exact counts stay legible even when multiple blips share a bearing.
		diamond(origin + Vector2(170, 68), 4.0, hud.tone(FlightHud.RED))
		label_at(self, origin + Vector2(184, 74), "HOSTILES   %d" % foes, 16, FlightHud.RED)
		draw_circle(origin + Vector2(170, 98), 3.0, hud.tone(FlightHud.CYAN))
		label_at(self, origin + Vector2(184, 104), "ALLIES   %d" % allies, 16, FlightHud.CYAN)
		return
	label_at(self, origin + Vector2(163, 61), "↑↓  HEIGHT", 13, FlightHud.MUTED)
	draw_arc(origin + Vector2(168, 78), 4, 0, TAU, 20, hud.tone(FlightHud.AMBER), 1.5, true)
	label_at(self, origin + Vector2(180, 82), "WAYPOINT", 13, FlightHud.MUTED)
	draw_rect(Rect2(origin + Vector2(165, 97), Vector2(6, 6)), hud.tone(FlightHud.GREEN))
	label_at(self, origin + Vector2(180, 104), "GATE / BASE", 13, FlightHud.MUTED)
	diamond(origin + Vector2(168, 120), 4.0, hud.tone(FlightHud.RED))
	label_at(self, origin + Vector2(180, 124), "HOSTILE", 13, FlightHud.MUTED)


## Radar icons: diamonds for aliens and objectives, squares for the outpost,
## rings for gates, dots for pilots and a framed square for the AI wingman.
func contact_icon(point: Vector2, contact: Dictionary, color: Color, canvas: Control = self) -> void:
	var key: String = contact["key"]
	if key.begins_with("alien"):
		diamond(point, 3.0, color, canvas)
	elif key == "station":
		canvas.draw_rect(Rect2(point - Vector2(3, 3), Vector2(6, 6)), color)
	elif key.begins_with("gate"):
		canvas.draw_arc(point, 3.5, 0, TAU, 16, color, 1.5, true)
	elif key.begins_with("story_"):
		diamond(point, 5.0, color, canvas)
		diamond(point, 2.0, Color(0.02, 0.035, 0.045, color.a), canvas)
	else:
		canvas.draw_circle(point, 2.5, color)
	if contact.get("bot", false):
		# A square frame sets the AI wingman apart from human pilots.
		canvas.draw_rect(Rect2(point - Vector2(5, 5), Vector2(10, 10)), color, false, 1.5)


func diamond(point: Vector2, radius: float, color: Color, canvas: Control = self) -> void:
	icon_points[0] = point + Vector2(0, -radius)
	icon_points[1] = point + Vector2(radius, 0)
	icon_points[2] = point + Vector2(0, radius)
	icon_points[3] = point + Vector2(-radius, 0)
	canvas.draw_colored_polygon(icon_points, color)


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


func draw_guidance(selected: Dictionary, local: Vector3) -> void:
	var hud := sector.hud
	var rect := guidance_rect()
	var compact := compact_guidance(selected)
	var short := hud.compact_panel("guidance")
	var color := FlightHud.RED if selected["key"] == "safe" else FlightHud.AMBER
	var strip := route_strip(selected)
	if strip:
		rect = route_rect()
		hud.readout_shade(self, rect)
	elif compact:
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
			guidance_title = "DESTINATION / " + guidance_name.to_upper()
		card(rect, guidance_title, color)
	var center := rect.position + (Vector2(36, rect.size.y * 0.5) if strip else Vector2(43, 36 if compact or short else 70))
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
	var hint := turn_hint(local, strip)
	if selected["key"] == "station" and local.length() <= Sector.REPAIR_RADIUS:
		hint = "IN SERVICE RANGE" if strip else "AT OUTPOST 01"
	elif selected["key"].begins_with("gate") and local.length() <= SectorMaps.JUMP_RADIUS:
		hint = GameSettings.binding_text("jump_gate") + " / JUMP THROUGH GATE"
	if strip:
		# Two steady columns. Leave amber to the compass point, even when
		# the fallback direction flips behind the ship on a fast pass.
		var title: String = selected["name"].to_upper()
		var origin := rect.position + Vector2(72, 26)
		draw_string(font, origin, title, HORIZONTAL_ALIGNMENT_LEFT, 132, FlightHud.fit_pixels(title, 16, 132), hud.tone(FlightHud.MUTED))
		draw_string(font, origin + Vector2(0, 23), hint, HORIZONTAL_ALIGNMENT_LEFT, 132, FlightHud.fit_pixels(hint, 16, 132), hud.tone(FlightHud.INK))
		draw_string(FlightHud.digits, origin + Vector2(134, 0), "%d m" % hud.display_metres(selected["position"]), HORIZONTAL_ALIGNMENT_RIGHT, 62, 17, hud.tone(FlightHud.INK))
		var height := "H %+.0f m" % local.y
		draw_string(font, origin + Vector2(134, 23), height, HORIZONTAL_ALIGNMENT_RIGHT, 62, FlightHud.fit_pixels(height, 15, 62), hud.tone(FlightHud.MUTED))
		return
	label_at(self, center + Vector2(39, 5 if short and not compact else -4), hint, FlightHud.fit_pixels(hint, 16, 186), FlightHud.INK if compact else color)
	var detail := center + Vector2(39, 18 if compact else 24)
	if not compact:
		var distance := "%d m" % hud.display_metres(selected["position"])
		canvas_value(detail, distance, 18, FlightHud.INK)
		detail.x += 6 + FlightHud.digits.get_string_size(distance, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	label_at(self, detail, "%+.0f m HEIGHT" % local.y, 13, FlightHud.MUTED)


func canvas_value(point: Vector2, text: String, pixels: int, color: Color) -> void:
	draw_string(FlightHud.digits, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, sector.hud.tone(color))


func plot_point(location: Vector3) -> Vector2:
	var rotated := Basis(Vector3.RIGHT, view_pitch) * Basis(Vector3.UP, view_yaw) * (location - SectorMaps.origin(sector.map_id))
	var scale := plot_radius() / Sector.MAP_RADIUS * view_zoom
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


# Project the sector equator once. The ticks and inner range circles share
# its axes even when the pilot rotates through an edge-on view.
func draw_plane(canvas: Control) -> void:
	var center := plot_point(SectorMaps.origin(sector.map_id))
	var radius := plot_radius() * view_zoom
	var depth := sin(view_pitch) * 0.89
	var rim := PackedVector2Array()
	for i in 96:
		var angle := i * TAU / 96 - view_yaw
		var radial := Vector2(cos(angle), sin(angle) * depth)
		rim.append(center + radial * radius)
		var major := i % 8 == 0
		var tick := radial * (9 if major else 4)
		canvas.draw_line(rim[i], rim[i] + tick, Color(FlightHud.AMBER, 0.85 if major else 0.4), 1.5 if major else 1.0, true)
	if absf(depth) > 0.01:
		canvas.draw_colored_polygon(rim, Color(0.13, 0.42, 0.56, 0.16))
	rim.append(rim[0])
	canvas.draw_polyline(rim, Color(FlightHud.AMBER, 0.65), 1.5, true)
	for fraction in [0.333333, 0.666667]:
		var inner := PackedVector2Array()
		for p in rim:
			inner.append(center.lerp(p, fraction))
		canvas.draw_polyline(inner, Color(FlightHud.CYAN, 0.2), 1.0, true)
	for i in range(0, 48, 8):
		canvas.draw_line(rim[i], rim[i + 48], Color(FlightHud.CYAN, 0.16), 1.0, true)
	for axis: Vector3 in [Vector3.RIGHT, Vector3.FORWARD]:
		var meridian := PackedVector2Array()
		for i in 97:
			var angle := i * TAU / 96
			var offset := (axis * cos(angle) + Vector3.UP * sin(angle)) * Sector.MAP_RADIUS
			meridian.append(plot_point(SectorMaps.origin(sector.map_id) + offset))
		canvas.draw_polyline(meridian, Color(FlightHud.MUTED, 0.28), 1, true)


func plot_heading() -> Vector2:
	var here := sector.player.position
	return plot_point(here).direction_to(plot_point(here - sector.player.global_basis.z * 100.0))


func draw_sector(canvas: Control) -> void:
	canvas.draw_style_box(sector_style, Rect2(Vector2.ZERO, canvas.size))
	var header := 40 + map_type_step * 2
	var radius := 6 + map_type_step * 0.5
	draw_plane(canvas)
	canvas.draw_rect(Rect2(1, 1, canvas.size.x - 2, header - 1), StationUi.SURFACE)
	canvas.draw_line(Vector2(2, 2), Vector2(2, header - 2), FlightHud.AMBER, 3)
	canvas.draw_line(Vector2(14, header), Vector2(canvas.size.x - 14, header), FlightHud.LINE)
	var player := plot_point(sector.player.position)
	var labels := plot_labels(true)
	var entries := contacts()
	# Bearing only. A dashed sight line does not promise a clear autopilot path.
	var waypoint := plot_point(destination()["position"])
	if player.distance_to(waypoint) > 36.0:
		var bearing := player.direction_to(waypoint)
		canvas.draw_dashed_line(player + bearing * 10, waypoint - bearing * 14, FlightHud.AMBER, 1.5, 6.0)
	var floor_point_player := plot_floor(sector.player.position)
	canvas.draw_line(floor_point_player, player, Color(FlightHud.INK, 0.52), 1.5, true)
	if labels.has("you"):
		plot_leader(canvas, player, labels["you"], FlightHud.INK)
	for contact in entries:
		var floor_point := plot_floor(contact["position"])
		var point := plot_point(contact["position"])
		var color: Color = contact["color"]
		canvas.draw_line(floor_point, point, Color(color, 0.72), 1.5, true)
		if floor_point.distance_to(point) > radius + 4:
			canvas.draw_arc(floor_point, 3, 0, TAU, 16, Color(color, 0.7), 1.5, true)
		if labels.has(contact["key"]):
			plot_leader(canvas, point, labels[contact["key"]], color)
	for contact in entries:
		var point := plot_point(contact["position"])
		canvas.draw_circle(point, radius + 4, Color(contact["color"], 0.14), true, -1, true)
		canvas.draw_circle(point, radius + 1, StationUi.SURFACE, true, -1, true)
		canvas.draw_set_transform(point, 0, Vector2.ONE * (radius / 3.25))
		contact_icon(Vector2.ZERO, contact, contact["color"], canvas)
	canvas.draw_set_transform(Vector2.ZERO)
	# The wingman and Outpost can be closer than one marker width on launch.
	var heading := plot_heading()
	canvas.draw_circle(player, radius, StationUi.SURFACE, true, -1, true)
	if heading.is_zero_approx():
		canvas.draw_circle(player, radius - 3, Color.WHITE, true, -1, true)
	else:
		var side := heading.orthogonal()
		canvas.draw_colored_polygon(PackedVector2Array([player + heading * radius,
			player + (side - heading) * radius * 0.78, player - heading * radius * 0.34,
			player - (side + heading) * radius * 0.78]), Color.WHITE)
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
