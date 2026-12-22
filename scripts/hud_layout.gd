class_name HudLayout
extends Control
## Device-local flight instruments. World-space contact markers retain their tracking.

const PATH := "user://hud-layout.cfg"
const GRID := 16.0
const MIN_SCALE := 0.8
const ITEMS := {
	"objectives": ["Quests", "quests"], "ship": ["Ship status", "hull"],
	"target": ["Target status", "damage"], "radar": ["Radar", "overview"],
	"guidance": ["Destination", "gates"], "speed": ["Speed", "speed"],
	"controls": ["Control hints", "settings"], "context": ["Notifications", "connection"],
	"station": ["Station actions", "shop"], "radiation": ["Radiation", "shield"],
	"reticle": ["Reticle", "damage"], "autopilot": ["Autopilot status", "speed"],
	"performance": ["Performance", "settings"], "ammo": ["Quickslots", "damage"],
	"tutorial": ["Control tips", "settings"], "netcode": ["Netcode", "connection"]
}
# Read-only default, so per-frame layout lookups do not allocate a Dictionary.
const NO_ENTRY := {}
# Entry key for a bar placement written by a quickslot orientation change rather
# than by the HUD editor; the first-flight quickslot bar ignores those.
const ORIENTATION := "orientation"
# A new pilot's first flight starts calm: these panels appear at the first
# Operations step that uses them. A saved editor entry for a panel overrides this.
# The control hints wait until Comms Check has taught steering and thrust; the
# target card waits for First Contact, unless the pilot locks a target earlier.
const REVEAL := {
	"radar": "survey_run", "guidance": "survey_run", "controls": "survey_run",
	"target": "first_contact", "station": "beacon_parts",
}
static var reveal_steps: Dictionary[String, int] = {}
# The editor chord, as a story controls row and hint token; it is not rebindable.
const ACTION := "hud_editor"
const CHORD := "Ctrl + Alt"

var hud: FlightHud
var editing := false
var entries: Dictionary = {}
var sidebar: PanelContainer
var buttons: Dictionary[String, Button] = {}
# The panels this build can edit, in drawing order; the sidebar lists the same ones.
var panels: Array[String] = []
var drag_id := ""
var resizing := false
var drag_start := Vector2.ZERO
var drag_rect := Rect2()
var chord_down := false
var snap := true
var save_path := PATH
var selected_id := ""
var rail_toggle: Button
## Transform of the panel being drawn: screen = draw_origin + local * draw_factor.
var draw_origin := Vector2.ZERO
var draw_factor := 1.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = StationUi.menu_theme()
	load_layout()
	sidebar = PanelContainer.new()
	sidebar.theme = StationUi.page_theme()
	add_child(sidebar)
	var rail_style := StationUi.chamfer(Color(0.047, 0.071, 0.09, 0.98), StationUi.LINE, 0, 0)
	rail_style.set_border_width_all(0)
	rail_style.border_width_right = 1
	rail_style.shadow_color = Color(0, 0, 0, 0.45)
	rail_style.shadow_size = 18
	sidebar.add_theme_stylebox_override("panel", rail_style)
	var rows := StationUi.rows(sidebar, 12)
	StationUi.header(rows, "HUD EDITOR", "CUSTOMIZE", 28)
	GamepadPrompts.track(StationUi.text(rows, "", 14, FlightHud.MUTED), "Drag panels to move\nResize from the lower-right corner", "D-pad: choose a panel\nLS: move  /  RS: resize\nA: show or hide")
	StationUi.heading(rows, "PANELS", 14, FlightHud.MUTED)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for id: String in ITEMS:
		# The netcode overlay measures server connections the browser build never makes.
		if id == "netcode" and Sector.browser:
			continue
		panels.append(id)
		var button := StationUi.button(list, ITEMS[id][0], func(): reopen(id))
		button.icon = load("res://assets/ui/menu/%s.svg" % ITEMS[id][1])
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 20)
		button.custom_minimum_size.y = 32
		StationUi.list_entry(button, false, 15)
		button.tooltip_text = "Show " + ITEMS[id][0]
		buttons[id] = button
	var snapping := CheckButton.new()
	snapping.text = "Snap to grid"
	snapping.button_pressed = snap
	snapping.toggled.connect(func(value: bool): snap = value)
	rows.add_child(snapping)
	var tools := HBoxContainer.new()
	rows.add_child(tools)
	for entry: Array in [["Reset layout", reset_layout], ["Hide sidebar", func(): sidebar.hide(); rail_toggle.show()]]:
		var tool := StationUi.button(tools, entry[0], entry[1])
		tool.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tool.add_theme_font_size_override("font_size", 15)
	var done := StationUi.button(rows, "", func(): set_editing(false))
	GamepadPrompts.track(done, "DONE  /  ESC", "DONE  /  B")
	StationUi.primary(done)
	done.custom_minimum_size.y = 42
	done.add_theme_font_size_override("font_size", 18)
	sidebar.hide()
	rail_toggle = StationUi.button(self, "HUD EDITOR  /  SHOW SIDEBAR", func(): sidebar.show(); rail_toggle.hide())
	rail_toggle.theme = StationUi.page_theme()
	rail_toggle.add_theme_font_override("font", StationUi.tracked(true, 2))
	rail_toggle.add_theme_font_size_override("font_size", 15)
	rail_toggle.position = Vector2(8, 8)
	rail_toggle.hide()


