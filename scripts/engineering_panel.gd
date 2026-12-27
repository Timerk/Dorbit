extends RefCounted
## The left Hangar column always quotes one step, independently of the rank planner.

const MATERIALS := ["credits", "prometid", "duranium", "promerium", "seprom"]
const Rules := Equipment.Engineering
const Planner := preload("res://scripts/engineering_planner.gd")
const DESCRIPTIONS := {
	"Power": "Increase damage against all targets.",
	"Hunter": "Gain a larger damage bonus against aliens only.",
	"Capacity": "Store more shield charge without changing absorption.",
	"Recovery": "Increase the ship's shield regeneration rate.",
	"Cruise": "Increase both cruise and boost speeds.",
	"Sprint": "Gain a larger speed bonus while boosting only.",
}

var screen: ShipEquipment
var panel: PanelContainer
var planner := Planner.new()
var plan_button: Button
var title: Label
var hint: Label
var warning: HBoxContainer
var paths: Array[Button] = []
var preview: Label
var quote: Label
var art: TextureRect
var rank: Label
var change: HBoxContainer
var metric: Label
var before: Label
var costs: GridContainer
var bill_rows: Array[Label] = []
var held: Array[Label] = []
var required: Array[Label] = []
var fee_label: Label
var next_cost: Label
var rack: HBoxContainer
var empty: VBoxContainer
var level_bar: UiKit.Meter
var max_art: TextureRect
var notice: Label
var buy: Button
var current_id := ""
var path := ""
var target := ""
var last_display: Array = []
var pressed_quote: Array = []
var last_inventory: Dictionary = {}


func build(owner: ShipEquipment, body: Control) -> void:
	screen = owner
	panel = StationUi.card(body)
	panel.custom_minimum_size.x = 320
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.3
	var rows := StationUi.rows(panel, 16)
	rows.add_theme_constant_override("separation", 5)
	var heading := HBoxContainer.new()
	rows.add_child(heading)
	StationUi.heading(heading, "ENGINEERING", 18, StationUi.AMBER).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plan_button = StationUi.button(heading, "PLAN RANKS", toggle_plan)
	StationUi.inspection_cursor(plan_button)
	plan_button.tooltip_text = "Compare specializations and total costs up to +10."
	plan_button.hide()
	empty = VBoxContainer.new()
	empty.alignment = BoxContainer.ALIGNMENT_CENTER
	empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(empty)
	var samples := HBoxContainer.new()
	empty.add_child(samples)
	for model in ["laser", "shield", "engine"]:
		var sample := StationUi.art(samples, model, Vector2(70, 96))
		StationUi.show_art(sample, model, false)
		sample.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var prompt := UiKit.empty(empty, "Select a laser, shield or engine", "Choose a fitted or stored item to compare its upgrades. The specialization stays with that copy through refitting and trade.")
	prompt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	max_art = StationUi.art(rows, "laser", Vector2(140, 138))
	max_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	max_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rack = HBoxContainer.new()
	rack.add_theme_constant_override("separation", 14)
	rack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(rack)
	art = StationUi.art(rack, "laser", Vector2(112, 72))
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.size_flags_horizontal = Control.SIZE_FILL
	rack.draw.connect(draw_mount)
	art.resized.connect(rack.queue_redraw)
	var identity := VBoxContainer.new()
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rack.add_child(identity)
	rank = StationUi.heading(identity, "", 17, StationUi.MUTED)
	title = StationUi.text(identity, "", 28)
	title.add_theme_font_override("font", StationUi.BOLD)
	hint = StationUi.text(identity, "", 18, StationUi.MUTED)
	level_bar = UiKit.meter(rows, StationUi.AMBER)
	level_bar.steps = Rules.MAX_LEVEL
	var options := HBoxContainer.new()
	rows.add_child(options)
	for i in 2:
		var button := StationUi.button(options, "", choose.bind(i))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		StationUi.tab(button)
		StationUi.inspection_cursor(button)
		paths.append(button)
	before = UiKit.stat(rows, "", "", FlightHud.INK, 19)
	change = before.get_parent()
	metric = change.get_child(0)
	metric.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	before.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var arrow := StationUi.text(change, "→", 20, StationUi.MUTED)
	arrow.autowrap_mode = TextServer.AUTOWRAP_OFF
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	preview = StationUi.heading(change, "", 24, FlightHud.GREEN)
	preview.add_theme_font_override("font", StationUi.BOLD)
	quote = UiKit.section(rows, "Upgrade", "", StationUi.AMBER)
	costs = GridContainer.new()
	costs.columns = 4
	costs.add_theme_constant_override("v_separation", 4)
	costs.add_theme_constant_override("h_separation", 14)
	rows.add_child(costs)
	costs.add_child(Control.new())
	fee_label = StationUi.text(costs, "FOUNDRY", 16, StationUi.MUTED)
	amount("HELD", StationUi.MUTED)
	next_cost = amount("", StationUi.MUTED)
	for key in MATERIALS:
		costs.add_child(planner.resource_icon(key, 24))
		var label := StationUi.text(costs, "Credits" if key == "credits" else CargoResources.TYPES[key]["name"], 18)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bill_rows.append(label)
		held.append(amount("", FlightHud.INK))
		required.append(amount("", FlightHud.INK))
	notice = StationUi.text(rows, "", 16, StationUi.AMBER)
	warning = HBoxContainer.new()
	warning.alignment = BoxContainer.ALIGNMENT_CENTER
	warning.add_theme_constant_override("separation", 8)
	rows.add_child(warning)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(22, 22)
	icon.draw.connect(func(): HudPalette.symbol(icon, "warning", icon.size * 0.5 + Vector2.DOWN * 2, 9, StationUi.AMBER))
	warning.add_child(icon)
	StationUi.text(warning, "First choice is permanent", 18, StationUi.AMBER).autowrap_mode = TextServer.AUTOWRAP_OFF
	buy = StationUi.button(rows, "", purchase)
	buy.button_down.connect(func(): pressed_quote = last_display)
	StationUi.primary(buy)
	StationUi.inspection_cursor(buy)
	buy.add_theme_font_size_override("font_size", 18)
	buy.custom_minimum_size.y = 46
	planner.build(body, select_rank)
	panel.hidden.connect(reset_selection)
	panel.hide()


