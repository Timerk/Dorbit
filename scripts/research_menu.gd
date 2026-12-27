class_name ResearchMenu
extends PanelContainer
## Skill tree page. The server validates points, prerequisites and Skylab stock.

const SIZE := Vector2(1150, 690)
const ORDER_HEIGHT := 156.0
var row_titles: Dictionary[String, Label] = {}
var meters: Dictionary[String, UiKit.Meter] = {}
var illustrations: Dictionary[String, TextureRect] = {}
var row_totals: Dictionary[String, Label] = {}
var costs: GridContainer
var material_rows: Dictionary[String, HBoxContainer] = {}
var material_need: Dictionary[String, Label] = {}
var material_held: Dictionary[String, Label] = {}
var stock_amounts: Dictionary[String, Label] = {}
var next_effect: Label
var blocker: Label
var sector: Sector
var selected := "reinforced_plating"
var nodes: Dictionary[String, Button] = {}
var titles: Dictionary[String, Label] = {}
var levels: Dictionary[String, Label] = {}
var connectors: Dictionary[String, ColorRect] = {}
var summary: Label
var detail_title: Label
var detail_row: Label
var detail_image: TextureRect
var artwork: Dictionary[String, Texture2D] = {}
var detail_effect: Label
var prerequisite: Label
var detail_cost: Label
var needed: Label
var held_amounts: Label
var learn_button: Button
var reset_button: Button
var test_points_button: Button
var stock_label: Label
var status: Label


## Resolve the live HUD palette after initialization and after settings changes.
func row_color(row: String) -> Color:
	match row:
		"defense": return FlightHud.CYAN
		"economy": return Color("c99bff")
		_: return Color("ff7a5c")


func _ready() -> void:
	StationUi.frame(self, SIZE)
	var rows := StationUi.rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	var notes := StationUi.header_notes(StationUi.header(rows, "RESEARCH", "INDUSTRY"))
	status = StationUi.header_reply(notes)
	summary = StationUi.heading(notes, "", 17, StationUi.MUTED)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	summary.mouse_filter = Control.MOUSE_FILTER_PASS
	summary.tooltip_text = "Earn research points from station quests."
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)
	var tree := StationUi.card(body)
	tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tree.size_flags_stretch_ratio = 1.8
	var tree_rows := StationUi.rows(tree, 16)
	tree_rows.add_theme_constant_override("separation", 8)
	for row: String in Research.ROWS:
		var section := UiKit.section(tree_rows, Research.ROW_NAMES[row], "", row_color(row))
		row_titles[row] = section.get_parent().get_child(0)
		row_totals[row] = section
		var line := HBoxContainer.new()
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
		line.add_theme_constant_override("separation", 0)
		tree_rows.add_child(line)
		for id: String in Research.ROWS[row]:
			if line.get_child_count() > 0:
				var connector := ColorRect.new()
				connector.custom_minimum_size = Vector2(18, 3)
				connector.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				connector.mouse_filter = Control.MOUSE_FILTER_IGNORE
				line.add_child(connector)
				connectors[id] = connector
			skill_node(line, id)
	var detail := StationUi.card(body)
	detail.custom_minimum_size.x = 370
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var detail_rows := StationUi.rows(detail, 16)
	detail_rows.add_theme_constant_override("separation", 8)
	detail_row = StationUi.heading(detail_rows, "", 16)
	detail_title = StationUi.text(detail_rows, "", 30)
	detail_title.add_theme_font_override("font", StationUi.BOLD)
	detail_image = TextureRect.new()
	detail_image.material = StationUi.thumbnail()
	detail_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	detail_image.custom_minimum_size = Vector2(0, 96)
	detail_image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	detail_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	detail_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_rows.add_child(detail_image)
	detail_effect = UiKit.stat(detail_rows, "Current", "")
	next_effect = UiKit.stat(detail_rows, "Next", "", FlightHud.GREEN)
	detail_rows.add_child(HSeparator.new())
	# The next level can need one to three minerals or show a blocker. Reserve the
	# tallest case so researching never moves the figures or resizes the artwork.
	var order := VBoxContainer.new()
	order.add_theme_constant_override("separation", 8)
	order.custom_minimum_size.y = ORDER_HEIGHT
	detail_rows.add_child(order)
	costs = GridContainer.new()
	costs.columns = 3
	costs.add_theme_constant_override("h_separation", 20)
	costs.add_theme_constant_override("v_separation", 0)
	order.add_child(costs)
	detail_cost = StationUi.text(costs, "NEXT LEVEL\nResearch point", 18)
	detail_cost.autowrap_mode = TextServer.AUTOWRAP_OFF
	detail_cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	needed = cost_figure("NEED\n1", FlightHud.INK)
	held_amounts = cost_figure("", StationUi.DISABLED_INK)
	prerequisite = StationUi.text(order, "", 17, StationUi.AMBER)
	blocker = StationUi.text(order, "", 17, StationUi.AMBER)
	learn_button = StationUi.button(detail_rows, "RESEARCH", learn)
	StationUi.primary(learn_button)
	reset_button = StationUi.button(detail_rows, "RESET TREE", func(): sector.session.combat.request_station("research_reset", ""))
	reset_button.add_theme_color_override("font_disabled_color", StationUi.DISABLED_INK)
	test_points_button = StationUi.button(detail_rows, "Preview: +%d research points" % PilotStore.PREVIEW_RESEARCH_GRANT, func(): sector.session.combat.request_station("test_research", ""))
	test_points_button.tooltip_text = "Adds saved test research points on an authorized preview server."
	test_points_button.hide()
	var stock_row := HBoxContainer.new()
	stock_row.add_theme_constant_override("separation", 12)
	rows.add_child(stock_row)
	stock_label = StationUi.heading(stock_row, "FOUNDRY STOCK", 15, StationUi.MUTED)
	for resource: String in ["prometid", "duranium", "promerium", "seprom"]:
		var material := HBoxContainer.new()
		material.add_theme_constant_override("separation", 8)
		costs.add_child(material)
		material_rows[resource] = material
		mineral_icon(material, resource, 24)
		StationUi.text(material, CargoResources.TYPES[resource]["name"], 18).autowrap_mode = TextServer.AUTOWRAP_OFF
		material_need[resource] = cost_figure("", FlightHud.INK)
		material_held[resource] = cost_figure("", StationUi.DISABLED_INK)
		mineral_icon(stock_row, resource, 36)
		StationUi.text(stock_row, CargoResources.TYPES[resource]["name"], 17, StationUi.MUTED).autowrap_mode = TextServer.AUTOWRAP_OFF
		var amount := StationUi.heading(stock_row, "", 17)
		amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stock_amounts[resource] = amount
	get_viewport().size_changed.connect(fit_window)
	fit_window()
	hide()


