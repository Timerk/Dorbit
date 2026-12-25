class_name SkylabMenu
extends PanelContainer
## Server snapshots drive every value; local time animates countdowns only.

class OreAmount extends LineEdit:
	var value: float:
		get: return float(text.to_int()) if valid_amount() else 0.0
		set(amount): text = str(int(amount))
	func valid_amount() -> bool:
		return text.is_valid_int() and text.to_int() >= 0 and text.to_int() <= Skylab.LIMIT
	func apply() -> void:
		if not valid_amount(): text = "0"

## Keep the plate footprint independent of live state and upgrade countdowns.
class ModulePlate extends Button:
	var level: Label
	var status: Label
	var progress: UiKit.Meter
	var transport := false
	var covered := false
	var fade: Tween

	func _init(id: String) -> void:
		transport = id == "transport"
		toggle_mode = true
		custom_minimum_size = Vector2(214, 56)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var active := state != "normal"
			var surface := StationUi.chamfer(Color("251e16f5") if active else Color("091218ed"), StationUi.AMBER if active else Color("465965"), 0, 8)
			surface.border_width_left = 3 if active else 1
			add_theme_stylebox_override(state, surface)
		StationUi.inspection_cursor(self)
		var rows := VBoxContainer.new()
		rows.mouse_filter = MOUSE_FILTER_IGNORE
		rows.add_theme_constant_override("separation", 0)
		add_child(rows)
		rows.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		rows.offset_left = 12
		rows.offset_top = 5
		rows.offset_right = -12
		var title := StationUi.text(rows, Skylab.MODULES[id], 18)
		if id in Skylab.OUTPUT:
			title.add_theme_color_override("font_color", CargoResources.TYPES[Skylab.OUTPUT[id]]["color"])
		title.add_theme_font_override("font", StationUi.BOLD)
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		var line := HBoxContainer.new()
		line.mouse_filter = MOUSE_FILTER_IGNORE
		rows.add_child(line)
		level = StationUi.text(line, "", 15, StationUi.MUTED)
		level.autowrap_mode = TextServer.AUTOWRAP_OFF
		level.size_flags_horizontal = SIZE_EXPAND_FILL
		status = StationUi.heading(line, "", 14)
		status.add_theme_font_override("font", StationUi.tracked(true, 1))
		progress = UiKit.meter(rows, StationUi.AMBER, 3)
		accessibility_name = Skylab.MODULES[id]

	## Keep the plate and its leader in sync, including quick tab changes.
	func set_covered(value: bool, preview: SkylabPreview, id: String) -> void:
		if covered == value:
			return
		covered = value
		mouse_filter = MOUSE_FILTER_IGNORE if covered else MOUSE_FILTER_STOP
		focus_mode = FOCUS_NONE if covered else FOCUS_ALL
		fade = MenuMotion.stop(fade)
		var start := modulate.a
		MenuMotion.finish_fade(self)
		var finish := 0.0 if covered else 1.0
		fade = MenuMotion.tween(self)
		if fade == null:
			set_opacity(finish, preview, id)
		else:
			set_opacity(start, preview, id)
			fade.tween_method(set_opacity.bind(preview, id), start, finish, MenuMotion.CARD_FADE)

	func set_opacity(alpha: float, preview: SkylabPreview, id: String) -> void:
		visible = not covered or alpha > 0
		modulate.a = alpha
		preview.leader_alpha[id] = alpha
		preview.queue_redraw()

	func refresh(module: Dictionary, at: int, shipping: bool) -> void:
		var job: Variant = module["upgrade"]
		var state := "RUNNING"
		var tint := FlightHud.GREEN
		progress.visible = job != null
		if job != null:
			state = "UPGRADING"
			tint = StationUi.AMBER
			progress.share = float(at - job["startedAt"]) / (job["finishesAt"] - job["startedAt"])
		elif module["state"] in ["disabled", "unbuilt"]:
			state = "UNBUILT" if module["level"] == 0 else "IDLE"
			tint = StationUi.MUTED
		elif not module["blockers"].is_empty():
			state = "BLOCKED"
			tint = FlightHud.RED
		elif transport:
			state = "IN FLIGHT" if shipping else "IDLE"
			tint = FlightHud.GREEN if shipping else StationUi.MUTED
		if status.text != state or status.get_theme_color("font_color") != tint:
			status.text = state
			status.add_theme_color_override("font_color", tint)
		var target := " → %d" % job["targetLevel"] if job != null else ""
		level.text = "Lv %d%s  ·  %s P" % [module["level"], target, UiKit.number(module["power"])]
		accessibility_description = level.text + " " + state
		tooltip_text = "Completed level, instantaneous power and productivity. Select the label or station module for details.\nProductivity  %.0f%%" % module["productivity"]


