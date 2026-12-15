class_name AmmoBar
extends Control
## One mixed instrument; weapon rules remain in existing combat commands.

const RAIL_HEIGHT := 44.0
const BINDING_HEIGHT := 24.0

var sector: Sector
var config := Quickslots.new()
var tiles: Array[QuickslotTile] = []
var buttons: Dictionary[String, Button] = {}
var counts: Dictionary[String, Label] = {}
var single_fire: Button
var launcher_fire: Button
var unload_button: Button
var toolbar: HBoxContainer
var picker: PanelContainer
var tabs: TabContainer
var picker_tiles: Array[QuickslotTile] = []
var slot_editing := false
var selected_slot := -1
var selection_label: Label
var picker_help: Label
var items_button: Button
var rail := StationUi.chamfer(Color(0.026, 0.045, 0.063, 0.80), Color(FlightHud.LINE, 0.65), 4, 6)
var live_slot := StationUi.chamfer(Color(0.035, 0.063, 0.087, 0.92), FlightHud.LINE, 4, 0)
var rail_visible := false
var combat_strip := false
var open_bindings := false
var orientation_button: Button
var clear_button: Button
var reset_button: Button
var extras: Dictionary = {}
var extra_ammo: OptionButton
var extra_ammo_row: HBoxContainer
var icons: Dictionary[String, Texture2D] = {}


func _ready() -> void:
	name = "AmmoBar"
	config.load_from()
	for family: String in ["repair", "repair-auto", "ammo", "generators"]:
		register_extra(family, func(): return equipment_extra_state(family), func(): use_equipment_extra(family))
	for index in config.slots.size():
		var tile := QuickslotTile.new()
		tile.bar = self
		tile.slot = index
		add_child(tile)
		tiles.append(tile)
	toolbar = HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 2)
	add_child(toolbar)
	items_button = StationUi.button(toolbar, "+", func():
		if picker.visible:
			close_picker()
		else:
			begin_editing())
	items_button.tooltip_text = "Open items and customize quickslots"
	items_button.custom_minimum_size = Vector2(34, 30)
	build_picker()
	config.changed.connect(func():
		if not config.save():
			sector.notify("Could not save quickslots.")
		refresh_tiles())
	get_parent().resized.connect(update_geometry)


func build_picker() -> void:
	picker = PanelContainer.new()
	add_child(picker)
	picker.set_as_top_level(true)
	picker.z_index = 20
	picker.theme = StationUi.page_theme()
	picker.add_theme_stylebox_override("panel", StationUi.window_style())
	var rows := StationUi.rows(picker, 8)
	rows.add_theme_constant_override("separation", 4)
	selection_label = StationUi.header(rows, "QUICKSLOTS", "", 20)
	var close := StationUi.button(StationUi.header_row(selection_label), "×", close_picker)
	close.tooltip_text = "Close"
	close.custom_minimum_size = Vector2(30, 28)
	close.add_theme_font_size_override("font_size", 20)
	picker_help = StationUi.text(rows, "Click automation to toggle. Drag to assign; Shift-click a slot to select it.", 14, FlightHud.MUTED)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Compact tabs leave room for complete tiles in the small flight picker.
	for state: String in ["unselected", "hovered", "selected", "focus", "disabled"]:
		var compact := StationUi.tab_style(state)
		compact.content_margin_top = 3
		compact.content_margin_bottom = 3
		tabs.add_theme_stylebox_override("tab_" + state, compact)
	tabs.add_theme_font_size_override("font_size", 15)
	rows.add_child(tabs)
	rebuild_picker()
	extra_ammo_row = HBoxContainer.new()
	rows.add_child(extra_ammo_row)
	var ammo_label := StationUi.text(extra_ammo_row, "Auto ammo purchase", 14)
	ammo_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	ammo_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra_ammo = OptionButton.new()
	extra_ammo.custom_minimum_size = Vector2(90, 28)
	for kind: String in ["x1", "x2", "x3"]:
		extra_ammo.add_item(Ammunition.TYPES[kind]["name"])
	extra_ammo.tooltip_text = "Automatic ammunition purchase type"
	extra_ammo.item_selected.connect(func(index: int):
		var item := equipment_extra("ammo")
		if slot_editing and not item.is_empty() and not sector.session.combat.station_pending:
			configure_equipment_extra("ammo", Extras.enabled(item), ["x1", "x2", "x3"][index]))
	extra_ammo_row.add_child(extra_ammo)
	extra_ammo_row.hide()
	var footer := HBoxContainer.new()
	rows.add_child(footer)
	clear_button = StationUi.button(footer, "Clear slot", func(): config.assign(selected_slot, ""))
	reset_button = StationUi.button(footer, "Reset slots", config.reset_slots)
	orientation_button = StationUi.button(footer, "Vertical", toggle_orientation)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var done := StationUi.button(footer, "DONE", close_picker)
	StationUi.primary(done)
	for button: Button in [clear_button, reset_button, orientation_button, done]:
		button.custom_minimum_size.y = 30
		button.add_theme_font_size_override("font_size", 15)
	done.custom_minimum_size.x = 96
	picker.hide()