func cost_figure(content: String, color: Color) -> Label:
	var figure := StationUi.text(costs, content, 18, color)
	figure.autowrap_mode = TextServer.AUTOWRAP_OFF
	figure.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return figure


func mineral_icon(parent: Node, resource: String, pixels: int) -> void:
	var icon := TextureRect.new()
	icon.texture = load("res://assets/ui/resources/%s.png" % resource)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(pixels, pixels)
	icon.material = StationUi.thumbnail()
	parent.add_child(icon)


func skill_node(parent: Node, id: String) -> void:
	var button := StationUi.button(parent, "", func(): selected = id)
	button.custom_minimum_size = Vector2(124, 152)
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	StationUi.inspection_cursor(button)
	button.toggle_mode = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var active := StationUi.chamfer(Color("362718"), StationUi.AMBER, 0, 10)
	active.set_border_width_all(2)
	active.border_width_left = 5
	for state: String in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, active)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	button.add_child(rows)
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rows.offset_left = 8
	rows.offset_right = -8
	rows.offset_top = 4
	rows.offset_bottom = -8
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	artwork[id] = load("res://assets/ui/research/%s.png" % id)
	var illustration := TextureRect.new()
	illustration.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	illustration.texture = artwork[id]
	illustration.material = StationUi.thumbnail()
	illustrations[id] = illustration
	illustration.size_flags_vertical = Control.SIZE_EXPAND_FILL
	illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(illustration)
	var name_label := StationUi.text(rows, Research.SKILLS[id]["name"], 17)
	name_label.add_theme_font_override("font", StationUi.BOLD)
	name_label.add_theme_constant_override("line_spacing", -4)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles[id] = name_label
	levels[id] = StationUi.heading(rows, "", 14, Color.WHITE)
	levels[id].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	levels[id].mouse_filter = Control.MOUSE_FILTER_IGNORE
	meters[id] = UiKit.meter(rows)
	meters[id].steps = Research.MAX_LEVEL
	nodes[id] = button


func research() -> Dictionary:
	return Research.state(StationUi.inventory(sector))


func stock() -> Dictionary:
	return {} if StationUi.offline_preview(sector) else sector.session.combat.lab_snapshot.get("inventory", {})


func learn() -> void:
	if not learn_button.disabled:
		sector.session.combat.request_station("research", selected)


func fit_window() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(self, SIZE)
	else:
		StationUi.centered(self, SIZE)


func open() -> void:
	if not StationUi.can_open(sector):
		return
	if sector.main_menu.route_page("research"):
		return
	sector.set_paused(true)
	fit_window()
	show()
	# Refresh lab stock, which only arrives with station replies.
	sector.session.combat.request_lab()


func close() -> void:
	hide()
	sector.set_paused(false)


