class_name PlayerTradeMenu
extends PanelContainer
## Modal trade review using private server offers. Editing is local until Update
## offer is pressed; confirmation is disabled while those edits are unsent.
## A confirmation consents only to the token and version displayed when its
## press began. Any later offer change cancels the press and needs a new one.

var sector: Sector
var shade: ColorRect
var partner: Label
var pilots: OptionButton
var invite_button: Button
var refresh_button: Button
var columns: HBoxContainer
var own_items: VBoxContainer
var other_items: VBoxContainer
var credits: SpinBox
var other_credits: Label
var own_status: Label
var other_status: Label
var own_total: Label
var other_total: Label
var rules: Label
var status: Label
var update_button: Button
var confirm_button: Button
var selected: Dictionary = {}
var last_state: Dictionary = {}
var last_candidates: Array = []
var last_revision := -1
var dirty := false
var rebuilding := false
# Trade token and version shown when the current confirmation press started.
var armed: Dictionary = {}


func _ready() -> void:
	# The Hangar attaches the input blocker before this panel so it stays behind
	# the controls for both drawing and input, without deferred orphan nodes.
	visibility_changed.connect(func(): shade.visible = visible)
	StationUi.frame(self, Vector2(1024, 688))
	get_viewport().size_changed.connect(fit_window)
	var rows := StationUi.rows(self, 18)
	var header := StationUi.header(rows, "PLAYER TRADE", "OUTPOST 01", 32)
	partner = StationUi.text(StationUi.header_row(header), "Choose a pilot.", 21)
	partner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	partner.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var selection := HBoxContainer.new()
	rows.add_child(selection)
	pilots = OptionButton.new()
	pilots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection.add_child(pilots)
	invite_button = StationUi.button(selection, "INVITE", invite)
	refresh_button = StationUi.button(selection, "REFRESH PILOTS", func(): sector.session.combat.request_trade("snapshot"))
	StationUi.primary(invite_button)
	columns = HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 16)
	rows.add_child(columns)
	for own: bool in [true, false]:
		var card := StationUi.card(columns)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_stretch_ratio = 1.0
		var content := StationUi.rows(card, 16)
		var heading := HBoxContainer.new()
		content.add_child(heading)
		var title := StationUi.heading(heading, "YOUR OFFER" if own else "THEIR OFFER", 20)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var confirmation := UiKit.chip(heading, "Reviewing", Color.WHITE)
		if own:
			credits = SpinBox.new()
			credits.min_value = 0
			credits.max_value = PilotStore.MAX_CREDITS
			credits.step = 1
			credits.suffix = " CR"
			credits.get_line_edit().select_all_on_focus = true
			content.add_child(credits)
			credits.value_changed.connect(func(_value: float): mark_dirty())
			StationUi.text(content, "Select up to %d stored items." % PlayerTrading.MAX_ITEMS, 15, StationUi.MUTED)
		else:
			other_credits = UiKit.stat(content, "Credits", "0 CR", StationUi.AMBER, 22)
			other_credits.get_parent().custom_minimum_size.y = 40
			StationUi.text(content, "Review every item before confirming.", 15, StationUi.MUTED)
		var scroll := ScrollContainer.new()
		scroll.follow_focus = true
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content.add_child(scroll)
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 6)
		scroll.add_child(list)
		var total := UiKit.section(content, "Total")
		if own:
			own_total = total
			own_items = list
			own_status = confirmation
		else:
			other_total = total
			other_items = list
			other_status = confirmation
	rules = StationUi.text(rows, "Both pilots must confirm. Updating either offer clears both confirmations.", 16, StationUi.MUTED)
	status = StationUi.text(rows, "", 16, StationUi.AMBER)
	var buttons := HBoxContainer.new()
	rows.add_child(buttons)
	StationUi.button(buttons, "CANCEL / CLOSE", close)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	update_button = StationUi.button(buttons, "UPDATE OFFER", update_offer)
	confirm_button = StationUi.button(buttons, "CONFIRM TRADE", confirm)
	StationUi.primary(confirm_button)
	# Mouse presses and focused ui_accept both begin with button_down.
	confirm_button.button_down.connect(arm_confirmation)
	fit_window()
	hide()
	shade.hide()


func fit_window() -> void:
	StationUi.centered(self, Vector2(1024, 688 if columns.visible else 230))


func open() -> void:
	if not StationUi.blocker(sector).is_empty(): return
	last_revision = -1
	dirty = false
	show()
	fit_window()
	sector.session.combat.request_trade("snapshot")
	refresh()
	if confirm_button.visible: confirm_button.grab_focus()
	else: pilots.grab_focus()


