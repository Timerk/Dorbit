class_name SkylabForecastPanel
extends MarginContainer
## A sibling of the station. No module actions or transaction controls here.

signal back

const COLUMNS := ["RESOURCE", "NOW", "MADE", "USED", "NET", "IN 24H", "FIRST FULL", "FIRST EMPTY"]
const GAIN := Color("79dcbd")

var selected := ""
var buttons := {}
var back_button: Button
var cells := {}
var links := {}
var result: SkylabForecast
var _pending: SkylabForecast
var _worker := Thread.new()
var _timer := Timer.new()
var _state: Label
var _title: Label
var _detail: Label
var _chart: Control
var _milestones: Label
var _advice: Label
var _inputs: HBoxContainer
var _outputs: HBoxContainer


func _ready() -> void:
	hide()
	_timer.wait_time = 0.025
	_timer.timeout.connect(_poll)
	add_child(_timer)
	visibility_changed.connect(func():
		if not is_visible_in_tree():
			_timer.stop()
			result = null)
	var body := StationUi.rows(self, 14)
	var header := StationUi.header(body, "Production forecast", "FOUNDRY   /   NEXT 24 HOURS", 32)
	var line := StationUi.header_row(header)
	_state = StationUi.heading(line, "", 16, StationUi.MUTED)
	back_button = StationUi.button(line, "Back to modules", back.emit)
	var table := StationUi.rows(StationUi.card(body), 8)
	table.add_theme_constant_override("separation", 3)
	var headings := HBoxContainer.new()
	table.add_child(headings)
	StationUi.heading(headings, COLUMNS[0], 16, StationUi.AMBER).custom_minimum_size.x = 184
	for index in range(1, COLUMNS.size()):
		_number(headings, index, COLUMNS[index], 16, StationUi.MUTED)
	for ore: String in Skylab.RESOURCES:
		var row := HBoxContainer.new()
		table.add_child(row)
		var button := StationUi.button(row, CargoResources.TYPES[ore]["name"], select_resource.bind(ore))
		StationUi.record_entry(button)
		button.custom_minimum_size = Vector2(184, 39)
		button.icon = load("res://assets/ui/resources/%s.png" % ore)
		button.add_theme_constant_override("icon_max_width", 32)
		button.add_theme_constant_override("h_separation", 10)
		button.add_theme_font_size_override("font_size", 21)
		buttons[ore] = button
		cells[ore] = []
		for index in range(1, COLUMNS.size()):
			cells[ore].append(_number(row, index, "…", 20, FlightHud.INK))
	var detail := HBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	detail.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(detail)
	var left := StationUi.card(detail)
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	var history := StationUi.rows(left, 14)
	_title = StationUi.text(history, "", 23, StationUi.AMBER)
	_detail = StationUi.text(history, "", 18)
	_chart = Control.new()
	_chart.custom_minimum_size.y = 52
	_chart.size_flags_vertical = SIZE_EXPAND_FILL
	history.add_child(_chart)
	_chart.draw.connect(_draw_stock)
	_milestones = StationUi.text(history, "", 18)
	var right := StationUi.card(detail)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.18
	var chain := StationUi.rows(right, 14)
	StationUi.heading(chain, "PRODUCTION CHAIN   /   PER UNIT", 17, StationUi.AMBER)
	_inputs = _link_row(chain, "Inputs")
	_outputs = _link_row(chain, "Feeds")
	_advice = StationUi.text(chain, "", 19)
	StationUi.text(body, "Estimates from the latest snapshot · Jobs and robot changes included · No new orders · Hidden progress and tie order estimated", 17, StationUi.MUTED)


func _number(parent: Node, index: int, value: String, font_size: int, color: Color) -> Label:
	var label := StationUi.text(parent, value, font_size, color)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = 1.4 if index >= 6 else 1.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	return label


func _link_row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var caption := StationUi.text(row, title, 18, StationUi.MUTED)
	caption.custom_minimum_size.x = 62
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var links_row := HBoxContainer.new()
	links_row.custom_minimum_size.y = 38
	links_row.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(links_row)
	return links_row


func _link(row: HBoxContainer, ore: String, units: int) -> void:
	var title: String = CargoResources.TYPES[ore]["name"]
	var label := "%d × %s" % [units, title] if row == _inputs else "%s (%d)" % [title, units]
	if ore == SkylabForecast.CHALK: label = "1 × Catalyst"
	var button := StationUi.button(row, label, select_resource.bind(ore))
	button.tooltip_text = "Follow %s · Quantity per unit of output" % title
	links[ore] = button


