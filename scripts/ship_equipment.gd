class_name ShipEquipment
extends PanelContainer
## Visual fitting for the active hull; authoritative inventory changes only on reply.

const STORAGE_CATEGORIES := {"weapon": "Weapons", "shield": "Shield generators", "engine": "Speed generators", "extra": "Extras"}

var sector: Sector
var ship_stats: Label
var storage_count: Label
var detail: Label
var preview: Label
var status: Label
var storage_panel: PanelContainer
var browse_shop: Button
var storage_groups: VBoxContainer
var storage_filter: OptionButton
var filter_category: String = "all"
var empty_storage: VBoxContainer
var storage_title: Label
var storage_hint: Label
var remove_button: Button
var trade_button: Button
var trade_menu: PlayerTradeMenu
var slots: Dictionary[String, EquipmentTile] = {}
var stored: Dictionary[String, EquipmentTile] = {}
var selected_item: String = ""
var last_inventory: Dictionary = {}
var last_revision: int = -1
var fitting_stats := Equipment.StatsCache.new()
var drop_hint: String = ""
var ship_title: Label
var ship_art: ShipHangarPreview
var ship_choice: OptionButton
var activate_button: Button
var owned_ships: Array[String] = []
var slot_rows: VBoxContainer
var slot_headers: Dictionary[String, Label] = {}
var targets_enabled := false
var inspected: Button
var current_slot_model: String = ""
var specifications: PanelContainer
var stat_values: Dictionary[String, Label] = {}
var stat_notes: Dictionary[String, Label] = {}


