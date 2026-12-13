extends HBoxContainer
## The journal lives in the map so a lead can become a waypoint in one click.

const S = preload("res://scripts/expedition_sites.gd")
const UI = preload("res://scripts/station_ui.gd")
var navigation: FlightNavigation
var region: OptionButton
var rows: Array[Button] = []
var sector_info: Label
var art: TextureRect
var category: Label
var headline: Label
var summary: Label
var action: Button
var current := Expedition.HUB
var page := -1
var displayed: Dictionary
var last_stage := -1
var last_aegis := -1
var last_map := -1


func build(nav: FlightNavigation) -> void:
	navigation = nav
	name = "Discovery journal"
	add_theme_constant_override("separation", 10)
	var left := UI.card(self)
	left.custom_minimum_size.x = 278
	var column := UI.rows(left, 7)
	region = OptionButton.new()
	region.add_theme_font_size_override("font_size", 17)
	for map in S.HUBS.size():
		region.add_item(SectorMaps.MAPS[map]["name"])
	column.add_child(region)
	region.item_selected.connect(open_sector)
	sector_info = UI.text(column, "", 15, FlightHud.CYAN)
	for slot in [0, 1, 2, 3, Expedition.HUB, Expedition.SEARCH]:
		var button := UI.button(column, "", select.bind(slot))
		UI.list_entry(button, false, 17)
		button.clip_text = true
		button.toggle_mode = true
		rows.append(button)
	var right := UI.card(self)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	var details := UI.rows(right, 12)
	art = TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.custom_minimum_size.y = 68
	details.add_child(art)
	category = UI.text(details, "", 15, FlightHud.CYAN)
	headline = UI.heading(details, "", 23)
	summary = UI.text(details, "", 17)
	summary.size_flags_vertical = SIZE_EXPAND_FILL
	action = UI.button(details, "", navigate)
	UI.primary(action)


func open_sector(map: int) -> void:
	page = map if map < S.HUBS.size() else 0
	region.select(page)
	select(Expedition.HUB)


func refresh() -> void:
	if page < 0:
		open_sector(navigation.sector.map_id)
		return
	var sector := navigation.sector
	if last_map != sector.map_id or last_stage != sector.construction[page] or last_aegis != sector.construction[0] \
			or displayed != Expedition.state(sector.session.combat.inventory):
		select(current)


