class_name QuickslotTile
extends Button
## Drag payloads are accepted only by their own bar, in slot-edit mode.

var bar: AmmoBar
var slot := -1
var action_id := ""
var key_label: Label
var title: Label
var header: HBoxContainer
var rows: VBoxContainer
var art: TextureRect
var amount: Label
var selected_style: StyleBoxFlat
var normal_style: StyleBoxFlat
## Unassigned flight slots recede so the usable ones read first.
var empty_style: StyleBoxFlat
var last_look := ""
var picker := false
# Values last applied; theme overrides notify even when unchanged, so skip equal states.
var shown: Array = []
var font_size := 0
var font_color := Color.TRANSPARENT


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	toggle_mode = true
	# Flight keys: individually chamfered dark glass with a slim metal edge.
	# The active key warms to amber with a lit top edge and a soft glow.
	selected_style = StationUi.chamfer(Color(0.15, 0.085, 0.03, 0.9), FlightHud.AMBER, 9, 9)
	selected_style.set_border_width_all(2)
	selected_style.border_width_top = 3
	selected_style.shadow_color = Color(FlightHud.AMBER, 0.3)
	selected_style.shadow_size = 7
	normal_style = StationUi.chamfer(Color(0.016, 0.028, 0.038, 0.8), Color(0.5, 0.58, 0.63, 0.55), 9, 9)
	normal_style.set_border_width_all(1)
	empty_style = StationUi.chamfer(Color(0.016, 0.028, 0.038, 0.36), Color(0.5, 0.58, 0.63, 0.22), 9, 9)
	empty_style.set_border_width_all(1)
	if picker:
		# Picker entries use the station item tiles; the flight bar keeps its HUD style.
		selected_style = EquipmentTile.tile_style("selected")
		normal_style = EquipmentTile.tile_style("filled")
	for style_name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		add_theme_stylebox_override(style_name, normal_style)
	if picker:
		add_theme_stylebox_override("hover", EquipmentTile.tile_style("hover"))
	rows = VBoxContainer.new()
	add_child(rows)
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rows.offset_left = 4
	rows.offset_right = -4
	rows.offset_top = 2
	rows.offset_bottom = -2
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 0)
	header = HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(header)
	header.add_theme_constant_override("separation", 4)
	# The key takes only its own width; the title fills the rest and trims with an ellipsis.
	key_label = StationUi.text(header, "", 13, FlightHud.INK)
	key_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if not picker and FlightHud.italic_digits != null:
		# Slanted key numbers, as on the speed figure.
		key_label.add_theme_font_override("font", FlightHud.italic_digits)
	title = StationUi.text(header, "", 12)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Only the title clips: a clipped label has no minimum width, so the key would collapse to nothing.
	key_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.clip_text = true
	art = TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(art)
	amount = StationUi.text(rows, "", 13)
	amount.autowrap_mode = TextServer.AUTOWRAP_OFF
	amount.clip_text = true
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pressed.connect(func():
		if bar.slot_editing:
			if bar.state_for(action_id).get("edit_toggle", false) and not (slot >= 0 and Input.is_key_pressed(KEY_SHIFT)):
				bar.selected_slot = -1
				bar.activate(action_id)
			elif slot >= 0:
				bar.select_slot(slot)
			elif bar.selected_slot >= 0:
				bar.assign_selected(action_id)
			else:
				bar.activate(action_id)
		else:
			bar.activate(action_id))