func rebuild_picker() -> void:
	for child: Node in tabs.get_children():
		tabs.remove_child(child)
		child.queue_free()
	picker_tiles.clear()
	for category: String in ["Lasers", "Rockets", "Launcher", "Extras"]:
		var scroll := ScrollContainer.new()
		scroll.name = category
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tabs.add_child(scroll)
		var grid := GridContainer.new()
		grid.columns = 6
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		scroll.add_child(grid)
		var actions: Array[String] = []
		if category == "Lasers":
			for kind: String in Ammunition.TYPES:
				actions.append("ammo:" + kind)
		elif category in ["Rockets", "Launcher"]:
			for kind: String in Ammunition.ROCKETS:
				if Ammunition.ROCKETS[kind]["launcher"] == (category == "Launcher"):
					actions.append("ammo:" + kind)
			actions.append("rocket:single" if category == "Rockets" else "rocket:launcher")
			if category == "Launcher":
				actions.append("rocket:unload")
		else:
			actions.assign(extras.keys())
		if actions.is_empty():
			StationUi.text(grid, "Usable extras appear here when available.", 14)
		for action: String in actions:
			var tile := QuickslotTile.new()
			tile.bar = self
			tile.picker = true
			tile.action_id = action
			tile.custom_minimum_size = Vector2(86, 80)
			grid.add_child(tile)
			picker_tiles.append(tile)
	for index in tabs.get_tab_count():
		tabs.set_tab_title(index, tabs.get_child(index).name.to_upper())


# Extras owners register their command and live state. Saved IDs survive removal.
# State returns name/icon/count/active/available/tooltip. Commands must use their
# normal authoritative request path; the bar never grants an equipment effect.
func register_extra(id: String, state: Callable, command: Callable) -> void:
	var action := "extra:" + id
	if not Quickslots.valid_id(action) or not state.is_valid() or not command.is_valid():
		return
	extras[action] = {"state": state, "command": command}
	if is_instance_valid(tabs):
		rebuild_picker()


func unregister_extra(id: String) -> void:
	extras.erase("extra:" + id)
	if is_instance_valid(tabs):
		rebuild_picker()


func equipment_extra(family: String) -> Dictionary:
	var data := sector.session.combat.inventory
	return Equipment.extra(data, family) if not data.is_empty() else {}


func equipment_extra_state(family: String) -> Dictionary:
	var item := equipment_extra(family)
	var automated := family != "repair"
	var fallback: String = {"repair": "rep-1", "repair-auto": "repair-auto", "ammo": "ammo-cpu", "generators": "generator-cpu"}[family]
	var model: String = item.get("model", fallback)
	var active: bool = Extras.enabled(item) if automated else sector.player.robot_repairing
	var available := not item.is_empty() and not sector.session.combat.station_pending
	var blocker := "Fit this extra to your active ship in Hangar first." if item.is_empty() else ("Waiting for the server to finish your previous request." if sector.session.combat.station_pending else "")
	var count := ("ON" if active else "OFF") if automated else ("REPAIR" if active else "START")
	if not available:
		count = "UNFITTED" if item.is_empty() else "WAIT"
	var hint: String = Equipment.MODELS[model]["description"]
	if automated:
		hint += "\nOpen quickslot editing (+), then click here to toggle automation. Drag to assign."
	else:
		hint += "\n" + Extras.repair_blocker(sector.player)
	if item.is_empty():
		hint += "\nEquip this extra on the active ship to use it."
	return {"name": {"repair": "Repair", "repair-auto": "Auto repair", "ammo": "Auto ammo", "generators": "Auto boost"}[family], "icon": icon(model), "count": count, "active": active, "available": available, "edit_toggle": automated, "tooltip": hint, "blocker": blocker}