func amount(value: String, color: Color) -> Label:
	var label := StationUi.heading(costs, value, 18, color)
	label.add_theme_font_override("font", StationUi.FONT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


func draw_mount() -> void:
	if not art.visible: return
	var center := art.get_rect().get_center()
	var radius := minf(art.size.x, art.size.y) * 0.47
	rack.draw_circle(center, radius, Color(StationUi.MUTED, 0.04), true, -1, true)
	rack.draw_arc(center, radius * 0.86, 0, TAU, 80, Color(StationUi.LINE, 0.6), 1.0, true)
	for i in 4:
		var theta := i * PI / 2
		rack.draw_arc(center, radius, theta - 0.54, theta + 0.54, 18, StationUi.LINE, 2.0, true)
		var axis := Vector2.from_angle(theta)
		rack.draw_line(center + (radius - 5) * axis, center + (radius + 3) * axis, StationUi.AMBER, 2.0)


func show_costs(bill: Dictionary, credits: int, stock: Dictionary, discount: int) -> void:
	fee_label.text = "FOUNDRY" if discount == 0 else "FEES  -%d%%" % discount
	next_cost.text = "COST TO +%s" % target
	for i in bill_rows.size():
		var key: String = MATERIALS[i]
		var need: int = bill["credits"] if i == 0 else bill["stock"].get(key, 0)
		var have: int = credits if i == 0 else stock.get(key, 0)
		for j in costs.columns:
			costs.get_child((i + 1) * costs.columns + j).visible = need > 0
		held[i].text = "—" if i > 0 and stock.is_empty() else UiKit.number(have)
		required[i].text = UiKit.number(need)
		required[i].add_theme_color_override("font_color", FlightHud.INK if have >= need else FlightHud.RED)


func show_change(item: Dictionary, proposed: Dictionary) -> void:
	metric.text = {"Power": "Damage", "Hunter": "Alien damage", "Recovery": "Regen bonus",
		"Capacity": "Shield", "Cruise": "Cruise · m/s", "Sprint": "Boost · m/s"}[path]
	before.text = stat_value(item)
	preview.text = stat_value(proposed)
	change.tooltip_text = "Now   %s\n+%s      %s" % [bonus(item), target, bonus(proposed)]


func stat_value(item: Dictionary) -> String:
	var info := Rules.stats(item)
	match path:
		"Power": return number(info["damage"])
		"Hunter": return number(info["damage"] * (1.0 + info.get("npc_bonus", 0.0)))
		"Capacity": return number(info["shield"])
		"Recovery": return number(info.get("regen_bonus", 0.0) * 100) + "%"
		"Cruise": return number(info["speed"])
		_: return number(info["speed"] + info.get("boost_extra", 0.0))


func choose(index: int) -> void:
	if not paths[index].is_visible_in_tree() or current_id != screen.selected_item:
		return
	path = paths[index].get_meta("specialization")
	paths[index].set_pressed_no_signal(true)
	refresh()


func purchase() -> void:
	if not buy.is_visible_in_tree() or buy.disabled:
		return
	# A reply or a different selection can arrive between press and release.
	refresh()
	if not buy.disabled and is_same(pressed_quote, last_display):
		screen.sector.session.combat.request_station("engineer", current_id, path, target)
	pressed_quote = []


func reset_selection() -> void:
	if planner.panel.visible:
		close_plan()
	last_display = []
	pressed_quote = []
	last_inventory = {}
	current_id = ""
	path = ""
	buy.disabled = true


func close_plan() -> void:
	planner.panel.hide()
	screen.equipment_panels.show()
	plan_button.text = "PLAN RANKS"
	plan_button.tooltip_text = "Compare specializations and total costs up to +10."


func toggle_plan() -> void:
	if not plan_button.is_visible_in_tree() or current_id != screen.selected_item:
		return
	if planner.panel.visible:
		close_plan()
		plan_button.grab_focus()
		return
	screen.equipment_panels.hide()
	screen.clear_proposal()
	planner.panel.show()
	plan_button.text = "BACK TO GEAR"
	plan_button.tooltip_text = "Close the preview and show slots and storage."
	select_rank(Rules.MAX_LEVEL)
	if planner.panel.visible:
		planner.ranks.back().grab_focus()


func select_rank(value: int) -> void:
	if planner.panel.is_visible_in_tree() and current_id == screen.selected_item:
		planner.rank = value
		planner.ranks[value - 1].set_pressed_no_signal(true)
		refresh()


func refresh() -> void:
	var inventory := screen.inventory()
	var item: Dictionary = inventory.get("items", {}).get(screen.selected_item, {})
	var stock: Dictionary = screen.sector.session.combat.lab_snapshot.get("inventory", {})
	var credits := screen.sector.credits
	var blocked := StationUi.blocker(screen.sector)
	var intel := int(inventory.get("expedition", {}).get("intel", 0))
	var level := int(item.get("level", 0))
	var discount := ExpeditionSites.discount(Expedition.state(inventory))
	var options := Rules.choices(item)
	var changed := current_id != screen.selected_item
	if changed or not path in options:
		path = "" if options.is_empty() else options[0]
	current_id = screen.selected_item
	path = item.get("specialization", path)
	var available := not options.is_empty()
	var can_advance := available and level < Rules.MAX_LEVEL
	if planner.panel.visible and (changed or not can_advance):
		var focus := panel.get_viewport().gui_get_focus_owner()
		if focus != null and (planner.panel.is_ancestor_of(focus) or panel.is_ancestor_of(focus)):
			(plan_button if can_advance else screen.engineering_button).grab_focus()
		close_plan()
	var boosts := screen.sector.player.resource_boosts
	var display := [screen.selected_item, level, item.get("model"), item.get("specialization"), item.get("ship"), item.get("slot"),
		path, credits, stock, blocked, intel, discount, inventory.get("revision"), planner.panel.visible, planner.rank]
	if planner.panel.visible:
		display.append(Research.state(inventory))
		for group: String in ["lasers", "shields", "engines"]:
			display.append(ResourceBoosts.bonus(boosts, group))
		display.append(ResourceBoosts.remaining(boosts, "lasers"))
	if is_same(inventory, last_inventory) and display == last_display:
		return
	last_inventory = inventory
	last_display = display.duplicate(true)
	plan_button.visible = can_advance
	level_bar.share = float(level) / Rules.MAX_LEVEL
	for i in paths.size():
		paths[i].visible = available and level == 0
		if available:
			paths[i].set_meta("specialization", options[i])
			paths[i].text = options[i].to_upper()
			paths[i].tooltip_text = DESCRIPTIONS[options[i]]
			paths[i].set_pressed_no_signal(path == options[i])
	warning.visible = can_advance and level == 0
	empty.visible = not available
	rack.visible = available
	rank.visible = available
	level_bar.visible = available
	max_art.visible = available and not can_advance
	art.visible = can_advance
	art.custom_minimum_size.x = 168 if planner.panel.visible else 144
	rack.queue_redraw()
	rack.size_flags_vertical = Control.SIZE_EXPAND_FILL if can_advance else Control.SIZE_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if can_advance else HORIZONTAL_ALIGNMENT_CENTER
	rank.horizontal_alignment = title.horizontal_alignment
	hint.horizontal_alignment = title.horizontal_alignment
	for control: Control in [change, quote.get_parent(), costs, notice, buy]:
		control.visible = can_advance
	buy.disabled = not can_advance
	if not available:
		return
	var model: String = item["model"]
	if art.get_meta("model", "") != model:
		StationUi.show_art(art, model, false)
		art.set_meta("model", model)
		MenuMotion.fade_in(art, MenuMotion.PAGE_FADE, 0.0, MenuMotion.CARD_ALPHA)
	title.text = Equipment.MODELS[model]["name"]
	var location := "Stored" if item["ship"].is_empty() else "Fitted"
	rank.text = "%s   /   RANK +%d" % [location.to_upper(), level]
	hint.visible = level > 0
	hint.text = path
	if not can_advance:
		StationUi.show_art(max_art, model, false)
		hint.text = "%s  /  Maximum\n%s" % [path, bonus(item)]
		return
	target = str(level + 1)
	var proposed := item.duplicate()
	proposed.merge({"specialization": path, "level": level + 1}, true)
	quote.text = "RANK +%d → +%s" % [level, target]
	show_change(item, proposed)
	show_costs(Rules.cost(item, inventory), credits, stock, discount)
	if blocked.is_empty() and stock.is_empty():
		blocked = "Foundry stock unavailable."
	if blocked.is_empty():
		blocked = Rules.blocker(inventory, item, path, credits, stock)
	notice.text = blocked if not blocked.is_empty() else ("Guaranteed   /   Surveys for +6     %d / 3" % intel if intel < 3 else "Guaranteed   /   Advanced engineering unlocked")
	notice.visible = not planner.panel.visible or not blocked.is_empty()
	notice.add_theme_color_override("font_color", FlightHud.RED if not blocked.is_empty() else StationUi.MUTED)
	buy.text = "UPGRADE TO +%s   /   %s" % [target, path.to_upper()]
	buy.disabled = not blocked.is_empty()
	if planner.panel.visible:
		planner.display(inventory, current_id, boosts, credits, stock)


static func number(value: float) -> String:
	return Planner.number(value)


static func bonus(item: Dictionary) -> String:
	var info := Rules.stats(item)
	if info["kind"] == "laser":
		return "%s damage / %s vs aliens" % [number(info["damage"]), number(info["damage"] * (1.0 + info.get("npc_bonus", 0.0)))]
	if info["shield"] > 0:
		return "%s shield / %s%% regen bonus / %d%% absorbed" % [number(info["shield"]), number(info.get("regen_bonus", 0.0) * 100), roundi(info["absorption"] * 100)]
	if info["speed"] > 0:
		return "%s cruise / %s boost (m/s)" % [number(info["speed"]), number(info["speed"] + info.get("boost_extra", 0.0))]
	return StationUi.bonus(item["model"])
