class_name ShipEquipment
extends PanelContainer
## Visual fitting for the active hull; authoritative inventory changes only on reply.

const STORAGE_CATEGORIES := {"weapon": "Weapons", "shield": "Shield generators", "engine": "Speed generators", "extra": "Extras"}

const EngineeringPanel := preload("res://scripts/engineering_panel.gd")

## Fit the pair as one unit without letting either number resize a stat column.
class Comparison extends Control:
	var before: Label
	var after: Label
	var text := ""

	func _init() -> void:
		custom_minimum_size.y = StationUi.BOLD.get_height(24)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		add_child(row)
		row.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
		before = StationUi.text(row, "", 24, StationUi.MUTED)
		after = StationUi.text(row, "", 24, FlightHud.INK)
		for label: Label in [before, after]:
			label.add_theme_font_override("font", StationUi.BOLD)
			label.autowrap_mode = TextServer.AUTOWRAP_OFF
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		resized.connect(fit)

	func set_pair(current: String, proposed: String) -> void:
		visible = not proposed.is_empty()
		if proposed.is_empty():
			text = ""
			return
		var pair := current + " → " + proposed
		if text == pair:
			return
		text = pair
		before.text = current + " → "
		after.text = proposed
		fit()

	func fit() -> void:
		if size.x <= 0 or text.is_empty():
			return
		var pixels := ShipEquipment.stat_size(text, size.x)
		for label: Label in [before, after]:
			if label.get_theme_font_size("font_size") != pixels:
				label.add_theme_font_size_override("font_size", pixels)


var sector: Sector
var engineering := EngineeringPanel.new()
var engineering_button: Button
var ship_card: PanelContainer
var ship_stats: Label
var storage_count: Label
var count_badge := StationUi.chamfer(Color("19262f"), StationUi.LINE, 0, 4)
var detail: Label
var selection_cue: Label
var preview: Label
var status: Label
var storage_panel: PanelContainer
var equipment_panels: BoxContainer
var drop_strip: HBoxContainer
var drop_label: Label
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
var ship_title: Label
var ship_art: ShipHangarPreview
var fitting_title: Label
var fitting_lock: Label
var fitting_hint: Label
var empty_fitting: Label
var stats_title: Label
var next_hull_path := ""
var next_hull: PackedScene
var ship_choice: OptionButton
var hull_caption: Label
var hull_readout: Label
var hull_meter: UiKit.Meter
var repair_note: Label
var active_chip: Label
var ship_thumbnails: Dictionary[String, Texture2D] = {}
var stat_deltas: Dictionary[String, Label] = {}
var retained_fraction := 0.0
var preview_ship := ""
var last_active := ""
var preview_hp := -1.0
var activate_button: Button
var owned_ships: Array[String] = []
var slot_rows: VBoxContainer
var slot_headers: Dictionary[String, Label] = {}
var targets_enabled := false
var fitting_locked := false
var inspected: Button
var current_slot_model: String = ""
var specifications: PanelContainer
var stat_values: Dictionary[String, Label] = {}
var comparisons: Dictionary[String, Comparison] = {}
var stat_notes: Dictionary[String, Label] = {}
var proposed_stats: Dictionary = {}
var proposal_item := ""
var proposal_slot := ""