func _ready() -> void:
	StationUi.frame(self, Vector2(1150, 690))
	get_viewport().size_changed.connect(fit_window)
	var rows := StationUi.rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	StationUi.header(rows, "HANGAR", "SHIP")
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)
	var ship_card := StationUi.card(body)
	ship_card.custom_minimum_size.x = 320
	ship_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ship_card.size_flags_stretch_ratio = 1.3
	var ship_rows := StationUi.rows(ship_card, 14)
	var starter_model := ShipCatalog.canonical("pathfinder")
	ship_title = StationUi.heading(ship_rows, ShipCatalog.info(starter_model)["name"].to_upper(), 30)
	ship_choice = OptionButton.new()
	ship_rows.add_child(ship_choice)
	# The live, lit hull on its deck, like the Overview, rather than a flat render.
	ship_art = ShipHangarPreview.new()
	ship_art.name = "HangarShip"
	ship_art.hull_only = true
	ship_art.idle_orbit = true
	ship_art.distance = 7.8
	ship_art.spotlight = true
	ship_art.custom_minimum_size = Vector2(0, 180)
	ship_art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ship_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ship_rows.add_child(ship_art)
	activate_button = StationUi.button(ship_rows, "ACTIVE", activate_selected)
	StationUi.primary(activate_button)
	var fitting := StationUi.card(body)
	fitting.custom_minimum_size.x = 360
	fitting.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fitting_rows := StationUi.rows(fitting, 12)
	StationUi.heading(fitting_rows, "EQUIPMENT", 20)
	var fitting_scroll := ScrollContainer.new()
	fitting_scroll.follow_focus = true
	fitting_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fitting_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fitting_rows.add_child(fitting_scroll)
	slot_rows = VBoxContainer.new()
	slot_rows.add_theme_constant_override("separation", 10)
	slot_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fitting_scroll.add_child(slot_rows)
	rebuild_slots(starter_model)
	remove_button = StationUi.button(fitting_rows, "REMOVE", func(): move_item(selected_item, ""))
	remove_button.mouse_entered.connect(preview_removal)
	remove_button.focus_entered.connect(preview_removal)
	remove_button.mouse_exited.connect(leave_inspection.bind(remove_button))
	remove_button.focus_exited.connect(leave_inspection.bind(remove_button))
	trade_button = StationUi.button(fitting_rows, "PLAYER TRADE", func(): trade_menu.open())
	var trade_layer := CanvasLayer.new()
	trade_layer.layer = 9
	add_child(trade_layer)
	trade_menu = PlayerTradeMenu.new()
	trade_menu.sector = sector
	trade_menu.shade = ColorRect.new()
	trade_menu.shade.color = Color(0, 0, 0, .8)
	trade_menu.shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	trade_layer.add_child(trade_menu.shade)
	trade_layer.add_child(trade_menu)
	storage_panel = StationUi.card(body)
	storage_panel.custom_minimum_size.x = 260
	storage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storage_panel.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
	var storage_rows := StationUi.rows(storage_panel, 12)
	storage_count = StationUi.heading(storage_rows, "INVENTORY", 20)
	storage_filter = OptionButton.new()
	storage_filter.add_item("All equipment")
	for title: String in STORAGE_CATEGORIES.values():
		storage_filter.add_item(title)
	storage_filter.item_selected.connect(func(index: int): set_filter("all" if index == 0 else STORAGE_CATEGORIES.keys()[index - 1]))
	storage_rows.add_child(storage_filter)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	storage_rows.add_child(scroll)
	storage_groups = VBoxContainer.new()
	storage_groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storage_groups.add_theme_constant_override("separation", 8)
	scroll.add_child(storage_groups)
	empty_storage = VBoxContainer.new()
	empty_storage.alignment = BoxContainer.ALIGNMENT_CENTER
	empty_storage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	empty_storage.add_theme_constant_override("separation", 10)
	storage_rows.add_child(empty_storage)
	var crate := TextureRect.new()
	crate.texture = preload("res://assets/ui/menu/cargo.svg")
	crate.modulate = FlightHud.CYAN
	crate.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	crate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_storage.add_child(crate)
	storage_title = StationUi.text(empty_storage, "", 20)
	storage_title.add_theme_font_override("font", StationUi.BOLD)
	storage_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	storage_hint = StationUi.text(empty_storage, "", 16, StationUi.MUTED)
	storage_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	browse_shop = StationUi.button(storage_rows, "BROWSE SHOP", func(): sector.main_menu.select_page("shop"))
	# Forward drops across the whole inventory, including its caption and empty area.
	for control: Control in [storage_rows.get_parent(), storage_rows, scroll, storage_groups, storage_count, empty_storage, storage_title, storage_hint]:
		control.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
	# Reserve a line so inspecting an item never moves the grid under the pointer.
	detail = StationUi.text(rows, "", 16)
	detail.autowrap_mode = TextServer.AUTOWRAP_OFF
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	update_detail()
	preview = StationUi.text(rows, "", 16, Color.WHITE)
	status = StationUi.text(rows, "", 16, StationUi.AMBER)
	specifications = StationUi.card(rows)
	var stats_rows := StationUi.rows(specifications, 12)
	StationUi.heading(stats_rows, "SHIP SPECIFICATIONS", 14, StationUi.MUTED).add_theme_font_override("font", StationUi.tracked(true, 3))
	# The same accent rule and divided stat bar as the Overview specifications.
	var rule := Control.new()
	rule.custom_minimum_size.y = 4
	rule.draw.connect(func():
		rule.draw_rect(Rect2(0, 1, rule.size.x, 1), StationUi.LINE)
		rule.draw_rect(Rect2(0, 0, 56, 3), StationUi.AMBER))
	stats_rows.add_child(rule)
	var stats_bar := HBoxContainer.new()
	stats_bar.add_theme_constant_override("separation", 14)
	stats_rows.add_child(stats_bar)
	for entry: Array in [["hull", "Hull"], ["shield", "Shield"], ["damage", "Damage"], ["speed", "Cruise"], ["cargo", "Cargo"]]:
		if stats_bar.get_child_count() > 0:
			var divider := ColorRect.new()
			divider.color = Color(StationUi.LINE, 0.7)
			divider.custom_minimum_size = Vector2(1, 40)
			divider.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
			stats_bar.add_child(divider)
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats_bar.add_child(cell)
		var icon := StationUi.art(cell, "ship", Vector2(28, 28))
		icon.texture = load("res://assets/ui/menu/%s.svg" % entry[0])
		# Center the icon on the value and caption, not on optional third-line notes.
		icon.custom_minimum_size = Vector2(28, 50)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		icon.modulate = StationUi.MUTED
		var values := VBoxContainer.new()
		values.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		values.add_theme_constant_override("separation", 0)
		cell.add_child(values)
		stat_values[entry[0]] = StationUi.text(values, "", 24)
		stat_values[entry[0]].add_theme_font_override("font", StationUi.BOLD)
		stat_values[entry[0]].autowrap_mode = TextServer.AUTOWRAP_OFF
		var caption := StationUi.heading(values, entry[1].to_upper(), 13, StationUi.MUTED)
		stat_notes[entry[0]] = StationUi.text(values, "", 14, StationUi.MUTED)
		stat_notes[entry[0]].autowrap_mode = TextServer.AUTOWRAP_OFF
	ship_stats = StationUi.text(stats_rows, "", 14, StationUi.MUTED)
	fit_window()
	hide()


