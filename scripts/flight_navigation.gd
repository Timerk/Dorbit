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
const RADAR_LEGEND := [["waypoint", "WAYPOINT"], ["base", "OUTPOST"], ["gate", "GATE"], ["hostile", "HOSTILE"]]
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
var overview: MapPage
var overview_shared: bool = false
var plot: MapChart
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
## The opening view of the chart, under the pilot's own zoom and pan: the
## middle of what is listed, relative to the sector, and its enlargement over
## the full flight limit. Fixed while the map is open, so moving ships do not
## make it breathe.
var frame_center := Vector3.ZERO
var frame_zoom := 1.0
var frame_points := PackedVector3Array()
var frame_map := -1
## The view angles as a rotation, rebuilt when they change.
var view_basis := Basis.IDENTITY
var view_angles := Vector2.INF
var font: Font = StationUi.FONT
var back_button: Button
var sidebar: PanelContainer
var map_type_step := 0
var tabs: TabContainer
var network_plot: MapNetwork
const FieldJournal := preload("res://scripts/field_journal.gd")
const MapPage := preload("res://scripts/map_page.gd")
const MapChart := preload("res://scripts/map_chart.gd")
const MapNetwork := preload("res://scripts/map_network.gd")
const Markers := preload("res://scripts/map_markers.gd")
## Longest time the chart keeps redrawing after the view stops, so markers can
## glide to rest.
const SETTLE_SECONDS := 0.8
var markers := Markers.new()
## What the markers and captions below were last placed for.
var arranged: Array = []
var settling := 0.0
var chart_labels: Dictionary[String, Rect2] = {}
## Everything on the chart that text keeps clear of, captions included.
var chart_taken: Array[Rect2] = []
## The distance on the course line, and which of its positions it took last.
var course_tag := Rect2()
var course_slot := -1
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
var radar_title := ""
var radar_title_state := Vector2i(-1, -1)
var blips: Dictionary[String, RadarBlip] = {}
var visible_blips: Array[RadarBlip] = []
var last_scan := -1.0
var guidance_name := ""
var guidance_title := ""
var overview_state := Vector3i(-1, -1, -1)
var radar_buttons: Array[Button] = []
var range_buttons: Array[Button] = []
var drew_instruments := true
var plates: HudPlates
var sweep_points := PackedVector2Array()
var sweep_colors := PackedColorArray()
## The forward view cone: centre plus an arc of points.
var cone_points := PackedVector2Array()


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
	map_button = StationUi.button(self, "", open_overview)
	GamepadPrompts.track(map_button, "Map [M]", "Map")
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


## Where the tracked job or the story leads, or -1 without a place to go.
func objective_map() -> int:
	var side := SideQuests.state(sector.session.combat.inventory)
	return SideQuests.destination(side) if side.tracked >= 0 else int(Story.current(sector.story_state()).get("map", -1))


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
	overview = MapPage.new()
	add_child(overview)
	overview.build(self)


func layout_overview() -> void:
	overview.fit()


## Type grows with the map page; `base` is its size at the 1440 x 900 base.
func map_pixels(base: int) -> int:
	return maxi(12, base - 4 + map_type_step)


func open_overview(show_journal: bool = false) -> void:
	if sector.paused or not sector.player.alive or (sector.client_only and not sector.session.active):
		return
	sector.set_paused(true)
	plot.drag_button = MOUSE_BUTTON_NONE
	plot.hovered_key = ""
	plot.listed_key = ""
	overview_state = Vector3i(-1, -1, -1)
	overview_shared = sector.session.active
	if show_journal:
		journal.open_sector(sector.map_id)
		tabs.current_tab = 2
	elif tabs.current_tab == 2:
		tabs.current_tab = 0
	overview.show()
	layout_overview()
	hold_frame()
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