func default_rect(id: String) -> Rect2:
	match id:
		"ship": return hud.ship_rect()
		"target": return hud.target_rect()
		"objectives": return hud.objectives_rect()
		"radar": return hud.navigation.radar_rect()
		"guidance": return hud.navigation.guidance_rect()
		"ammo": return hud.ammo_bar.default_rect()
		"speed": return speed_rect()
		"controls":
			if hud.compact_panel("controls"):
				return compact_controls_rect()
			# Between the ship dial with its speed readout and the docked target readout.
			var left := hud.ship_rect().position.x + FlightHud.SPEED_REACH + 8
			return Rect2(left, size.y - 46, hud.target_slot().position.x - 8 - left, 32)
		"context": return Rect2(FlightHud.SIDE_MARGIN, hud.objectives_rect().end.y + 12, hud.context_width(), 170)
		"station": return Rect2(hud.target_slot().position - Vector2(0, 88 if hud.sector.session.active else 66), Vector2(290, 78 if hud.sector.session.active else 56))
		"radiation": return Rect2(maxf(FlightHud.SIDE_MARGIN, (size.x - 764) * 0.5), 248, 410, 62)
		"reticle": return Rect2(size * 0.5 - Vector2(48, 20), Vector2(96, 40))
		"autopilot": return Rect2(hud.navigation.radar_rect().position + Vector2(FlightNavigation.RADAR_SIZE.x - 184, FlightNavigation.RADAR_SIZE.y + 4), Vector2(170, 26))
		"performance":
			var top := minf(hud.objectives_rect().end.y + 192, hud.ship_rect().position.y - 29)
			return Rect2(FlightHud.SIDE_MARGIN, top, FlightHud.CARD_WIDTH, 26)
		"tutorial": return hud.tutorial_rect()
		"netcode": return Rect2(Vector2(size.x - FlightHud.SIDE_MARGIN - NetcodeOverlay.SIZE.x, minf(hud.navigation.radar_rect().end.y + 14, size.y - NetcodeOverlay.SIZE.y - 8)), NetcodeOverlay.SIZE)
	return Rect2()


## Use the widest clear stretch below the status cards. Only a wrapped
## dock reaches this row, and either instrument can have a saved placement.
func compact_controls_rect() -> Rect2:
	var row := Rect2(FlightHud.SIDE_MARGIN, hud.size.y - 36, hud.size.x - 2 * FlightHud.SIDE_MARGIN, 32)
	var bar := hud.ammo_bar.get_rect() if shown("ammo") else Rect2()
	var speed := rect_for("speed") if shown("speed") else Rect2()
	var left := row.position.x
	var best := Rect2(row.position, Vector2(1, row.size.y))
	var obstacles := [bar, speed] if bar.position.x <= speed.position.x else [speed, bar]
	for obstacle: Rect2 in obstacles:
		if not row.intersects(obstacle):
			continue
		var width := obstacle.position.x - 8 - left
		if width > best.size.x:
			best = Rect2(left, row.position.y, width, row.size.y)
		left = maxf(left, obstacle.end.x + 8)
	if row.end.x - left > best.size.x:
		return Rect2(left, row.position.y, row.end.x - left, row.size.y)
	return best