func fit_window() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(self, Vector2(1150, 690))
		return
	StationUi.centered(self, Vector2(1150, 690))


func inventory() -> Dictionary:
	return StationUi.inventory(sector)


func slots_kind(slot: String) -> String:
	return (Equipment.slots(inventory()) if not inventory().is_empty() else ShipCatalog.slots(current_slot_model)).get(slot, "")


func rebuild_slots(model_id: String) -> void:
	var available := Equipment.slots(inventory()) if not inventory().is_empty() else ShipCatalog.slots(model_id)
	# The catalogue starts with launchers. The UI groups lasers first.
	# Keep the focused control alive across replies that only move items.
	if current_slot_model == model_id and slots.size() == available.size() and available.has_all(slots.keys()):
		return
	current_slot_model = model_id
	for child in slot_rows.get_children():
		slot_rows.remove_child(child)
		child.queue_free()
	slots.clear()
	slot_headers.clear()
	for kind: String in ["laser", "launcher", "generator", "extra"]:
		var count: int = available.values().count(kind)
		var header := StationUi.heading(slot_rows, "", 14, Color("f4c778") if kind == "laser" else FlightHud.CYAN)
		slot_headers[kind] = header
		header.draw.connect(draw_capacity.bind(header, count))
		var group := GridContainer.new()
		group.columns = 4
		group.add_theme_constant_override("h_separation", 6)
		group.add_theme_constant_override("v_separation", 6)
		slot_rows.add_child(group)
		for slot: String in available:
			if available[slot] != kind:
				continue
			var tile := EquipmentTile.new()
			tile.screen = self
			tile.slot = slot
			tile.compact = true
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.focus_entered.connect(reveal_tile.bind(tile, slot_rows.get_parent()), CONNECT_DEFERRED)
			group.add_child(tile)
			slots[slot] = tile
	# Leave clearance below the last row when the shared menu scales its scroll
	# area; rounding must not clip the bottom tiles at minimum window size.
	var bottom_clearance := Control.new()
	bottom_clearance.custom_minimum_size.y = 6
	slot_rows.add_child(bottom_clearance)


func draw_capacity(header: Label, count: int) -> void:
	# Keep the meter inside the existing heading, even on high-capacity hulls.
	var width := minf(96, header.size.x - header.get_minimum_size().x - 12)
	if count == 0 or width < count * 4:
		return
	var step := minf(16, width / count)
	var used: int = header.get_meta("used", 0)
	for index in count:
		var color := header.get_theme_color("font_color") if index < used else StationUi.LINE
		header.draw_rect(Rect2(header.size.x - step * (count - index), floorf(header.size.y / 2) - 2, step - 2, 4), color)


func update_capacity(data: Dictionary) -> void:
	var kinds := Equipment.slots(data)
	for kind: String in slot_headers:
		var used := 0
		for slot: String in kinds:
			if kinds[slot] == kind and not slots[slot].item_id.is_empty():
				used += 1
		var header := slot_headers[kind]
		header.set_meta("used", used)
		header.text = "%sS   %d / %d" % [kind.to_upper(), used, kinds.values().count(kind)]


func activate_selected() -> void:
	if ship_choice.selected < 0 or not StationUi.blocker(sector).is_empty():
		return
	sector.session.combat.request_station("switch_ship", owned_ships[ship_choice.selected])


func open() -> void:
	if not StationUi.can_open(sector):
		return
	if sector.main_menu.route_page("hangar"):
		return
	sector.shop.hide()
	sector.hud.contract_panel.hide()
	sector.session.menu.hide()
	sector.set_paused(true)
	fit_window()
	show()
	refresh_inventory()


func close() -> void:
	hide()
	drop_hint = ""
	sector.set_paused(false)