func _ready() -> void:
	StationUi.frame(self, Vector2(1150, 690))
	get_viewport().size_changed.connect(fit_window)
	var rows := StationUi.rows(self, 10)
	# Keep the lift tall on short pages without squeezing the specification strip.
	var page_margin := rows.get_parent() as MarginContainer
	page_margin.add_theme_constant_override("margin_top", 4)
	page_margin.add_theme_constant_override("margin_bottom", 4)
	rows.add_theme_constant_override("separation", 8)
	var starter_model := ShipCatalog.canonical("pathfinder")
	ship_title = StationUi.header(rows, ShipCatalog.info(starter_model)["name"].to_upper(), "HANGAR")
	var header := StationUi.header_row(ship_title)
	header.add_theme_constant_override("separation", 12)
	engineering_button = StationUi.button(header, "ENGINEERING", toggle_engineering)
	engineering_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	engineering_button.tooltip_text = "Upgrade one fitted or stored laser, shield or engine."
	ship_choice = OptionButton.new()
	StationUi.inspection_cursor(ship_choice)
	ship_choice.custom_minimum_size = Vector2(340, 56)
	ship_choice.fit_to_longest_item = false
	ship_choice.clip_text = true
	ship_choice.add_theme_constant_override("icon_max_width", 56)
	ship_choice.add_theme_constant_override("h_separation", 14)
	ship_choice.add_theme_font_size_override("font_size", 20)
	ship_choice.get_popup().add_theme_constant_override("v_separation", 12)
	ship_choice.get_popup().max_size = Vector2i(0, 480)
	ship_choice.item_selected.connect(func(_index: int): update_ship_preview())
	ship_choice.get_popup().about_to_popup.connect(refresh_choices)
	ship_choice.get_popup().about_to_popup.connect(align_choices, CONNECT_DEFERRED)
	ship_choice.get_popup().popup_hide.connect(restore_choice)
	active_chip = UiKit.chip(ship_choice, "Active", FlightHud.GREEN)
	active_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	active_chip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	active_chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	active_chip.grow_vertical = Control.GROW_DIRECTION_BOTH
	active_chip.offset_left = -36
	active_chip.offset_right = -36
	ship_choice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(ship_choice)
	activate_button = StationUi.button(header, "ACTIVE", activate_selected)
	StationUi.primary(activate_button)
	activate_button.custom_minimum_size.x = 150
	activate_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)
	ship_card = StationUi.card(body)
	ship_card.custom_minimum_size.x = 410
	ship_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ship_rows := StationUi.rows(ship_card, 4)
	ship_art = ShipHangarPreview.new()
	ship_art.name = "HangarShip"
	ship_art.hull_only = true
	ship_art.idle_orbit = true
	ship_art.fitting_bay = true
	ship_art.custom_minimum_size = Vector2(0, 152)
	ship_art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ship_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ship_rows.add_child(ship_art)
	hull_meter = UiKit.meter(ship_rows, FlightHud.GREEN)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 12)
	inset.add_theme_constant_override("margin_right", 12)
	ship_rows.add_child(inset)
	hull_readout = UiKit.stat(inset, "Hull", "", FlightHud.INK, 17)
	hull_readout.add_theme_font_override("font", StationUi.BOLD)
	var condition := hull_readout.get_parent()
	hull_caption = condition.get_child(0)
	hull_caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	hull_caption.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hull_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repair_note = StationUi.text(condition, "", 16, StationUi.AMBER)
	repair_note.autowrap_mode = TextServer.AUTOWRAP_OFF
	repair_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	condition.move_child(repair_note, 1)
	engineering.build(self, body)
	# Empty storage needs one drop target. Expand alongside the active
	# racks only when there are actual inventory tiles to drag from.
	equipment_panels = BoxContainer.new()
	equipment_panels.add_theme_constant_override("separation", 8)
	body.add_child(equipment_panels)
	var fitting := StationUi.card(equipment_panels)
	fitting.custom_minimum_size.x = 382
	fitting.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var fitting_rows := StationUi.rows(fitting, 9)
	fitting_rows.add_theme_constant_override("separation", 6)
	var rack_header := HBoxContainer.new()
	fitting_rows.add_child(rack_header)
	fitting_title = StationUi.heading(rack_header, "ACTIVE EQUIPMENT", 17)
	fitting_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fitting_lock = UiKit.chip(rack_header, "View only", StationUi.MUTED)
	fitting_lock.hide()
	fitting_hint = StationUi.text(fitting_rows, "", 16, StationUi.MUTED)
	fitting_hint.hide()
	empty_fitting = StationUi.text(fitting_rows, "No equipment fitted", 17)
	empty_fitting.hide()
	var fitting_scroll := ScrollContainer.new()
	fitting_scroll.follow_focus = true
	fitting_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fitting_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fitting_rows.add_child(fitting_scroll)
	slot_rows = VBoxContainer.new()
	slot_rows.add_theme_constant_override("separation", 4)
	slot_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fitting_scroll.add_child(slot_rows)
	rebuild_slots(starter_model)
	var actions := HBoxContainer.new()
	fitting_rows.add_child(actions)
	remove_button = StationUi.button(actions, "REMOVE", func(): move_item(selected_item, ""))
	remove_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	remove_button.mouse_entered.connect(preview_removal)
	remove_button.focus_entered.connect(preview_removal)
	remove_button.mouse_exited.connect(leave_inspection.bind(remove_button))
	remove_button.focus_exited.connect(leave_inspection.bind(remove_button))
	trade_button = StationUi.button(actions, "PLAYER TRADE", func(): trade_menu.open())
	trade_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	storage_panel = StationUi.card(equipment_panels)
	storage_panel.custom_minimum_size.x = 260
	storage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storage_panel.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
	storage_panel.mouse_exited.connect(func():
		if get_viewport().gui_is_dragging():
			clear_proposal())
	var storage_rows := StationUi.rows(storage_panel, 8)
	drop_strip = HBoxContainer.new()
	storage_rows.add_child(drop_strip)
	drop_label = StationUi.text(drop_strip, "", 18, StationUi.MUTED)
	GamepadPrompts.track(drop_label, "Drop here to store", "X on a slot stores it")
	drop_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drop_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	drop_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	browse_shop = StationUi.button(drop_strip, "BROWSE SHOP", func(): sector.main_menu.select_page("shop"))
	count_badge.set_content_margin_all(0)
	count_badge.content_margin_left = 8
	count_badge.content_margin_right = 8
	storage_count = UiKit.section(storage_rows, "Inventory", "", FlightHud.INK)
	storage_count.add_theme_stylebox_override("normal", count_badge)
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
	storage_groups.add_theme_constant_override("separation", 5)
	scroll.add_child(storage_groups)
	empty_storage = VBoxContainer.new()
	empty_storage.alignment = BoxContainer.ALIGNMENT_CENTER
	empty_storage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	empty_storage.add_theme_constant_override("separation", 10)
	storage_rows.add_child(empty_storage)
	var crate := TextureRect.new()
	crate.texture = preload("res://assets/ui/menu/cargo.svg")
	crate.modulate = StationUi.MUTED
	crate.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	crate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_storage.add_child(crate)
	storage_title = StationUi.text(empty_storage, "", 20)
	storage_title.add_theme_font_override("font", StationUi.BOLD)
	storage_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	storage_hint = StationUi.text(empty_storage, "", 16, StationUi.MUTED)
	storage_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Forward drops across the whole inventory, including its caption and empty area.
	for control: Control in [storage_rows.get_parent(), storage_rows, drop_strip, drop_label, browse_shop, scroll, storage_groups, storage_count, empty_storage, storage_title, storage_hint]:
		control.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
	# Reserve a line so inspecting an item never moves the grid under the pointer.
	var feedback := HBoxContainer.new()
	feedback.custom_minimum_size.y = 26
	rows.add_child(feedback)
	detail = StationUi.text(feedback, "", 18)
	preview = StationUi.text(feedback, "", 18, Color.WHITE)
	preview.add_theme_font_override("font", StationUi.BOLD)
	selection_cue = StationUi.text(feedback, "", 18, StationUi.AMBER)
	selection_cue.autowrap_mode = TextServer.AUTOWRAP_OFF
	selection_cue.hide()
	status = StationUi.text(feedback, "", 18, StationUi.AMBER)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for line: Label in [detail, preview, status]:
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.autowrap_mode = TextServer.AUTOWRAP_OFF
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail.size_flags_stretch_ratio = 2
	hidden.connect(clear_proposal)
	update_detail()
	specifications = StationUi.card(rows)
	var stats_rows := StationUi.rows(specifications, 16)
	stats_rows.add_theme_constant_override("separation", 4)
	var heading := HBoxContainer.new()
	stats_rows.add_child(heading)
	stats_title = StationUi.heading(heading, "ACTIVE SHIP SPECIFICATIONS", 18, StationUi.MUTED)
	stats_title.add_theme_font_override("font", StationUi.tracked(true, 3))
	ship_stats = StationUi.text(heading, "", 18, StationUi.MUTED)
	ship_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ship_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ship_stats.autowrap_mode = TextServer.AUTOWRAP_OFF
	ship_stats.clip_text = true
	# The same accent rule and divided stat bar as the Overview specifications.
	var rule := Control.new()
	rule.custom_minimum_size.y = 4
	rule.draw.connect(func():
		rule.draw_rect(Rect2(0, 1, rule.size.x, 1), StationUi.LINE)
		rule.draw_rect(Rect2(0, 0, 56, 3), StationUi.AMBER))
	stats_rows.add_child(rule)
	var stats_bar := HBoxContainer.new()
	stats_bar.add_theme_constant_override("separation", 9)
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
		cell.add_theme_constant_override("separation", 10)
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
		var current := StationUi.text(values, "", 24)
		stat_values[entry[0]] = current
		current.add_theme_font_override("font", StationUi.BOLD)
		current.autowrap_mode = TextServer.AUTOWRAP_OFF
		current.clip_text = true
		current.custom_minimum_size.y = StationUi.BOLD.get_height(24)
		current.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		current.resized.connect(fit_stat.bind(current))
		var comparison := Comparison.new()
		values.add_child(comparison)
		comparisons[entry[0]] = comparison
		comparison.hide()
		var caption := HBoxContainer.new()
		values.add_child(caption)
		StationUi.heading(caption, entry[1].to_upper(), 15, StationUi.MUTED)
		var delta := StationUi.text(caption, "", 15)
		delta.autowrap_mode = TextServer.AUTOWRAP_OFF
		delta.clip_text = true
		delta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		delta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		stat_deltas[entry[0]] = delta
		stat_notes[entry[0]] = StationUi.text(values, "", 17, StationUi.MUTED)
		stat_notes[entry[0]].autowrap_mode = TextServer.AUTOWRAP_OFF
		stat_notes[entry[0]].clip_text = true
	fit_window()
	hide()