func update_contacts(delta := 0.0) -> void:
	var tab := tabs.current_tab
	var state := Vector3i(tab, sector.map_id, GameSettings.binding_revision + HudPalette.revision)
	var entered := state != overview_state
	if entered:
		overview_state = state
		overview.refresh_frame()
	if tab == 2:
		overview.refresh_journal()
	elif tab == 1:
		if network_plot.changed() or entered:
			overview.refresh_network()
			network_plot.queue_redraw()
	else:
		var changed := plot.changed()
		if glide_markers(delta) or changed or entered:
			plot.queue_redraw()
		if changed or entered:
			overview.refresh_sector()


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
			update_contacts(delta)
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
	# The left column: sector and range, then the counts, or the legend while a
	# new pilot learns the symbols. The range stays off the scope, where the
	# waypoint and other contacts would cover it.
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
	HudPalette.arrow(self, center, 5.0, -PI * 0.5, hud.tone(Color.WHITE))
	if selected_point != Vector2.INF:
		if selected_point.distance_squared_to(center) < 16 * 16:
			draw_circle(selected_point, 4.0, hud.tone(Color("0b1821")))
		contact_icon(selected_point, selected, hud.tone(selected["color"]))
		HudPalette.symbol(self, "waypoint", selected_point, 5.6 + 0.6 * pulse, hud.tone(FlightHud.AMBER))
	draw_set_transform(layout.draw_origin, 0, Vector2.ONE * layout.draw_factor)
	if hud.combat_focus() or not radar_lesson():
		# Exact counts stay legible even when multiple blips share a bearing.
		var foe_ink := FlightHud.RED if foes > 0 else FlightHud.MUTED
		var ally_ink := FlightHud.CYAN if allies > 0 else FlightHud.MUTED
		HudPalette.symbol(self, "hostile", origin + Vector2(12, 101), 3.6, hud.tone(foe_ink))
		label_at(self, origin + Vector2(24, 107), "HOSTILES", 12, foe_ink)
		canvas_value(origin + Vector2(24, 128), str(foes), 18, foe_ink.lerp(FlightHud.INK, 0.2))
		HudPalette.symbol(self, "friend", origin + Vector2(12, 144), 3.5, hud.tone(ally_ink))
		label_at(self, origin + Vector2(24, 150), "ALLIES", 12, ally_ink)
		canvas_value(origin + Vector2(24, 171), str(allies), 18, ally_ink.lerp(FlightHud.INK, 0.2))
		return
	label_at(self, origin + Vector2(6, 98), "↑↓  HEIGHT", 12, FlightHud.MUTED)
	for index in RADAR_LEGEND.size():
		var row := origin + Vector2(11, 111 + index * 18)
		var gates := HudPalette.gate_colors(contacts()) if RADAR_LEGEND[index][0] == "gate" else PackedColorArray()
		if gates.is_empty():
			HudPalette.symbol(self, RADAR_LEGEND[index][0], row, 5.0 if index == 0 else 4.0, hud.tone([FlightHud.AMBER, FlightHud.GREEN, FlightHud.MUTED, FlightHud.RED][index]))
		else:
			for gate in gates.size():
				gates[gate] = hud.tone(gates[gate])
			HudPalette.gate_ring(self, row, 4.5, gates)
		label_at(self, row + Vector2(11, 5), RADAR_LEGEND[index][1], 12, FlightHud.MUTED)


## Whether the radar still explains its symbols: during the introductory
## chapters, which end where the tutorial quickslot bar does.
func radar_lesson() -> bool:
	var story := sector.story_state()
	if AmmoBar.reveal_step < 0:
		AmmoBar.reveal_step = Story.index(AmmoBar.REVEAL_STEP)
	return not story.is_empty() and int(story["step"]) < AmmoBar.reveal_step


## A height difference, or LEVEL when it rounds to nothing.
static func height_text(metres: float) -> String:
	return "LEVEL" if absf(metres) < 0.5 else "%+.0f m" % metres


## Half the chase camera's horizontal field of view, for the radar's view cone.
func view_half_angle() -> float:
	var camera := sector.player.camera
	var view := get_viewport().get_visible_rect().size
	var aspect := view.x / maxf(view.y, 1.0)
	return clampf(atan(tan(deg_to_rad(camera.fov) * 0.5) * aspect), 0.3, 1.3)


## The shared map icons, at the sizes separate_blips() keeps apart.
func contact_icon(point: Vector2, contact: Dictionary, color: Color) -> void:
	var kind := HudPalette.contact_kind(contact)
	var radius := 2.5
	match kind:
		"goal": radius = 4.0
		"gate", "site": radius = 3.8
		"base": radius = 3.6
		"wingman": radius = 4.6
	HudPalette.symbol(self, kind, point, radius, color)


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
	var height := height_text(local.y)
	label_at(self, detail, height if height == "LEVEL" else height + " HEIGHT", 13, FlightHud.MUTED)


func canvas_value(point: Vector2, text: String, pixels: int, color: Color) -> void:
	draw_string(FlightHud.digits, point, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, sector.hud.tone(color))