func _process(_delta: float) -> void:
	if not visible:
		return
	var data := research()
	var lab := stock()
	var spent := Research.spent(data)
	var points := int(data["points"])
	StationUi.set_text(summary, "%s RESEARCH %s  /  %d OF %d LEVELS" % [UiKit.number(points), "POINT" if points == 1 else "POINTS", spent, Research.SPENT_CAP])
	for key: String in row_titles:
		var total := 0
		for skill_id: String in Research.ROWS[key]:
			total += Research.level(data, skill_id)
		StationUi.set_text(row_totals[key], "%d / %d" % [total, Research.ROWS[key].size() * Research.MAX_LEVEL])
		var heading := row_titles[key]
		if heading.get_theme_color("font_color") != row_color(key):
			heading.add_theme_color_override("font_color", row_color(key))
	for id: String in nodes:
		var current := Research.level(data, id)
		var previous := Research.previous_skill(id)
		var unlocked := previous.is_empty() or Research.level(data, previous) >= Research.MAX_LEVEL
		nodes[id].set_pressed_no_signal(id == selected)
		var accent := row_color(Research.row(id))
		levels[id].modulate = accent if unlocked else StationUi.DISABLED_INK
		illustrations[id].modulate.a = 1.0 if unlocked else 0.55
		meters[id].color = accent
		meters[id].share = float(current) / Research.MAX_LEVEL
		var state := "%d / %d" % [current, Research.MAX_LEVEL]
		if not unlocked:
			state = "LOCKED"
		elif current == 0:
			state = "AVAILABLE"
		elif current == Research.MAX_LEVEL:
			state = "MAXED"
		StationUi.set_text(levels[id], state)
		if connectors.has(id):
			connectors[id].color = accent if unlocked else StationUi.LINE
	var skill: Dictionary = Research.SKILLS[selected]
	var row := Research.row(selected)
	var current := Research.level(data, selected)
	StationUi.set_text(detail_row, "%s  /  LEVEL %d OF %d" % [Research.ROW_NAMES[row].to_upper(), current, Research.MAX_LEVEL])
	StationUi.set_text(detail_title, skill["name"])
	if detail_row.get_theme_color("font_color") != row_color(row):
		detail_row.add_theme_color_override("font_color", row_color(row))
	if detail_image.texture != artwork[selected]:
		detail_image.texture = artwork[selected]
	StationUi.set_text(detail_effect, "No bonus" if current == 0 else skill.text % Research.format_value(selected, skill["values"][current - 1]))
	var top := current >= Research.MAX_LEVEL
	var next_color := StationUi.MUTED if top else FlightHud.GREEN
	if next_effect.get_theme_color("font_color") != next_color:
		next_effect.add_theme_color_override("font_color", next_color)
	StationUi.set_text(next_effect, "Maximum level" if top else skill.text % Research.format_value(selected, skill["values"][current]))
	var cost := Research.cost(data, selected)
	var previous := Research.previous_skill(selected)
	prerequisite.visible = not previous.is_empty() and Research.level(data, previous) < Research.MAX_LEVEL
	if prerequisite.visible:
		StationUi.set_text(prerequisite, "Complete %s  ·  %d / %d" % [Research.SKILLS[previous]["name"], Research.level(data, previous), Research.MAX_LEVEL])
	var maxed := cost.is_empty()
	needed.visible = not maxed
	held_amounts.visible = not maxed
	StationUi.set_text(detail_cost, "Fully researched." if maxed else "NEXT LEVEL\nResearch point")
	StationUi.set_text(held_amounts, "HELD\n" + UiKit.number(points))
	for resource: String in material_rows:
		var used := cost.has(resource)
		material_rows[resource].visible = used
		material_need[resource].visible = used
		material_held[resource].visible = used
		if used:
			StationUi.set_text(material_need[resource], UiKit.number(cost[resource]))
			StationUi.set_text(material_held[resource], UiKit.number(int(lab.get(resource, 0))))
	var station := StationUi.blocker(sector)
	var reason := station
	if reason.is_empty():
		reason = Research.learn_blocker(data, selected, lab)
	blocker.visible = not reason.is_empty() and not prerequisite.visible and not cost.is_empty()
	StationUi.set_text(blocker, reason)
	learn_button.disabled = not reason.is_empty()
	learn_button.tooltip_text = reason
	var price := Research.reset_price(data)
	reset_button.text = "RESET TREE  /  %s CR" % UiKit.number(price)
	var reset_reason := station
	if reset_reason.is_empty() and spent == 0:
		reset_reason = "No skills to reset."
	if reset_reason.is_empty() and sector.credits < price:
		reset_reason = "Insufficient credits."
	reset_button.disabled = not reset_reason.is_empty()
	reset_button.tooltip_text = reset_reason if not reset_reason.is_empty() else "Refund every research point. Consumed Foundry materials are not returned; the next reset costs twice as much."
	test_points_button.visible = not StationUi.offline_preview(sector) and sector.session.combat.preview_tools_available
	var points_reason := station
	if points_reason.is_empty() and int(data["points"]) >= Research.MAX_POINTS:
		points_reason = "Research point limit reached."
	test_points_button.disabled = not points_reason.is_empty()
	test_points_button.tooltip_text = points_reason if not points_reason.is_empty() else "Adds saved test research points on an authorized preview server."
	for resource: String in stock_amounts:
		StationUi.set_text(stock_amounts[resource], UiKit.number(int(lab.get(resource, 0))))
	var message := station if not station.is_empty() else StationUi.message(sector)
	StationUi.set_text(status, "" if blocker.visible and message == reason else message)
