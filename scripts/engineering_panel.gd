extends RefCounted
## The left Hangar column. Slots and storage stay available to compare copies.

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
var costs: Label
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
	var rows := StationUi.rows(panel, 14)
	StationUi.heading(rows, "ENGINEERING", 20, StationUi.AMBER)
	title = StationUi.text(rows, "", 18)
	var bar := HBoxContainer.new()
	rows.add_child(bar)
	for i in Rules.MAX_LEVEL:
		var pip := ColorRect.new()
		pip.custom_minimum_size.y = 5
		pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(pip)
		track.append(pip)
	hint = StationUi.text(rows, "", 14, StationUi.MUTED)
	var options := HBoxContainer.new()
	rows.add_child(options)
	for i in 2:
		var button := StationUi.button(options, "", choose.bind(i))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		paths.append(button)
	preview = StationUi.text(rows, "", 16, Color("a7e277"))
	costs = StationUi.text(rows, "", 15)
	costs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	notice = StationUi.text(rows, "", 14, StationUi.AMBER)
	buy = StationUi.button(rows, "", purchase)
	StationUi.primary(buy)
	panel.hide()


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
		track[i].color = StationUi.AMBER if i < level else StationUi.LINE
	for i in paths.size():
		paths[i].visible = available and level == 0
		if available:
			paths[i].text = options[i]
			paths[i].tooltip_text = DESCRIPTIONS[options[i]]
			paths[i].set_pressed_no_signal(path == options[i])
	for control: Control in [preview, costs, notice, buy]:
		control.visible = can_advance
	buy.disabled = true
	if not available:
		title.text = "Select a laser, shield or engine"
		hint.text = "Choose a fitted or stored copy. Each upgrade is guaranteed and stays with the item through refitting and trade."
		return
	title.text = Rules.label(item)
	hint.text = "Choose a permanent specialization for this copy." if level == 0 else "Specialization locked to this copy."
	if not can_advance:
		hint.text = "Maximum level reached.\n" + bonus(item)
		return
	target = str(level + 1)
	var proposed := item.duplicate()
	proposed.merge({"specialization": path, "level": level + 1}, true)
	preview.text = "Now   %s\n+%s      %s" % [bonus(item), target, bonus(proposed)]
	var bill := Rules.cost(item, inventory)
	var lines := ["COST   /   HELD" + ("    -%d%% CR" % discount if discount > 0 else ""), "%s CR   /   %s" % [StationShop.credits_text(bill["credits"]), StationShop.credits_text(credits)]]
	for resource: String in bill["stock"]:
		lines.append("%d %s   /   %d" % [bill["stock"][resource], CargoResources.TYPES[resource]["name"], stock.get(resource, 0)])
	costs.text = "\n".join(lines)
	if blocked.is_empty():
		blocked = Rules.blocker(inventory, item, path, credits, stock)
	notice.text = blocked if not blocked.is_empty() else "Foundry stock  /  Guaranteed upgrade"
	if intel < 3 and not notice.text.contains("Survey"):
		notice.text += "\nSurvey 3 hidden sites for +6  (%d/3)" % intel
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
