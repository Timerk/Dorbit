class_name SkylabForecastPanel
extends MarginContainer
## A sibling of the station. No module actions or transaction controls here.

signal back

const COLUMNS := ["RESOURCE", "NOW", "MADE", "USED", "NET", "IN 24H", "FIRST FULL", "FIRST EMPTY"]
const GAIN := Color("79dcbd")
const NAME_WIDTH := 187

var selected := ""
var buttons := {}
var back_button: Button
var details_button: Button
var cells := {}
var links := {}
var outlooks := {}
var _trends := {}
var _summary_columns: Array[Control] = []
var _detail_columns: Array[Control] = []
var result: SkylabForecast
var _pending: SkylabForecast
var _worker := Thread.new()
var _timer := Timer.new()
var _state: Label
var _title: Label
var _detail: Label
var _history: VBoxContainer
var _chart: Control
var _milestones: Array[Label] = []
var _advice: Label
var _reason: Label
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
			_set_details(false)
			result = null)
	var body := StationUi.rows(self, 14)
	var header := StationUi.header(body, "Production forecast", "FOUNDRY   /   NEXT 24 HOURS", 32)
	var line := StationUi.header_row(header)
	line.add_theme_constant_override("separation", 14)
	_state = StationUi.heading(line, "", 15, StationUi.MUTED)
	details_button = StationUi.button(line, "", func(): _set_details(details_button.button_pressed))
	details_button.toggle_mode = true
	details_button.custom_minimum_size.x = 138
	back_button = StationUi.button(line, "Back to modules", back.emit)
	for button: Button in [back_button, details_button]:
		StationUi.inspection_cursor(button)
		button.size_flags_vertical = SIZE_SHRINK_CENTER
		button.custom_minimum_size.y = 42
	var table := StationUi.rows(StationUi.card(body), 8)
	table.add_theme_constant_override("separation", 3)
	var headings := HBoxContainer.new()
	table.add_child(headings)
	StationUi.heading(headings, "   RESOURCE", 16, StationUi.AMBER).custom_minimum_size.x = NAME_WIDTH - 4
	_build_columns(headings, "")
	for ore: String in Skylab.RESOURCES:
		var button := StationUi.button(table, CargoResources.TYPES[ore]["name"], select_resource.bind(ore))
		StationUi.record_entry(button)
		StationUi.inspection_cursor(button)
		button.custom_minimum_size.y = 39
		button.icon = load("res://assets/ui/resources/%s.png" % ore)
		button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		button.add_theme_constant_override("icon_max_width", 32)
		button.add_theme_constant_override("h_separation", 10)
		button.add_theme_font_size_override("font_size", 21)
		buttons[ore] = button
		var row := HBoxContainer.new()
		button.add_child(row)
		row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		row.offset_left = NAME_WIDTH
		_build_columns(row, ore)
	_set_details(false)
	var detail := HBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	detail.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(detail)
	var left := StationUi.card(detail)
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	_history = StationUi.rows(left, 14)
	_title = StationUi.text(_history, "", 23)
	_title.add_theme_font_override("font", StationUi.BOLD)
	_detail = StationUi.text(_history, "", 18, StationUi.MUTED)
	_chart = Control.new()
	_chart.custom_minimum_size.y = 52
	_chart.size_flags_vertical = SIZE_EXPAND_FILL
	_history.add_child(_chart)
	_chart.draw.connect(_draw_stock)
	var milestones := HBoxContainer.new()
	_history.add_child(milestones)
	for i in 4:
		var milestone := StationUi.text(milestones, "", 17, StationUi.MUTED)
		milestone.size_flags_horizontal = SIZE_EXPAND_FILL
		milestone.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT if i == 3 else HORIZONTAL_ALIGNMENT_CENTER
		_milestones.append(milestone)
	var right := StationUi.card(detail)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.18
	var chain := StationUi.rows(right, 14)
	var guidance := VBoxContainer.new()
	guidance.alignment = BoxContainer.ALIGNMENT_CENTER
	guidance.size_flags_vertical = SIZE_EXPAND_FILL
	chain.add_child(guidance)
	_advice = StationUi.text(guidance, "", 22)
	_advice.add_theme_font_override("font", StationUi.BOLD)
	_reason = StationUi.text(guidance, "", 18, StationUi.MUTED)
	chain.add_child(HSeparator.new())
	StationUi.heading(chain, "PRODUCTION CHAIN   /   PER UNIT", 16, StationUi.AMBER)
	_inputs = _link_row(chain, "Inputs")
	_outputs = _link_row(chain, "Feeds")
	var note := StationUi.text(body, "Estimates include scheduled upgrades and robot changes. New orders can change the forecast.", 17, StationUi.MUTED)
	note.tooltip_text = "Assumes zero fractional progress and the default order for sharing Frostspar."