func plot_point(location: Vector3) -> Vector2:
	if view_angles != Vector2(view_yaw, view_pitch):
		view_angles = Vector2(view_yaw, view_pitch)
		view_basis = Basis(Vector3.RIGHT, view_pitch) * Basis(Vector3.UP, view_yaw)
	var limit := Sector.flight_radius(sector.map_id)
	var rotated := view_basis * (location - SectorMaps.origin(sector.map_id) - frame_center) / limit
	# The near side of the disc opens towards the viewer.
	var depth := 1.0 / maxf(1.0 - rotated.z / PLOT_LENS, 0.25)
	return plot.size * 0.5 + view_offset + Vector2(rotated.x, -rotated.y) * (depth * plot_radius() * frame_zoom * view_zoom)


## Out to the whole flight limit, in to three times the opening view.
func zoom_plot(point: Vector2, factor: float) -> void:
	var next_zoom := clampf(view_zoom * factor, 0.6 / frame_zoom, 3.0)
	# Keep the position under the cursor stable while zooming.
	view_offset = point - plot.size * 0.5 - (point - plot.size * 0.5 - view_offset) * (next_zoom / view_zoom)
	view_zoom = next_zoom
	plot.queue_redraw()


## Back to the opening view.
func reset_view() -> void:
	if frame_map != sector.map_id:
		frame_points.clear()
		frame_center = Vector3.ZERO
		frame_zoom = 1.0
	view_yaw = -0.55
	view_pitch = atan2(0.55, 0.7)
	view_zoom = 1.0
	view_offset = Vector2.ZERO
	forget_markers()
	plot.queue_redraw()


## Open on what the list holds now, and keep that frame until the map closes.
func hold_frame() -> void:
	frame_map = sector.map_id
	frame_points.clear()
	var origin := SectorMaps.origin(sector.map_id)
	var spots: Array[Vector3] = [sector.player.position]
	for contact in contacts():
		spots.append(contact["position"])
	for spot in spots:
		frame_points.append(spot - origin)
		frame_points.append(Vector3(spot.x - origin.x, 0, spot.z - origin.z))
	reset_view()
	fit_frame()


## Center and enlarge the held frame until it fills the chart at the default
## angles, with room for names. Runs again when the chart changes size.
func fit_frame() -> void:
	var view := [view_yaw, view_pitch, view_zoom, view_offset]
	frame_center = Vector3.ZERO
	frame_zoom = 1.0
	if frame_points.is_empty() or plot.size.x < 200.0 or plot.size.y < 150.0:
		return
	reset_view()
	var limit := Sector.flight_radius(sector.map_id)
	var origin := SectorMaps.origin(sector.map_id)
	var margin := Vector2(plot.size.x * 0.13, 30.0 + map_type_step * 1.5)
	var room := Rect2(margin.x, plot_header() + margin.y, plot.size.x - margin.x * 2.0, plot.size.y - plot_header() - margin.y * 2.0)
	# The perspective shifts with the center, so settle in a few steps.
	for step in 8:
		var box := Rect2(plot_point(origin + frame_points[0]), Vector2.ZERO)
		for point in frame_points:
			box = box.expand(plot_point(origin + point))
		var miss := box.get_center() - room.get_center()
		frame_center += view_basis.inverse() * Vector3(miss.x, -miss.y, 0) * (limit / (plot_radius() * frame_zoom))
		frame_zoom = clampf(frame_zoom * minf(room.size.x / maxf(box.size.x, 1.0), room.size.y / maxf(box.size.y, 1.0)), 1.0, maxf(1.0, limit / FRAME_LEAST))
	view_yaw = view[0]
	view_pitch = view[1]
	view_zoom = view[2]
	view_offset = view[3]


# Reserve the full pick radius even before hover so the highlight never moves a label.
const PLOT_PICK_RADIUS := 16.0


## Viewing distance of the chart, in sector radii.
const PLOT_LENS := 3.4
## The opening view never closes in further than this many metres around.
const FRAME_LEAST := 1000.0
const PLOT_INSET := 6.0


## The largest sector whose ground disc stays inside the chart at this tilt.
func plot_radius() -> float:
	var tilt := maxf(sin(absf(view_pitch)), 0.5)
	var near := tilt / (1.0 - cos(view_pitch) / PLOT_LENS)
	return minf(plot.size.x * 0.4, (plot.size.y * 0.5 - 16) / near)


func plot_header() -> float:
	return 36.0 + map_type_step * 1.5


func plot_pixels() -> int:
	return 12 + map_type_step


func plot_floor(position: Vector3) -> Vector2:
	return plot_point(Vector3(position.x, 0, position.z))


## Start again from the true positions, without the last view's choices.
func forget_markers() -> void:
	markers.clear()
	arranged.clear()
	course_slot = -1