func refresh_inventory() -> void:
	var data := inventory()
	if data.is_empty() or (is_same(data, last_inventory) and int(data["revision"]) == last_revision):
		return
	last_inventory = data
	last_revision = int(data["revision"])
	var model_id: String = ShipCatalog.canonical(data["ships"][data["active_ship"]])
	rebuild_slots(model_id)
	ship_title.text = ShipCatalog.info(model_id)["name"].to_upper()
	ship_art.set_model(model_id)
	ship_choice.clear()
	owned_ships.clear()
	for id: String in data["ships"]:
		owned_ships.append(id)
		ship_choice.add_item(ShipCatalog.info(data["ships"][id])["name"] + (" (active)" if id == data["active_ship"] else ""))
		if id == data["active_ship"]:
			ship_choice.select(owned_ships.size() - 1)
	if not data["items"].has(selected_item):
		selected_item = ""
	for slot: String in slots:
		slots[slot].item_id = ""
	for id: String in data["items"]:
		var item: Dictionary = data["items"][id]
		if item["ship"] == data["active_ship"]:
			slots[item["slot"]].item_id = id
	for tile: EquipmentTile in slots.values():
		tile.refresh()
	update_capacity(data)
	refresh_storage()
	update_targets()
	update_detail()
	update_stats()
	drop_hint = ""
	preview.text = ""


func storage_category(model: String) -> String:
	var info: Dictionary = Equipment.MODELS[model]
	if info["kind"] in ["laser", "launcher"]:
		return "weapon"
	if info["kind"] == "generator":
		return "shield" if info["shield"] > 0 else "engine"
	return "extra"


func set_filter(category: String) -> void:
	filter_category = category
	storage_filter.select(0 if category == "all" else STORAGE_CATEGORIES.keys().find(category) + 1)
	var selected: Dictionary = inventory().get("items", {}).get(selected_item, {})
	if not selected.is_empty() and selected["ship"].is_empty() and category != "all" and storage_category(selected["model"]) != category:
		selected_item = ""
	preview.text = ""
	drop_hint = ""
	refresh_storage()
	update_targets()
	update_detail()
	(storage_groups.get_parent() as ScrollContainer).scroll_vertical = 0


func refresh_storage() -> void:
	for child in storage_groups.get_children():
		storage_groups.remove_child(child)
		child.queue_free()
	stored.clear()
	var groups: Dictionary = {}
	var total := 0
	for id: String in inventory().get("items", {}):
		var item: Dictionary = inventory()["items"][id]
		if not item["ship"].is_empty():
			continue
		total += 1
		var category := storage_category(item["model"])
		if filter_category != "all" and category != filter_category:
			continue
		if not groups.has(category):
			groups[category] = []
		groups[category].append(id)
	for category: String in STORAGE_CATEGORIES:
		if not groups.has(category):
			continue
		var heading := StationUi.text(storage_groups, "%s / %d" % [STORAGE_CATEGORIES[category].to_upper(), groups[category].size()], 12, FlightHud.CYAN)
		heading.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		storage_groups.add_child(grid)
		grid.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
		for id: String in groups[category]:
			var tile := EquipmentTile.new()
			tile.screen = self
			tile.item_id = id
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.focus_entered.connect(reveal_tile.bind(tile, storage_groups.get_parent()), CONNECT_DEFERRED)
			grid.add_child(tile)
			stored[id] = tile
	storage_count.text = "INVENTORY / %d" % total if filter_category == "all" else "INVENTORY / %d OF %d" % [stored.size(), total]
	empty_storage.visible = stored.is_empty()
	browse_shop.visible = total == 0 and is_instance_valid(sector.main_menu) and sector.main_menu.visible
	(storage_groups.get_parent() as ScrollContainer).visible = not stored.is_empty()
	storage_title.text = "No spare equipment" if total == 0 else "No %s" % STORAGE_CATEGORIES.get(filter_category, "items").to_lower()
	storage_hint.text = "Drag fitted items here to store them." if total == 0 else "Choose another filter to see stored items."
	empty_storage.tooltip_text = "Buy items in the shop or drag an installed item here to remove it." if total == 0 else "Choose another inventory filter."


## Native follow_focus can round down by one logical pixel on a scaled page.
## Leave room for the border after the scroll container has followed the key.
func reveal_tile(tile: EquipmentTile, scroll: ScrollContainer) -> void:
	if not is_instance_valid(tile) or not tile.has_focus():
		return
	var rect := scroll.get_global_transform().affine_inverse() * tile.get_global_rect()
	if rect.end.y > scroll.size.y - 4:
		scroll.scroll_vertical += ceili(rect.end.y - scroll.size.y + 4)
	elif rect.position.y < 4:
		scroll.scroll_vertical -= ceili(4 - rect.position.y)