## Nested in the ship dial's lower-right corner, below its figures and beside
## the quickslots; to the right of the dial when the bar needs that room.
func speed_rect() -> Rect2:
	if hud.compact_panel("speed"):
		return Rect2(hud.size.x - FlightHud.SIDE_MARGIN - 224, hud.size.y - 40, 224, 34)
	var ship := hud.ship_rect()
	var low := Rect2(ship.position.x + FlightHud.SPEED_REACH - FlightHud.SPEED.x, size.y - FlightHud.DIAL_MARGIN - FlightHud.SPEED.y + 4, FlightHud.SPEED.x, FlightHud.SPEED.y)
	var bar := hud.ammo_bar.default_rect()
	if size.x >= 1200 and not hud.ammo_bar.needs_dock(bar) and (hud.ammo_bar.config.vertical or not low.grow(6).intersects(bar)):
		return low
	return Rect2(ship.end.x + 12, ship.position.y + 8, FlightHud.SPEED.x, FlightHud.SPEED.y)


func placed(id: String) -> bool:
	return entries.get(id, NO_ENTRY).has("position")


func shown(id: String) -> bool:
	var entry: Dictionary = entries.get(id, NO_ENTRY)
	if entry.has("visible"):
		return entry["visible"]
	return not REVEAL.has(id) or revealed(id)


## Whether the pilot has reached the step that introduces a panel. Without a
## synchronized inventory, such as while disconnected, every panel shows as before.
func revealed(id: String) -> bool:
	if reveal_steps.is_empty():
		for panel: String in REVEAL:
			reveal_steps[panel] = Story.index(REVEAL[panel])
	var story := hud.sector.story_state() if hud != null else NO_ENTRY
	return story.is_empty() or int(story["step"]) >= reveal_steps[id]


func rect_for(id: String) -> Rect2:
	var base := default_rect(id)
	var entry: Dictionary = entries.get(id, NO_ENTRY)
	if not entry.has("position") and id != "reticle":
		return base
	var factor := clampf(float(entry.get("scale", 1.0)), MIN_SCALE, 3.0)
	factor = minf(factor, minf(size.x / base.size.x, size.y / base.size.y))
	var dimensions := base.size * factor
	if id == "reticle":
		return Rect2((size - dimensions) * 0.5, dimensions)
	# Store a fraction of available travel, preserving edge placement on resize.
	var position_ratio: Vector2 = entry["position"]
	var origin := position_ratio * (size - dimensions).max(Vector2.ZERO)
	return Rect2(origin, dimensions)


func store_rect(id: String, rect: Rect2) -> void:
	var base := default_rect(id)
	var factor := clampf(rect.size.x / base.size.x, MIN_SCALE, 3.0)
	factor = minf(factor, minf(size.x / base.size.x, size.y / base.size.y))
	var dimensions := base.size * factor
	if id == "reticle":
		entries[id] = {"scale": factor, "visible": shown(id)}
		return
	var travel := (size - dimensions).max(Vector2.ZERO)
	var origin := rect.position.clamp(Vector2.ZERO, travel)
	entries[id] = {"position": origin / travel.max(Vector2.ONE), "scale": factor, "visible": shown(id)}


func header_rect(rect: Rect2) -> Rect2:
	# Editor chrome overlaps the panel at the top edge instead of reserving space.
	return Rect2(Vector2(rect.position.x, maxf(0, rect.position.y - 24)), Vector2(rect.size.x, 24))


## `always` draws a panel the tutorial still holds back, for gameplay feedback.
func begin_draw(canvas: Control, id: String, always: bool = false) -> bool:
	if not shown(id) and not (always and not entries.has(id)):
		return false
	var base := default_rect(id)
	var actual := rect_for(id)
	var factor := actual.size.x / base.size.x
	# Launches and jumps slide each panel in from its nearest edge while it fades up.
	var amount := hud.reveal(id)
	hud.fade = amount
	draw_origin = actual.position - base.position * factor
	# Aim stays on axis. Fade Speed in place when sliding down would
	# cross the first row of the docked quickslots.
	if id != "reticle" and not (id == "speed" and hud.ammo_bar.needs_dock(hud.ammo_bar.default_rect())):
		draw_origin += hud.reveal_offset(actual, amount)
	draw_factor = factor
	canvas.draw_set_transform(draw_origin, 0, Vector2.ONE * factor)
	return true