func use_equipment_extra(family: String) -> void:
	var item := equipment_extra(family)
	if item.is_empty():
		return
	if family == "repair":
		sector.request_repair()
	elif not slot_editing:
		sector.notify("Open quickslot editing (+) to toggle automation.")
	else:
		configure_equipment_extra(family, not Extras.enabled(item), item.get("ammo_type", "x1") if family == "ammo" else "")


func configure_equipment_extra(family: String, enabled: bool, ammo_type: String) -> void:
	var item := equipment_extra(family)
	if item.is_empty():
		return
	var data := sector.session.combat.inventory
	for id: String in data["items"]:
		if data["items"][id] == item:
			sector.session.combat.request_station("configure_extra", id, "on" if enabled else "off", ammo_type)
			return


func begin_editing() -> void:
	if sector.hud.layout.editing or sector.paused or sector.preflight or not sector.player.alive or (sector.client_only and not sector.session.active):
		return
	slot_editing = true
	selected_slot = -1
	picker.show()
	refresh_tiles()


func close_picker() -> void:
	slot_editing = false
	selected_slot = -1
	picker.hide()


func select_slot(index: int) -> void:
	selected_slot = index
	refresh_tiles()


func assign_selected(action: String) -> void:
	if slot_editing and selected_slot >= 0:
		config.assign(selected_slot, action)
		selected_slot = -1
		refresh_tiles()


func toggle_orientation() -> void:
	if not slot_editing:
		return
	var layout := sector.hud.layout
	var previous := layout.rect_for("ammo")
	var factor := previous.size.x / default_rect().size.x
	config.vertical = not config.vertical
	config.customized = true
	var dimensions := default_rect().size * factor
	layout.store_rect("ammo", Rect2(previous.get_center() - dimensions * 0.5, dimensions))
	# Marks a placement made by the orientation change, not by the HUD editor.
	layout.entries["ammo"][HudLayout.ORIENTATION] = true
	layout.save_layout()
	config.changed.emit()
	update_geometry()


## Leave 16 units beside each status card for the full-width bar.
const FULL_ROW_INSET := FlightHud.SIDE_MARGIN + FlightHud.CARD_WIDTH + 16.0
## Until this step teaches rockets and ammunition switching, a new pilot's
## untouched bar shows only the slots that can act now. See tutorial_bar().
const REVEAL_STEP := "heavier_resistance"
static var reveal_step := -1


func default_rect() -> Rect2:
	var hud_size: Vector2 = get_parent().size
	if config.vertical:
		return Rect2(Vector2(hud_size.x - 122, 24), Vector2(90, 548))
	var dimensions := Vector2(745, 80)
	var x := (hud_size.x - dimensions.x) * 0.5
	# Keep the editor's full-size placement. In flight, unplaced bars that
	# cannot fit at full width use the flexible dock in update_geometry().
	var lift := 0.0 if x >= FULL_ROW_INSET else FlightHud.CARD_HEIGHT + 8
	return Rect2(Vector2(x, hud_size.y - FlightHud.BOTTOM_MARGIN - lift - dimensions.y), dimensions)


## Whether the bar shows only its useful slots, centred where the full bar sits.
## It applies to a new pilot before Heavier Resistance who has not customized
## the quickslots since the last Reset slots, nor moved or resized the bar in
## the HUD editor. Quickslot editing (+) and the HUD editor show every slot, as
## does a pilot without synchronized story progress.
func tutorial_bar() -> bool:
	var layout := sector.hud.layout
	var entry: Dictionary = layout.entries.get("ammo", HudLayout.NO_ENTRY)
	var placed: bool = entry.has("position") and not entry.get(HudLayout.ORIENTATION, false)
	if slot_editing or layout.editing or config.vertical or config.customized or placed:
		return false
	var story := sector.story_state()
	if reveal_step < 0:
		reveal_step = Story.index(REVEAL_STEP)
	return not story.is_empty() and int(story["step"]) < reveal_step