func select_resource(ore: String) -> void:
	selected = ore
	for key: String in buttons: buttons[key].set_pressed_no_signal(key == ore)
	buttons[ore].grab_focus()
	links.clear()
	for row: HBoxContainer in [_inputs, _outputs]:
		for child: Node in row.get_children():
			row.remove_child(child)
			child.queue_free()
	var recipe := SkylabForecast.ingredients(ore)
	for input: String in recipe: _link(_inputs, input, recipe[input])
	for product: String in Skylab.OUTPUT.values():
		var needs := SkylabForecast.ingredients(product)
		if needs.has(ore): _link(_outputs, product, needs[ore])
	if recipe.is_empty():
		StationUi.text(_inputs, "No physical production" if ore == SkylabForecast.CHALK else "Direct collection", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	if _outputs.get_child_count() == 0:
		StationUi.text(_outputs, "Final product", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	_show_detail()


func refresh(snapshot: Dictionary) -> void:
	# Snapshot updates supersede unfinished work without blocking input or
	# taking focus. Only the most recent request can publish a result.
	_pending = SkylabForecast.new(snapshot)
	_state.text = "UPDATING…"
	if result == null:
		for row: Array in cells.values():
			for label: Label in row: label.text = "…"
	_timer.start()
	_poll()


func _poll() -> void:
	if _worker.is_started():
		if _worker.is_alive(): return
		var finished: SkylabForecast = _worker.wait_to_finish()
		if finished == _pending:
			_publish()
			return
	if not OS.has_feature("web") and _worker.start(_calculate.bind(_pending)) == OK: return
	# The single-threaded web export yields between bounded chunks.
	if _pending.calculate(4000): _publish()


static func _calculate(job: SkylabForecast) -> SkylabForecast:
	job.calculate()
	return job


func _exit_tree() -> void:
	if _worker.is_started(): _worker.wait_to_finish()


func _eta(seconds: int) -> String:
	if seconds < 0: return "—"
	return "Now" if seconds == 0 else SkylabMenu.duration(seconds)


func _publish() -> void:
	_timer.stop()
	result = _pending
	_state.text = "—   NOT WITHIN 24H    "
	for ore: String in cells:
		var row: Dictionary = result.rows[ore]
		var net := int(row["made"]) - int(row["used"])
		var labels: Array = cells[ore]
		labels[0].text = StationShop.credits_text(result.source["inventory"][ore])
		labels[1].text = StationShop.credits_text(row["made"])
		labels[2].text = StationShop.credits_text(row["used"])
		labels[3].text = ("+" if net > 0 else "-" if net < 0 else "") + StationShop.credits_text(absi(net))
		labels[3].add_theme_color_override("font_color", GAIN if net > 0 else StationUi.AMBER if net < 0 else StationUi.MUTED)
		labels[4].text = StationShop.credits_text(row["stock"])
		labels[4].add_theme_font_override("font", StationUi.BOLD)
		labels[5].text = _eta(row["full"])
		labels[6].text = _eta(row["empty"])
	_show_detail()


func _show_detail() -> void:
	_chart.queue_redraw()
	_title.text = CargoResources.TYPES[selected]["name"] + "   /   Hourly stock"
	_detail.text = ""
	_milestones.text = ""
	_advice.text = ""
	if result == null: return
	var row: Dictionary = result.rows[selected]
	_title.text += "   ·   Peak " + StationShop.credits_text(row["hourly"].max())
	var module: Dictionary = result.source["modules"][row["plant"]]
	_detail.text = "%s Lv %d  ·  Capacity %s" % [Skylab.MODULES[row["plant"]], module["level"], StationShop.credits_text(result.source["capacities"][selected])]
	if module["upgrade"] != null:
		_detail.text += "  ·  Lv %d in %s" % [module["upgrade"]["targetLevel"], SkylabMenu.duration(module["upgrade"]["finishesAt"] - result.source["server_time"])]
	var points := PackedStringArray()
	for hour in [1, 6, 12, 24]:
		points.append("%dh   %s" % [hour, StationShop.credits_text(row["hourly"][hour])])
	_milestones.text = "     /     ".join(points)
	_advice.text = result.advice(selected)
	if row["low"] > 0 and row["empty"] < 0:
		_advice.text = "Below one batch (%d) in %s. " % [row["batch"], SkylabMenu.duration(row["low"])] + _advice.text
	if selected in [SkylabForecast.SUN, SkylabForecast.CHALK]:
		_advice.text = "Used %s virtual + %s stored Chalksalt. " % [StationShop.credits_text(result.virtual_used), StationShop.credits_text(result.rows[SkylabForecast.CHALK]["used"])] + _advice.text


func _draw_stock() -> void:
	if result == null: return
	var values: Array = result.rows[selected]["hourly"]
	var peak := maxi(1, values.max())
	var width := _chart.size.x / values.size()
	for index in values.size():
		var height := _chart.size.y * float(values[index]) / peak
		var x := width * index
		_chart.draw_rect(Rect2(x, 0, width - 3, _chart.size.y), Color(StationUi.LINE, 0.36))
		_chart.draw_rect(Rect2(x, _chart.size.y - height, width - 3, height), StationUi.AMBER if index == SkylabForecast.HOURS else CargoResources.TYPES[selected]["color"])