func toggle_engineering() -> void:
	engineering.panel.visible = not engineering.panel.visible
	update_detail()
	ship_card.visible = not engineering.panel.visible
	engineering_button.text = "SHOW SHIP" if engineering.panel.visible else "ENGINEERING"
	# Upgrading is the primary action while the bench is open.
	if engineering.panel.visible:
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			activate_button.remove_theme_stylebox_override(state)
			activate_button.remove_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color")
	else:
		StationUi.primary(activate_button)
	if engineering.panel.visible:
		sector.session.combat.request_lab()
		engineering.refresh()


func fit_window() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(self, Vector2(1150, 690))
		return
	StationUi.centered(self, Vector2(1150, 690))


func inventory() -> Dictionary:
	return StationUi.inventory(sector)


func slots_kind(slot: String) -> String:
	return (Equipment.slots(inventory(), preview_ship) if not inventory().is_empty() else ShipCatalog.slots(current_slot_model)).get(slot, "")


func rebuild_slots(model_id: String) -> void:
	var available := Equipment.slots(inventory(), preview_ship) if not inventory().is_empty() else ShipCatalog.slots(model_id)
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
	# Two rows per rack, even on Longspan. Keep the launcher and extras side by side.
	var shared_row := HBoxContainer.new()
	shared_row.add_theme_constant_override("separation", 16)
	shared_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var title := {"laser": "Lasers", "generator": "Generators", "launcher": "Launcher", "extra": "Extras"}
	for kind: String in title:
		var section := slot_rows
		var count: int = available.values().count(kind)
		if kind == "launcher":
			# Keep the last focus border inside the scaled clip, including
			# the lower-right corner on an expanded rack.
			var inset := MarginContainer.new()
			inset.add_theme_constant_override("margin_right", 2)
			inset.add_theme_constant_override("margin_bottom", 4)
			inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
			inset.size_flags_stretch_ratio = 1.35
			slot_rows.add_child(inset)
			inset.add_child(shared_row)
		if kind in ["launcher", "extra"]:
			section = VBoxContainer.new()
			section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			section.size_flags_stretch_ratio = 1.0 if kind == "launcher" else 1.5
			section.add_theme_constant_override("separation", 4)
			shared_row.add_child(section)
		slot_headers[kind] = UiKit.section(section, title[kind])
		var group := GridContainer.new()
		group.columns = count if count <= 5 else ceili(count / 2.0)
		group.size_flags_vertical = Control.SIZE_EXPAND_FILL
		group.size_flags_stretch_ratio = 2 if count > 5 else 1
		group.add_theme_constant_override("h_separation", 4)
		group.add_theme_constant_override("v_separation", 4)
		section.add_child(group)
		for slot: String in available:
			if available[slot] != kind:
				continue
			var tile := EquipmentTile.new()
			tile.screen = self
			tile.slot = slot
			tile.compact = true
			tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.focus_entered.connect(reveal_tile.bind(tile, slot_rows.get_parent()), CONNECT_DEFERRED)
			group.add_child(tile)
			slots[slot] = tile


