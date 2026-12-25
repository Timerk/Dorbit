extends PanelContainer
## The navigation computer: one console page around the sector chart, the
## connected maps and the discovery journal.

const Readout := preload("res://scripts/map_readout.gd")
const Network := preload("res://scripts/map_network.gd")
const Q := preload("res://scripts/side_quests.gd")
const GROUPS: Array[String] = ["PLACES", "OBJECTIVE", "HOSTILES", "PILOTS"]
const GROUP := {"base": 0, "gate": 0, "site": 0, "signal": 0, "goal": 1, "hostile": 2, "heavy": 2, "friend": 3, "wingman": 3}
const TITLES: Array[String] = ["LOCAL SECTOR", "CONNECTED MAPS", "DISCOVERY JOURNAL"]

var navigation: FlightNavigation
var title: Label
var kicker: Label
var figure_name: Label
var figure: Label
## The column the contact list fills, down to the detail strip's edge.
var rail: Control
var readout: Readout
var network_readout: Readout
var hints: Hints
var group_rows: Array[VBoxContainer] = []
var group_counts: Array[Label] = []
var close_keys: Array[Label] = []
## Labels whose size follows the page, with their size at the 1440 x 900 base.
var scaled: Array[Array] = []


## A contact in the list: its map icon, its name and the distance to it.
class ContactRow extends Button:
	static var styles: Dictionary[String, StyleBox] = {}
	var kind := "gate":
		set(value):
			if value != kind:
				kind = value
				queue_redraw()
	var tint := Color.WHITE:
		set(value):
			if value != tint:
				tint = value
				queue_redraw()
	var distance := "":
		set(value):
			if value != distance:
				distance = value
				queue_redraw()

	func _init() -> void:
		StationUi.list_entry(self, false, 17)
		add_theme_font_override("font", StationUi.FONT)
		clip_text = true
		text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		toggle_mode = true
		if styles.is_empty():
			for state: String in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
				styles[state] = get_theme_stylebox(state).duplicate()
				styles[state].content_margin_left = 42
				styles[state].content_margin_right = 78
		for state: String in styles:
			add_theme_stylebox_override(state, styles[state])

	func _draw() -> void:
		var pixels := get_theme_font_size("font_size")
		HudPalette.symbol(self, kind, Vector2(23, size.y * 0.5), 7.0, tint)
		var width := FlightHud.digits.get_string_size(distance, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		draw_string(FlightHud.digits, Vector2(size.x - 10 - width, size.y * 0.5 + pixels * 0.34), distance, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels,
			FlightHud.AMBER if button_pressed else StationUi.MUTED)


## One quiet line of input hints: a key cap and what it does.
class Hints extends Control:
	var entries: Array = []:
		set(value):
			if value != entries:
				entries = value
				queue_redraw()
	var note := "":
		set(value):
			if value != note:
				note = value
				queue_redraw()
	var pixels := 15:
		set(value):
			pixels = value
			custom_minimum_size.y = value + 9
			queue_redraw()

	func _init() -> void:
		custom_minimum_size.y = 24
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var baseline := size.y * 0.5 + pixels * 0.34
		var x := 0.0
		for entry: Array in entries:
			var cap := StationUi.BOLD.get_string_size(entry[0], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels - 1).x + 14.0
			draw_style_box(SettingsMenu.keycap(), Rect2(x, 0, cap, size.y))
			draw_string(StationUi.BOLD, Vector2(x + 7, baseline), entry[0], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels - 1, FlightHud.INK)
			x += cap + 8
			draw_string(StationUi.FONT, Vector2(x, baseline), entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, StationUi.MUTED)
			x += StationUi.FONT.get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 24
		var width := StationUi.FONT.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		if x + width <= size.x:
			draw_string(StationUi.FONT, Vector2(size.x - width, baseline), note, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, StationUi.MUTED)


func build(nav: FlightNavigation) -> void:
	navigation = nav
	StationUi.frame(self, Vector2(880, 550))
	var rows := StationUi.rows(self, 14)
	rows.add_theme_constant_override("separation", 6)
	title = StationUi.header(rows, "", "NAVIGATION", 36)
	kicker = title.get_parent().get_child(0)
	var top := StationUi.header_row(title)
	top.add_theme_constant_override("separation", 12)
	var live := VBoxContainer.new()
	live.add_theme_constant_override("separation", -4)
	live.alignment = BoxContainer.ALIGNMENT_CENTER
	live.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(live)
	figure_name = StationUi.heading(live, "", 14, StationUi.MUTED)
	figure = StationUi.text(live, "", 24)
	figure.autowrap_mode = TextServer.AUTOWRAP_OFF
	for label: Label in [figure_name, figure]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(gap)
	navigation.reset_button = StationUi.button(top, "RESET VIEW", navigation.reset_view)
	navigation.back_button = StationUi.button(top, "BACK TO FLIGHT", navigation.close_overview)
	for button: Button in [navigation.reset_button, navigation.back_button]:
		button.add_theme_font_override("font", StationUi.tracked(true, 2))
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.custom_minimum_size.y = 40
	build_close_keys()
	var tabs := TabContainer.new()
	navigation.tabs = tabs
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bare := StyleBoxEmpty.new()
	bare.content_margin_top = 10
	tabs.add_theme_stylebox_override("panel", bare)
	rows.add_child(tabs)
	build_sector(tabs)
	build_network(tabs)
	navigation.journal = navigation.FieldJournal.new()
	navigation.journal.build(navigation)
	tabs.add_child(navigation.journal)
	for index in TITLES.size():
		tabs.set_tab_title(index, TITLES[index])
	hints = Hints.new()
	rows.add_child(hints)
	scaled.assign([[title, 36], [figure_name, 14], [figure, 24], [navigation.reset_button, 16], [navigation.back_button, 16]])
	hide()


## The keys that leave the map sit inside the button that does the same.
func build_close_keys() -> void:
	var button := navigation.back_button
	var keys := HBoxContainer.new()
	keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	keys.add_theme_constant_override("separation", 4)
	button.add_child(keys)
	keys.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	keys.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	keys.grow_vertical = Control.GROW_DIRECTION_BOTH
	keys.offset_right = -10
	for index in 2:
		var key := StationUi.text(keys, "", 14)
		key.autowrap_mode = TextServer.AUTOWRAP_OFF
		key.add_theme_font_override("font", StationUi.BOLD)
		key.add_theme_stylebox_override("normal", SettingsMenu.keycap())
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		close_keys.append(key)
	keys.minimum_size_changed.connect(func(): pad_close(keys.get_combined_minimum_size().x))


func pad_close(width: float) -> void:
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := StationUi.page_theme().get_stylebox(state, "Button").duplicate() as StyleBoxFlat
		style.content_margin_right = width + 22
		navigation.back_button.add_theme_stylebox_override(state, style)


func build_sector(tabs: TabContainer) -> void:
	var body := HBoxContainer.new()
	body.name = "Local sector"
	body.add_theme_constant_override("separation", 12)
	tabs.add_child(body)
	# Leave room for the site, range and scrollbar at the smallest map size.
	rail = Control.new()
	rail.custom_minimum_size.x = 260
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(rail)
	rail.resized.connect(size_rows)
	navigation.sidebar = StationUi.card(rail)
	navigation.sidebar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	StationUi.rows(navigation.sidebar, 12).add_child(scroll)
	navigation.contact_list = VBoxContainer.new()
	navigation.contact_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	navigation.contact_list.add_theme_constant_override("separation", 14)
	scroll.add_child(navigation.contact_list)
	for group in GROUPS:
		var block := VBoxContainer.new()
		block.add_theme_constant_override("separation", 0)
		navigation.contact_list.add_child(block)
		group_counts.append(UiKit.section(block, group))
		group_rows.append(block)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	body.add_child(column)
	navigation.plot = navigation.MapChart.new()
	navigation.plot.navigation = navigation
	navigation.plot.custom_minimum_size = Vector2(550, 260)
	navigation.plot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(navigation.plot)
	readout = Readout.new()
	readout.build(column)


func build_network(tabs: TabContainer) -> void:
	var column := VBoxContainer.new()
	column.name = "Connected maps"
	column.add_theme_constant_override("separation", 10)
	tabs.add_child(column)
	navigation.network_plot = navigation.MapNetwork.new()
	navigation.network_plot.navigation = navigation
	navigation.network_plot.custom_minimum_size = Vector2(810, 340)
	navigation.network_plot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(navigation.network_plot)
	network_readout = Readout.new()
	network_readout.build(column)


## Fill the screen inside one margin. Tabs that need more room than a small
## window has are scaled down to it instead of being clipped.
func fit() -> void:
	var screen := navigation.get_viewport_rect().size / get_canvas_transform().get_scale()
	var edge := maxf(16.0, roundf(minf(screen.x, screen.y) * 0.026))
	var area := screen - Vector2.ONE * edge * 2.0
	# Ultrawide screens keep the page readable instead of stretching its rows.
	area.x = minf(area.x, area.y * 2.1)
	var smallest := Vector2(880, 550) if navigation.tabs.current_tab == 0 else Vector2(1140, 690)
	var step := clampi(roundi((minf(screen.x / 1.6, screen.y) - 600) / 200.0), 0, 6) * 2
	if step != navigation.map_type_step:
		navigation.map_type_step = step
		rail.custom_minimum_size.x = 260 + 18 * step
		for entry: Array in scaled:
			(entry[0] as Control).add_theme_font_size_override("font_size", navigation.map_pixels(entry[1]))
		for part: Readout in [readout, network_readout]:
			part.resize_type(navigation.map_pixels)
		hints.pixels = navigation.map_pixels(15)
		navigation.tabs.get_tab_bar().add_theme_font_size_override("font_size", navigation.map_pixels(17))
		size_rows()
	StationUi.centered(self, area.max(smallest))


func size_rows() -> void:
	for button: Button in navigation.contact_buttons.values():
		size_contact(button)


func size_contact(button: Button) -> void:
	button.add_theme_font_size_override("font_size", navigation.map_pixels(17))
	button.custom_minimum_size.y = row_height()


## A short list has room for taller rows.
func row_height() -> float:
	var least := 28.0 + navigation.map_type_step * 2
	var room := rail.size.y - 40.0 - 40.0 * GROUPS.size()
	return clampf(floorf(room / maxi(navigation.contacts().size(), 1)), least, least * 1.25)


## The parts that depend only on the open tab, the sector and the bindings.
func refresh_frame() -> void:
	var tab := navigation.tabs.current_tab
	var map := navigation.sector.map_id
	navigation.reset_button.visible = tab == 0
	StationUi.set_text(title, [SectorMaps.MAPS[map]["name"].get_slice(" / ", 1).to_upper(), "STAR SYSTEM", "RECLAMATION SURVEYS"][tab])
	StationUi.set_text(kicker, "NAVIGATION  /  " + SectorMaps.code(map) if tab == 0 else "NAVIGATION")
	var keys := [GameSettings.binding_text("sector_map"), GameSettings.binding_text("pause_game")]
	for index in 2:
		StationUi.set_text(close_keys[index], keys[index].to_upper())
	match tab:
		0:
			hints.entries = [["CLICK", "Set waypoint"], ["DRAG", "Rotate"], ["WHEEL", "Zoom"]]
			hints.note = ""
		1:
			hints.entries = [["CLICK", "Plot the next gate"], ["ARROWS", "Choose a sector"], ["ENTER", "Plot"]]
			hints.note = "Fly within %d m of a gate to jump" % SectorMaps.JUMP_RADIUS
		2:
			hints.entries = [["cruise", "Cruise"], ["autopilot", "Autopilot"], ["relay_jump", "Local relay"], ["field_journal", "Journal"]].map(
				func(entry: Array): return [GameSettings.binding_text(entry[0]).to_upper(), entry[1]])
			hints.note = "Two records in a sector reveal a search area"


func show_figure(label: String, value: String, color: Color = FlightHud.INK) -> void:
	StationUi.set_text(figure_name, label)
	StationUi.set_text(figure, value)
	if figure.get_theme_color("font_color") != color:
		figure.add_theme_color_override("font_color", color)


## Rows are kept between refreshes; only contacts that left lose theirs.
func refresh_rows() -> void:
	var current := navigation.contacts()
	var buttons := navigation.contact_buttons
	if navigation.contact_builds != navigation.contact_buttons_build:
		navigation.contact_buttons_build = navigation.contact_builds
		for key: String in buttons.keys():
			if not navigation.has_contact(key):
				buttons[key].queue_free()
				buttons.erase(key)
		var counts := [0, 0, 0, 0]
		for contact in current:
			var key: String = contact["key"]
			var kind := HudPalette.contact_kind(contact)
			counts[GROUP[kind]] += 1
			if buttons.has(key):
				# Contacts rebuild in their own order; keep the rows in it too.
				buttons[key].move_to_front()
				continue
			var row := ContactRow.new()
			row.pressed.connect(navigation.choose_contact.bind(key))
			row.mouse_entered.connect(highlight.bind(key))
			row.mouse_exited.connect(highlight.bind(""))
			row.focus_entered.connect(highlight.bind(key))
			row.focus_exited.connect(highlight.bind(""))
			group_rows[GROUP[kind]].add_child(row)
			buttons[key] = row
		for index in GROUPS.size():
			group_rows[index].visible = counts[index] > 0
			StationUi.set_text(group_counts[index], str(counts[index]))
		size_rows()
	for contact in current:
		var row := buttons[contact["key"]] as ContactRow
		var name := (contact["name"] as String).trim_prefix("Objective: ")
		row.kind = HudPalette.contact_kind(contact)
		row.tint = contact["color"]
		row.distance = FlightHud.number(navigation.sector.player.position.distance_to(contact["position"])) + " m"
		if row.text != name:
			row.text = name
		var tip := "%s / %s" % [contact["name"], row.distance]
		if row.tooltip_text != tip:
			row.tooltip_text = tip
		row.set_pressed_no_signal(contact["key"] == navigation.waypoint_key)


func highlight(key: String) -> void:
	navigation.plot.listed_key = key


func refresh_sector() -> void:
	refresh_rows()
	var sector := navigation.sector
	var room := Sector.flight_radius(sector.map_id) - sector.player.position.distance_to(SectorMaps.origin(sector.map_id))
	if room > 0.0:
		show_figure("TO THE FLIGHT LIMIT", FlightHud.number(room) + " m")
	else:
		show_figure("OUTSIDE THE LIMIT", FlightHud.number(-room) + " m", FlightHud.RED)
	var selected := navigation.destination()
	var focus := navigation.plot.highlighted()
	for contact in navigation.contacts():
		if contact["key"] == focus and selected["key"] != "safe":
			selected = contact
	describe(selected)


## What a contact is, what to do there and its figures, all from game data.
func describe(contact: Dictionary) -> void:
	var sector := navigation.sector
	var key: String = contact["key"]
	var kind := HudPalette.contact_kind(contact)
	var offset: Vector3 = contact["position"] - sector.player.position
	var figures: Array = [["DISTANCE", FlightHud.number(offset.length()) + " m"],
		["HEIGHT", ("+" if offset.y >= 0.5 else "-" if offset.y <= -0.5 else "") + FlightHud.number(roundf(absf(offset.y))) + " m"]]
	var name := (contact["name"] as String).trim_prefix("Objective: ")
	var type := ""
	var note := ""
	match kind:
		"base":
			type = "OUTPOST"
			note = "Repairs, fitting and quest deliveries within %d m." % Sector.REPAIR_RADIUS
		"gate":
			var map := int(key.trim_prefix("gate"))
			type = "GALAXY GATE" if GalaxyGates.is_arena(map) else "ARENA EXIT" if GalaxyGates.is_arena(sector.map_id) else "GATE"
			name = SectorMaps.MAPS[map]["name"].replace(" / ", "  ")
			note = "%s. Press %s within %d m to jump." % ["Home station" if map == 0 else Network.enemies(map), GameSettings.binding_text("jump_gate"), SectorMaps.JUMP_RADIUS]
			if map != 0:
				figures.append(["THREAT", Network.threat(map), FlightHud.RED])
		"hostile", "heavy":
			var tuning: Dictionary = (contact["ship"] as Alien).tuning()
			type = "HOSTILE" if kind == "hostile" else "HEAVY HOSTILE"
			note = "Attacks pilots within %d m." % tuning["detection"]
			figures.append_array([["HULL", UiKit.number(int(tuning["hull"]))], ["SHIELD", UiKit.number(int(tuning["shield"]))], ["BOUNTY", UiKit.credits(int(tuning["reward"])), FlightHud.AMBER]])
		"goal":
			type = "OBJECTIVE"
			if key.begins_with("side"):
				note = Q.JOBS[sector.map_id]["task"]
			else:
				var site := sector.story_site()
				if not site.is_empty():
					note = "%s. %s" % [str(site["objective"]).get_slice(" / ", 1) if str(site["objective"]).contains(" / ") else site["objective"], Story.hint(site)]
		"site", "signal":
			type = "FIELD SITE" if kind == "site" else "UNSURVEYED SITE"
			note = site_note(int(key.trim_prefix("field")))
		"wingman":
			type = "AI WINGMAN"
			note = "A bot that flies beside you, not another pilot."
		"friend":
			type = "PILOT"
			note = "Another pilot in this sector."
		"warning":
			type = "RADIATION"
			note = "You are outside the flight limit. Return to safety first."
	var chosen := key == navigation.waypoint_key or kind == "warning"
	readout.present(kind, contact["color"], ("WAYPOINT  /  " if chosen else "") + type, name, note, figures,
		FlightHud.RED if kind in ["hostile", "heavy", "warning"] and (not chosen or kind == "warning") else StationUi.AMBER if chosen else StationUi.MUTED)


func site_note(slot: int) -> String:
	var map := navigation.sector.map_id
	var stage := int(navigation.sector.construction[map])
	if slot == Expedition.HUB:
		return "Reclamation facility. Status: %s." % ExpeditionSites.STATUS[stage].to_lower()
	if slot == Expedition.BEACON:
		return "Recalibrate here: hold within %d m for %d seconds." % [ExpeditionSites.SAMPLE_RANGE, ExpeditionSites.SAMPLE_SECONDS] if stage == 3 \
			else "Press %s within %d m to jump to %s." % [GameSettings.binding_text("relay_jump"), ExpeditionSites.RELAY_RANGE, ExpeditionSites.NAMES[map]]
	if slot == Expedition.SEARCH:
		return "Approximate position. Fly within %d m of the gold fragments." % ExpeditionSites.MEMORY_RADIUS
	if ExpeditionSites.known(Expedition.state(navigation.sector.session.combat.inventory), map, slot):
		return "Surveyed. The record is in the discovery journal."
	return "Hold within %d m for %d seconds. %s" % [ExpeditionSites.SAMPLE_RANGE, ExpeditionSites.SAMPLE_SECONDS, Expedition.scan_hint(slot)]


func refresh_network() -> void:
	var plot := navigation.network_plot
	var here := navigation.sector.map_id
	var goal := navigation.objective_map()
	if goal < 0:
		show_figure("YOU ARE IN", SectorMaps.code(here))
	else:
		show_figure("OBJECTIVE IN " + SectorMaps.code(goal), "HERE" if goal == here else StationUi.count(plot.path(goal).size() - 1, "jump").to_upper(), FlightHud.GOLD)
	var map := plot.shown_map()
	var code := SectorMaps.code(map)
	var status := "YOU ARE HERE" if map == here else "OBJECTIVE" if map == goal else "GALAXY GATE" if GalaxyGates.is_arena(map) else "SECTOR"
	var figures: Array = [["HOSTILES", str(SectorMaps.MAPS[map]["aliens"].size())]]
	if map != 0:
		figures.append(["THREAT", Network.threat(map), FlightHud.RED])
	if map != here:
		figures.append(["NEXT GATE", SectorMaps.code(plot.hop(map)), FlightHud.AMBER])
		figures.append(["JUMPS", str(plot.path(map).size() - 1)])
	var service := "Repairs, fitting and quest deliveries." if map == 0 else "The only way out leads back to Outpost 01." if GalaxyGates.is_arena(map) else "No station."
	network_readout.present("gate", SectorMaps.MAPS[map]["color"], "%s  /  %s" % [status, code], SectorMaps.MAPS[map]["name"].get_slice(" / ", 1),
		"%s. %s" % [Network.enemies(map), service], figures)


func refresh_journal() -> void:
	navigation.journal.refresh()
	show_figure("RECORDS", "%d / %d" % [int(navigation.journal.displayed["intel"]), ExpeditionSites.HUBS.size() * ExpeditionSites.SLOTS],
		FlightHud.GREEN if int(navigation.journal.displayed["intel"]) >= ExpeditionSites.HUBS.size() * ExpeditionSites.SLOTS else FlightHud.INK)