func select(slot: int) -> void:
	current = slot
	var sector := navigation.sector
	displayed = Expedition.state(sector.session.combat.inventory)
	last_stage = sector.construction[page]
	last_aegis = sector.construction[0]
	last_map = sector.map_id
	var count := S.surveyed(displayed, page)
	sector_info.text = "%d / 4  SURVEYED     ·     %s" % [count, S.STATUS[last_stage].to_upper()]
	art.texture = FlightNavigation.NetworkPlot.PICTURES[page]
	for i in rows.size():
		var button := rows[i]
		if i == rows.size() - 1:
			button.visible = count >= 2 or S.recovered(displayed, page)
			button.set_pressed_no_signal(slot == Expedition.SEARCH)
			button.text = S.MEMORIES[page][2] if S.recovered(displayed, page) else "Trace a lost memory"
			continue
		button.set_pressed_no_signal(i == slot)
		button.disabled = i < S.SLOTS and not S.located(displayed, page, i)
		if i == Expedition.HUB:
			button.text = S.NAMES[page]
		elif S.known(displayed, page, i):
			button.text = "%02d   %s" % [i + 1, S.CATALOG[page][i][0]]
		else:
			button.text = "%02d   %s" % [i + 1, "Unlocated" if button.disabled else "Unidentified signal"]
	var target := waypoint()
	var here := sector.map_id == page
	action.disabled = GalaxyGates.is_arena(sector.map_id)
	action.text = "Return from the gate arena first" if action.disabled else ("Plot course to M%d" % (page + 1) if not here else "Set waypoint  /  " + contact_name(displayed, page, target))
	if slot == Expedition.SEARCH:
		category.text = "RETURN ADDRESS   /   FRAGMENT %d" % (page + 1)
		if S.recovered(displayed, page):
			headline.text = S.MEMORIES[page][2]
			summary.text = S.MEMORIES[page][4]
			action.disabled = true
			action.text = "Recovered  /  %d%% savings on Engineering fees" % S.discount(displayed)
		else:
			headline.text = "A voice between signals"
			summary.text = "%s The waypoint is approximate. Watch the range readout and fly through the spinning gold fragments. Each memory cuts Engineering fees by 5%%." % S.MEMORIES[page][3]
	elif slot == Expedition.HUB:
		category.text = "RECLAMATION   /   " + S.STATUS[last_stage].to_upper()
		headline.text = S.NAMES[page]
		if last_stage == 3:
			summary.text = "Alien interference has cut the local link. Slow to 15 m/s within 42 m of the beacon for three seconds to recalibrate it for everyone. Recovery pays %d CR and 1 RP." % (5000 * (page + 1))
		elif last_stage != 2:
			summary.text = "Complete chapter %d to bring the local relay online. Construction is shared. Survey the four signals here to open a repeatable field assignment once the relay is working." % (page + 2)
		elif count < S.SLOTS:
			summary.text = "Use %s within 65 m of either endpoint to jump between the beacon and this facility. Survey %d more sites to open %s." % [GameSettings.binding_text("relay_jump"), S.SLOTS - count, S.TASKS[page]]
		else:
			headline.text = S.TASKS[page]
			var supply := "Aegis extends signal range to 1,050 m." if page == 0 else "Foundry receives up to %s." % CargoResources.describe(Expedition.SUPPLIES[page])
			summary.text = "Leg %d of 3   /   Sample two sites and return here for %d CR and 1 RP. %s Every second run draws interference until a pilot resets the beacon." % [int(displayed["routes"][page]) % 3 + 1, 12000 * (page + 1), supply]
	elif S.known(displayed, page, slot):
		var entry: Array = S.CATALOG[page][slot]
		category.text = "FIELD LOG   /   " + str(entry[2]).to_upper()
		headline.text = entry[0]
		summary.text = entry[3]
	else:
		category.text = "UNRESOLVED   /   SIGNATURE %02d" % (slot + 1)
		headline.text = "Investigate the transmission"
		summary.text = "Hold inside the violet field (42 m) for three seconds. %s Each record grants research points and can uncover a new lead. Your receiver also detects uncharted signals within %s m." % [Expedition.scan_hint(slot), "1,050" if sector.construction[0] == 2 else "680"]


func waypoint() -> int:
	if current == Expedition.HUB:
		var target := Expedition.route_target(displayed, page, last_stage)
		if target >= 0:
			return target
	return current


func navigate() -> void:
	if navigation.sector.map_id != page:
		navigation.network_plot.select_map(page)
	else:
		navigation.choose_contact("field%d" % waypoint())


static func contact_name(data: Dictionary, map: int, slot: int) -> String:
	if slot < S.SLOTS and not S.known(data, map, slot):
		return "Signal %02d" % (slot + 1)
	return Expedition.name_for(map, slot)


static func append_contacts(sector: Sector, contacts: Array[Dictionary]) -> int:
	var map := sector.map_id
	if GalaxyGates.is_arena(map):
		return 0
	var data := Expedition.state(sector.session.combat.inventory)
	var count := 0
	var stage := int(sector.construction[map])
	for slot in [Expedition.HUB, Expedition.BEACON, 0, 1, 2, 3, Expedition.SEARCH]:
		if slot == Expedition.SEARCH and (S.surveyed(data, map) < 2 or S.recovered(data, map)):
			continue
		if slot == Expedition.BEACON and stage < 2:
			continue
		if slot < S.SLOTS and not S.located(data, map, slot):
			continue
		var tint := FlightHud.CYAN if slot >= S.SLOTS or S.known(data, map, slot) else Color("da9ef9")
		if slot == Expedition.SEARCH:
			tint = FlightHud.AMBER
		contacts.append({"key": "field%d" % slot, "name": contact_name(data, map, slot),
			"position": Expedition.location(map, slot), "color": tint, "ship": null})
		count += 1
	return count