func refresh(state: Dictionary, shortcut: String) -> void:
	var narrow := slot >= 0 and size.x < 60
	var compact := slot >= 0 and (size.y < 80 or narrow)
	var active: bool = state.get("active", false)
	var selected: bool = active or (bar.slot_editing and slot >= 0 and slot == bar.selected_slot)
	var locked: bool = not bar.slot_editing and (bar.sector.hud.layout.editing or not state.get("available", true))
	var count: String = state.get("compact", state.get("count", "")).replace("\n", " ") if compact else state.get("count", "")
	var depleted: bool = slot >= 0 and not bar.slot_editing and state.get("depleted", false)
	var next := [shortcut, state.get("name", "Empty"), state.get("icon"), count, compact, state.get("color", FlightHud.INK), active, locked, selected, depleted, narrow]
	if narrow:
		next[1] = state.get("short_name", next[1])
		next[3] = state.get("short_count", count)
	if slot >= 0 and not bar.slot_editing:
		if action_id.is_empty():
			next[1] = "—"
		elif action_id in ["rocket:launcher", "rocket:unload"] and not state.get("available", true):
			next[3] = ""
			next[5] = FlightHud.MUTED
	# Clicks toggle the button itself, so its pressed state is checked separately.
	if next == shown and button_pressed == active:
		return
	if shown.is_empty() or shown.back() != narrow:
		rows.offset_left = 2 if narrow else 4
		rows.offset_right = -rows.offset_left
		header.add_theme_constant_override("separation", 1 if narrow else 4)
		title.add_theme_font_size_override("font_size", 10 if narrow else 12)
	shown = next
	if key_label.text != shortcut and not picker and FlightHud.italic_digits != null:
		# The slant suits digits; button names such as LB read better upright.
		key_label.add_theme_font_override("font", StationUi.BOLD if GamepadInput.active else FlightHud.italic_digits)
	key_label.text = shortcut
	title.text = next[1]
	art.texture = next[2]
	art.self_modulate = Color(1, 1, 1, 0.4) if depleted else Color.WHITE
	amount.text = next[3]
	if font_size != (11 if compact else 13):
		font_size = 11 if compact else 13
		amount.add_theme_font_size_override("font_size", font_size)
	if font_color != next[5]:
		font_color = next[5]
		amount.add_theme_color_override("font_color", font_color)
	set_pressed_no_signal(active)
	disabled = locked
	var look := "selected" if selected else ("empty" if empty_slot() else "normal")
	if look != last_look:
		last_look = look
		var style: StyleBoxFlat = {"selected": selected_style, "empty": empty_style, "normal": normal_style}[look]
		for style_name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(style_name, style)
		if picker and not selected:
			add_theme_stylebox_override("hover", EquipmentTile.tile_style("hover"))


func empty_slot() -> bool:
	return not picker and slot >= 0 and action_id.is_empty() and not bar.slot_editing


# Built when Godot shows the tooltip instead of on every refresh.
func _get_tooltip(_at_position: Vector2) -> String:
	if action_id.is_empty() and not bar.slot_editing:
		return ""
	var state := bar.state_for(action_id, true)
	var shortcut := key_label.text
	var edit_toggle: bool = state.get("edit_toggle", false)
	var text: String = state.get("tooltip", "Empty slot")
	if not shortcut.is_empty() and not edit_toggle and not bar.slot_editing and state.get("available", true):
		text += "\nPress %s or click." % shortcut
	if bar.slot_editing:
		text += "\nDrag to assign or swap. Shift-click a slot to select it." if edit_toggle else "\nDrag to assign or swap. Click a slot, then an item to assign."
	return text


func _get_drag_data(_position: Vector2) -> Variant:
	if not bar.slot_editing or action_id.is_empty():
		return null
	var preview := make_drag_preview()
	# Previews are drawn outside the HUD layer; match its scale.
	preview.scale = Vector2.ONE * bar.sector.hud.ui_scale
	set_drag_preview(preview)
	return {"bar": bar, "slot": slot, "action": action_id}


func make_drag_preview() -> Control:
	# Copy the displayed contents, without the live tile's script or callbacks.
	var preview := Control.new()
	preview.name = "QuickslotDragPreview"
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.z_as_relative = false
	preview.z_index = 100 # Above the category picker and HUD instruments.
	var tile := Button.new()
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.focus_mode = Control.FOCUS_NONE
	tile.size = size
	tile.scale = get_global_transform().get_scale()
	tile.position = -tile.size * tile.scale * 0.5
	for style_name: String in ["normal", "hover", "pressed", "disabled"]:
		tile.add_theme_stylebox_override(style_name, get_theme_stylebox("normal"))
	preview.add_child(tile)
	tile.add_child(get_child(0).duplicate())
	return preview


func _can_drop_data(_position: Vector2, data: Variant) -> bool:
	return bar.slot_editing and slot >= 0 and data is Dictionary and data.get("bar") == bar and Quickslots.valid_id(data.get("action"))


func _drop_data(_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(_position, data):
		return
	if data.get("slot", -1) >= 0:
		bar.config.swap(data["slot"], slot)
	else:
		bar.config.assign(slot, data["action"])