func end_draw(canvas: Control) -> void:
	canvas.draw_set_transform(Vector2.ZERO)
	draw_origin = Vector2.ZERO
	draw_factor = 1.0
	hud.fade = 1.0


## A rect drawn in the current panel's local space, in screen space.
func to_screen(rect: Rect2) -> Rect2:
	return Rect2(draw_origin + rect.position * draw_factor, rect.size * draw_factor)


func transform_rect(id: String, drawn_rect: Rect2) -> Rect2:
	var base := default_rect(id)
	var actual := rect_for(id)
	var factor := actual.size.x / base.size.x
	return Rect2(actual.position + (drawn_rect.position - base.position) * factor, drawn_rect.size * factor)


func set_editing(value: bool, resume: bool = true) -> void:
	if value == editing:
		return
	if value and (hud.sector.preflight or hud.sector.paused or not hud.sector.player.alive or (hud.sector.client_only and not hud.sector.session.active)):
		return
	editing = value
	if value and is_instance_valid(hud.sector.story_sites):
		hud.sector.story_sites.use_tip(ACTION)
	hud.ammo_bar.close_picker()
	drag_id = ""
	sidebar.visible = value
	rail_toggle.hide()
	if value:
		hud.sector.set_paused(true)
	else:
		save_layout()
		if resume:
			hud.sector.set_paused(false)
	queue_redraw()


func reopen(id: String) -> void:
	var entry: Dictionary = entries.get(id, {})
	entry["visible"] = true
	entries[id] = entry
	selected_id = id
	if id == "performance":
		hud.sector.settings.show_performance = true
		hud.sector.show_performance = true
		hud.sector.settings.save()
	if id == "netcode":
		hud.sector.show_netcode = true
	# Hide the rail when it covers the selected panel, so its full saved position
	# can be edited without relocating it just by opening the editor.
	if rect_for(id).intersects(sidebar.get_rect()):
		sidebar.hide()
		rail_toggle.show()
	queue_redraw()


func close_item(id: String) -> void:
	var entry: Dictionary = entries.get(id, {})
	entry["visible"] = false
	entries[id] = entry
	queue_redraw()


func reset_layout() -> void:
	entries.clear()
	selected_id = ""
	save_layout()
	queue_redraw()


func save_layout() -> void:
	var config := ConfigFile.new()
	for id: String in entries:
		for key: String in entries[id]:
			config.set_value(id, key, entries[id][key])
	if config.save(save_path) != OK:
		hud.sector.notify("Could not save HUD layout.")