func quick_equip(id: String) -> void:
	var blocked := StationUi.blocker(sector)
	if not blocked.is_empty():
		drop_hint = blocked
		return
	var data := inventory()
	var item: Dictionary = data.get("items", {}).get(id, {})
	if item.is_empty() or not item["ship"].is_empty():
		return
	select_item(id)
	for slot: String in Equipment.slots(data):
		if Equipment.fitting_blocker(data, id, data["active_ship"], slot).is_empty():
			move_item(id, slot)
			return
	drop_hint = "No compatible empty slot on the active ship."
	preview.modulate = StationUi.AMBER
	preview.text = drop_hint


func update_stats() -> void:
	var values := ResourceBoosts.stats(fitting_stats.get_stats(inventory()), sector.player.resource_boosts)
	StationUi.set_text(stat_values["hull"], StationShop.credits_text(int(values["hull"])))
	StationUi.set_text(stat_values["shield"], StationShop.credits_text(int(values["shield"])))
	StationUi.set_text(stat_values["damage"], str(int(values["damage"])))
	StationUi.set_text(stat_values["speed"], "%d m/s" % values["speed"])
	StationUi.set_text(stat_values["cargo"], "%d / %d" % [CargoResources.units(sector.cargo), CargoResources.capacity(inventory())])
	StationUi.set_text(stat_notes["shield"], "%d%% absorption" % roundi(values["absorption"] * 100))
	StationUi.set_text(stat_notes["speed"], "%d m/s boost" % values["boost"])
	var bonuses := ""
	if values["npc_damage"] > 0.0:
		bonuses = "+%.2f damage against aliens" % values["npc_damage"]
	if values["regen_bonus"] > 0.0:
		bonuses += ("   /   " if not bonuses.is_empty() else "") + "+%.2f%% shield regeneration" % (values["regen_bonus"] * 100)
	StationUi.set_text(ship_stats, bonuses)
	ship_stats.visible = not ship_stats.text.is_empty()


func select_item(id: String) -> void:
	var previous := selected_item
	selected_item = id
	for tile: EquipmentTile in slots.values():
		tile.refresh()
	for key: String in [previous, id]:
		if stored.has(key):
			stored[key].refresh()
	update_targets()
	update_detail()
	preview.text = ""


func update_targets() -> void:
	targets_enabled = not selected_item.is_empty() and StationUi.blocker(sector).is_empty()
	for tile: EquipmentTile in slots.values():
		tile.set_target(targets_enabled and tile.item_id.is_empty() and reason(selected_item, tile.slot).is_empty())


func update_detail() -> void:
	var id := selected_item
	if is_instance_valid(inspected) and inspected is EquipmentTile and inspected.is_inside_tree() and not inspected.item_id.is_empty():
		id = inspected.item_id
	var item: Dictionary = inventory().get("items", {}).get(id, {})
	if item.is_empty():
		detail.text = "Select an item to see matching slots   /   Drag to fit or store   /   Shift-click inventory to equip"
		detail.modulate = StationUi.MUTED
		return
	var model: String = item["model"]
	var location: String = "INVENTORY" if item["ship"].is_empty() else item["slot"].to_upper()
	detail.text = "%s   /   %s   /   %s" % [location, Equipment.MODELS[model]["name"], StationUi.bonus(model).replace("\n", "   /   ")]
	detail.modulate = StationUi.AMBER if id == selected_item else FlightHud.INK


func choose(tile: EquipmentTile) -> void:
	if not tile.slot.is_empty() and tile.item_id.is_empty() and not selected_item.is_empty():
		move_item(selected_item, tile.slot)
	elif not tile.item_id.is_empty():
		select_item(tile.item_id)


func inspect_tile(tile: EquipmentTile) -> void:
	inspected = tile
	update_detail()
	if not selected_item.is_empty() and not tile.slot.is_empty() and tile.item_id.is_empty():
		show_proposal(selected_item, tile.slot)
	else:
		preview.text = ""


func leave_inspection(button: Button) -> void:
	if inspected == button and not button.has_focus():
		inspected = null
		update_detail()
		preview.text = ""


func preview_removal() -> void:
	if not selected_item.is_empty():
		inspected = remove_button
		show_proposal(selected_item, "")


func reason(id: String, slot: String) -> String:
	var blocked := StationUi.blocker(sector)
	if not blocked.is_empty():
		return blocked
	return Equipment.fitting_blocker(inventory(), id, inventory()["active_ship"] if not slot.is_empty() else "", slot)


