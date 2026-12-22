class_name GateMenu
extends PanelContainer
## Galaxy Gates station page: per-gate parts, operation and the open run. Tabs
## select a gate. The server validates every action and owns the gate run.

const SIZE := Vector2(1150, 690)
var sector: Sector
var selected: String = GalaxyGates.ORDER[0]
var tabs: Dictionary[String, Button] = {}
var arena: Label
var title: Label
var lore: Label
var parts_label: Label
var ring: CenterContainer
var collected := -1
var facts: Label
var rewards: Label
var run_label: Label
var assemble_button: Button
var preview_button: Button
var assault_button: Button
var operation_title: Label
var portrait: TextureRect
var contact: Label
var briefing: Label
var operation_rules: Label
var signal_state: Label
var signal_progress: ProgressBar
var accept_button: Button
var status: Label
var shown := ""
var shown_signal := ""


func _ready() -> void:
	StationUi.frame(self, SIZE)
	var rows := StationUi.rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	var header := StationUi.header_row(StationUi.header(rows, "GALAXY GATES", "OPERATIONS"))
	var summary := StationUi.heading(header, "OUTPOST 01    /    ANY PILOT MAY JOIN", 17, StationUi.MUTED)
	summary.size_flags_vertical = Control.SIZE_SHRINK_END
	var tab_row := HBoxContainer.new()
	rows.add_child(tab_row)
	# A button group keeps exactly one tab pressed; clicking the selected tab
	# leaves it highlighted.
	var tab_group := ButtonGroup.new()
	for gate: String in GalaxyGates.ORDER:
		var tab := StationUi.button(tab_row, GalaxyGates.info(gate)["name"], func(): select(gate))
		tab.toggle_mode = true
		tab.button_group = tab_group
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		StationUi.tab(tab)
		tabs[gate] = tab
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)

	var gate_card := StationUi.card(body)
	gate_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gate_rows := StationUi.rows(gate_card, 16)
	gate_rows.add_theme_constant_override("separation", 10)
	var hero := HBoxContainer.new()
	hero.add_theme_constant_override("separation", 24)
	gate_rows.add_child(hero)
	ring = CenterContainer.new()
	ring.custom_minimum_size = Vector2(184, 184)
	ring.draw.connect(draw_ring)
	hero.add_child(ring)
	var counter := VBoxContainer.new()
	ring.add_child(counter)
	parts_label = StationUi.heading(counter, "", 26)
	parts_label.add_theme_font_override("font", StationUi.BOLD)
	parts_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	StationUi.heading(counter, "PARTS", 14, StationUi.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var details := VBoxContainer.new()
	details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	details.add_theme_constant_override("separation", 6)
	hero.add_child(details)
	arena = StationUi.heading(details, "", 16)
	title = StationUi.heading(details, "", 36)
	facts = StationUi.heading(details, "", 16, StationUi.MUTED)
	lore = StationUi.text(gate_rows, "", 16)
	lore.size_flags_vertical = Control.SIZE_EXPAND_FILL
	StationUi.heading(gate_rows, "VICTORY REWARDS PER PILOT", 14, StationUi.MUTED)
	rewards = StationUi.text(gate_rows, "", 17)
	run_label = StationUi.text(gate_rows, "", 18)
	assemble_button = StationUi.button(gate_rows, "ASSEMBLE AND OPEN GATE", func(): act("gate_assemble"))
	StationUi.primary(assemble_button)
	preview_button = StationUi.button(gate_rows, "Preview: open gate without parts", func(): act("gate_preview"))
	preview_button.hide()
	assault_button = StationUi.button(gate_rows, "Preview: start a station assault", func(): act("assault_preview"))
	assault_button.hide()

	var operation := StationUi.card(body)
	operation.custom_minimum_size.x = 420
	var op_rows := StationUi.rows(operation, 16)
	op_rows.add_theme_constant_override("separation", 10)
	var speaker := HBoxContainer.new()
	speaker.add_theme_constant_override("separation", 14)
	op_rows.add_child(speaker)
	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(96, 96)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	speaker.add_child(portrait)
	var identity := VBoxContainer.new()
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speaker.add_child(identity)
	StationUi.heading(identity, "PARTS OPERATION", 14, StationUi.MUTED)
	operation_title = StationUi.heading(identity, "", 24)
	contact = StationUi.heading(identity, "", 14, StationUi.MUTED)
	briefing = StationUi.text(op_rows, "", 16)
	briefing.size_flags_vertical = Control.SIZE_EXPAND_FILL
	operation_rules = StationUi.text(op_rows, "", 16, StationUi.MUTED)
	signal_state = StationUi.heading(op_rows, "", 17, StationUi.AMBER)
	signal_progress = ProgressBar.new()
	signal_progress.custom_minimum_size.y = 8
	signal_progress.show_percentage = false
	op_rows.add_child(signal_progress)
	accept_button = StationUi.button(op_rows, "ACCEPT OPERATION", func(): act("gate_signal"))
	StationUi.primary(accept_button)
	status = StationUi.text(rows, "", 16, StationUi.AMBER)
	status.custom_minimum_size.y = 26
	get_viewport().size_changed.connect(fit_window)
	fit_window()
	hide()


# One segment per required part. Keep the actual stock visible above the cost.
func draw_ring() -> void:
	var definition := GalaxyGates.info(selected)
	var glow: Color = definition["glow"]
	var center := ring.size * 0.5
	var step := TAU / float(definition["parts_required"])
	ring.draw_circle(center, 86, StationUi.DEEP)
	ring.draw_arc(center, 88, 0, TAU, 96, Color(glow, 0.45), 1.5, true)
	for radius in [58, 62, 66, 70]:
		ring.draw_arc(center, radius, 0, TAU, 96, Color(glow, 0.06), 4, true)
	ring.draw_arc(center, 58, 0, TAU, 96, glow, 2, true)
	for index in range(definition["parts_required"]):
		var angle := index * step - PI / 2
		var radial := Vector2.from_angle(angle)
		var color := glow if index < collected else StationUi.LINE
		ring.draw_arc(center, 77, angle + 0.025, angle + step - 0.025, 8, color, 12, true)
		ring.draw_line(center + radial * 84, center + radial * 89, glow, 1, true)


func select(gate: String) -> void:
	selected = gate


func show_gate() -> void:
	shown = selected
	shown_signal = ""
	var definition := GalaxyGates.info(selected)
	var operation: Dictionary = definition["signal"]
	var reward: Dictionary = definition["reward"]
	for gate: String in tabs:
		tabs[gate].set_pressed_no_signal(gate == selected)
	arena.text = definition["arena"].to_upper()
	arena.add_theme_color_override("font_color", definition["glow"])
	ring.queue_redraw()
	title.text = definition["name"].to_upper()
	lore.text = definition["summary"]
	facts.text = "%d WAVES    /    %d LIVES PER PILOT\nBOSS    %s" % [
		definition["waves"].size(), definition["lives"], definition["boss"].to_upper()]
	rewards.text = "%s\n%d%% chance of %s" % [
		GalaxyGates.reward_text(selected, false), roundi(reward["item_chance"] * 100), GalaxyGates.item_name(selected)]
	operation_title.text = str(operation["title"]).to_upper()
	portrait.texture = StorySites.portrait(operation["contact"])
	contact.text = Story.CONTACTS[operation["contact"]]["name"].to_upper()
	signal_progress.max_value = operation["required"]


func update_parts(inventory: Dictionary) -> void:
	for gate: String in tabs:
		var definition := GalaxyGates.info(gate)
		var count := int(GalaxyGates.state(inventory, gate)["parts"])
		var cost := int(definition["parts_required"])
		var progress := "READY" if count >= cost else "%d / %d" % [count, cost]
		var caption := "%s    %s" % [definition["name"].to_upper(), progress]
		if tabs[gate].text != caption:
			tabs[gate].text = caption
		if gate == selected:
			StationUi.set_text(parts_label, "%d / %d" % [count, cost])
			if collected != count:
				collected = count
				ring.queue_redraw()


func update_operation(data: Dictionary, operation: Dictionary) -> void:
	var map_code := SectorMaps.code(operation["map"])
	signal_progress.value = int(data["progress"])
	if data["signal"] == "active":
		StationUi.set_text(signal_state, "%s    RECOVER PARTS    %d / %d" % [map_code, data["progress"], operation["required"]])
	if shown_signal == data["signal"]:
		return
	shown_signal = data["signal"]
	var done := shown_signal == "done"
	StationUi.set_text(briefing, operation["done"] if done else operation["briefing"])
	var rules := "During this operation, every alien you help destroy in %s drops a part. Recover %d there for +%d parts and %s." % [
		map_code, operation["required"], operation["parts"], Story.reward_text(operation["credits"], operation["research"])]
	if done:
		rules = "Assemble this gate to unlock the next operation."
	StationUi.set_text(operation_rules, rules)
	signal_progress.visible = shown_signal == "active"
	match shown_signal:
		"active":
			accept_button.text = "OPERATION ACTIVE"
		"done":
			StationUi.set_text(signal_state, "BONUS PAID    +%d PARTS" % operation["parts"])
			accept_button.text = "OPERATION COMPLETE"
		_:
			StationUi.set_text(signal_state, "%s    RECOVER %d PARTS" % [map_code, operation["required"]])
			accept_button.text = "ACCEPT OPERATION"


func act(action: String) -> void:
	var button := {"gate_assemble": assemble_button, "gate_preview": preview_button, "assault_preview": assault_button, "gate_signal": accept_button}[action] as Button
	if not button.disabled and button.visible:
		sector.session.combat.request_station(action, selected)


func fit_window() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(self, SIZE)
	else:
		StationUi.centered(self, SIZE)


func open() -> void:
	if sector.main_menu.route_page("gates"):
		return
	sector.set_paused(true)
	fit_window()
	show()


func close() -> void:
	hide()
	sector.set_paused(false)


func _process(_delta: float) -> void:
	if not visible:
		return
	if shown != selected:
		show_gate()
	var definition := GalaxyGates.info(selected)
	var required: int = definition["parts_required"]
	var inventory := StationUi.inventory(sector)
	update_parts(inventory)
	var data := GalaxyGates.state(inventory, selected)
	var parts := int(data["parts"])
	var run: Dictionary = sector.session.combat.gate_summary
	var missing := required - parts
	var run_text := "READY TO ASSEMBLE" if missing <= 0 else "%d MORE %s NEEDED" % [missing, "PART" if missing == 1 else "PARTS"]
	if parts < required and data["signal"] == "done":
		run_text += "    /    Hunt aliens in %s for more parts." % SectorMaps.code(definition["signal"]["map"])
	if run.get("active", false):
		var open_name: String = GalaxyGates.info(run["gate"])["name"]
		if run["phase"] == "victory":
			run_text = "VICTORY    /    %s cleared. The arena closes shortly." % open_name
		elif run["phase"] == "waiting":
			run_text = "%s OPEN near Outpost 01, assembled by %s. Fly through to join and start the first wave." % [open_name.to_upper(), run["builder"]]
		else:
			var progress := "Wave %d of %d in progress" % [run["wave"], run["waves"]] if run["phase"] == "fighting" else "Wave %d of %d cleared, next wave incoming" % [run["wave"], run["waves"]]
			run_text = "%s OPEN near Outpost 01. %s, %d pilots inside. Your lives: %d." % [open_name.to_upper(), progress, run["pilots"], run["lives"]]
	StationUi.set_text(run_label, run_text)
	var accent: Color = GalaxyGates.info(run["gate"])["glow"] if run.get("active", false) else definition["glow"]
	if run_label.get_theme_color("font_color") != accent:
		run_label.add_theme_color_override("font_color", accent)
	var station := StationUi.blocker(sector)
	var reason := station
	if reason.is_empty() and run.get("active", false):
		reason = "A %s run is already open." % GalaxyGates.info(run["gate"])["name"]
	if reason.is_empty():
		reason = GalaxyGates.assemble_blocker(data, selected)
	assemble_button.disabled = not reason.is_empty()
	assemble_button.tooltip_text = reason if not reason.is_empty() else "Consumes %d parts and opens the gate for everyone near Outpost 01." % required
	preview_button.visible = not StationUi.offline_preview(sector) and sector.session.combat.preview_tools_available
	preview_button.disabled = not station.is_empty() or run.get("active", false)
	assault_button.visible = preview_button.visible
	assault_button.disabled = not station.is_empty() or sector.session.combat.assault_summary.get("active", false)
	assault_button.tooltip_text = "Starts the Outpost 01 defense event for everyone after a short warning."
	preview_button.tooltip_text = "Opens the gate on an authorized preview server without consuming parts."
	update_operation(data, definition["signal"])
	var accept_reason := station if not station.is_empty() else GalaxyGates.accept_blocker(data, selected)
	accept_button.disabled = not accept_reason.is_empty()
	accept_button.tooltip_text = accept_reason
	StationUi.set_text(status, station if not station.is_empty() else sector.session.combat.station_message)