func update_capacity(data: Dictionary) -> void:
	var kinds := Equipment.slots(data, preview_ship)
	for kind: String in slot_headers:
		var used := 0
		for slot: String in kinds:
			if kinds[slot] == kind and not slots[slot].item_id.is_empty():
				used += 1
		slot_headers[kind].text = "%d / %d" % [used, kinds.values().count(kind)]


## Bound both axes so a taller thumbnail cannot move the deck when browsing.
func thumbnail(model: String) -> Texture2D:
	if not ship_thumbnails.has(model):
		var portrait := StationShop.Stage.hull(model, StationUi.texture(model)).get_image()
		var fit := minf(56.0 / portrait.get_width(), 42.0 / portrait.get_height())
		portrait.resize(roundi(portrait.get_width() * fit), roundi(portrait.get_height() * fit), Image.INTERPOLATE_LANCZOS)
		ship_thumbnails[model] = ImageTexture.create_from_image(portrait)
	return ship_thumbnails[model]


func refresh_choices() -> void:
	var data := inventory()
	var popup := ship_choice.get_popup()
	for index in owned_ships.size():
		var id := owned_ships[index]
		var stats := fitting_stats.get_stats(data, id)
		var hp := minf(sector.player.hull, stats["hull"])
		var active := "   ACTIVE" if id == data["active_ship"] else ""
		popup.set_item_text(index, "%s%s    ·    Hull %s / %s" % [ShipCatalog.info(stats["model"])["name"], active, UiKit.number(roundi(hp)), UiKit.number(roundi(stats["hull"]))])


# The embedded list can be wider than its selector. Keep their right edges together.
func align_choices() -> void:
	var popup := ship_choice.get_popup()
	if not popup.visible or not popup.is_embedded():
		return
	var edge := ship_choice.get_global_rect().end
	popup.position = Vector2i(roundi(edge.x) - popup.size.x, ceili(edge.y))


func restore_choice() -> void:
	if ship_choice.selected >= 0:
		ship_choice.text = ShipCatalog.info(inventory()["ships"][owned_ships[ship_choice.selected]])["name"]


func update_ship_preview() -> void:
	if ship_choice.selected < 0:
		return
	var id := owned_ships[ship_choice.selected]
	if preview_ship == id and preview_hp == sector.player.hull:
		return
	var ship_changed := preview_ship != id
	preview_ship = id
	preview_hp = sector.player.hull
	var data := inventory()
	var stats := fitting_stats.get_stats(data, id)
	var model: String = stats["model"]
	if ship_art.model_id != model:
		ship_title.text = ShipCatalog.info(model)["name"].to_upper()
		ship_art.set_model(model)
	# Equipment.apply_stats carries absolute HP across the switch, capped by
	# the selected fitting including research. Repairs can change HP mid-preview.
	var maximum: float = stats["hull"]
	var hp := minf(preview_hp, maximum)
	var critical := hp <= maximum * FlightHud.HULL_WARNING
	# Match the conservative whole percent used by the flight warning.
	var percent := "<1%" if hp > 0 and hp < maximum * 0.01 else "%d%%" % floori(100.0 * (hp / maximum))
	hull_caption.text = "Hull" if id == data["active_ship"] else "Hull on switch"
	hull_readout.text = "%s / %s  %s%s" % [
		UiKit.number(roundi(hp)), UiKit.number(roundi(maximum)),
		percent, "  CRITICAL" if critical else ""]
	hull_readout.add_theme_color_override("font_color", FlightHud.RED if critical else FlightHud.INK)
	retained_fraction = clampf(hp / maximum, 0, 1)
	hull_meter.share = retained_fraction
	hull_meter.color = FlightHud.RED if critical else FlightHud.GREEN
	active_chip.visible = id == data["active_ship"]
	activate_button.visible = not active_chip.visible
	ship_choice.text = ShipCatalog.info(model)["name"]
	repair_note.visible = active_chip.visible and hp < maximum
	if ship_changed:
		show_fitting(data, model)