func show_proposal(id: String, slot: String) -> void:
	var blocked := reason(id, slot)
	preview.modulate = Color("a7e277") if blocked.is_empty() else StationUi.AMBER
	if not blocked.is_empty():
		preview.text = blocked
		return
	var proposed := inventory().duplicate(true)
	Equipment.move(proposed, id, proposed["active_ship"] if not slot.is_empty() else "", slot)
	var values := ResourceBoosts.stats(Equipment.stats(proposed), sector.player.resource_boosts)
	preview.text = "After %s: %d damage / %d shield (%d%%) / %d m/s cruise / %d m/s boost" % ["install" if not slot.is_empty() else "removal", values["damage"], values["shield"], roundi(values["absorption"] * 100), values["speed"], values["boost"]]
	if values["npc_damage"] > 0.0:
		preview.text += " / +%.2f alien damage" % values["npc_damage"]
	if values["regen_bonus"] > 0.0:
		preview.text += " / +%.2f%% shield regeneration" % (values["regen_bonus"] * 100)
	preview.text += " / %d cargo / %s" % [CargoResources.capacity(proposed), StationUi.count(Equipment.slots(proposed).values().count("extra"), "extra slot")]


func valid_drag(data: Variant) -> bool:
	return data is Dictionary and data.get("screen") == self and data.get("equipment_item") is String and inventory().get("items", {}).has(data["equipment_item"])


func can_drop(data: Variant, slot: String) -> bool:
	if not visible or not valid_drag(data):
		return false
	drop_hint = reason(data["equipment_item"], slot)
	show_proposal(data["equipment_item"], slot)
	return drop_hint.is_empty()


func drop_item(data: Variant, slot: String) -> void:
	if visible and valid_drag(data):
		move_item(data["equipment_item"], slot)


func storage_can_drop(_position: Vector2, data: Variant) -> bool:
	return can_drop(data, "")


func storage_drop(_position: Vector2, data: Variant) -> void:
	drop_item(data, "")


func move_item(id: String, slot: String) -> void:
	var blocked := reason(id, slot)
	if not blocked.is_empty():
		drop_hint = blocked
		return
	sector.session.combat.request_station("fit", id, inventory()["active_ship"] if not slot.is_empty() else "", slot)
	drop_hint = ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		drop_hint = ""
		if is_instance_valid(preview):
			preview.text = ""


func _process(_delta: float) -> void:
	if not visible:
		return
	var combat := sector.session.combat
	if (not sector.session.active and not StationUi.offline_preview(sector)) or sector.session.menu.visible or inventory().is_empty():
		hide()
		return
	fit_window()
	refresh_inventory()
	update_stats()
	var blocked := StationUi.blocker(sector)
	if targets_enabled != (not selected_item.is_empty() and blocked.is_empty()):
		update_targets()
	activate_button.disabled = not blocked.is_empty() or ship_choice.selected < 0 or owned_ships[ship_choice.selected] == inventory()["active_ship"]
	trade_button.disabled = not blocked.is_empty()
	trade_button.text = "TRADE INVITATION" if not combat.trade_state.is_empty() and not combat.trade_state["joined"] and not combat.trade_state["inviter"] else "PLAYER TRADE"
	trade_button.tooltip_text = blocked if not blocked.is_empty() else "Exchange stored equipment and credits with another pilot at Outpost 01."
	activate_button.tooltip_text = blocked if not blocked.is_empty() else "Switch for free. Fittings and cargo stay with each ship; switching does not repair hull or recharge shields."
	activate_button.text = "ACTIVE" if ship_choice.selected >= 0 and owned_ships[ship_choice.selected] == inventory()["active_ship"] else "ACTIVATE"
	remove_button.visible = not selected_item.is_empty() and not inventory()["items"].get(selected_item, {}).get("ship", "").is_empty()
	remove_button.disabled = selected_item.is_empty() or not reason(selected_item, "").is_empty()
	remove_button.tooltip_text = "Select an installed item to remove it." if selected_item.is_empty() else reason(selected_item, "")
	StationUi.set_text(status, blocked if not blocked.is_empty() else (drop_hint if not drop_hint.is_empty() else combat.station_message))
	status.visible = not status.text.is_empty()
	preview.visible = not preview.text.is_empty()
	detail.visible = not preview.visible