func _build_columns(row: HBoxContainer, ore: String) -> void:
	var header := ore.is_empty()
	var trend: Control
	if header:
		trend = StationUi.heading(row, "24H TREND", 15, StationUi.MUTED)
	else:
		cells[ore] = []
		trend = Control.new()
		row.add_child(trend)
		_trends[ore] = trend
		trend.draw.connect(_draw_trend.bind(trend, ore))
	trend.size_flags_horizontal = SIZE_EXPAND_FILL
	trend.size_flags_stretch_ratio = 1.35
	_summary_columns.append(trend)
	for index in range(1, COLUMNS.size()):
		var label := _number(row, index, COLUMNS[index] if header else "…", 16 if header else 20, StationUi.MUTED if header else FlightHud.INK)
		if index in [2, 3, 6, 7]: _detail_columns.append(label)
		if not header: cells[ore].append(label)
	var outlook := _number(row, 8, "OUTLOOK" if header else "", 16 if header else 19, StationUi.MUTED)
	outlook.size_flags_stretch_ratio = 1.55
	_summary_columns.append(outlook)
	if not header: outlooks[ore] = outlook
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 14
	row.add_child(spacer)
	# All parts of a resource row share one click, hover and keyboard target.
	row.mouse_filter = MOUSE_FILTER_IGNORE
	for child: Control in row.get_children(): child.mouse_filter = MOUSE_FILTER_IGNORE


func _set_details(expanded: bool) -> void:
	for control in _summary_columns: control.visible = not expanded
	for control in _detail_columns: control.visible = expanded
	details_button.set_pressed_no_signal(expanded)
	details_button.text = "Summary" if expanded else "Details"
	if _timer.is_stopped(): _state.text = "—   NOT WITHIN 24H    " if expanded else ""
	if is_visible_in_tree() and buttons.has(selected):
		MenuMotion.fade_in(buttons[selected].get_parent(), MenuMotion.CARD_FADE, 0, MenuMotion.CARD_ALPHA)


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
	StationUi.inspection_cursor(button)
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
	MenuMotion.fade_in(_history, MenuMotion.CARD_FADE, 0, MenuMotion.CARD_ALPHA)


func refresh(snapshot: Dictionary) -> void:
	# Snapshot updates supersede unfinished work without blocking input or
	# taking focus. Only the most recent request can publish a result.
	_pending = SkylabForecast.new(snapshot)
	_state.text = "UPDATING…"
	if result == null:
		for row: Array in cells.values():
			for label: Label in row: label.text = "…"
		for label: Label in outlooks.values(): label.text = ""
		for trend: Control in _trends.values(): trend.queue_redraw()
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
	_state.text = "—   NOT WITHIN 24H    " if details_button.button_pressed else ""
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
		_show_outlook(ore, row)
		_trends[ore].queue_redraw()
	_show_detail()


func _show_outlook(ore: String, row: Dictionary) -> void:
	var label: Label = outlooks[ore]
	var cause := result.limit(ore)
	var module: Dictionary = result.source["modules"][row["plant"]]
	var color := StationUi.MUTED
	if row["empty"] > 0 and row["stock"] == 0:
		label.text = "Empty in " + _short_time(row["empty"])
		color = StationUi.AMBER
	elif row["low"] > 0 and row["stock"] < row["batch"] and row["empty"] < 0:
		label.text = "Low in " + _short_time(row["low"])
		color = StationUi.AMBER
	elif not module["enabled"] or module["level"] == 0:
		label.text = "Offline" if module["level"] > 0 else "Unbuilt"
		color = StationUi.AMBER
	elif module["missing_power"] > 0:
		label.text = "Low power"
		color = StationUi.AMBER
	elif ore == SkylabForecast.CHALK:
		label.text = "Stored only"
	elif not cause.is_empty() and cause != "storage":
		label.text = "Needs " + ("catalyst" if cause == SkylabForecast.CHALK else str(CargoResources.TYPES[cause]["name"]))
		color = StationUi.AMBER
	elif cause == "storage" or row["full"] > 0:
		label.text = "Full in " + _short_time(row["full"]) if row["full"] > 0 else "Storage limit"
	else:
		label.text = "On track"
	label.add_theme_color_override("font_color", color)


