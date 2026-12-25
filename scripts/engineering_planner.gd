extends RefCounted
## Companion to the single-step purchase card. Rank controls only change this view.

const Plan := preload("res://scripts/engineering_plan.gd")
const Rules := Equipment.Engineering
const GAIN := Color("a7e277")
const SYMBOLS := {
	"Power": preload("res://assets/ui/menu/damage.svg"),
	"Hunter": preload("res://assets/ui/menu/hunter.svg"),
	"Capacity": preload("res://assets/ui/menu/shield.svg"),
	"Recovery": preload("res://assets/ui/menu/recovery.svg"),
	"Cruise": preload("res://assets/ui/menu/speed.svg"),
	"Sprint": preload("res://assets/ui/menu/sprint.svg"),
}
const BENEFITS := {
	"Power": {"stat": "Damage", "label": "Base damage to all targets"},
	"Hunter": {"stat": "Against aliens", "label": "Damage against aliens only"},
	"Capacity": {"stat": "Capacity", "label": "Shield capacity"},
	"Recovery": {"stat": "Regen bonus", "unit": "%", "label": "Shield regeneration bonus"},
	"Cruise": {"stat": "Cruise · m/s", "unit": " m/s", "label": "Cruise and boost speed"},
	"Sprint": {"stat": "Boost · m/s", "unit": " m/s", "label": "Boost speed only"},
}

var panel: PanelContainer
var ranks: Array[Button] = []
var rank := Rules.MAX_LEVEL
var gate: Label
var lock: TextureRect
var summary: VBoxContainer
var gains: HBoxContainer
var totals: GridContainer
var details: VBoxContainer
var toggle: Button
var comparison: GridContainer
var context: Label
var total: Label
var fees: Label
var costs: GridContainer
var advice: Label


func build(body: Control, select: Callable) -> void:
	panel = StationUi.card(body)
	# Reserve the full comparison and bill so changing rank keeps buttons under the pointer.
	panel.custom_minimum_size = Vector2(660, 520)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 2
	var rows := StationUi.rows(panel, 14)
	rows.add_theme_constant_override("separation", 6)
	var strip := HBoxContainer.new()
	rows.add_child(strip)
	StationUi.heading(strip, "PREVIEW   ", 17, StationUi.AMBER).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for level in range(1, Rules.MAX_LEVEL + 1):
		if level == 6:
			var gap := Control.new()
			gap.custom_minimum_size.x = 14
			strip.add_child(gap)
		var button := StationUi.button(strip, "+%d" % level, select.bind(level))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		StationUi.tab(button)
		button.add_theme_font_override("font", StationUi.BOLD)
		button.add_theme_font_size_override("font_size", 20)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var style := button.get_theme_stylebox(state)
			style.content_margin_left = 5
			style.content_margin_right = 5
		StationUi.inspection_cursor(button)
		ranks.append(button)
	strip.add_theme_constant_override("separation", 3)

	summary = VBoxContainer.new()
	summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	summary.add_theme_constant_override("separation", 14)
	rows.add_child(summary)
	gains = HBoxContainer.new()
	gains.add_theme_constant_override("separation", 12)
	gains.size_flags_vertical = Control.SIZE_EXPAND_FILL
	summary.add_child(gains)
	UiKit.section(summary, "Cumulative cost")
	totals = grid(summary, 3)
	totals.add_theme_constant_override("v_separation", 9)
	totals.draw.connect(draw_rules)

	details = VBoxContainer.new()
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 4)
	rows.add_child(details)
	comparison = grid(details, 4)
	context = StationUi.text(details, "", 17, StationUi.MUTED)
	context.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(HSeparator.new())
	var heading := HBoxContainer.new()
	details.add_child(heading)
	total = StationUi.heading(heading, "", 17, StationUi.AMBER)
	total.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fees = StationUi.text(heading, "", 17, StationUi.MUTED)
	fees.autowrap_mode = TextServer.AUTOWRAP_OFF
	costs = grid(details, 5)
	advice = StationUi.text(details, "", 17, StationUi.MUTED)

	rows.add_child(HSeparator.new())
	var footer := HBoxContainer.new()
	rows.add_child(footer)
	footer.add_theme_constant_override("separation", 10)
	lock = symbol(preload("res://assets/ui/menu/lock.svg"), 21, StationUi.AMBER)
	footer.add_child(lock)
	gate = StationUi.text(footer, "", 18, StationUi.AMBER)
	gate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toggle = StationUi.button(footer, "", func(): show_details(not details.visible))
	toggle.custom_minimum_size.x = 130
	StationUi.inspection_cursor(toggle)
	panel.hidden.connect(show_details.bind(false))
	show_details(false)
	panel.hide()