func close() -> void:
	sector.session.combat.close_trade()
	hide()


func _input(event: InputEvent) -> void:
	if not visible: return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		# Keep Tab navigation inside the modal instead of reaching Hangar actions.
		var controls: Array[Control] = []
		for control: Control in find_children("*", "Control", true, false):
			if control.focus_mode != Control.FOCUS_ALL or not control.is_visible_in_tree(): continue
			if control is BaseButton and control.disabled: continue
			if control is LineEdit and not control.editable: continue
			controls.append(control)
		if not controls.is_empty():
			var index := controls.find(get_viewport().gui_get_focus_owner())
			index = posmod(index + (-1 if event.is_action_pressed("ui_focus_prev") else 1), controls.size())
			controls[index].grab_focus()
		get_viewport().set_input_as_handled()


func mark_dirty() -> void:
	if not rebuilding: dirty = true


func invite() -> void:
	if pilots.selected >= 0:
		sector.session.combat.request_trade("invite", {"peer": pilots.get_item_id(pilots.selected)})


func update_offer() -> void:
	credits.apply()
	dirty = false
	sector.session.combat.request_trade("offer", {"items": selected.keys(), "credits": int(credits.value)})


func arm_confirmation() -> void:
	armed = {"token": last_state.get("token", ""), "version": int(last_state.get("version", -1))}


func confirm() -> void:
	# A typed SpinBox value may not have lost focus when the button is pressed.
	credits.apply()
	var reviewed := armed
	armed = {}
	if dirty: return
	var combat := sector.session.combat
	var state := combat.trade_state
	# Never let a release accept terms that arrived after the press began. The
	# server also rejects the reviewed version once either offer has changed.
	if (reviewed.is_empty() or reviewed["token"] != state.get("token", "") or reviewed["token"] != last_state.get("token", "")
			or reviewed["version"] != int(state.get("version", -1)) or reviewed["version"] != int(last_state.get("version", -1))):
		combat.trade_message = "Offer changed. Review both offers, then confirm again."
		return
	combat.request_trade("join" if not state.get("joined", false) else "confirm", {}, reviewed)


func clear_rows(list: VBoxContainer) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()


func item_text(item: Dictionary) -> String:
	var text := Equipment.Engineering.label(item)
	if item.has("enabled"):
		text += " / " + ("Auto on" if item["enabled"] else "Auto off")
	if item.has("ammo_type"): text += " / " + Ammunition.TYPES[item["ammo_type"]]["name"]
	return text


# Both sides use the same tier treatment and the catalog price of the base item.
func offer_item(parent: Control, item: Dictionary) -> void:
	var model: String = item["model"]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	if parent is CheckButton:
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 6
		row.offset_right = -54
		row.minimum_size_changed.connect(func(): parent.custom_minimum_size.y = row.get_combined_minimum_size().y + 6)
	var picture := TextureRect.new()
	picture.custom_minimum_size = Vector2(56, 50)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(picture)
	StationUi.show_art(picture, model, false)
	var level := StationUi.tier(model)
	picture.draw.connect(func(): EquipmentTile.draw_pips(picture, level, Vector2(picture.size.x - 4, 2)))
	var details := VBoxContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.alignment = BoxContainer.ALIGNMENT_CENTER
	details.add_theme_constant_override("separation", 0)
	row.add_child(details)
	StationUi.text(details, item_text(item), 17).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var price: int = Equipment.MODELS[model]["price"]
	if price > 0:
		StationUi.text(details, "Shop value  " + UiKit.credits(price), 15, StationUi.MUTED).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent is CheckButton:
		parent.tooltip_text = ShipEquipment.EngineeringPanel.bonus(item)
	else:
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.tooltip_text = ShipEquipment.EngineeringPanel.bonus(item)