## A slot the tutorial bar keeps: laser and rocket ammunition the ship holds or
## has selected, rocket fire, and launcher, unload or extras only when usable.
func useful(action: String) -> bool:
	var ship := sector.player
	var rockets := ship.rockets
	if action.begins_with("ammo:"):
		var kind := action.trim_prefix("ammo:")
		if Ammunition.TYPES.has(kind):
			return kind == ship.ammo_type or int(ship.ammo.get(kind, 0)) > 0
		if Ammunition.ROCKETS.has(kind):
			if Ammunition.ROCKETS[kind]["launcher"]:
				# Loaded rounds still count, so loading never moves the launcher tile.
				return rockets.capacity > 0 and (kind == rockets.launcher_type or int(ship.ammo.get(kind, 0)) > 0)
			return kind == rockets.single_type or rockets.available(kind) > 0
		return false
	match action:
		"": return false
		"rocket:single": return true
		"rocket:launcher": return rockets.capacity > 0
		# Shown with a fitted launcher, so loading never shifts the centred tiles.
		"rocket:unload": return rockets.capacity > 0
	return state_for(action).get("available", false)


func needs_dock(rect: Rect2) -> bool:
	var layout := sector.hud.layout
	var area: Vector2 = get_parent().size
	return area.x >= HudScale.MIN_UI.x and not config.vertical and not layout.editing \
		and not layout.placed("ammo") and rect.position.x < FULL_ROW_INSET


func update_geometry() -> void:
	if not is_instance_valid(sector.hud) or not is_instance_valid(sector.hud.layout):
		return
	var layout := sector.hud.layout
	var rect := layout.rect_for("ammo")
	size = default_rect().size
	position = rect.position
	scale = Vector2.ONE * (rect.size.x / size.x)
	var compact := not config.vertical and tutorial_bar()
	var count := 0
	for index in tiles.size():
		var tile := tiles[index]
		tile.visible = not compact or useful(config.slots[index])
		if tile.visible:
			count += 1
	var area: Vector2 = get_parent().size
	var columns := maxi(1, count)
	var pitch := 71.0
	var tile_height := 80.0
	if needs_dock(rect):
		if sector.hud.compact_panel("ammo"):
			tile_height = 64.0
		# A raised row can cover the chase hull even when it clears the reticle.
		# Fit the space between status cards, wrapping in shortcut order.
		var room := area.x - 2 * (FlightHud.SIDE_MARGIN + FlightHud.CARD_WIDTH + 8)
		if columns > 5 and columns * 53 + 35 > room:
			columns = ceili(count / 2.0)
			tile_height = 52.0
		pitch = minf(pitch, floorf((room - 35) / columns))
		size = Vector2(columns * pitch + 35, tile_height if count <= columns else tile_height * 2 + 5)
		position = Vector2(floorf((area.x - size.x) * 0.5), sector.hud.ship_rect().end.y - size.y)
		# In the short layout hints and speed occupy the two corners. Give
		# tall hulls breathing room above the wrapped bar between them.
		if count > columns and sector.hud.compact_panel("controls"):
			position.y = area.y - size.y - 16
		if layout.placed("speed") and layout.shown("speed"):
			var speed := layout.rect_for("speed").grow(6)
			if get_rect().intersects(speed):
				var above_speed := speed.position.y - size.y
				var vacant := Rect2(Vector2(area.x - FlightHud.SIDE_MARGIN - size.x, position.y), size)
				if not layout.shown("target") and not vacant.intersects(speed):
					position = vacant.position
				elif above_speed >= area.y * 0.5 + 24:
					position.y = above_speed
				elif speed.end.y + size.y <= area.y - 46:
					position.y = speed.end.y
		rect = get_rect()
	elif compact:
		# Shrink to the kept slots and the + button, centred on the full bar.
		var width := count * 71 + 35.0
		position.x += (size.x - width) * 0.5 * scale.x
		size.x = width
	var place := 0
	for tile in tiles:
		if tile.visible:
			tile.position = Vector2(0, place * 51) if config.vertical else Vector2((place % columns) * pitch, (tile_height + 5) if place >= columns else 0)
			tile.size = Vector2(90, 48) if config.vertical else Vector2(pitch - 5, tile_height)
			place += 1
	toolbar.position = Vector2(0, 510) if config.vertical else Vector2(size.x - 35, 0)
	toolbar.size = Vector2(90, 38) if config.vertical else Vector2(35, size.y)
	var above := rect.position.y - 24
	var below := area.y - rect.end.y - 24
	var minimum_height := 300.0 if tabs.current_tab == 3 else 210.0
	var height := minf(320, maxf(minimum_height, maxf(above, below)))
	picker.size = Vector2(minf(620, area.x - 32), height)
	picker_help.visible = height >= (320 if tabs.current_tab == 3 else 280)
	for tile: QuickslotTile in picker_tiles:
		tile.custom_minimum_size.y = 64 if height < 280 else 80
	var origin := Vector2(rect.position.x, rect.position.y - picker.size.y - 8 if above >= below else rect.end.y + 8)
	if not config.vertical and rect.size.y > 80 and not layout.placed("ammo"):
		origin.x = (area.x - picker.size.x) * 0.5
	if config.vertical:
		origin = Vector2(rect.position.x - picker.size.x - 8 if rect.position.x >= picker.size.x + 24 else rect.end.x + 8, rect.position.y)
	picker.position = origin.clamp(Vector2(16, 16), (area - picker.size - Vector2(16, 16)).max(Vector2(16, 16)))