func load_layout() -> void:
	entries.clear()
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return
	for id: String in ITEMS:
		if not config.has_section(id):
			continue
		var entry := {"visible": config.get_value(id, "visible", true) == true}
		if config.get_value(id, ORIENTATION, false) == true:
			entry[ORIENTATION] = true
		var position_ratio: Variant = config.get_value(id, "position") if config.has_section_key(id, "position") else null
		var factor: Variant = config.get_value(id, "scale", 1.0)
		var valid_scale: bool = (factor is float or factor is int) and is_finite(float(factor))
		if id == "reticle" and valid_scale:
			entry["scale"] = clampf(float(factor), MIN_SCALE, 3.0)
		elif position_ratio is Vector2 and is_finite(position_ratio.x) and is_finite(position_ratio.y) and valid_scale:
			entry["position"] = position_ratio.clamp(Vector2.ZERO, Vector2.ONE)
			entry["scale"] = clampf(float(factor), MIN_SCALE, 3.0)
		entries[id] = entry


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		# Toggle once on the modifier chord; ignore key repeat and right Alt / AltGr.
		# Windows omits a modifier's own flag on that key's event. Include the
		# currently pressed key, so either Ctrl-then-Alt or Alt-then-Ctrl works.
		var control: bool = event.ctrl_pressed or (event.keycode == KEY_CTRL and event.pressed)
		var alt: bool = event.alt_pressed or (event.keycode == KEY_ALT and event.pressed)
		var chord: bool = control and alt and not event.shift_pressed and not event.meta_pressed and not (event.keycode == KEY_ALT and event.location == KEY_LOCATION_RIGHT)
		if event.keycode in [KEY_CTRL, KEY_ALT]:
			if event.pressed and chord and not chord_down and not event.echo:
				chord_down = true
				set_editing(not editing)
				get_viewport().set_input_as_handled()
			elif not event.pressed:
				chord_down = false
		if editing and event.pressed and event.keycode == KEY_ESCAPE:
			set_editing(false)
			get_viewport().set_input_as_handled()
	if not editing:
		return
	if event is InputEventMouse:
		# Viewport coordinates to HUD units, through the HUD layer's scale.
		event = make_input_local(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			drag_id = ""
		elif not over_rail(event.position):
			var order: Array[String] = panels.duplicate()
			if not selected_id.is_empty():
				order.erase(selected_id)
				order.append(selected_id)
			order.reverse()
			for id: String in order:
				if not shown(id):
					continue
				var rect := rect_for(id)
				var header := header_rect(rect)
				if header.has_point(event.position) and event.position.x > header.end.x - 24:
					close_item(id)
					break
				if rect.merge(header).has_point(event.position):
					drag_id = id
					selected_id = id
					drag_start = event.position
					drag_rect = rect
					resizing = Rect2(rect.end - Vector2(24, 24), Vector2(24, 24)).has_point(event.position)
					if id == "reticle" and not resizing:
						drag_id = ""
					break
	if event is InputEventMouseMotion and not drag_id.is_empty():
		var delta: Vector2 = event.position - drag_start
		var rect := drag_rect
		if resizing:
			if drag_id == "reticle":
				delta *= 2.0 # Resizing expands equally on both sides of the center.
			# Project the pointer onto the aspect-ratio diagonal, supporting both axes.
			var aspect := default_rect(drag_id).size.normalized()
			var width := drag_rect.size.x + delta.dot(aspect) * aspect.x
			if snap:
				width = snappedf(width, GRID)
			rect.size = default_rect(drag_id).size * (width / default_rect(drag_id).size.x)
		else:
			rect.position += delta
			if snap:
				rect.position = rect.position.snapped(Vector2.ONE * GRID)
		store_rect(drag_id, rect)
		queue_redraw()
	# The sidebar still receives GUI events; everything else is editor input.
	if not (event is InputEventMouse and over_rail(event.position) and drag_id.is_empty()):
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		drag_id = ""
		chord_down = false


func over_rail(point: Vector2) -> bool:
	return sidebar.visible and sidebar.get_rect().has_point(point) or rail_toggle.visible and rail_toggle.get_rect().has_point(point)


func _process(_delta: float) -> void:
	if editing and (hud.sector.preflight or not hud.sector.player.alive or (hud.sector.client_only and not hud.sector.session.active)):
		set_editing(false, false)
	if editing:
		sidebar.position = Vector2.ZERO
		sidebar.size = Vector2(224, size.y)
		for id: String in buttons:
			buttons[id].modulate = FlightHud.INK if shown(id) else FlightHud.AMBER
		queue_redraw()


func _draw() -> void:
	if not editing:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.04, 0.06, 0.2))
	for x in range(0, int(size.x), int(GRID)):
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(FlightHud.CYAN, 0.12))
	for y in range(0, int(size.y), int(GRID)):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(FlightHud.CYAN, 0.12))
	var order: Array[String] = panels.duplicate()
	if not selected_id.is_empty():
		order.erase(selected_id)
		order.append(selected_id)
	for id: String in order:
		if not shown(id):
			continue
		var rect := rect_for(id)
		var selected := id == selected_id
		draw_rect(rect, Color(FlightHud.AMBER, 0.08 if selected else 0.03))
		draw_rect(rect, Color(FlightHud.AMBER, 0.95 if selected else 0.5), false, 2 if selected else 1)
		var header := header_rect(rect)
		draw_rect(header, Color("3a2814") if selected else Color("141d23", 0.96))
		draw_rect(Rect2(header.position, Vector2(3, header.size.y)), FlightHud.AMBER)
		draw_string(StationUi.tracked(true, 1), header.position + Vector2(10, 17), ITEMS[id][0].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 34, 13, FlightHud.INK if selected else FlightHud.MUTED)
		draw_string(StationUi.FONT, header.position + Vector2(header.size.x - 18, 17), "×", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, FlightHud.AMBER)
		draw_line(rect.end - Vector2(18, 3), rect.end - Vector2(3, 18), FlightHud.AMBER, 3)
