extends RefCounted
## The left Hangar column. Slots and storage stay available to compare copies.

const MATERIALS := ["credits", "prometid", "duranium", "promerium", "seprom"]
const Rules := Equipment.Engineering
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
var title: Label
var track: Array[ColorRect] = []
var hint: Label
var paths: Array[Button] = []
var preview: Label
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
var rack: HBoxContainer
var empty: VBoxContainer
var level_bar: HBoxContainer
var max_art: TextureRect
var notice: Label
var buy: Button
var current_id := ""
var path := ""
var target := ""
var last_display: Array = []


func build(owner: ShipEquipment, body: Control) -> void:
	screen = owner
	panel = StationUi.card(body)
	panel.custom_minimum_size.x = 320
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.3
	var rows := StationUi.rows(panel, 12)
	rows.add_theme_constant_override("separation", 5)
	var heading := HBoxContainer.new()
	rows.add_child(heading)
	StationUi.heading(heading, "ENGINEERING", 18, StationUi.AMBER).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rank = StationUi.heading(heading, "", 16, FlightHud.CYAN)
	empty = VBoxContainer.new()
	empty.alignment = BoxContainer.ALIGNMENT_CENTER
	empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(empty)
	var samples := HBoxContainer.new()
	empty.add_child(samples)
	for model in ["laser", "shield", "engine"]:
		var sample := StationUi.art(samples, model, Vector2(70, 96))
		sample.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var prompt := StationUi.text(empty, "Select a laser, shield or engine", 22)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	StationUi.text(empty, "Choose a fitted or stored item to compare its upgrades. The specialization stays with that copy through refitting and trade.", 17, StationUi.MUTED)
	max_art = StationUi.art(rows, "laser", Vector2(140, 138))
	max_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	max_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rack = HBoxContainer.new()
	rack.add_theme_constant_override("separation", 14)
	rack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(rack)
	art = StationUi.art(rack, "laser", Vector2(94, 72))
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.size_flags_horizontal = Control.SIZE_FILL
	art.draw.connect(draw_mount)
	var identity := VBoxContainer.new()
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rack.add_child(identity)
	title = StationUi.text(identity, "", 24)
	title.add_theme_font_override("font", StationUi.BOLD)
	hint = StationUi.text(identity, "", 16, StationUi.MUTED)
	level_bar = HBoxContainer.new()
	rows.add_child(level_bar)
	for i in Rules.MAX_LEVEL:
		var pip := ColorRect.new()
		pip.custom_minimum_size.y = 5
		pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		level_bar.add_child(pip)
		track.append(pip)
	var options := HBoxContainer.new()
	rows.add_child(options)
	for i in 2:
		var button := StationUi.button(options, "", choose.bind(i))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		StationUi.tab(button)
		paths.append(button)
	change = HBoxContainer.new()
	change.add_theme_constant_override("separation", 10)
	rows.add_child(change)
	metric = StationUi.text(change, "", 17)
	metric.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	before = StationUi.heading(change, "", 18, StationUi.MUTED)
	before.add_theme_font_override("font", StationUi.FONT)
	StationUi.text(change, "to", 16, StationUi.MUTED).autowrap_mode = TextServer.AUTOWRAP_OFF
	preview = StationUi.heading(change, "", 21, Color("a7e277"))
	preview.add_theme_font_override("font", StationUi.BOLD)
	costs = GridContainer.new()
	costs.columns = 4
	costs.add_theme_constant_override("v_separation", 1)
	costs.add_theme_constant_override("h_separation", 14)
	rows.add_child(costs)
	costs.add_child(Control.new())
	fee_label = StationUi.text(costs, "FOUNDRY", 15, StationUi.MUTED)
	for heading_text in ["HELD", "COST"]:
		amount(heading_text, StationUi.MUTED)
	for key in MATERIALS:
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(21, 21)
		icon.texture = preload("res://assets/ui/menu/wallet.svg") if key == "credits" else load("res://assets/ui/resources/%s.png" % key)
		if key == "credits":
			icon.modulate = StationUi.AMBER
		costs.add_child(icon)
		var label := StationUi.text(costs, "Credits" if key == "credits" else CargoResources.TYPES[key]["name"], 17)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		bill_rows.append(label)
		held.append(amount("", FlightHud.INK))
		required.append(amount("", FlightHud.CYAN))
	notice = StationUi.text(rows, "", 16, StationUi.AMBER)
	buy = StationUi.button(rows, "", purchase)
	StationUi.primary(buy)
	buy.add_theme_font_size_override("font_size", 18)
	buy.custom_minimum_size.y = 42
	panel.hide()