# Tooltips are formatted only when detailed; per-frame refreshes leave them empty.
func state_for(action: String, detailed := false) -> Dictionary:
	var ship := sector.player
	if action.begins_with("ammo:"):
		var kind := action.trim_prefix("ammo:")
		if Ammunition.TYPES.has(kind):
			var amount := int(ship.ammo.get(kind, 0))
			var ammo_name: String = Ammunition.TYPES[kind]["name"]
			var stocked := amount >= maxi(1, ship.laser_count)
			return {"name": ammo_name, "icon": icon(kind), "count": compact_count(amount), "active": ship.ammo_type == kind, "empty": amount == 0, "depleted": not stocked, "color": FlightHud.INK if stocked else FlightHud.RED, "tooltip": "%s / %dx laser damage / %s shots\n%d rounds per volley (%d installed lasers)" % [ammo_name, Ammunition.TYPES[kind]["multiplier"], StationShop.credits_text(amount), ship.laser_count, ship.laser_count] if detailed else ""}
		if Ammunition.ROCKETS.has(kind):
			var rockets := ship.rockets
			var amount := rockets.available(kind)
			var stocked := amount > 0
			var equipped := kind == rockets.single_type or (rockets.capacity > 0 and kind == rockets.launcher_type)
			return {"name": Ammunition.ROCKETS[kind]["name"], "icon": icon(kind), "count": compact_count(amount), "active": equipped, "empty": not stocked, "depleted": not stocked, "color": FlightHud.INK if stocked else FlightHud.RED, "tooltip": "%s\n%s\n%s available / select ammunition" % [Ammunition.ROCKETS[kind]["name"], StationShop.ammo_description(kind), StationShop.credits_text(amount)] if detailed else ""}
	if action.begins_with("rocket:"):
		var rockets := ship.rockets
		if action == "rocket:single":
			var readiness := "Ready" if rockets.available(rockets.single_type) > 0 else "Empty"
			return {"name": "Rocket", "icon": icon(rockets.single_type), "count": "%.1fs" % rockets.single_cooldown if rockets.single_cooldown > 0 else readiness, "tooltip": "Fire one selected %s rocket. Independent of laser fire." % Ammunition.ROCKETS[rockets.single_type]["name"] if detailed else ""}
		if action == "rocket:launcher":
			var dots := ""
			for index in rockets.capacity:
				dots += "●" if index < rockets.loaded else "○"
			var status := "%.1fs" % rockets.launcher_cooldown if rockets.launcher_cooldown > 0 else ("%.1fs LOAD" % rockets.load_clock if rockets.loading else ("FIRE %d" % rockets.loaded if rockets.loaded > 0 else "LOAD"))
			var launcher_model := "hst-2" if rockets.capacity == 5 else "hst-1"
			var launcher_name: String = Equipment.MODELS[launcher_model]["name"] if rockets.capacity > 0 else "Launcher"
			var short_count := "%.1fs" % rockets.launcher_cooldown if rockets.launcher_cooldown > 0 else ("%.1fs" % rockets.load_clock if rockets.loading else "%d/%d" % [rockets.loaded, rockets.capacity])
			return {"name": launcher_name, "short_name": launcher_name if rockets.capacity > 0 else "Rack", "short_count": short_count if rockets.capacity > 0 else "", "icon": icon(launcher_model) if rockets.capacity > 0 else null, "count": dots + "\n" + status, "compact": "%d/%d %s" % [rockets.loaded, rockets.capacity, "FIRE" if status.begins_with("FIRE ") else status], "available": rockets.capacity > 0, "tooltip": "Load without a target; activate again to fire loaded %s rockets.\n%s / %s" % [Ammunition.ROCKETS[rockets.launcher_type]["name"], dots if rockets.capacity > 0 else "No launcher equipped", status] if detailed else ""}
		if action == "rocket:unload":
			return {"name": "Unload", "count": str(rockets.loaded), "available": rockets.loaded > 0 or rockets.loading, "tooltip": "Unload the launcher and release unfired ammunition."}
	if extras.has(action) and extras[action]["state"].is_valid() and extras[action]["command"].is_valid():
		var value: Variant = extras[action]["state"].call()
		if value is Dictionary:
			return value.merged({"name": action.get_slice(":", 1), "available": false})
	return {"name": "Empty" if action.is_empty() else action.get_slice(":", 1), "available": false, "tooltip": "Empty slot" if action.is_empty() else "This action is unavailable on the active ship."}


