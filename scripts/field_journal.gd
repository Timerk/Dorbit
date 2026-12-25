extends HBoxContainer
## The journal lives in the map so a lead can become a waypoint in one click.

const S = preload("res://scripts/expedition_sites.gd")
const UI = preload("res://scripts/station_ui.gd")
## The search entry's name until its memory is found, in the list and as title.
const LOST_MEMORY := "Trace a lost memory"
var navigation: FlightNavigation
var region: OptionButton
var rows: Array[Button] = []
var sector_info: Label
var stage_info: Label
const Banner := preload("res://scripts/sector_banner.gd")
var banner: Banner
var marks: Array[Mark] = []
var report: Label
var report_row: HBoxContainer
var reward: Label
var reward_row: HBoxContainer
var progress: Array[ColorRect] = []
var headline: Label
var perk: Label
var summary: Label
var action: Button
var listen: Button
var current := Expedition.HUB
var page := -1
var displayed: Dictionary
var last_stage := -1
var last_aegis := -1
var last_map := -1
var last_bindings := -1


class Mark extends Control:
	enum { MISSING, SIGNAL, LOG, FACILITY, MEMORY }
	var state := MISSING
	var tint := Color.WHITE
	func _draw() -> void:
		var c := size * 0.5
		match state:
			MISSING:
				draw_arc(c, 6, 0, TAU, 24, UI.MUTED, 1.2, true)
				draw_circle(c, 1.5, UI.MUTED)
			SIGNAL:
				for i in 5:
					var v := Vector2(0, [3, 6, 9, 5, 2][i])
					var p := c + Vector2(4 * (i - 2), 0)
					draw_line(p - v, p + v, FlightHud.INK, 2, true)
			LOG:
				draw_circle(c, 9, Color(FlightHud.GREEN, 0.13))
				draw_polyline(PackedVector2Array([c + Vector2(-5, 0), c + Vector2(-1, 4), c + Vector2(6, -4)]), FlightHud.GREEN, 2, true)
			FACILITY:
				HudPalette.symbol(self, "site", c, 8, tint)
			MEMORY:
				for radius in [4, 9]:
					draw_arc(c, radius, 0, TAU, 5, UI.AMBER, 1.6, true)


func build(nav: FlightNavigation) -> void:
	navigation = nav
	name = "Discovery journal"
	add_theme_constant_override("separation", 12)
	var left := UI.card(self)
	left.custom_minimum_size.x = 332
	var column := UI.rows(left, 12)
	column.add_theme_constant_override("separation", 5)
	region = OptionButton.new()
	region.add_theme_font_size_override("font_size", 17)
	for map: int in S.HUBS:
		region.add_item(SectorMaps.MAPS[map]["name"], map)
	column.add_child(region)
	region.item_selected.connect(func(index: int): open_sector(region.get_item_id(index)))
	var status := HBoxContainer.new()
	column.add_child(status)
	sector_info = UI.heading(status, "", 14)
	sector_info.size_flags_horizontal = SIZE_EXPAND_FILL
	stage_info = UI.heading(status, "", 14)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	for i in S.SLOTS:
		var segment := ColorRect.new()
		segment.custom_minimum_size.y = 4
		segment.size_flags_horizontal = SIZE_EXPAND_FILL
		bar.add_child(segment)
		progress.append(segment)
	for slot in [0, 1, 2, 3, Expedition.HUB, Expedition.SEARCH]:
		var button := UI.button(column, "", select.bind(slot))
		UI.record_entry(button)
		button.custom_minimum_size.y = 32
		button.size_flags_vertical = SIZE_EXPAND_FILL
		for state in ["normal", "pressed", "disabled", "hover", "hover_pressed", "focus"]:
			var style := button.get_theme_stylebox(state).duplicate() as StyleBox
			style.content_margin_left = 42
			button.add_theme_stylebox_override(state, style)
		var mark := Mark.new()
		button.add_child(mark)
		mark.mouse_filter = MOUSE_FILTER_IGNORE
		mark.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
		mark.offset_left = 9
		mark.offset_right = 35
		marks.append(mark)
		button.clip_text = true
		rows.append(button)
	perk = UI.text(column, "", 16, UI.MUTED)
	var right := UI.card(self)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	var details := UI.rows(right, 14)
	banner = Banner.new()
	details.add_child(banner)
	banner.size_flags_vertical = SIZE_EXPAND_FILL
	headline = banner.headline
	report_row = HBoxContainer.new()
	details.add_child(report_row)
	report = UI.heading(report_row, "", 15, UI.MUTED)
	report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	listen = UI.button(report_row, "LISTEN", listen_to_record)
	reward_row = HBoxContainer.new()
	reward_row.add_theme_constant_override("separation", 16)
	details.add_child(reward_row)
	UI.heading(reward_row, "REWARD", 15, UI.MUTED)
	reward = UI.text(reward_row, "", 20, UI.AMBER)
	reward.size_flags_horizontal = SIZE_EXPAND_FILL
	reward.add_theme_font_override("font", UI.BOLD)
	summary = UI.text(details, "", 19)
	summary.custom_minimum_size.y = 54
	summary.add_theme_constant_override("line_spacing", 2)
	action = UI.button(details, "", navigate)
	UI.primary(action)
	action.add_theme_font_size_override("font_size", 19)
	action.size_flags_horizontal = SIZE_SHRINK_END
	action.custom_minimum_size.x = 440