func amount(value: String, color: Color) -> Label:
	var label := StationUi.heading(costs, value, 16, color)
	label.add_theme_font_override("font", StationUi.FONT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


func draw_mount() -> void:
	var center := art.size * 0.5
	var radius := minf(center.x, center.y) - 3.0
	for i in 4:
		var theta := i * PI / 2
		art.draw_arc(center, radius, theta - 0.44, theta + 0.44, 16, StationUi.LINE, 1.5, true)
		var axis := Vector2.from_angle(theta)
		art.draw_line(center + (radius - 2) * axis, center + (radius + 2) * axis, FlightHud.CYAN, 1.5)


func show_costs(bill: Dictionary, credits: int, stock: Dictionary, discount: int) -> void:
	fee_label.text = "FOUNDRY" if discount == 0 else "FEES  -%d%%" % discount
	for i in bill_rows.size():
		var key: String = MATERIALS[i]
		var need: int = bill["credits"] if i == 0 else bill["stock"].get(key, 0)
		var have: int = credits if i == 0 else stock.get(key, 0)
		for j in costs.columns:
			costs.get_child((i + 1) * costs.columns + j).visible = need > 0
		held[i].text = StationShop.credits_text(have)
		required[i].text = StationShop.credits_text(need)
		required[i].add_theme_color_override("font_color", FlightHud.CYAN if have >= need else FlightHud.RED)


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
	path = paths[index].text
	paths[index].set_pressed_no_signal(true)
	refresh()


func purchase() -> void:
	if not buy.disabled and current_id == screen.selected_item:
		screen.sector.session.combat.request_station("engineer", current_id, path, target)


func refresh() -> void:
	var inventory := screen.inventory()
	var item: Dictionary = inventory["items"].get(screen.selected_item, {})
	var stock: Dictionary = screen.sector.session.combat.lab_snapshot.get("inventory", {})
	var credits := screen.sector.credits
	var blocked := StationUi.blocker(screen.sector)
	var intel := int(inventory.get("expedition", {}).get("intel", 0))
	var level := int(item.get("level", 0))
	var discount := ExpeditionSites.discount(Expedition.state(inventory))
	var display := [screen.selected_item, level, item.get("model"), item.get("specialization"), path, credits, stock, blocked, intel, discount]
	if display == last_display:
		return
	last_display = display
	var options := Rules.choices(item)
	if current_id != screen.selected_item or not path in options:
		path = "" if options.is_empty() else options[0]
	current_id = screen.selected_item
	path = item.get("specialization", path)
	var available := not options.is_empty()
	var can_advance := available and level < Rules.MAX_LEVEL
	for i in track.size():
		track[i].color = StationUi.AMBER if i < level else (FlightHud.CYAN if i == level else StationUi.LINE)
	for i in paths.size():
		paths[i].visible = available and level == 0
		if available:
			paths[i].text = options[i]
			paths[i].tooltip_text = DESCRIPTIONS[options[i]]
			paths[i].set_pressed_no_signal(path == options[i])
	empty.visible = not available
	rack.visible = available
	rank.visible = available
	level_bar.visible = available
	max_art.visible = available and not can_advance
	art.visible = can_advance
	rack.size_flags_vertical = Control.SIZE_EXPAND_FILL if can_advance else Control.SIZE_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if can_advance else HORIZONTAL_ALIGNMENT_CENTER
	hint.horizontal_alignment = title.horizontal_alignment
	for control: Control in [change, costs, notice, buy]:
		control.visible = can_advance
	buy.disabled = true
	if not available:
		return
	var model: String = item["model"]
	if art.get_meta("model", "") != model:
		StationUi.show_art(art, model, false)
		art.set_meta("model", model)
		MenuMotion.fade_in(art, MenuMotion.PAGE_FADE, 0.0, MenuMotion.CARD_ALPHA)
	title.text = Equipment.MODELS[model]["name"]
	rank.text = "+%d / %d" % [level, Rules.MAX_LEVEL]
	hint.text = "Specialization is permanent" if level == 0 else "%s  /  Permanent" % path
	if not can_advance:
		StationUi.show_art(max_art, model, false)
		hint.text = "%s  /  Maximum\n%s" % [path, bonus(item)]
		return
	target = str(level + 1)
	var proposed := item.duplicate()
	proposed.merge({"specialization": path, "level": level + 1}, true)
	show_change(item, proposed)
	show_costs(Rules.cost(item, inventory), credits, stock, discount)
	if blocked.is_empty():
		blocked = Rules.blocker(inventory, item, path, credits, stock)
	notice.text = blocked if not blocked.is_empty() else ("Surveys for +6     %d / 3" % intel if intel < 3 else "Advanced engineering unlocked")
	notice.add_theme_color_override("font_color", FlightHud.RED if not blocked.is_empty() else StationUi.MUTED)
	buy.text = "UPGRADE TO +%s  /  %s" % [target, path.to_upper()]
	buy.disabled = not blocked.is_empty()


static func number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0")


static func bonus(item: Dictionary) -> String:
	var info := Rules.stats(item)
	if info["kind"] == "laser":
		return "%s damage / %s vs aliens" % [number(info["damage"]), number(info["damage"] * (1.0 + info.get("npc_bonus", 0.0)))]
	if info["shield"] > 0:
		return "%s shield / %s%% regen / %d%% absorbed" % [number(info["shield"]), number(info.get("regen_bonus", 0.0) * 100), roundi(info["absorption"] * 100)]
	if info["speed"] > 0:
		return "%s cruise / %s boost (m/s)" % [number(info["speed"]), number(info["speed"] + info.get("boost_extra", 0.0))]
	return StationUi.bonus(item["model"])