func previewing_inactive() -> bool:
	return not preview_ship.is_empty() and preview_ship != inventory().get("active_ship", "")


func show_fitting(data: Dictionary, model: String) -> void:
	var inactive := previewing_inactive()
	inspected = null
	clear_proposal()
	var selected_ship: String = data["items"].get(selected_item, {}).get("ship", "")
	if selected_ship not in ["", preview_ship]:
		selected_item = ""
	rebuild_slots(model)
	fitting_title.text = ship_title.text if inactive else ship_title.text + "  /  ACTIVE"
	fitting_hint.visible = inactive
	fitting_hint.text = "Activate %s to change its fitting" % ShipCatalog.info(model)["name"]
	slot_rows.modulate = Color(1, 1, 1, 0.7 if inactive else 1.0)
	for slot: String in slots:
		slots[slot].item_id = ""
	var fitted := false
	for id: String in data["items"]:
		var item: Dictionary = data["items"][id]
		if item["ship"] == preview_ship:
			slots[item["slot"]].item_id = id
			fitted = true
	empty_fitting.visible = inactive and not fitted
	for tile: EquipmentTile in slots.values():
		tile.refresh()
	update_capacity(data)
	update_targets()
	update_detail()


func activate_selected() -> void:
	if ship_choice.selected < 0 or not StationUi.blocker(sector, true).is_empty():
		return
	sector.session.combat.request_station("switch_ship", owned_ships[ship_choice.selected])


func open() -> void:
	if not StationUi.can_open(sector):
		return
	if sector.main_menu.route_page("hangar"):
		return
	sector.shop.hide()
	sector.hud.quests.hide()
	sector.session.menu.hide()
	sector.set_paused(true)
	fit_window()
	show()
	if engineering.panel.visible:
		sector.session.combat.request_lab()
	refresh_inventory()


func close() -> void:
	hide()
	sector.set_paused(false)


func refresh_inventory() -> void:
	var data := inventory()
	if data.is_empty() or (is_same(data, last_inventory) and int(data["revision"]) == last_revision):
		return
	last_inventory = data
	last_revision = int(data["revision"])
	var previous := preview_ship
	if last_active != data["active_ship"] or not data["ships"].has(previous):
		previous = data["active_ship"]
	last_active = data["active_ship"]
	ship_choice.clear()
	owned_ships.clear()
	for id: String in data["ships"]:
		owned_ships.append(id)
		var model := ShipCatalog.canonical(data["ships"][id])
		ship_choice.add_icon_item(thumbnail(model), ShipCatalog.info(model)["name"])
		ship_choice.get_popup().set_item_icon_max_width(owned_ships.size() - 1, 54)
		if id == previous:
			ship_choice.select(owned_ships.size() - 1)
	if not data["items"].has(selected_item):
		selected_item = ""
	preview_ship = ""
	update_ship_preview()
	refresh_storage()
	update_detail()
	update_stats()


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
	clear_proposal()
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
		var heading := UiKit.section(storage_groups, STORAGE_CATEGORIES[category], UiKit.number(groups[category].size()))
		heading.add_theme_stylebox_override("normal", count_badge)
		heading.set_drag_forwarding(Callable(), storage_can_drop, storage_drop)
		var grid := GridContainer.new()
		grid.columns = mini(3, groups[category].size())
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
	storage_count.text = UiKit.number(total) if filter_category == "all" else "%s OF %s" % [UiKit.number(stored.size()), UiKit.number(total)]
	equipment_panels.vertical = total == 0
	drop_strip.visible = total == 0
	storage_filter.visible = total > 0
	storage_count.get_parent().visible = total > 0
	empty_storage.visible = total > 0 and stored.is_empty()
	browse_shop.visible = total == 0 and is_instance_valid(sector.main_menu) and sector.main_menu.visible
	(storage_groups.get_parent() as ScrollContainer).visible = not stored.is_empty()
	storage_title.text = "No %s" % STORAGE_CATEGORIES.get(filter_category, "items").to_lower()
	storage_hint.text = "Choose another filter to see stored items."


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
	if previewing_inactive():
		return
	var blocked := StationUi.blocker(sector, true)
	if not blocked.is_empty():
		clear_proposal()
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
	preview.modulate = StationUi.AMBER
	preview.text = "No compatible empty slot on the active ship."


# Keep each column and its baseline fixed, even for six-digit shield comparisons.
static func stat_size(content: String, width: float) -> int:
	var pixels := 24
	while pixels > 14 and StationUi.BOLD.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		pixels -= 1
	return pixels


