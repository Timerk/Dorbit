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
var last_selected := false
var picker := false
# Values last applied; theme overrides notify even when unchanged, so skip equal states.
var shown: Array = []
var font_size := 0
var font_color := Color.TRANSPARENT
var folded := false
var binding_only := false


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	toggle_mode = true
	# Flight tiles share the HUD glass: translucent graphite with a chamfered corner.
	selected_style = StationUi.chamfer(Color(0.09, 0.17, 0.23, 0.9), FlightHud.AMBER, 0, 6)
	selected_style.shadow_color = Color(FlightHud.AMBER, 0.25)
	selected_style.shadow_size = 4
	normal_style = StationUi.chamfer(Color(0.035, 0.052, 0.066, 0.84), FlightHud.LINE, 0, 6)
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
	key_label = StationUi.text(header, "", 12, FlightHud.MUTED)
	key_label.add_theme_color_override("font_outline_color", FlightHud.DAMAGE_OUTLINE)
	key_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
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
	var idle := slot >= 0 and not bar.slot_editing and not bar.sector.hud.layout.editing
	var resting := idle and not bar.config.vertical and not is_hovered()
	var focused := resting and bar.combat_strip
	var compact := slot >= 0 and (size.y < 80 or narrow or focused)
	var active: bool = state.get("active", false)
	var selected: bool = active or (bar.slot_editing and slot >= 0 and slot == bar.selected_slot)
	var locked: bool = not bar.slot_editing and (bar.sector.hud.layout.editing or not state.get("available", true))
	var count: String = state.get("compact", state.get("count", "")).replace("\n", " ") if compact else state.get("count", "")
	var depleted: bool = slot >= 0 and not bar.slot_editing and state.get("depleted", false)
	var fold := focused or (resting and (locked or depleted))
	# Keep the selected item, partial stacks, cooldowns and server replies.
	# An unused binding still occupies its usual spot and expands on hover.
	var inactive := locked and not action_id.begins_with("extra:")
	var key_only: bool = fold and not selected and (inactive or (focused and state.get("empty", false)))
	var floating_key := key_only and bar.open_bindings
	var next := [shortcut, state.get("name", "Empty"), state.get("icon"), count, compact, state.get("color", FlightHud.INK), active, locked, selected, depleted, idle, fold, key_only, size.y, floating_key, narrow]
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
	if shown.is_empty() or shown[-2] != floating_key:
		key_label.add_theme_constant_override("outline_size", 4 if floating_key else 0)
	if shown.is_empty() or shown.back() != narrow:
		rows.offset_left = 2 if narrow else 4
		rows.offset_right = -rows.offset_left
		header.add_theme_constant_override("separation", 1 if narrow else 4)
	if shown.is_empty() or shown.back() != narrow or folded != fold or binding_only != key_only:
		title.add_theme_font_size_override("font_size", 10 if narrow else (15 if fold else 12))
		key_label.add_theme_font_size_override("font_size", 16 if key_only else (14 if fold and not narrow else 12))
	shown = next
	# Collapse the contents into the shared rail. Keep the whole button
	# available to hover, inspect or select in its original position.
	var rail_height := AmmoBar.BINDING_HEIGHT if key_only else AmmoBar.RAIL_HEIGHT
	var top := size.y - rail_height + 2 if fold else 2.0
	# Firing and cooldown ticks change the labels, not the shared chrome.
	if folded != fold or binding_only != key_only or (fold and (last_selected != selected or rows.offset_top != top)):
		folded = fold
		binding_only = key_only
		rows.offset_top = top
		art.visible = not folded
		title.visible = not key_only
		amount.visible = not key_only
		header.alignment = BoxContainer.ALIGNMENT_CENTER if key_only else BoxContainer.ALIGNMENT_BEGIN
		title.self_modulate = Color("acbfce") if folded and not selected else Color.WHITE
		bar.queue_redraw()
	self_modulate.a = 0.0 if folded else 1.0
	if idle and not folded and (locked or depleted):
		self_modulate.a = 0.64 if depleted else 0.39
	key_label.text = shortcut
	title.text = next[1]
	art.texture = next[2]
	art.self_modulate = Color(1, 1, 1, 0.4) if depleted else Color.WHITE
	amount.text = next[3]
	var pixels := 13 if not compact or (focused and not narrow and not state.has("compact")) else 11
	if focused and not narrow and not state.has("compact") and count.length() <= 6:
		pixels = 15
	if font_size != pixels:
		font_size = pixels
		amount.add_theme_font_size_override("font_size", font_size)
	if font_color != next[5]:
		font_color = next[5]
		amount.add_theme_color_override("font_color", font_color)
	set_pressed_no_signal(active)
	disabled = locked
	if selected != last_selected:
		last_selected = selected
		for style_name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(style_name, selected_style if selected else normal_style)
		if picker and not selected:
			add_theme_stylebox_override("hover", EquipmentTile.tile_style("hover"))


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