## Everything that decides where markers and captions go.
func chart_state() -> Array:
	return [plot.view_key(), plot.motion_key(), contact_builds, waypoint_key, map_type_step, plot.size]


## Bring markers up to date with the view, at rest. Picking and drawing share
## this one arrangement, so a click always lands on what is drawn.
func ensure_markers() -> void:
	contacts()
	var state := chart_state()
	if state != arranged:
		arranged = state
		arrange_markers(0.0)


## One frame of the same, easing each marker towards its place. Returns whether
## the chart has to be drawn again; a still chart is not.
func glide_markers(delta: float) -> bool:
	contacts()
	var state := chart_state()
	if state != arranged:
		arranged = state
		settling = SETTLE_SECONDS
	elif settling <= 0.0:
		return false
	settling -= delta
	var at_once := delta <= 0.0 or markers.items.is_empty() or sector.settings.reduce_motion
	if not arrange_markers(0.0 if at_once else delta):
		settling = 0.0
	return true


func arrange_markers(delta: float) -> bool:
	var keys := {"you": true}
	var ship := sector.player.position
	markers.track("you", Markers.YOU, 12.0 + map_type_step * 0.6, plot_point(ship), plot_floor(ship))
	for contact in contacts():
		var key: String = contact["key"]
		var kind := HudPalette.contact_kind(contact)
		keys[key] = true
		var rank: int = Markers.WAYPOINT if key == waypoint_key else Markers.GATE if kind == "gate" else Markers.PLACE if contact["ship"] == null else Markers.SHIP
		markers.track(key, rank, marker_radius(kind, key == waypoint_key), plot_point(contact["position"]), plot_floor(contact["position"]))
	markers.retain(keys)
	markers.face = Rect2(Vector2(0, plot_header()), plot.size - Vector2(0, plot_header()))
	var moving := markers.settle(delta)
	arrange_labels()
	return moving


## The drawn extent of a chart marker.
func marker_radius(kind: String, chosen: bool) -> float:
	var radius := 8.0 + map_type_step * 0.5
	match kind:
		"gate": radius = 14.0 + map_type_step * 0.75
		"base": radius = 12.0 + map_type_step * 0.5
		"heavy": radius = 11.5 + map_type_step * 0.7
	return maxf(radius, 16.0 + map_type_step * 0.8) if chosen else radius


func marker_point(key: String) -> Vector2:
	ensure_markers()
	return markers.by_key[key].point


## Caption rows around a marker, nearest first, each with three columns: centred,
## right and left. Row 0 is beside the marker, so it has no centred column.
const LABEL_LANES: Array[int] = [0, -1, 1, -2, 2, -3, 3]
## Below this chart width a name stays in the three nearest rows or is left out:
## leaders would cross in the crowd around the ship, and the list has every name.
const SMALL_CHART := 700.0


func label_area() -> Rect2:
	var top := 43 + map_type_step * 2
	return Rect2(Vector2(3, top), plot.size - Vector2(6, top + 3))


func label_spot(point: Vector2, width: float, slot: int, bounds: Rect2) -> Rect2:
	var height := 18.0 + map_type_step * 1.5
	var gap := PLOT_PICK_RADIUS + map_type_step + 1
	var lane := LABEL_LANES[slot / 3]
	var center := point.round()
	var row := signi(lane) * (gap + height * 0.5 + (absi(lane) - 1) * (height + 2))
	var offset: float = [-floorf(width * 0.5), gap, -width - gap][slot % 3]
	# Clamp horizontally so even a corner marker can use the inward-facing row.
	return Rect2(clampf(center.x + offset, bounds.position.x, bounds.end.x - width), center.y + row - height * 0.5, width, height)


## Whether `rect` keeps clear of everything placed so far, and then claims it.
func claim(rect: Rect2, bounds: Rect2) -> bool:
	if not bounds.encloses(rect):
		return false
	for other in chart_taken:
		if rect.intersects(other):
			return false
	chart_taken.append(rect)
	return true


## `held` accepts only the place the caption already has, so it does not hop
## between two free places while the view turns.
func place_label(item: Markers.Marker, caption: String, held: bool) -> bool:
	if chart_labels.has(item.key) or not Rect2(Vector2.ZERO, plot.size).has_point(item.point):
		return false
	var bounds := label_area()
	var width := ceilf(font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, plot_pixels()).x) + PLOT_INSET * 2
	if width > bounds.size.x:
		return false
	var lanes := LABEL_LANES.size()
	if plot.size.x < SMALL_CHART and item.rank > Markers.WAYPOINT:
		lanes = 3
	if item.slot >= 0 and item.slot < lanes * 3:
		var kept := label_spot(item.point, width, item.slot, bounds)
		if claim(kept, bounds):
			chart_labels[item.key] = kept
			return true
	if held:
		return false
	for slot in lanes * 3:
		var rect := label_spot(item.point, width, slot, bounds)
		if claim(rect, bounds):
			item.slot = slot
			chart_labels[item.key] = rect
			return true
	return false