func fit_stat(line: Label) -> void:
	if line.size.x <= 0 or line.text.is_empty():
		return
	var pixels := stat_size(line.text, line.size.x)
	if line.get_theme_font_size("font_size") != pixels:
		line.add_theme_font_size_override("font_size", pixels)


func display_stat(key: String, current: String, proposed := "", base := "") -> void:
	var value := stat_values[key]
	if value.text != current:
		value.text = current
		fit_stat(value)
	comparisons[key].set_pair(current if base.is_empty() else base, proposed)
	value.visible = proposed.is_empty()


func update_stats() -> void:
	var data := inventory()
	var compare: bool = not preview_ship.is_empty() and preview_ship != data["active_ship"] and proposed_stats.is_empty()
	# The client knows temporary boosts only for the active ship. Compare
	# both permanent fittings, and let an equipment proposal take precedence.
	var boosts := sector.player.resource_boosts
	var values := fitting_stats.get_stats(data)
	var capacity := CargoResources.capacity(data)
	var after: Dictionary
	if compare:
		after = fitting_stats.get_stats(data, preview_ship)
		after["cargo"] = CargoResources.capacity(data, preview_ship)
		var active: String = ShipCatalog.info(values["model"])["name"]
		StationUi.set_text(stats_title, "%s  TO  %s" % [active.to_upper(), ship_title.text])
	else:
		StationUi.set_text(stats_title, "ACTIVE SHIP SPECIFICATIONS")
		values = ResourceBoosts.stats(values, boosts)
		after = values if proposed_stats.is_empty() else ResourceBoosts.stats(proposed_stats, boosts)
	var new_capacity := int(after.get("cargo", capacity))
	var used := CargoResources.units(sector.cargo)
	for key: String in stat_deltas:
		var delta := float(new_capacity - capacity) if key == "cargo" else float(after[key]) - float(values[key])
		var label := stat_deltas[key]
		var difference := "" if is_zero_approx(delta) else ("+" if delta > 0 else "-") + EngineeringPanel.number(absf(delta))
		if label.text != difference:
			label.text = difference
			label.add_theme_color_override("font_color", FlightHud.GREEN if delta > 0 else FlightHud.RED)
	var shield := UiKit.number(int(values["shield"]))
	var absorption := roundi(values["absorption"] * 100)
	var new_absorption := roundi(after["absorption"] * 100)
	var maximum := UiKit.number(int(values["hull"]))
	display_stat("hull", maximum, UiKit.number(int(after["hull"])) if values["hull"] != after["hull"] else "")
	display_stat("shield", shield, UiKit.number(int(after["shield"])) if values["shield"] != after["shield"] else "")
	display_stat("damage", EngineeringPanel.number(values["damage"]), EngineeringPanel.number(after["damage"]) if values["damage"] != after["damage"] else "")
	var speed := EngineeringPanel.number(values["speed"])
	display_stat("speed", speed + " m/s", EngineeringPanel.number(after["speed"]) + " m/s" if values["speed"] != after["speed"] else "", speed)
	var hold := UiKit.number(capacity)
	display_stat("cargo", hold if compare else "%s / %s" % [UiKit.number(used), hold], UiKit.number(new_capacity) if capacity != new_capacity else "", hold)
	StationUi.set_text(stat_notes["cargo"], "Capacity" if compare else ("%s used" % UiKit.number(used) if capacity != new_capacity else ""))
	StationUi.set_text(stat_notes["shield"], "%d → %d%% absorbed" % [absorption, new_absorption] if absorption != new_absorption else "%d%% absorption" % absorption)
	StationUi.set_text(stat_notes["speed"], "%s → %s m/s boost" % [EngineeringPanel.number(values["boost"]), EngineeringPanel.number(after["boost"])] if values["boost"] != after["boost"] else "%s m/s boost" % EngineeringPanel.number(values["boost"]))
	if compare:
		StationUi.set_text(ship_stats, "Fitted values without temporary boosts")
		return
	var bonuses := ""
	if values["npc_damage"] > 0.0:
		bonuses = "+%s damage against aliens" % EngineeringPanel.number(values["npc_damage"])
	if values["regen_bonus"] > 0.0:
		bonuses += ("   /   " if not bonuses.is_empty() else "") + "+%.2f%% shield regeneration" % (values["regen_bonus"] * 100)
	StationUi.set_text(ship_stats, bonuses)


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
	clear_proposal()


func update_targets() -> void:
	targets_enabled = not previewing_inactive() and not selected_item.is_empty() and StationUi.blocker(sector, true).is_empty()
	for tile: EquipmentTile in slots.values():
		tile.set_target(targets_enabled and tile.item_id.is_empty() and reason(selected_item, tile.slot).is_empty())


static func slot_label(slot: String) -> String:
	var kind := slot.rstrip("0123456789")
	return "%s %s" % [kind.capitalize(), slot.trim_prefix(kind)]