# Cached so per-frame tile state avoids a load() path lookup.
func icon(model: String) -> Texture2D:
	if not icons.has(model):
		icons[model] = StationUi.texture(model)
	return icons[model]


static func compact_count(amount: int) -> String:
	return StationShop.credits_text(amount) if amount < 1000000 else ("%.1fM" % (amount / 1000000.0) if amount < 1000000000 else "%.1fB" % (amount / 1000000000.0))


## A quickslot key. A slot the tutorial bar hides stays inert, so its key
## cannot select ammunition the ship does not carry.
func press_slot(index: int) -> void:
	var action := config.slots[index]
	if tutorial_bar() and not useful(action):
		if action.begins_with("ammo:"):
			sector.notify("No %s ammunition." % state_for(action)["name"])
		return
	activate(action)


func activate(action: String) -> void:
	if sector.paused or sector.preflight or not sector.player.alive or (sector.client_only and not sector.session.active):
		return
	var state := state_for(action)
	if not state.get("available", true):
		if not str(state.get("blocker", "")).is_empty():
			sector.notify(state["blocker"])
		return
	if action.begins_with("ammo:"):
		var kind := action.trim_prefix("ammo:")
		sector.session.combat.request_ammo(kind)
		# With an attackable alien locked, laser ammo starts fire and single rockets launch.
		var enemy := sector.target as Alien
		if is_instance_valid(enemy) and enemy.available():
			if Ammunition.TYPES.has(kind):
				sector.auto_fire = true
			elif Ammunition.ROCKETS.has(kind) and not Ammunition.ROCKETS[kind]["launcher"]:
				sector.session.combat.request_rocket("single")
	elif action.begins_with("rocket:"):
		sector.session.combat.request_rocket(action.trim_prefix("rocket:"))
	elif extras.has(action) and extras[action]["command"].is_valid():
		extras[action]["command"].call()