## Captions keep clear of markers, stems and leaders. The waypoint and YOU
## choose first, then the course distance, then everyone who can stay put.
func arrange_labels() -> void:
	chart_labels.clear()
	chart_taken.clear()
	for item in markers.items:
		chart_taken.append(Rect2(item.point, Vector2.ZERO).grow(item.radius if item.key == "you" else PLOT_PICK_RADIUS + map_type_step))
		chart_taken.append(Rect2(item.ground, Vector2.ZERO).expand(item.anchor).grow(3))
		if item.displaced():
			chart_taken.append(Rect2(item.anchor, Vector2.ZERO).expand(item.point).grow(2))
	if markers.by_key.has(waypoint_key):
		for contact in contacts():
			if contact["key"] == waypoint_key:
				place_label(markers.by_key[waypoint_key], contact["name"], false)
	place_label(markers.by_key["you"], "YOU", false)
	place_course_tag()
	for held: bool in [true, false]:
		for contact in contacts():
			place_label(markers.by_key[contact["key"]], contact["name"], held)


## The two ends of the course line between the drawn markers; equal without room.
func course_line() -> PackedVector2Array:
	var target := destination()
	var start := markers.by_key["you"].point
	var finish := markers.by_key[target["key"]].point if markers.by_key.has(target["key"]) else plot_point(target["position"])
	var clear := (26.0 + map_type_step) * 0.7
	var length := start.distance_to(finish)
	if length < clear * 2.6:
		return PackedVector2Array()
	var along := (finish - start) / length
	return PackedVector2Array([start + along * clear, finish - along * clear])


func course_caption() -> String:
	return FlightHud.number(sector.player.position.distance_to(destination()["position"])) + " m"


## On the line where it is free, otherwise just beside it.
func place_course_tag() -> void:
	course_tag = Rect2()
	var line := course_line()
	if line.is_empty():
		return
	var pixels := map_pixels(15)
	var extent := Vector2(FlightHud.digits.get_string_size(course_caption(), HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 12, pixels + 6)
	var across := (line[1] - line[0]).normalized().orthogonal()
	var aside := across * (absf(across.x) * extent.x * 0.5 + absf(across.y) * extent.y * 0.5 + 6.0)
	var bounds := label_area()
	var slots: Array[int] = []
	if course_slot >= 0:
		slots.append(course_slot)
	slots.append_array(range(COURSE_SHARES.size() * 3))
	for slot in slots:
		var side: float = [0.0, 1.0, -1.0][slot / COURSE_SHARES.size()]
		# A tag on the line needs some of the line left on both sides.
		if side == 0.0 and line[0].distance_to(line[1]) < extent.x + 12.0:
			continue
		var rect := Rect2(line[0].lerp(line[1], COURSE_SHARES[slot % COURSE_SHARES.size()]) + aside * side - extent * 0.5, extent)
		if claim(rect, bounds):
			course_slot = slot
			course_tag = rect
			return


const COURSE_SHARES: Array[float] = [0.5, 0.38, 0.62, 0.26, 0.74]


func plot_labels(include_player: bool = false) -> Dictionary[String, Rect2]:
	ensure_markers()
	if include_player:
		return chart_labels
	var labels := chart_labels.duplicate()
	labels.erase("you")
	return labels


func contact_at(point: Vector2) -> String:
	if not Rect2(Vector2.ZERO, plot.size).has_point(point):
		return ""
	ensure_markers()
	var nearest := PLOT_PICK_RADIUS + map_type_step
	var key := ""
	for item in markers.items:
		var distance := item.point.distance_to(point)
		if item.key != "you" and distance < nearest:
			nearest = distance
			key = item.key
	if not key.is_empty():
		return key
	for label_key: String in chart_labels:
		if chart_labels[label_key].has_point(point):
			return "" if label_key == "you" else label_key
	for item in markers.items:
		if item.key != "you" and point.distance_to(Geometry2D.get_closest_point_to_segment(point, item.ground, item.anchor)) <= 5:
			return item.key
	return ""


func pick_contact(point: Vector2) -> void:
	var key := contact_at(point)
	if not key.is_empty():
		choose_contact(key)