func update_detail() -> void:
	var id := selected_item
	if is_instance_valid(inspected) and inspected is EquipmentTile and inspected.is_inside_tree() and not inspected.item_id.is_empty():
		id = inspected.item_id
	var items: Dictionary = inventory().get("items", {})
	selection_cue.text = ""
	if id != selected_item and items.has(selected_item):
		var selected: Dictionary = Equipment.MODELS[items[selected_item]["model"]]
		selection_cue.text = "SELECTED   /   " + selected.get("short_name", selected["name"])
	var item: Dictionary = items.get(id, {})
	if item.is_empty():
		detail.text = GamepadPrompts.pick("Drag to rotate   /   Scroll to zoom   /   Double-click to reset", "RS to rotate") if stored.is_empty() else GamepadPrompts.pick("Drag to fit or store   /   Shift-click to equip", "X to equip or store   /   A to select, then A on a slot")
		if fitting_locked or engineering.panel.visible or previewing_inactive():
			detail.text = "Select equipment to inspect it."
		detail.modulate = StationUi.MUTED
		return
	var location: String = "INVENTORY" if item["ship"].is_empty() else slot_label(item["slot"])
	detail.text = "%s   /   %s   /   %s" % [location, Equipment.Engineering.label(item), EngineeringPanel.bonus(item).replace("\n", "   /   ")]
	detail.modulate = StationUi.AMBER if id == selected_item else FlightHud.INK


func choose(tile: EquipmentTile) -> void:
	if previewing_inactive() and not tile.slot.is_empty():
		return
	if not tile.slot.is_empty() and tile.item_id.is_empty() and not selected_item.is_empty():
		move_item(selected_item, tile.slot)
	elif not tile.item_id.is_empty():
		select_item(tile.item_id)


func inspect_tile(tile: EquipmentTile) -> void:
	inspected = tile
	update_detail()
	if not previewing_inactive() and not selected_item.is_empty() and not tile.slot.is_empty() and tile.item_id.is_empty():
		show_proposal(selected_item, tile.slot)
	else:
		clear_proposal()


func leave_inspection(button: Button) -> void:
	if inspected == button and (not button.has_focus() or get_viewport().gui_is_dragging()):
		inspected = null
		update_detail()
		clear_proposal()


func preview_removal() -> void:
	if previewing_inactive():
		return
	var item: Dictionary = inventory().get("items", {}).get(selected_item, {})
	if not item.get("ship", "").is_empty():
		inspected = remove_button
		show_proposal(selected_item, "")


func reason(id: String, slot: String) -> String:
	if previewing_inactive():
		return fitting_hint.text
	var blocked := StationUi.blocker(sector, true)
	if not blocked.is_empty():
		return blocked
	return Equipment.fitting_blocker(inventory(), id, inventory()["active_ship"] if not slot.is_empty() else "", slot)


func clear_proposal() -> void:
	proposal_item = ""
	preview.text = ""
	if not proposed_stats.is_empty():
		proposed_stats = {}
		if is_visible_in_tree() and not inventory().is_empty():
			update_stats()


func show_proposal(id: String, slot: String) -> bool:
	var blocked := reason(id, slot)
	if not blocked.is_empty():
		clear_proposal()
		preview.modulate = StationUi.AMBER
		if blocked.begins_with("Incompatible slot"):
			var item: Dictionary = Equipment.MODELS[inventory()["items"][id]["model"]]
			blocked = "Incompatible slot. Fit %s under %s." % [item["name"], item["kind"].to_upper() + "S"]
		preview.text = blocked
		return false
	# Drag motion can ask about the same target many times per frame.
	if proposal_item == id and proposal_slot == slot and is_same(last_inventory, inventory()) and last_revision == int(inventory()["revision"]):
		return true
	proposal_item = id
	proposal_slot = slot
	var proposed := inventory().duplicate(true)
	var removing := slot.is_empty()
	Equipment.move(proposed, id, "" if removing else proposed["active_ship"], slot)
	proposed_stats = Equipment.stats(proposed)
	proposed_stats["cargo"] = CargoResources.capacity(proposed)
	var info: Dictionary = Equipment.MODELS[proposed["items"][id]["model"]]
	preview.modulate = StationUi.AMBER if removing else FlightHud.GREEN
	var summary := "After %s   /   %s" % ["removal" if removing else "install", info["name"]]
	if info.get("family") == "slots":
		summary += "   /   " + StationUi.count(Equipment.slots(proposed).values().count("extra"), "extra slot")
	# These bonuses are independent of live engine and shield boosts.
	var values := fitting_stats.get_stats(inventory())
	if proposed_stats["damage"] != values["damage"]:
		summary += "   /   %s damage" % EngineeringPanel.number(proposed_stats["damage"])
	if proposed_stats["npc_damage"] != values["npc_damage"]:
		summary += "   /   +%s alien damage" % EngineeringPanel.number(proposed_stats["npc_damage"])
	if proposed_stats["regen_bonus"] != values["regen_bonus"]:
		summary += "   /   +%.2f%% shield regeneration" % (proposed_stats["regen_bonus"] * 100)
	if proposed_stats["launcher_capacity"] != values["launcher_capacity"]:
		summary += "   /   %s per volley" % StationUi.count(proposed_stats["launcher_capacity"], "rocket")
	StationUi.set_text(preview, summary)
	update_stats()
	return true