func symbol(texture: Texture2D, side: int, color: Color) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.modulate = color
	icon.custom_minimum_size = Vector2(side, side)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func draw_rules() -> void:
	var gap := totals.get_theme_constant("v_separation") * 0.5
	for index in range(totals.columns, totals.get_child_count(), totals.columns):
		var y: float = totals.get_child(index).position.y - gap
		totals.draw_line(Vector2(0, y), Vector2(totals.size.x, y), Color(StationUi.LINE, 0.6))


func show_details(expanded: bool) -> void:
	summary.visible = not expanded
	details.visible = expanded
	toggle.text = "SUMMARY" if expanded else "DETAILS"
	toggle.tooltip_text = "Show gains and costs." if expanded else "Compare stats, holdings and Foundry recipes."
	if panel.is_visible_in_tree():
		MenuMotion.fade_in(details if expanded else summary, MenuMotion.CARD_FADE, 0, MenuMotion.CARD_ALPHA)


func grid(rows: VBoxContainer, columns: int) -> GridContainer:
	var table := GridContainer.new()
	table.columns = columns
	table.add_theme_constant_override("h_separation", 16)
	table.add_theme_constant_override("v_separation", 1)
	rows.add_child(table)
	return table


func cell(table: GridContainer, value: String, color: Color, left := false, bold := false) -> void:
	var label := StationUi.text(table, value, 21 if table == totals else 18, color)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	if bold:
		label.add_theme_font_override("font", StationUi.BOLD)
	if not left:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if table != costs or left:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func display(inventory: Dictionary, id: String, boosts: Dictionary, credits: int, stock: Dictionary) -> void:
	var item: Dictionary = inventory["items"][id]
	var level := int(item.get("level", 0))
	rank = clampi(rank, level + 1, Rules.MAX_LEVEL)
	var focus := panel.get_viewport().gui_get_focus_owner()
	for i in ranks.size():
		ranks[i].disabled = i < level
		ranks[i].set_pressed_no_signal(i + 1 == rank)
	if focus in ranks and focus.disabled:
		ranks[rank - 1].grab_focus()
	var plan := Plan.project(inventory, id, rank, boosts)
	var expedition := Expedition.state(inventory)
	lock.visible = not plan["gate"].is_empty()
	gate.text = "" if plan["gate"].is_empty() else "Locked from +6   /   %d of 3 hidden sites surveyed" % expedition["intel"]
	# Only rebuild non-interactive rows. Focus stays on the same rank through updates.
	for group: Container in [gains, totals, comparison, costs]:
		for child in group.get_children():
			child.free()
	show_stats(inventory, item, plan["columns"])
	show_bill(level, plan["bill"], credits, stock, ExpeditionSites.discount(expedition))
	totals.queue_redraw()


static func number(value: float, precision: int = 2) -> String:
	var parts := String.num(absf(value), precision).trim_suffix(".0").split(".")
	var fraction := "." + parts[1] if parts.size() > 1 else ""
	return ("-" if value < 0 else "") + UiKit.number(parts[0].to_int()) + fraction


func show_stats(inventory: Dictionary, item: Dictionary, columns: Dictionary) -> void:
	comparison.columns = columns.size() + 1
	cell(comparison, Equipment.MODELS[item["model"]]["name"], StationUi.AMBER, true, true)
	for key: String in columns:
		var title := "NOW" if key == "Now" else "%s  +%d" % [key.to_upper(), rank]
		cell(comparison, title, StationUi.MUTED if key == "Now" else FlightHud.CYAN, false, true)
		if key != "Now":
			show_gain(key, columns["Now"], columns[key])
	for stat: String in columns["Now"]:
		var percent := stat in ["Regen bonus", "Ship absorption"]
		cell(comparison, stat, FlightHud.INK, true)
		for key: String in columns:
			var value: float = columns[key][stat]
			var delta: float = value - columns["Now"][stat]
			var label := number(value) + ("%" if percent else "")
			var color := StationUi.MUTED
			if not is_zero_approx(delta):
				var diff := number(delta, 4 if absf(delta) < 0.005 else 2)
				label += "   (%s%s%s)" % ["+" if delta > 0 else "", diff, " pp" if percent else ""]
				color = GAIN if delta > 0 else FlightHud.RED
			cell(comparison, label, color)
	var ship: String = item["ship"]
	if ship.is_empty():
		context.text = "Stored   /   No change to ship stats until fitted."
	else:
		var basis := "Current boosts included" if ship == inventory["active_ship"] else "Temporary boosts excluded"
		if Equipment.category(item["model"]) == "weapons":
			basis += ", base ammo"
		context.text = "Fitted to %s   /   %s" % [ShipCatalog.info(inventory["ships"][ship])["name"], basis]


