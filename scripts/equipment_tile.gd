class_name EquipmentTile
extends Button
## One owned item or one empty slot. All moves use the equipment screen's rules.

var screen: ShipEquipment
var item_id: String = ""
var slot: String = ""
var compact: bool = false
var rank_badge: Label
var caption: Label
var artwork: TextureRect
var last_display: Array = []
var is_target := false
var tier := 0


func _ready() -> void:
	custom_minimum_size = Vector2(36, 36) if compact else Vector2(68, 61)
	StationUi.inspection_cursor(self)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rows.offset_left = 3
	rows.offset_right = -3
	rows.offset_top = 2
	rows.offset_bottom = -5 if compact else -2
	add_child(rows)
	artwork = TextureRect.new()
	artwork.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	artwork.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	artwork.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	artwork.size_flags_vertical = Control.SIZE_EXPAND_FILL
	artwork.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(artwork)
	caption = StationUi.text(rows, "", 14)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank_badge = StationUi.text(self, "", 15, StationUi.AMBER)
	rank_badge.add_theme_font_override("font", StationUi.BOLD)
	rank_badge.autowrap_mode = TextServer.AUTOWRAP_OFF
	rank_badge.add_theme_color_override("font_outline_color", Color.BLACK)
	rank_badge.add_theme_constant_override("outline_size", 5)
	rank_badge.position = Vector2(4, 2)
	rank_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pressed.connect(func(): screen.choose(self))
	mouse_entered.connect(func(): screen.inspect_tile(self))
	focus_entered.connect(func(): screen.inspect_tile(self))
	mouse_exited.connect(screen.leave_inspection.bind(self))
	focus_exited.connect(screen.leave_inspection.bind(self))
	refresh()


func refresh() -> void:
	var item: Dictionary = screen.inventory().get("items", {}).get(item_id, {})
	var display := [item_id, item.get("level"), item.get("specialization"), item.get("model", ""), slot, screen.current_slot_model, not item_id.is_empty() and item_id == screen.selected_item]
	if display == last_display:
		return
	last_display = display
	queue_redraw()
	rank_badge.text = "+%d" % item["level"] if item.has("level") else ""
	tier = StationUi.tier(item.get("model", ""))
	caption.visible = item.is_empty() or not compact
	if item.is_empty():
		var kind: String = screen.slots_kind(slot)
		artwork.texture = null
		artwork.hide()
		caption.size_flags_vertical = Control.SIZE_EXPAND_FILL
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		artwork.modulate = Color(1, 1, 1, 0.18)
		caption.text = "+"
		caption.add_theme_font_size_override("font_size", 26)
		tooltip_text = "Empty %s slot. Drag compatible equipment here." % kind
		add_theme_stylebox_override("normal", tile_style("empty"))
	else:
		var model: String = item["model"]
		artwork.show()
		caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		caption.add_theme_font_size_override("font_size", 14)
		artwork.modulate = Color.WHITE
		StationUi.show_art(artwork, model, false)
		var info: Dictionary = Equipment.MODELS[model]
		caption.text = info.get("short_name", info["name"])
		tooltip_text = "%s\n%s\n%s" % [Equipment.Engineering.label(item), ShipEquipment.EngineeringPanel.bonus(item), "In inventory / Shift-click to equip" if slot.is_empty() else ShipEquipment.slot_label(slot)]
		if info.has("description"):
			tooltip_text += "\n" + info["description"]
		add_theme_stylebox_override("normal", tile_style("filled"))
	# The selected tile keeps a visible outline after focus moves to a destination.
	if not item_id.is_empty() and item_id == screen.selected_item:
		add_theme_stylebox_override("normal", tile_style("selected"))
		add_theme_stylebox_override("hover", tile_style("selected"))
	else:
		add_theme_stylebox_override("hover", tile_style("hover"))


func set_target(enabled: bool) -> void:
	if is_target == enabled:
		return
	is_target = enabled
	caption.add_theme_color_override("font_color", StationUi.AMBER if enabled else FlightHud.INK)
	queue_redraw()


static func draw_pips(canvas: Control, level: int, corner: Vector2) -> void:
	for i in level:
		canvas.draw_rect(Rect2(corner - Vector2(i * 5, 0), Vector2(3, 5)), StationUi.TIER_COLORS[level - 1])


func _draw() -> void:
	draw_pips(self, tier, Vector2(size.x - 12, size.y - 9) if compact else Vector2(size.x - 8, 4))
	# Inset marks survive clipping at the edge of either scroll container.
	if is_target:
		draw_rect(Rect2(Vector2(2, 2), size - Vector2(5, 6)), Color(StationUi.AMBER, 0.09))
		for x: float in [5.0, size.x - 7.0]:
			draw_rect(Rect2(x, size.y / 2 - 7, 2, 14), StationUi.AMBER)
	elif not item_id.is_empty() and item_id == screen.selected_item and rank_badge.text.is_empty():
		# An upgraded item's rank already occupies this corner.
		draw_colored_polygon(PackedVector2Array([Vector2(2, 2), Vector2(14, 2), Vector2(2, 14)]), StationUi.AMBER)


static func tile_style(state: String) -> StyleBoxFlat:
	var key := "tile:" + state
	if not StationUi.cached.has(key):
		var fill: Color = {"empty": Color(StationUi.DEEP, 0.75), "filled": Color("111a20"), "hover": Color("1f1e1a"), "selected": Color("2e2216")}[state]
		var edge: Color = {"empty": Color(StationUi.LINE, 0.7), "filled": StationUi.LINE.lightened(0.12)}.get(state, StationUi.AMBER)
		var value := StationUi.chamfer(fill, edge, 0, 8)
		if state in ["hover", "selected"]:
			value.border_width_bottom = 2
		StationUi.cached[key] = value
	return StationUi.cached[key]


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.shift_pressed and slot.is_empty() and not item_id.is_empty():
		screen.quick_equip(item_id)
		accept_event()


func _get_tooltip(_at: Vector2) -> String:
	if screen.fitting_locked:
		return tooltip_text.replace(" / Shift-click to equip", "").replace(" Drag compatible equipment here.", "")
	return tooltip_text


func _get_drag_data(_position: Vector2) -> Variant:
	if item_id.is_empty() or screen.previewing_inactive() or not StationUi.blocker(screen.sector, true).is_empty():
		return null
	screen.select_item(item_id)
	var preview := TextureRect.new()
	preview.texture = artwork.texture
	preview.material = artwork.material
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.custom_minimum_size = Vector2(72, 72)
	set_drag_preview(preview)
	return {"equipment_item": item_id, "screen": screen}


func _can_drop_data(_position: Vector2, data: Variant) -> bool:
	return screen.can_drop(data, slot)


func _drop_data(_position: Vector2, data: Variant) -> void:
	screen.drop_item(data, slot)