func _short_time(seconds: int) -> String:
	var minutes := ceili(seconds / 60.0)
	if minutes < 60: return "%d min" % minutes
	if minutes % 60 == 0: return "%dh" % (minutes / 60)
	return "%dh %02dm" % [minutes / 60, minutes % 60]


func _show_detail() -> void:
	_chart.queue_redraw()
	_title.text = CargoResources.TYPES[selected]["name"] + "   /   Hourly stock"
	_detail.text = ""
	for milestone in _milestones: milestone.text = ""
	_reason.text = ""
	_advice.text = ""
	if result == null: return
	var row: Dictionary = result.rows[selected]
	_title.add_theme_color_override("font_color", CargoResources.TYPES[selected]["color"])
	_title.text += "   ·   Peak " + StationShop.credits_text(row["hourly"].max())
	var module: Dictionary = result.source["modules"][row["plant"]]
	_detail.text = "%s Lv %d  ·  Capacity %s" % [Skylab.MODULES[row["plant"]], module["level"], StationShop.credits_text(result.source["capacities"][selected])]
	if module["upgrade"] != null:
		_detail.text += "  ·  Lv %d in %s" % [module["upgrade"]["targetLevel"], SkylabMenu.duration(module["upgrade"]["finishesAt"] - result.source["server_time"])]
	for index in _milestones.size():
		var hour: int = [1, 6, 12, 24][index]
		_milestones[index].text = "%dh   %s" % [hour, StationShop.credits_text(row["hourly"][hour])]
	var advice := result.advice(selected).split("\n", false, 1)
	_advice.text = advice[0]
	_advice.add_theme_color_override("font_color", StationUi.AMBER if not result.limit(selected).is_empty() or not module["enabled"] or module["missing_power"] > 0 else FlightHud.INK)
	var notes := PackedStringArray()
	if advice.size() > 1: notes.append(advice[1])
	if row["low"] > 0 and row["empty"] < 0:
		notes.append("Below one batch (%d) in %s." % [row["batch"], SkylabMenu.duration(row["low"])])
	if selected in [SkylabForecast.SUN, SkylabForecast.CHALK]:
		notes.append("Catalyst used · %s virtual, %s stored." % [StationShop.credits_text(result.virtual_used), StationShop.credits_text(result.rows[SkylabForecast.CHALK]["used"])])
	_reason.text = "  ".join(notes)
	_reason.visible = not notes.is_empty()


func _draw_trend(plot: Control, ore: String) -> void:
	if result == null: return
	var values: Array = result.rows[ore]["hourly"]
	var peak := maxi(1, values.max())
	var color: Color = CargoResources.TYPES[ore]["color"] if values.max() > 0 else StationUi.LINE
	var points := PackedVector2Array()
	var base := plot.size.y - 7
	var width := plot.size.x - 18
	plot.draw_line(Vector2(0, base), Vector2(width, base), StationUi.LINE)
	for hour in values.size():
		points.append(Vector2(width * hour / SkylabForecast.HOURS, base - (base - 7) * values[hour] / peak))
	plot.draw_polyline(points, color, 2.0, true)
	plot.draw_circle(points[-1], 2.9, color, true, -1, true)


func _draw_stock() -> void:
	if result == null: return
	var values: Array = result.rows[selected]["hourly"]
	var peak := maxi(1, values.max())
	var width := _chart.size.x / values.size()
	for index in values.size():
		var height := _chart.size.y * float(values[index]) / peak
		var x := width * index
		var color: Color = StationUi.AMBER if index == SkylabForecast.HOURS else CargoResources.TYPES[selected]["color"]
		_chart.draw_rect(Rect2(x, 0, width - 3, _chart.size.y), Color(StationUi.LINE, 0.28))
		if height > 0:
			_chart.draw_rect(Rect2(x, _chart.size.y - height, width - 3, height), Color(color, 0.47))
			_chart.draw_rect(Rect2(x, _chart.size.y - height, width - 3, minf(height, 3)), color)