func refresh() -> void:
	var combat := sector.session.combat
	var state := combat.trade_state
	var active := not state.is_empty()
	var joined: bool = state.get("joined", false)
	var revision := int(combat.inventory.get("revision", -1))
	if not is_same(last_candidates, combat.trade_candidates):
		var chosen := pilots.get_selected_id() if pilots.selected >= 0 else -1
		pilots.clear()
		for pilot: Dictionary in combat.trade_candidates:
			pilots.add_item(pilot["name"], pilot["peer"])
			if pilot["peer"] == chosen: pilots.select(pilots.item_count - 1)
		if pilots.item_count == 0: pilots.text = "Trading needs another pilot. Offline play has only yours." if sector.session.local else "No available pilots. Refresh to check again."
		last_candidates = combat.trade_candidates
	var changed := not is_same(last_state, state) or revision != last_revision
	if changed:
		rebuilding = true
		if not armed.is_empty() and (armed["token"] != state.get("token", "") or armed["version"] != int(state.get("version", -1))):
			# Disabling a pressed button discards its press, so the release that
			# follows cannot send confirmation. Refresh re-enables it below.
			armed = {}
			confirm_button.disabled = true
		if state.get("token", "") != last_state.get("token", "") or revision != last_revision:
			dirty = false
		if not dirty:
			selected.clear()
			for id: String in state.get("own", {}).get("items", []): selected[id] = true
			credits.set_value_no_signal(state.get("own", {}).get("credits", 0))
		clear_rows(own_items)
		for id: String in combat.inventory.get("items", {}):
			var item: Dictionary = combat.inventory["items"][id]
			if not item["ship"].is_empty(): continue
			var check := CheckButton.new()
			check.accessibility_name = item_text(item)
			check.custom_minimum_size.y = 56
			offer_item(check, item)
			check.button_pressed = selected.has(id)
			check.toggled.connect(func(on: bool):
				if on: selected[id] = true
				else: selected.erase(id)
				mark_dirty())
			own_items.add_child(check)
		if own_items.get_child_count() == 0:
			UiKit.empty(own_items, "No stored equipment", "Remove fitted items in the Hangar first.")
		clear_rows(other_items)
		for item: Dictionary in state.get("other", {}).get("items", []):
			offer_item(other_items, item)
		if other_items.get_child_count() == 0:
			UiKit.empty(other_items, "No items offered", "Check the credit offer above.")
		other_credits.text = UiKit.credits(state.get("other", {}).get("credits", 0))
		other_total.text = offer_total(state.get("other", {}).get("items", []).size(), state.get("other", {}).get("credits", 0))
		last_state = state
		last_revision = revision
		rebuilding = false
	partner.text = "Trading with %s" % state["partner"] if active else "Choose a pilot."
	pilots.get_parent().visible = not active
	columns.visible = active
	rules.visible = active
	own_total.text = offer_total(selected.size(), int(credits.value))
	var waiting := combat.trade_pending or combat.station_pending
	var blocked := StationUi.blocker(sector)
	invite_button.disabled = waiting or pilots.item_count == 0 or not blocked.is_empty()
	refresh_button.disabled = waiting
	credits.editable = joined and not waiting and not state.get("confirmed", false)
	for child in own_items.get_children():
		if child is CheckButton: child.disabled = not joined or waiting or state.get("confirmed", false)
	update_button.visible = joined
	update_button.disabled = waiting or not dirty or selected.size() > PlayerTrading.MAX_ITEMS or not blocked.is_empty()
	confirm_button.visible = active and (joined or not state["inviter"])
	confirm_button.text = "ACCEPT INVITATION" if not joined else "CONFIRM TRADE"
	confirm_button.disabled = waiting or dirty or state.get("confirmed", false) or not blocked.is_empty()
	own_status.text = "UNSENT" if dirty else ("CONFIRMED" if state.get("confirmed", false) else "UNCONFIRMED")
	other_status.text = "CONFIRMED" if state.get("other_confirmed", false) else "UNCONFIRMED"
	own_status.modulate = StationUi.AMBER if dirty else (FlightHud.GREEN if state.get("confirmed", false) else StationUi.MUTED)
	other_status.modulate = FlightHud.GREEN if state.get("other_confirmed", false) else StationUi.MUTED
	var hint := "Update your offer to send these changes." if dirty else ("Waiting for invitation acceptance." if active and not joined and state["inviter"] else "")
	update_button.tooltip_text = "Change the credits or stored items to update your offer." if not dirty else hint
	if state.get("confirmed", false): hint = "Waiting for the other pilot. Cancel to withdraw your confirmation."
	if selected.size() > PlayerTrading.MAX_ITEMS: hint = "Select at most %d items." % PlayerTrading.MAX_ITEMS
	status.text = blocked if not blocked.is_empty() else (combat.trade_message if not combat.trade_message.is_empty() else hint)
	status.visible = not status.text.is_empty()
	confirm_button.tooltip_text = status.text if confirm_button.disabled else ""


func offer_total(count: int, amount: int) -> String:
	return "%s   /   %s" % [StationUi.count(count, "item").to_upper(), UiKit.credits(amount)]


func _process(_delta: float) -> void:
	if not visible: return
	if not sector.session.active or not sector.equipment_menu.visible:
		close()
		return
	refresh()
	fit_window()