func valid_drag(data: Variant) -> bool:
	return not previewing_inactive() and data is Dictionary and data.get("screen") == self and data.get("equipment_item") is String and inventory().get("items", {}).has(data["equipment_item"])


func can_drop(data: Variant, slot: String) -> bool:
	if not visible or not valid_drag(data):
		clear_proposal()
		return false
	return show_proposal(data["equipment_item"], slot)


func drop_item(data: Variant, slot: String) -> void:
	if visible and valid_drag(data):
		move_item(data["equipment_item"], slot)


func storage_can_drop(_position: Vector2, data: Variant) -> bool:
	return can_drop(data, "")


func storage_drop(_position: Vector2, data: Variant) -> void:
	drop_item(data, "")


func move_item(id: String, slot: String) -> void:
	if not reason(id, slot).is_empty():
		show_proposal(id, slot)
		return
	clear_proposal()
	sector.session.combat.request_station("fit", id, inventory()["active_ship"] if not slot.is_empty() else "", slot)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and is_instance_valid(preview):
		clear_proposal()


## Stage at most one neighbour in the ship selector. Claim each completed
## request even if the pilot has already closed the screen or changed ships.
func stage_neighbour() -> void:
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	if not next_hull_path.is_empty():
		if ResourceLoader.load_threaded_get_status(next_hull_path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		next_hull = ResourceLoader.load_threaded_get(next_hull_path) as PackedScene
		next_hull_path = ""
	if not is_visible_in_tree() or owned_ships.size() < 2 or ship_choice.selected < 0:
		next_hull = null
		return
	var id := owned_ships[(ship_choice.selected + 1) % owned_ships.size()]
	var path := ShipCatalog.model_path(inventory()["ships"][id])
	if next_hull != null and next_hull.resource_path == path:
		return
	next_hull = null
	if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
		next_hull_path = path


func _process(_delta: float) -> void:
	if not visible:
		if not next_hull_path.is_empty() or next_hull != null:
			stage_neighbour()
		return
	var combat := sector.session.combat
	if (not sector.session.active and not StationUi.offline_preview(sector)) or sector.session.menu.visible or inventory().is_empty():
		hide()
		return
	fit_window()
	refresh_inventory()
	update_ship_preview()
	stage_neighbour()
	if repair_note.visible:
		repair_note.text = "Repair  ·  " + UiKit.credits(sector.repair_cost())
		var reason_text := sector.repair_blocker()
		repair_note.tooltip_text = reason_text if not reason_text.is_empty() else ("Launch before requesting repairs." if sector.preflight else "Repair at Outpost 01 when stationary and out of combat.")
	if engineering.panel.visible:
		engineering.refresh()
	var blocked := StationUi.blocker(sector, true)
	var trade_blocked := StationUi.blocker(sector)
	var locked := previewing_inactive() or (not blocked.is_empty() and trade_blocked.is_empty())
	if fitting_locked != locked:
		fitting_locked = locked
		fitting_lock.visible = locked
		GamepadPrompts.track(drop_label, "No stored equipment" if locked else "Drop here to store", "No stored equipment" if locked else "X on a slot stores it")
		status.size_flags_stretch_ratio = 2 if locked else 1
		update_detail()
	if not blocked.is_empty() and not preview.text.is_empty():
		clear_proposal()
	update_stats()
	if targets_enabled != (not previewing_inactive() and not selected_item.is_empty() and blocked.is_empty()):
		update_targets()
	activate_button.disabled = not blocked.is_empty() or ship_choice.selected < 0 or owned_ships[ship_choice.selected] == inventory()["active_ship"]
	trade_button.disabled = not trade_blocked.is_empty()
	trade_button.text = "TRADE INVITATION" if not combat.trade_state.is_empty() and not combat.trade_state["joined"] and not combat.trade_state["inviter"] else "PLAYER TRADE"
	trade_button.tooltip_text = trade_blocked if not trade_blocked.is_empty() else "Exchange stored equipment and credits with another pilot."
	activate_button.tooltip_text = blocked if not blocked.is_empty() else "Switch for free. Fittings and cargo stay with each ship; switching does not repair hull or recharge shields."
	activate_button.text = "ACTIVE" if ship_choice.selected >= 0 and owned_ships[ship_choice.selected] == inventory()["active_ship"] else "ACTIVATE"
	remove_button.disabled = selected_item.is_empty() or not reason(selected_item, "").is_empty()
	remove_button.tooltip_text = "Select an installed item to remove it." if selected_item.is_empty() else reason(selected_item, "")
	StationUi.set_text(status, blocked if not blocked.is_empty() else StationUi.message(sector))
	preview.visible = not preview.text.is_empty()
	detail.visible = not preview.visible
	selection_cue.visible = detail.visible and not selection_cue.text.is_empty()
	# Station replies are free text. Keep errors and unknown replies alongside the cue.
	var redundant := selection_cue.visible and status.text == "Fitting saved."
	status.visible = not preview.visible and not status.text.is_empty() and not redundant
	status.tooltip_text = status.text
	detail.tooltip_text = detail.text