func refresh_tiles() -> void:
	buttons.clear()
	counts.clear()
	single_fire = null
	launcher_fire = null
	unload_button = null
	combat_strip = is_instance_valid(sector.hud.layout) and sector.hud.combat_focus() and not slot_editing and not config.vertical
	var open := combat_strip and not sector.hud.layout.entries.has("ammo")
	if open != open_bindings:
		open_bindings = open
		queue_redraw()
	var has_folded := false
	for index in tiles.size():
		var tile := tiles[index]
		tile.action_id = config.slots[index]
		if not is_instance_valid(tile.amount) or not is_instance_valid(sector.hud.layout):
			continue
		tile.refresh(state_for(tile.action_id), GameSettings.binding_text("quickslot_%d" % (index + 1)))
		has_folded = has_folded or (tile.visible and tile.folded)
		if tile.action_id.begins_with("ammo:"):
			var kind := tile.action_id.trim_prefix("ammo:")
			buttons[kind] = tile
			counts[kind] = tile.amount
		match tile.action_id:
			"rocket:single": single_fire = tile
			"rocket:launcher": launcher_fire = tile
			"rocket:unload": unload_button = tile
	# Leave the picker button's entire hit area intact. Its resting glyph
	# sits on the rail, and hovering brings back the full-height button.
	var show_button := not has_folded or items_button.is_hovered()
	if has_folded != rail_visible or show_button != (items_button.self_modulate.a > 0):
		rail_visible = has_folded
		items_button.self_modulate.a = 1.0 if show_button else 0.0
		queue_redraw()
	# A hidden picker does no work; begin_editing() refreshes it when shown.
	if not picker.visible:
		return
	var item := equipment_extra("ammo")
	extra_ammo_row.visible = tabs.current_tab == 3
	extra_ammo.disabled = item.is_empty() or sector.session.combat.station_pending
	extra_ammo.select(["x1", "x2", "x3"].find(item.get("ammo_type", "x1")))
	for tile: QuickslotTile in picker_tiles:
		tile.refresh(state_for(tile.action_id), "")
	selection_label.text = "EDIT SLOT %d" % (selected_slot + 1) if slot_editing and selected_slot >= 0 else "QUICKSLOTS"
	clear_button.disabled = selected_slot < 0
	for button: Button in [clear_button, reset_button, orientation_button]:
		button.visible = slot_editing
	orientation_button.text = "Horizontal" if config.vertical else "Vertical"


func _draw() -> void:
	if not rail_visible:
		return
	var bottom := -1.0
	for tile in tiles:
		if not tile.visible:
			continue
		var rect := tile.get_rect()
		if not open_bindings and rect.end.y != bottom:
			bottom = rect.end.y
			var width := size.x if bottom == size.y else toolbar.position.x
			draw_style_box(rail, Rect2(0, bottom - BINDING_HEIGHT, width, BINDING_HEIGHT))
		if not tile.folded or (open_bindings and tile.binding_only):
			continue
		if tile.binding_only:
			# One small index tick per resting key, without a wall of boxes.
			var tick := Vector2(rect.get_center().x, bottom - BINDING_HEIGHT)
			draw_line(tick - Vector2(5, 0), tick + Vector2(5, 0), FlightHud.MUTED)
			continue
		var cell := Rect2(rect.position.x, rect.end.y - RAIL_HEIGHT, rect.size.x, RAIL_HEIGHT)
		if open_bindings:
			sector.hud.readout_shade(self, cell.grow_individual(3, 3, 3, 0), 0.9)
		else:
			draw_style_box(live_slot, cell)
		if tile.last_selected:
			var inset := 12 if open_bindings else 3
			var start := cell.position + Vector2(inset, 1)
			draw_line(start, start + Vector2(rect.size.x - inset * 2, 0), FlightHud.AMBER, 2)
	if items_button.self_modulate.a == 0:
		var plus := Vector2(toolbar.get_rect().get_center().x, size.y - BINDING_HEIGHT * 0.5).round()
		if open_bindings:
			draw_line(plus - Vector2(7, 0), plus + Vector2(7, 0), FlightHud.DAMAGE_OUTLINE, 5)
			draw_line(plus - Vector2(0, 7), plus + Vector2(0, 7), FlightHud.DAMAGE_OUTLINE, 5)
		draw_line(plus - Vector2(6, 0), plus + Vector2(6, 0), FlightHud.MUTED, 2)
		draw_line(plus - Vector2(0, 6), plus + Vector2(0, 6), FlightHud.MUTED, 2)


func _process(_delta: float) -> void:
	var layout := sector.hud.layout
	visible = not sector.preflight and (not sector.paused or layout.editing) and sector.player.alive and (not sector.client_only or sector.session.active) and layout.shown("ammo")
	if not visible:
		close_picker()
		return
	items_button.disabled = layout.editing
	z_index = 5 if slot_editing else 0
	update_geometry()
	refresh_tiles()