var sector: Sector
var art: SkylabPreview
var canvas: Control
var ore_strip: HBoxContainer
var ore_labels: Dictionary = {}
var buttons: Dictionary[String, ModulePlate] = {}
var stock_bars: Dictionary = {}
var detail: PanelContainer
var tabs: TabContainer
var selected := "basic"
var snapshot: Dictionary = {}
var received_at := 0
var refresh_clock := 0.0
var last_snapshot: Dictionary = {}
var last_second := -1
var power_label: Label
var status: Label
var detail_title: Label
var info: Label
var info_rows: VBoxContainer
var overview: GridContainer
var overview_values: Dictionary = {}
var flow: VBoxContainer
var flow_cards: Dictionary = {}
var comparison: Label
var inspect_upgrade: Button
var stock_meters: Dictionary[String, UiKit.Meter] = {}
var next_output: Label
var cargo_meter: UiKit.Meter
var cargo_amount: Label
var transport_duration: Label
var transport_stock: Dictionary[String, Label] = {}
var fee: Label
var cancel_note: Label
var upgrade_info: Label
var upgrade_grid: GridContainer
var upgrade_values: Dictionary = {}
var progress: ProgressBar
var enable: Button
var module_level: Label
var module_power: Label
var module_productivity: Label
var build: Button
var instant: Button
var finish: Button
var cancel: Button
var basic_link: Button
var robot_info: Label
var robot_summary: Label
var robot_amount: SpinBox
var credit_robot: Button
var advanced_robot: Button
var transport_info: Label
var transport_rows: VBoxContainer
var amounts: Dictionary = {}
var send: Button
var instant_send: Button
var finish_send: Button
var cancel_dialog: ConfirmationDialog
var preview_max: Button
var preview_reset: Button
var reset_dialog: ConfirmationDialog
var forecast: SkylabForecastPanel
var forecast_button: Button
var station: Control


func _ready() -> void:
	StationUi.frame(self, Vector2(1150, 790))
	var rows := StationUi.rows(self, 0)
	station = rows.get_parent()
	rows.add_theme_constant_override("separation", 0)
	ore_strip = HBoxContainer.new()
	ore_strip.add_theme_constant_override("separation", 4)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 16)
	inset.add_theme_constant_override("margin_right", 16)
	inset.add_theme_constant_override("margin_top", 16)
	rows.add_child(inset)
	inset.add_child(ore_strip)
	for resource: String in Skylab.RESOURCES:
		var cell := StationUi.card(ore_strip)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var content := StationUi.rows(cell, 7)
		content.add_theme_constant_override("separation", 3)
		var header := HBoxContainer.new()
		content.add_child(header)
		mineral(header, resource, Vector2(34, 34))
		var name_label := StationUi.text(header, CargoResources.TYPES[resource]["name"], 18, CargoResources.TYPES[resource]["color"])
		name_label.add_theme_font_override("font", StationUi.BOLD)
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		ore_labels[resource] = StationUi.text(content, "", 16, FlightHud.INK)
		ore_labels[resource].autowrap_mode = TextServer.AUTOWRAP_OFF
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = 6
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := StyleBoxFlat.new()
		fill.bg_color = CargoResources.TYPES[resource]["color"]
		bar.add_theme_stylebox_override("fill", fill)
		content.add_child(bar)
		stock_bars[resource] = bar
	canvas = Control.new()
	canvas.custom_minimum_size = Vector2(1100, 625)
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(canvas)
	art = SkylabPreview.new()
	canvas.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var chosen := art.module_at(event.position)
			if not chosen.is_empty(): select_module(chosen))
	for id: String in Skylab.MODULES:
		var button := ModulePlate.new(id)
		button.pressed.connect(func(): select_module(id))
		canvas.add_child(button)
		buttons[id] = button
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 16)
	rows.add_child(footer)
	power_label = StationUi.text(footer, "", 16, StationUi.AMBER)
	power_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	status = StationUi.text(footer, "", 15, StationUi.MUTED)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forecast_button = StationUi.button(footer, "24H FORECAST", show_forecast)
	forecast_button.custom_minimum_size.x = 178
	forecast_button.disabled = true
	preview_max = StationUi.button(footer, "Preview: Max Foundry", func(): sector.session.combat.request_lab("test_skylab_max"))
	preview_max.tooltip_text = "Sets every module to its final level and fills storage on an authorized preview server."
	preview_reset = StationUi.button(footer, "Preview: Reset Foundry", func(): reset_dialog.popup_centered())
	preview_reset.tooltip_text = "Returns every module and stock to the starting values on an authorized preview server."
	StationUi.button(footer, "REFRESH", func(): sector.session.combat.request_lab())
	build_detail()
	detail.hidden.connect(layout)
	forecast = SkylabForecastPanel.new()
	add_child(forecast)
	forecast.back.connect(func():
		forecast.hide()
		station.show()
		forecast_button.grab_focus())
	cancel_dialog = ConfirmationDialog.new()
	cancel_dialog.title = "Cancel upgrade?"
	cancel_dialog.dialog_text = "Paid credits and raw ore are forfeited. The completed level is kept."
	cancel_dialog.confirmed.connect(func(): command("cancel"))
	add_child(cancel_dialog)
	reset_dialog = ConfirmationDialog.new()
	reset_dialog.title = "Reset Foundry?"
	reset_dialog.dialog_text = "Every module, stock and robot returns to the starting values. A shipment in flight still arrives."
	reset_dialog.confirmed.connect(func(): sector.session.combat.request_lab("test_skylab_reset"))
	add_child(reset_dialog)
	hide()


func mineral(parent: Node, resource: String, dimensions := Vector2(28, 28)) -> void:
	var image := TextureRect.new()
	image.texture = load("res://assets/ui/resources/%s.png" % resource)
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = dimensions
	parent.add_child(image)