func show_gain(path: String, current: Dictionary, projected: Dictionary) -> void:
	var benefit: Dictionary = BENEFITS[path]
	var stat: String = benefit["stat"]
	var gain: float = projected[stat] - current[stat]
	var value := "+%s%s" % [number(gain), benefit.get("unit", "")]
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gains.add_child(column)
	var heading := HBoxContainer.new()
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.add_theme_constant_override("separation", 10)
	column.add_child(heading)
	heading.add_child(symbol(SYMBOLS[path], 25, FlightHud.CYAN))
	StationUi.heading(heading, path.to_upper(), 19, FlightHud.CYAN).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var amount := StationUi.text(column, value, 40, GAIN)
	amount.add_theme_font_override("font", StationUi.BOLD)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	StationUi.text(column, benefit["label"], 19).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func show_total(key: String, resource: String, cost: String, shortfall: int, unknown: bool) -> void:
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	name_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	totals.add_child(name_row)
	name_row.add_child(resource_icon(key, 26))
	StationUi.text(name_row, resource, 21).autowrap_mode = TextServer.AUTOWRAP_OFF
	cell(totals, cost, FlightHud.INK)
	if unknown:
		cell(totals, "Unknown", StationUi.MUTED)
	elif shortfall > 0:
		cell(totals, UiKit.number(shortfall), FlightHud.RED)
	else:
		cell(totals, "Ready", GAIN)


func show_bill(level: int, bill: Dictionary, credits: int, stock: Dictionary, discount: int) -> void:
	total.text = "TOTAL   +%d TO +%d" % [level, rank]
	fees.text = "Memory discount   -%d%% CR" % discount if discount else "Standard credit fees"
	cell(totals, "RANK  +%d TO +%d" % [level, rank], StationUi.AMBER, true, true)
	cell(totals, "TOTAL COST", StationUi.MUTED, false, true)
	cell(totals, "MISSING", StationUi.MUTED, false, true)
	cell(costs, "RESOURCE", StationUi.MUTED, true, true)
	for heading: String in ["HELD", "COST", "SHORT"]:
		cell(costs, heading, StationUi.MUTED, false, true)
	cell(costs, "FOUNDRY  /  PER UNIT", StationUi.MUTED, true, true)
	var missing := false
	for key: String in bill:
		var money := key == "credits"
		var unknown := not money and stock.is_empty()
		var have := credits if money else int(stock.get(key, 0))
		var shortfall := maxi(0, bill[key] - have)
		var resource := "Credits" if money else str(CargoResources.TYPES[key]["name"])
		var cost := UiKit.number(bill[key])
		show_total(key, resource, cost, shortfall, unknown)
		cell(costs, "Credits (CR)" if money else resource, FlightHud.INK, true)
		cell(costs, "—" if unknown else UiKit.number(have), FlightHud.INK)
		cell(costs, cost, FlightHud.CYAN)
		cell(costs, "—" if unknown else UiKit.number(shortfall), FlightHud.RED if shortfall else StationUi.MUTED)
		var source := ""
		if money:
			source = "Earn CR from hunts" if shortfall else ""
		else:
			missing = missing or shortfall > 0
			var inputs: PackedStringArray = []
			var recipe: Dictionary = Skylab.RECIPES[Skylab.OUTPUT.find_key(key)]
			for ingredient: String in recipe:
				inputs.append("%d %s" % [recipe[ingredient], CargoResources.TYPES[ingredient]["name"]])
			if key == "promerium":
				inputs.append("1 catalyst")
			source = " + ".join(inputs)
		cell(costs, source, FlightHud.INK if shortfall else StationUi.MUTED, true)
	advice.text = "Refine missing stock in Foundry." if missing else "Materials covered by Foundry stock."
	if stock.is_empty():
		advice.text = "Foundry stock unavailable. Reopen Engineering to refresh."
	elif bill.has("promerium"):
		advice.text += " Sunsteel uses Catalyst first, then Chalksalt."


func resource_icon(key: String, side: int) -> TextureRect:
	var texture: Texture2D = preload("res://assets/ui/menu/wallet.svg") if key == "credits" else load("res://assets/ui/resources/%s.png" % key)
	var icon := symbol(texture, side, StationUi.AMBER if key == "credits" else Color.WHITE)
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return icon