func open_sector(map: int) -> void:
	page = map if S.HUBS.has(map) else 0
	region.select(region.get_item_index(page))
	select(Expedition.HUB)


func refresh() -> void:
	if page < 0:
		open_sector(navigation.sector.map_id)
		return
	var sector := navigation.sector
	if listen.visible:
		listen.text = "STOP" if sector.story_sites.radio.replay_id == StoryRadio.record(page, current) else "LISTEN"
	if last_bindings != GameSettings.binding_revision or last_map != sector.map_id or last_stage != sector.construction[page] or last_aegis != sector.construction[0] \
			or displayed != Expedition.state(sector.session.combat.inventory):
		select(current)


func can_listen(data: Dictionary) -> bool:
	if current == Expedition.SEARCH:
		return S.recovered(data, page)
	return current >= 0 and current < S.SLOTS and S.known(data, page, current)


func listen_to_record() -> void:
	var sector := navigation.sector
	if can_listen(Expedition.state(sector.session.combat.inventory)):
		sector.story_sites.radio.listen([StoryRadio.record(page, current)])


func select(slot: int) -> void:
	current = slot
	var sector := navigation.sector
	displayed = Expedition.state(sector.session.combat.inventory)
	listen.visible = can_listen(displayed)
	listen.disabled = not sector.story_sites.radio.enabled()
	listen.tooltip_text = "Enable story dialogue in Audio settings" if listen.disabled else "Replay this recording"
	last_stage = sector.construction[page]
	last_aegis = sector.construction[0]
	last_map = sector.map_id
	last_bindings = GameSettings.binding_revision
	var count := S.surveyed(displayed, page)
	# Green is finished work: a full survey, a relay on line, a filed record.
	var stage_ink := FlightHud.GREEN if last_stage == 2 else FlightHud.RED if last_stage == 3 else UI.MUTED
	sector_info.text = "%d / 4  SURVEYED" % count
	sector_info.add_theme_color_override("font_color", FlightHud.GREEN if count == S.SLOTS else UI.MUTED)
	stage_info.text = S.STATUS[last_stage].to_upper()
	stage_info.add_theme_color_override("font_color", stage_ink)
	perk.text = "Advanced engineering available" if int(displayed["intel"]) >= Expedition.ADVANCED else "Survey three sites to unlock engineering beyond +5"
	for i in progress.size():
		progress[i].color = FlightHud.GREEN if S.known(displayed, page, i) else UI.LINE
	for i in rows.size():
		var button := rows[i]
		var mark := marks[i]
		mark.queue_redraw()
		if i == rows.size() - 1:
			mark.state = Mark.MEMORY
			button.visible = count >= 2 or S.recovered(displayed, page)
			button.set_pressed_no_signal(slot == Expedition.SEARCH)
			button.text = S.MEMORIES[page][2] if S.recovered(displayed, page) else LOST_MEMORY
			continue
		button.set_pressed_no_signal(i == slot)
		button.disabled = i < S.SLOTS and not S.located(displayed, page, i)
		if i == Expedition.HUB:
			mark.state = Mark.FACILITY
			mark.tint = stage_ink
			button.text = S.NAMES[page]
		elif S.known(displayed, page, i):
			mark.state = Mark.LOG
			button.text = "%02d   %s" % [i + 1, S.CATALOG[page][i][0]]
		else:
			mark.state = Mark.MISSING if button.disabled else Mark.SIGNAL
			button.text = "%02d   %s" % [i + 1, "Unlocated" if button.disabled else "Unidentified signal"]
	var target := waypoint()
	var here := sector.map_id == page
	action.disabled = GalaxyGates.is_arena(sector.map_id)
	action.text = "Return from the gate arena first" if action.disabled else ("Plot course to M%d" % (S.ledger_slot(page) + 1) if not here else "Set waypoint  /  " + contact_name(displayed, page, target))
	var title: String
	var tag: String
	var line := ""
	var ink := UI.MUTED
	var pay := ""
	if slot == Expedition.SEARCH:
		tag = "RETURN ADDRESS   /   FRAGMENT %02d" % (S.ledger_slot(page) + 1)
		if S.recovered(displayed, page):
			title = S.MEMORIES[page][2]
			line = "MEMORY RECOVERED"
			ink = FlightHud.GREEN
			summary.text = S.MEMORIES[page][4]
			action.disabled = true
			action.text = "Engineering fees reduced by %d%%" % S.discount(displayed)
		else:
			title = LOST_MEMORY
			line = "A VOICE BETWEEN SIGNALS"
			pay = "2 RP     5% off engineering fees"
			summary.text = "%s The waypoint is approximate. Watch the range readout and fly within 20 m of the gold fragments." % S.MEMORIES[page][3]
	elif slot == Expedition.HUB:
		tag = "RECLAMATION   /   " + S.STATUS[last_stage].to_upper()
		title = S.NAMES[page]
		if last_stage == 3:
			line = "REPAIR BEACON"
			ink = FlightHud.RED
			pay = QuestBoard.payout(5000 * (S.ledger_slot(page) + 1), 1)
			summary.text = "Alien interference has cut the link. Slow to 15 m/s within 42 m of the beacon for three seconds to recalibrate it for everyone."
		elif last_stage != 2:
			var chapter := 9 if page == S.LAST_LIGHT else page + 2
			line = "CHAPTER %d    /    %s" % [chapter, str(Story.CHAPTERS[chapter]["title"]).to_upper()]
			summary.text = "Complete the chapter to bring this relay online for all pilots. Survey the four signals here to open a repeatable field assignment once the relay is working."
		elif count < S.SLOTS:
			line = "LOCAL RELAY    /    65 M"
			summary.text = "Press %s near either endpoint to jump between the beacon and this facility. Survey all four sites to open %s." % [GameSettings.binding_text("relay_jump"), S.TASKS[page]]
		else:
			line = S.TASKS[page].to_upper() + "    /    LEG %d OF 3" % (Expedition.counter(displayed, "routes", page) % 3 + 1)
			pay = QuestBoard.payout(12000 * (S.ledger_slot(page) + 1), 1)
			var supply := "Aegis extends signal range to 1,050 m." if page == 0 else "Foundry receives up to %s." % CargoResources.describe(Expedition.SUPPLIES[page])
			summary.text = "Sample two sites and return here. %s Every second run draws interference until a pilot resets the beacon." % supply
	elif S.known(displayed, page, slot):
		var entry: Array = S.CATALOG[page][slot]
		tag = "FIELD LOG   /   " + str(entry[2]).to_upper()
		title = entry[0]
		ink = FlightHud.GREEN
		line = "ARCHIVED    /    M%d   ·   RECORD %02d" % [S.ledger_slot(page) + 1, slot + 1]
		summary.text = entry[3]
	else:
		tag = "UNRESOLVED   /   SIGNATURE %02d" % (slot + 1)
		title = "Unidentified signal"
		pay = QuestBoard.payout(1000 * (S.ledger_slot(page) + 1), 2 if count == S.SLOTS - 1 else 1)
		summary.text = "Stay within 42 m of the signal for three seconds. %s Your receiver detects new signals within %s m." % [Expedition.scan_hint(slot), "1,050" if sector.construction[0] == 2 else "680"]
	action.text = action.text.to_upper()
	report.text = line
	report.add_theme_color_override("font_color", ink)
	report_row.visible = not line.is_empty() or listen.visible
	reward.text = pay
	reward_row.visible = not pay.is_empty()
	banner.show_record(page, tag, title)
	if slot == Expedition.HUB and last_stage >= 2:
		banner.category.add_theme_color_override("font_color", stage_ink)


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
		contacts.append({"key": "field%d" % slot, "name": contact_name(data, map, slot),
			"position": Expedition.location(map, slot), "color": FlightHud.CYAN, "ship": null,
			"unsurveyed": slot == Expedition.SEARCH or (slot < S.SLOTS and not S.known(data, map, slot))})
		count += 1
	return count