func page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	tabs.add_child(scroll)
	tabs.set_tab_title(scroll.get_index(), title.to_upper())
	var rows := StationUi.rows(scroll, 8)
	(rows.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	return rows


func grid(parent: Node, columns: int) -> GridContainer:
	var value := GridContainer.new()
	value.columns = columns
	value.add_theme_constant_override("h_separation", 14)
	value.add_theme_constant_override("v_separation", 6)
	parent.add_child(value)
	return value


func cell(parent: Node, text: String, color := StationUi.MUTED) -> Label:
	var label := StationUi.text(parent, text, 17, color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	return label


func build_detail() -> void:
	detail = PanelContainer.new()
	StationUi.frame(detail, Vector2(540, 610))
	canvas.add_child(detail)
	var rows := StationUi.rows(detail, 6)
	var heading := HBoxContainer.new()
	rows.add_child(heading)
	detail_title = StationUi.text(heading, "", 28)
	detail_title.add_theme_font_override("font", StationUi.BOLD)
	detail_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	StationUi.button(heading, "CLOSE", func(): detail.hide(); buttons[selected].grab_focus())
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(tabs)
	info_rows = page("Info")
	comparison = UiKit.section(info_rows, "Module", "", StationUi.AMBER)
	info = StationUi.text(info_rows, "", 17)
	info.custom_minimum_size.x = 408
	overview = grid(info_rows, 3)
	flow = VBoxContainer.new()
	info_rows.add_child(flow)
	next_output = UiKit.stat(info_rows, "Base output / hour", "")
	build_transport()
	inspect_upgrade = StationUi.button(info_rows, "VIEW UPGRADE", func(): tabs.current_tab = 1; tabs.get_tab_bar().grab_focus())
	StationUi.primary(inspect_upgrade)
	var upgrade_rows := page("Upgrade")
	upgrade_info = StationUi.text(upgrade_rows, "", 17)
	upgrade_info.custom_minimum_size.x = 408
	basic_link = StationUi.button(upgrade_rows, "Open Basic module →", func(): select_module("basic"); tabs.current_tab = 1)
	upgrade_grid = grid(upgrade_rows, 3)
	for text: String in ["REQUIREMENT", "INSTANT", "NORMAL"]: cell(upgrade_grid, text, StationUi.AMBER)
	for key: String in ["credits", "time", "prometium", "endurium", "terbium"]:
		cell(upgrade_grid, CargoResources.TYPES[key]["name"] if CargoResources.TYPES.has(key) else key.capitalize())
		upgrade_values[key] = [cell(upgrade_grid, "", Color.WHITE), cell(upgrade_grid, "", Color.WHITE)]
	var builds := HBoxContainer.new()
	upgrade_rows.add_child(builds)
	instant = StationUi.button(builds, "INSTANT BUILD", func(): command("build_instant"))
	build = StationUi.button(builds, "Build", func(): command("upgrade"))
	instant.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	build.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	StationUi.primary(build)
	build.add_theme_font_size_override("font_size", 17)
	progress = ProgressBar.new()
	progress.custom_minimum_size.y = 28
	progress.show_percentage = true
	upgrade_rows.add_child(progress)
	var job_actions := HBoxContainer.new()
	upgrade_rows.add_child(job_actions)
	finish = StationUi.button(job_actions, "Finish now", func(): command("finish_upgrade"))
	cancel = StationUi.button(job_actions, "CANCEL UPGRADE", func(): cancel_dialog.popup_centered())
	StationUi.primary(finish)
	finish.add_theme_font_size_override("font_size", 17)
	finish.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_note = StationUi.text(upgrade_rows, "Canceling forfeits paid credits and raw ore.", 15, StationUi.MUTED)
	build_robots(page("Productivity"))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 16)
	rows.add_child(footer)
	enable = StationUi.button(footer, "ON", func(): command("enable", {"enabled": not snapshot["modules"][selected]["enabled"]}))
	enable.custom_minimum_size.x = 65
	module_level = StationUi.text(footer, "", 18)
	module_level.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	module_power = StationUi.text(footer, "", 18, StationUi.AMBER)
	module_power.autowrap_mode = TextServer.AUTOWRAP_OFF
	module_level.autowrap_mode = TextServer.AUTOWRAP_OFF
	module_productivity = StationUi.text(footer, "", 18)
	module_productivity.autowrap_mode = TextServer.AUTOWRAP_OFF
	detail.hide()


func build_robots(rows: VBoxContainer) -> void:
	(rows.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(tabs.get_child(2) as ScrollContainer).vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	robot_summary = StationUi.text(rows, "", 18)
	var choices := HBoxContainer.new()
	rows.add_child(choices)
	for kind: String in ["credit", "advanced"]:
		var card := StationUi.card(choices)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var content := StationUi.rows(card, 8)
		var image := TextureRect.new()
		image.texture = load("res://assets/ui/skylab/robot-advanced.png" if kind == "advanced" else "res://assets/ui/skylab/robot-standard.png")
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.custom_minimum_size = Vector2(110, 112)
		content.add_child(image)
		var name_label := StationUi.text(content, "Advanced +4%" if kind == "advanced" else "Standard +1%", 18)
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var button := StationUi.button(content, "", func(): buy_robots(kind))
		if kind == "credit": credit_robot = button
		else: advanced_robot = button
	var quantity := HBoxContainer.new()
	rows.add_child(quantity)
	StationUi.text(quantity, "Quantity", 17).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	robot_amount = SpinBox.new()
	robot_amount.min_value = 1
	robot_amount.max_value = 1000000
	robot_amount.value = 1
	quantity.add_child(robot_amount)
	robot_info = StationUi.text(rows, "", 16, StationUi.MUTED)
	StationUi.text(rows, "48-hour lifetime · Advanced activates first", 15, StationUi.MUTED)


func build_transport() -> void:
	transport_rows = VBoxContainer.new()
	transport_rows.add_theme_constant_override("separation", 3)
	info_rows.add_child(transport_rows)
	UiKit.section(transport_rows, "Foundry", "→   SHIP CARGO", StationUi.AMBER)
	cargo_amount = UiKit.stat(transport_rows, "Cargo after delivery", "")
	cargo_meter = UiKit.meter(transport_rows, StationUi.AMBER)
	var inputs := grid(transport_rows, 4)
	inputs.add_theme_constant_override("v_separation", 2)
	inputs.add_child(Control.new())
	cell(inputs, "RESOURCE")
	cell(inputs, "IN STOCK").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cell(inputs, "SEND").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for resource: String in Skylab.RESOURCES:
		mineral(inputs, resource, Vector2(22, 24))
		cell(inputs, CargoResources.TYPES[resource]["name"], FlightHud.INK)
		var stock := cell(inputs, "")
		stock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		transport_stock[resource] = stock
		var amount := OreAmount.new()
		amount.value = 0
		amount.custom_minimum_size = Vector2(112, 30)
		amount.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		amount.add_theme_font_size_override("font_size", 16)
		var input_style := StationUi.style(Color("111a20"), StationUi.LINE)
		input_style.set_content_margin_all(2)
		amount.add_theme_stylebox_override("read_only", input_style)
		amount.add_theme_stylebox_override("normal", input_style)
		var focused := input_style.duplicate() as StyleBoxFlat
		focused.border_color = FlightHud.CYAN
		amount.add_theme_stylebox_override("focus", focused)
		inputs.add_child(amount)
		amounts[resource] = amount
	transport_info = StationUi.text(transport_rows, "", 16, StationUi.AMBER)
	var actions := grid(transport_rows, 2)
	actions.add_theme_constant_override("v_separation", 3)
	instant_send = StationUi.button(actions, "INSTANT SEND", func(): dispatch(true))
	instant_send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send = StationUi.button(actions, "SEND", func(): dispatch(false))
	send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	StationUi.primary(send)
	fee = cell(actions, "", Color.WHITE)
	transport_duration = cell(actions, "")
	finish_send = StationUi.button(transport_rows, "", func(): command("finish_shipment"))
	StationUi.primary(finish_send)


func open() -> void:
	forecast.hide()
	station.show()
	show()
	if StationUi.offline_preview(sector):
		var pilot := {"equipment": Equipment.starter(), "cargo": {"starter": {}}, "credits": 0, "premium": false, "skylab": Skylab.bootstrap(Skylab.now())}
		snapshot = Skylab.snapshot(pilot, Skylab.now())
		received_at = Time.get_ticks_msec()
	else: sector.session.combat.request_lab()
	received()
	layout()


func received() -> void:
	if not StationUi.offline_preview(sector): snapshot = sector.session.combat.lab_snapshot
	received_at = Time.get_ticks_msec()
	refresh_clock = 0.0
	forecast_button.disabled = snapshot.is_empty()
	if forecast.is_visible_in_tree() and not snapshot.is_empty(): forecast.refresh(snapshot)


func show_forecast() -> void:
	if snapshot.is_empty(): return
	station.hide()
	forecast.show()
	var fallback := SkylabForecast.CHALK if selected == "xeno" else SkylabForecast.SUN
	forecast.select_resource(Skylab.OUTPUT.get(selected, Skylab.COLLECTORS.get(selected, fallback)))
	MenuMotion.fade_in(forecast, MenuMotion.PAGE_FADE, 0, MenuMotion.CARD_ALPHA)
	forecast.refresh(snapshot)


func server_time() -> int:
	return int(snapshot.get("server_time", 0)) + int((Time.get_ticks_msec() - received_at) / 1000)


static func duration(seconds: int) -> String:
	seconds = maxi(0, seconds)
	return "%sh %02dm %02ds" % [UiKit.number(int(seconds / 3600)), int(seconds / 60) % 60, seconds % 60]


func money(value: int) -> String:
	return UiKit.credits(value)


func signed(value: float) -> String:
	return ("+" if value >= 0 else "") + UiKit.number(roundi(value))


func command(action: String, payload: Dictionary = {}) -> void:
	if StationUi.offline_preview(sector): return
	payload = payload.duplicate()
	payload["module"] = selected
	sector.session.combat.request_lab(action, payload)


func buy_robots(kind: String) -> void:
	robot_amount.apply()
	command("robots", {"kind": kind, "amount": int(robot_amount.value)})


func dispatch(immediate: bool = false) -> void:
	var manifest := {}
	for resource: String in amounts:
		amounts[resource].apply()
		var amount := int(amounts[resource].value)
		if amount > 0: manifest[resource] = amount
	command("ship_instant" if immediate else "ship", {"manifest": manifest})


func select_module(id: String) -> void:
	selected = id
	tabs.set_tab_hidden(2, not Skylab.COLLECTORS.has(id))
	tabs.current_tab = 0
	rebuild_info()
	(tabs.get_child(0) as ScrollContainer).scroll_vertical = 0
	detail.show()
	if buttons[id].has_focus(): tabs.get_tab_bar().grab_focus()
	update_detail()
	layout()


func rebuild_info() -> void:
	for node: Node in overview.get_children(): overview.remove_child(node); node.queue_free()
	for node: Node in flow.get_children(): flow.remove_child(node); node.queue_free()
	overview.add_theme_constant_override("v_separation", 2 if selected == "storage" else 4)
	overview_values.clear()
	flow_cards.clear()
	stock_meters.clear()
	comparison.get_parent().visible = selected != "transport"
	overview.visible = selected in ["basic", "solar", "xeno", "storage"]
	flow.visible = not overview.visible and selected != "transport"
	transport_rows.visible = selected == "transport"
	info.visible = selected != "transport"
	if selected == "basic":
		for title: String in ["FACILITY", "LEVEL TRACK", "LEVEL"]: cell(overview, title, StationUi.AMBER)
		for id: String in Skylab.MODULES:
			if id == "transport": continue
			cell(overview, Skylab.MODULES[id])
			var bar := ProgressBar.new()
			bar.max_value = 20
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(86, 10)
			var track := StationUi.style(Color("18252e"), StationUi.LINE)
			track.set_content_margin_all(0)
			var fill := track.duplicate() as StyleBoxFlat
			fill.bg_color = StationUi.AMBER
			bar.add_theme_stylebox_override("background", track)
			bar.add_theme_stylebox_override("fill", fill)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			overview.add_child(bar)
			overview_values[id] = [bar, cell(overview, "", Color.WHITE)]
	elif selected == "solar":
		for title: String in ["FACILITY", "POWER", "STATE"]: cell(overview, title, StationUi.AMBER)
		for id: String in Skylab.MODULES:
			if id == "solar": continue
			cell(overview, Skylab.MODULES[id])
			overview_values[id] = [cell(overview, "", Color.WHITE), cell(overview, "")]
	elif selected == "storage":
		for title: String in ["RESOURCE", "STOCK / CAPACITY", "NET / H"]:
			var heading := cell(overview, title, StationUi.AMBER)
			if title != "RESOURCE":
				heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		for resource: String in Skylab.RESOURCES:
			var row := HBoxContainer.new()
			overview.add_child(row)
			mineral(row, resource, Vector2(30, 30))
			var title := cell(row, CargoResources.TYPES[resource]["name"], FlightHud.INK)
			var amount := cell(overview, "", Color.WHITE)
			var rate := cell(overview, "")
			for label: Label in [title, amount, rate]:
				label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			for figure: Label in [amount, rate]:
				figure.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			overview.add_child(Control.new())
			stock_meters[resource] = UiKit.meter(overview, CargoResources.TYPES[resource]["color"], 4)
			overview.add_child(Control.new())
			overview_values[resource] = [amount, rate]
	elif selected == "xeno":
		for title: String in ["CATALYST SUPPORT", "ACTIVE", "INACTIVE"]: cell(overview, title, StationUi.AMBER)
		for key: String in ["Catalyst / hour", "Real Chalksalt / output", "Power"]:
			cell(overview, key)
			overview_values[key] = [cell(overview, "", Color.WHITE), cell(overview, "")]
	elif Skylab.RECIPES.has(selected) or Skylab.COLLECTORS.has(selected):
		if Skylab.RECIPES.has(selected):
			UiKit.section(flow, "Inputs", "PER OUTPUT    /    PER HOUR")
			for resource: String in Skylab.RECIPES[selected]:
				flow_card(resource, "input")
			if selected == "promeriumRefinery":
				flow_card("xenomit", "catalyst")
		UiKit.section(flow, "Output", "GROSS    /    NET PER HOUR")
		flow_card(Skylab.OUTPUT.get(selected, Skylab.COLLECTORS.get(selected, "")), "output")


func flow_card(resource: String, role: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	StationUi.card(flow).add_child(row)
	mineral(row, resource, Vector2(44, 44))
	var title := cell(row, CargoResources.TYPES[resource]["name"], CargoResources.TYPES[resource]["color"])
	title.add_theme_font_override("font", StationUi.BOLD)
	title.add_theme_font_size_override("font_size", 20)
	var value := cell(row, "", FlightHud.INK)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var margin := Control.new()
	margin.custom_minimum_size.x = 2
	row.add_child(margin)
	flow_cards[resource] = {"label": value, "role": role}
	if role == "output":
		var amount := UiKit.stat(flow, "Storage", "")
		flow_cards[resource]["amount"] = amount
		stock_meters[resource] = UiKit.meter(flow, CargoResources.TYPES[resource]["color"])


func layout() -> void:
	if not visible: return
	# Fill the navigation content area, retaining readable logical UI dimensions.
	var area := sector.main_menu.content_rect()
	var minimum := Vector2(1150, 790).max(get_combined_minimum_size())
	var factor := minf(area.size.x / minimum.x, area.size.y / minimum.y)
	if not forecast.visible: factor = minf(1.0, factor)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	scale = Vector2.ONE * factor
	size = area.size / factor
	position = area.position
	if forecast.visible: return
	detail.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	var height := 646.0
	if tabs.current_tab == 1:
		height = 416.0 if progress.visible else (548.0 if build.visible else 280.0)
	elif tabs.current_tab == 0:
		if selected == "transport":
			height = 680.0 if finish_send.visible else 650.0
		elif selected == "xeno" or Skylab.COLLECTORS.has(selected):
			height = 464.0
		elif selected == "storage":
			height = 636.0
	detail.size = Vector2(540, minf(height, canvas.size.y - 24))
	var left := art.point(selected).x >= canvas.size.x * 0.5
	detail.position = Vector2(12 if left else canvas.size.x - detail.size.x - 12, 12)
	var connectors := {}
	for id: String in buttons:
		var button := buttons[id]
		# Labels follow the drawn image, not the canvas shape, so they stay beside
		# their modules in wide browser windows and tall desktop windows alike.
		var label := art.caption_rect(id, button.get_combined_minimum_size())
		button.size = label.size
		button.position = label.position
		var endpoint := art.point(id)
		var covered := detail.visible and id != selected and detail.get_rect().grow(4).intersects(label.expand(endpoint))
		button.set_covered(covered, art, id)
		connectors[id] = Vector2(label.end.x if label.get_center().x < endpoint.x else label.position.x, label.get_center().y)
	art.set_connectors(connectors, selected if detail.visible else "")


func _process(delta: float) -> void:
	if not visible: return
	layout()
	refresh_clock += delta
	if refresh_clock >= 15 and not StationUi.offline_preview(sector):
		refresh_clock = 0
		sector.session.combat.request_lab()
	if snapshot.is_empty(): status.text = "Waiting for Foundry snapshot..."; return
	if forecast.visible: return
	var at := server_time()
	if not is_same(last_snapshot, snapshot) or at != last_second:
		last_second = at
		last_snapshot = snapshot
		for resource: String in Skylab.RESOURCES:
			ore_labels[resource].text = "%s / %s" % [UiKit.number(snapshot["inventory"][resource]), UiKit.number(snapshot["capacities"][resource])]
			stock_bars[resource].max_value = snapshot["capacities"][resource]
			stock_bars[resource].value = snapshot["inventory"][resource]
			ore_labels[resource].tooltip_text = "Separate capacity · Last-minute net: %s / hour" % signed(snapshot["net_per_hour"][resource])
		for id: String in buttons:
			buttons[id].refresh(snapshot["modules"][id], at, snapshot["shipment"] != null)
	for id: String in buttons:
		buttons[id].set_pressed_no_signal(detail.visible and selected == id)
	var preview := not StationUi.offline_preview(sector) and sector.session.combat.preview_tools_available
	preview_max.visible = preview
	preview_reset.visible = preview
	preview_max.disabled = sector.session.combat.station_pending
	preview_reset.disabled = sector.session.combat.station_pending
	power_label.text = "POWER %s / %s" % [UiKit.number(snapshot["power"]["demand"]), UiKit.number(snapshot["power"]["capacity"])]
	power_label.tooltip_text = "Power is instantaneous capacity. All Foundry purchases use credits."
	status.text = StationUi.offline_blocker() if StationUi.offline_preview(sector) else sector.session.combat.station_message
	if status.text.is_empty(): status.text = "Ore settles each minute · Rates show the last completed minute"
	if detail.visible: update_detail()


func update_detail() -> void:
	if snapshot.is_empty(): return
	var module: Dictionary = snapshot["modules"][selected]
	var blocked := StationUi.offline_preview(sector) or sector.session.combat.station_pending
	var at := server_time()
	var wallet := int(snapshot["credits"])
	detail_title.text = Skylab.MODULES[selected]
	var reasons := PackedStringArray(module["blockers"])
	var state := ", ".join(reasons) if not reasons.is_empty() else "Running"
	info.text = state.replace("blocked-input", "waiting for materials").replace("blocked-no-power", "insufficient power").replace("blocked-output-full", "storage full").capitalize()
	info.add_theme_color_override("font_color", StationUi.MUTED if reasons.is_empty() else StationUi.AMBER)
	module_level.text = "Lv %d" % module["level"]
	if module["upgrade"] != null: module_level.text += " → %d" % module["upgrade"]["targetLevel"]
	module_power.text = "%s P" % UiKit.number(module["power"])
	module_power.tooltip_text = "Instantaneous power demand · Missing: %s" % UiKit.number(module["missing_power"])
	module_productivity.text = "%.0f%%" % module["productivity"] if Skylab.RECIPES.has(selected) or Skylab.COLLECTORS.has(selected) else ""
	module_productivity.tooltip_text = "Production effectiveness, separate from construction progress."
	enable.text = "ON" if module["enabled"] else "OFF"
	enable.disabled = blocked or selected == "basic" or module["level"] == 0
	enable.tooltip_text = "Basic is always on." if selected == "basic" else "Toggle output and power. Construction and robot expiry continue."
	var entry: Dictionary = module["next"]
	var level := "LEVEL %d" % module["level"]
	next_output.get_parent().visible = not entry.is_empty() and not flow_cards.is_empty()
	if not entry.is_empty():
		level += " → %d" % entry["level"]
		if not flow_cards.is_empty():
			var base := roundi(Skylab.table(selected, module["level"])["rate_per_hour"])
			next_output.text = "%s → %s" % [UiKit.number(base), UiKit.number(roundi(entry["rate_per_hour"]))]
	comparison.text = level
	inspect_upgrade.visible = not entry.is_empty()
	inspect_upgrade.text = "VIEW PROGRESS" if module["upgrade"] != null else "VIEW UPGRADE"
	for resource: String in stock_meters:
		stock_meters[resource].share = float(snapshot["inventory"][resource]) / maxi(1, snapshot["capacities"][resource])
	update_info(module)
	update_upgrade(module, blocked, wallet, at)
	if Skylab.COLLECTORS.has(selected): update_robots(blocked, wallet, at)
	if selected == "transport": update_transport(blocked, wallet, at)


func update_info(module: Dictionary) -> void:
	if selected == "basic":
		info.text += " · Other modules cannot exceed completed Basic level %d." % module["level"]
		for id: String in overview_values:
			var item: Dictionary = snapshot["modules"][id]
			overview_values[id][0].value = item["level"]
			overview_values[id][1].text = "%d%s" % [item["level"], " → %d" % item["upgrade"]["targetLevel"] if item["upgrade"] != null else ""]
	elif selected == "solar":
		info.text += " · Total demand %s / %s capacity" % [UiKit.number(snapshot["power"]["demand"]), UiKit.number(snapshot["power"]["capacity"])]
		for id: String in overview_values:
			var item: Dictionary = snapshot["modules"][id]
			overview_values[id][0].text = UiKit.number(item["power"])
			overview_values[id][1].text = "No power" if "blocked-no-power" in item["blockers"] else ("On" if item["enabled"] else "Off")
	elif selected == "storage":
		info.text += " · Independent capacity for each resource"
		for resource: String in overview_values:
			overview_values[resource][0].text = "%s / %s" % [UiKit.number(int(snapshot["inventory"][resource])), UiKit.number(int(snapshot["capacities"][resource]))]
			overview_values[resource][1].text = signed(snapshot["net_per_hour"][resource])
	elif selected == "xeno":
		info.text += "\nVirtual catalyst supports Sunsteel; it creates no stored Chalksalt."
		overview_values["Catalyst / hour"][0].text = UiKit.number(roundi(module["nominal_per_hour"]))
		overview_values["Catalyst / hour"][1].text = "0"
		overview_values["Real Chalksalt / output"][0].text = "0 if covered"
		overview_values["Real Chalksalt / output"][1].text = "1"
		overview_values["Power"][0].text = str(Skylab.table("xeno", int(module["level"]))["power"])
		overview_values["Power"][1].text = "0"
	elif not flow_cards.is_empty():
		var gross: float = module["gross_per_hour"]
		for resource: String in flow_cards:
			var card: Dictionary = flow_cards[resource]
			if card["role"] == "input":
				var per_unit: int = Skylab.RECIPES[selected][resource]
				card["label"].text = "%d    /    %s" % [per_unit, UiKit.number(roundi(gross * per_unit))]
			elif card["role"] == "catalyst":
				card["label"].text = "1   /   Virtual first"
			else:
				card["label"].text = "%s    /    %s" % [UiKit.number(roundi(gross)), signed(snapshot["net_per_hour"][resource])]
				card["amount"].text = "%s / %s" % [UiKit.number(snapshot["inventory"][resource]), UiKit.number(snapshot["capacities"][resource])]
		info.text += "  ·  Nominal output %s / hour" % UiKit.number(roundi(module["nominal_per_hour"]))
		if selected == "promeriumRefinery": info.text += "\nVirtual catalyst or Chalksalt"


func update_upgrade(module: Dictionary, blocked: bool, wallet: int, at: int) -> void:
	var job: Variant = module["upgrade"]
	var entry: Dictionary = module["next"]
	cancel_note.visible = job != null
	progress.visible = job != null
	upgrade_grid.visible = job == null and not entry.is_empty()
	build.visible = job == null and not entry.is_empty()
	instant.visible = build.visible
	finish.visible = job != null
	cancel.visible = job != null
	basic_link.visible = job == null and module["upgrade_blocker"].contains("Basic")
	cancel.disabled = blocked
	if job != null:
		var price := Skylab.speed_price(job, int(entry["instant_credits"]), at)
		upgrade_info.text = "Completed: %d → Target: %d\nRemaining: %s\nComplete this construction now for %s." % [module["level"], job["targetLevel"], duration(job["finishesAt"] - at), money(price)]
		progress.value = clampf(100.0 * (at - job["startedAt"]) / (job["finishesAt"] - job["startedAt"]), 0, 100)
		finish.text = "FINISH · " + money(price)
		finish.disabled = blocked or wallet < price
		return
	if entry.is_empty(): upgrade_info.text = module["upgrade_blocker"]; return
	var ordinary := int(entry["credits"])
	var total := ordinary + int(entry["instant_credits"])
	upgrade_values["credits"][0].text = money(total)
	upgrade_values["credits"][1].text = money(ordinary)
	upgrade_values["credits"][0].modulate = StationUi.AMBER if wallet >= total else FlightHud.RED
	upgrade_values["credits"][1].modulate = StationUi.AMBER if wallet >= ordinary else FlightHud.RED
	upgrade_values["time"][0].text = "0:00"
	upgrade_values["time"][1].text = duration(int(entry["duration"]))
	var enough := true
	for resource: String in ["prometium", "endurium", "terbium"]:
		var cost := int(entry["ores"].get(resource, 0))
		for label: Label in upgrade_values[resource]:
			label.text = UiKit.number(cost)
			label.add_theme_color_override("font_color", Color.WHITE if snapshot["inventory"][resource] >= cost else FlightHud.RED)
		enough = enough and snapshot["inventory"][resource] >= cost
	upgrade_info.text = "Level %d → %d  ·  Power %s → %s" % [module["level"], entry["level"], UiKit.number(module["power"]), UiKit.number(entry["power"])]
	if selected == "solar": upgrade_info.text += "\nCapacity %s → %s power" % [UiKit.number(snapshot["power"]["capacity"]), UiKit.number(entry["solar_capacity"])]
	elif selected == "storage": upgrade_info.text += "\nIndependent capacities increase for all eight ores."
	elif float(entry["rate_per_hour"]) > 0: upgrade_info.text += "\nBase output %s → %s / hour" % [UiKit.number(roundi(Skylab.table(selected, module["level"])["rate_per_hour"])), UiKit.number(roundi(entry["rate_per_hour"]))]
	var reason: String = module["upgrade_blocker"]
	if reason.contains("Basic"): reason = "Requires Basic level %d. Upgrade Basic and wait for completion." % entry["level"]
	elif reason.is_empty() and not enough: reason = "Insufficient lab ore."
	elif reason.is_empty() and wallet < ordinary: reason = "Insufficient credits."
	if not reason.is_empty(): upgrade_info.text += "\n" + reason
	build.text = "BUILD · " + money(ordinary)
	instant.text = "INSTANT · " + money(total)
	build.disabled = blocked or not module["upgrade_blocker"].is_empty() or not enough or wallet < ordinary
	instant.disabled = build.disabled or wallet < total
	instant.tooltip_text = "Includes ordinary construction plus %s acceleration. The same raw ore is required." % money(int(entry["instant_credits"]))


func update_robots(blocked: bool, wallet: int, at: int) -> void:
	var robots: Dictionary = snapshot["robots"][selected]
	var boost := 0
	var expiries := PackedStringArray()
	for robot: Dictionary in robots["active"]:
		boost += 4 if robot["kind"] == "advanced" else 1
		expiries.append("%s · %s" % ["Advanced" if robot["kind"] == "advanced" else "Standard", duration(robot["expiresAt"] - at)])
	robot_summary.text = "Bonus +%d%% · Active %d / 12" % [boost, robots["active"].size()]
	robot_info.text = "Queue: %s standard · %s advanced" % [UiKit.number(robots["credit"]), UiKit.number(robots["advanced"])]
	if not robots["active"].is_empty():
		var next_expiry := 10_000_000_000
		for robot: Dictionary in robots["active"]: next_expiry = mini(next_expiry, int(robot["expiresAt"]))
		robot_info.text += "\nNext expiry: " + duration(next_expiry - at)
	robot_info.tooltip_text = "\n".join(expiries)
	var standard := int(robot_amount.value) * int(Skylab.data()["policies"]["robot_credit_price"])
	var advanced := int(robot_amount.value) * int(Skylab.data()["policies"]["robot_advanced_price"])
	credit_robot.text = "Buy · " + money(standard)
	advanced_robot.text = "Buy · " + money(advanced)
	credit_robot.disabled = blocked or wallet < standard
	advanced_robot.disabled = blocked or wallet < advanced


func update_transport(blocked: bool, wallet: int, at: int) -> void:
	var requested := 0
	var enough := true
	for resource: String in amounts:
		requested += int(amounts[resource].value)
		enough = enough and amounts[resource].valid_amount() and amounts[resource].value <= snapshot["inventory"][resource]
		transport_stock[resource].text = UiKit.number(int(snapshot["inventory"][resource]))
		amounts[resource].tooltip_text = "Lab stock: %s" % transport_stock[resource].text
	var free := maxi(0, sector.cargo_capacity - CargoResources.units(sector.cargo))
	var shipment: Variant = snapshot["shipment"]
	var seconds := maxi(int(Skylab.data()["policies"]["minimum_shipment_seconds"]), requested * int(Skylab.data()["policies"]["seconds_per_cargo_unit"]))
	if snapshot["premium"]: seconds = ceili(seconds * .5)
	var price := int(Skylab.data()["policies"]["instant_shipment_credits"])
	var eventual := CargoResources.units(sector.cargo) + requested
	cargo_amount.text = "%s / %s    ·    %s free now" % [UiKit.number(eventual), UiKit.number(sector.cargo_capacity), UiKit.number(free)]
	cargo_meter.share = float(eventual) / maxi(1, sector.cargo_capacity)
	cargo_meter.color = FlightHud.RED if requested > free else StationUi.AMBER
	transport_duration.text = duration(seconds) + "   /   Free"
	fee.text = "Flat fee  ·  " + money(price)
	fee.modulate = StationUi.AMBER if wallet >= price else FlightHud.RED
	if shipment != null:
		var manifest := PackedStringArray()
		for resource: String in shipment["manifest"]:
			manifest.append("%s × %s" % [CargoResources.TYPES[resource]["name"], UiKit.number(shipment["manifest"][resource])])
		transport_info.text = "In flight to %s · Arrival in %s\n%s" % [shipment["recipientId"], duration(shipment["arrivesAt"] - at), ", ".join(manifest)]
	elif not enough:
		transport_info.text = "Enter whole amounts within Foundry stock."
	elif requested > free:
		transport_info.text = "Requested %s exceeds free cargo space." % UiKit.number(requested)
	elif requested == 0:
		transport_info.text = "Enter an amount to ship."
	else:
		transport_info.text = "%s %s requested" % [UiKit.number(requested), "unit" if requested == 1 else "units"]
	var transport: Dictionary = snapshot["modules"]["transport"]
	if not transport["blockers"].is_empty(): transport_info.text += "\n" + ", ".join(transport["blockers"])
	send.disabled = blocked or shipment != null or requested < 1 or requested > free or not enough or not transport["enabled"] or "blocked-no-power" in transport["blockers"]
	instant_send.disabled = send.disabled or wallet < price
	instant_send.tooltip_text = "Delivers this manifest immediately for a flat %s. Normal stock and free-cargo limits apply." % money(price)
	finish_send.visible = shipment != null
	finish_send.text = "DELIVER NOW  ·  " + money(price)
	finish_send.disabled = blocked or wallet < price
