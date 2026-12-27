extends RefCounted
## Shares the station's briefing surface with campaign missions.
const Q := preload("res://scripts/side_quests.gd")
const UI := preload("res://scripts/station_ui.gd")
const Dialogue := preload("res://scripts/side_dialogue.gd")
var flight_log: Button
var board: QuestBoard
var tab: Button
var rows: Array[Button] = []
var choices: Array[Button] = []
var action: Button
var visible := false
var selected := 0
var armed := 0
var waiting := false
var requested_revision := 0


func build(owner: QuestBoard, tabs: HBoxContainer, offers: VBoxContainer, right: VBoxContainer) -> void:
	board = owner
	flight_log = UI.button(board.story_listen.get_parent(), "Flight log", listen.bind(true))
	tab = UI.button(tabs, "Side quests", open)
	tabs.move_child(tab, 1)
	tab.toggle_mode = true
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.tab(tab)
	for child: Button in tabs.get_children():
		child.add_theme_font_size_override("font_size", 15)
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var style := child.get_theme_stylebox(state).duplicate() as StyleBox
			style.content_margin_left = 9
			style.content_margin_right = 9
			child.add_theme_stylebox_override(state, style)
	for i in Q.JOBS.size():
		var button := UI.button(offers, "", select.bind(i))
		UI.record_entry(button)
		button.custom_minimum_size.y = 88
		rows.append(button)
	action = UI.button(right, "", manage)
	UI.primary(action)
	for i in [1, 2]:
		var button := UI.button(right, "", decide.bind(i))
		button.custom_minimum_size.y = 44
		choices.append(button)
	close()


func disarm() -> void:
	armed = 0
	waiting = false


func close() -> void:
	visible = false
	disarm()
	board.contract_reward.show()
	board.contract_reward.add_theme_font_size_override("font_size", 26)
	tab.set_pressed_no_signal(false)
	for button in rows + choices:
		button.hide()
	action.hide()
	flight_log.hide()


func state() -> Dictionary:
	return Q.state(board.sector.session.combat.inventory)


func open() -> void:
	visible = true
	board.contract_reward.add_theme_font_size_override("font_size", 18)
	board.story_view = false
	board.contract_active_only = false
	var data := state()
	select(int(data.tracked) if data.tracked >= 0 else selected)
	board.story_scroll.scroll_vertical = 0


func select(index: int) -> void:
	selected = index
	disarm()
	board.update_contract_panel()


func manage() -> void:
	if visible and action.visible and not action.disabled:
		submit("pause" if state().tracked == selected else "track")


func decide(choice: int) -> void:
	if not visible or not choices[choice - 1].visible or choices[choice - 1].disabled:
		return
	if armed == choice:
		armed = 0
		submit(str(choice))
	else:
		armed = choice
		waiting = false
		board.update_contract_panel()


func submit(command: String) -> void:
	waiting = true
	requested_revision = int(board.sector.session.combat.inventory.revision)
	board.sector.session.combat.request_station("side_quest", str(selected), command)
	board.update_contract_panel()


static func payment(job: int, choice: int) -> String:
	var reward := Q.reward(job, choice)
	return "%s CR   +   %d RP" % [StationShop.credits_text(reward.x), reward.y]


func refresh(blocker: String) -> void:
	var combat := board.sector.session.combat
	var data := state()
	var entry: Dictionary = Q.JOBS[selected]
	var ending := int(data.endings[selected])
	var ready: bool = data.steps[selected] == Q.LENGTH[selected] and ending == 0
	var tracked: bool = data.tracked == selected
	tab.set_pressed_no_signal(true)
	for button: Button in board.contract_choices.values():
		button.hide()
	board.contract_empty.hide()
	board.contract_preview.hide()
	board.contract_accept.hide()
	board.contract_abandon.hide()
	var radio := board.sector.story_sites.radio
	var current := Dialogue.panel(selected, data)
	board.story_listen.text = "Stop" if radio.replay_id == current[0] else "Listen"
	board.story_listen.disabled = combat.inventory.is_empty() or not radio.enabled()
	board.story_listen.tooltip_text = "Enable story dialogue in Audio settings" if board.story_listen.disabled else "Play this message"
	flight_log.visible = data.steps[selected] > 0
	flight_log.disabled = board.story_listen.disabled
	flight_log.text = "Stop" if radio.replay_id == Dialogue.flight(selected, 0) else "Flight log"
	flight_log.tooltip_text = board.story_listen.tooltip_text if flight_log.disabled else "Replay recovered transmissions"
	var done := 0
	for i in rows.size():
		var status := "Available"
		if data.endings[i] != 0:
			status = "Resolved"
			done += 1
		elif data.steps[i] == Q.LENGTH[i]:
			status = "Decision pending"
		elif data.tracked == i:
			status = "Tracking"
		elif data.steps[i] > 0:
			status = "Paused"
		rows[i].show()
		rows[i].text = "%s\nM%d     /     %s" % [Q.JOBS[i].title, i + 1, status]
		rows[i].set_pressed_no_signal(i == selected)
	board.contract_slots.text = "ROLL CALL     /     %d of 3 resolved" % done
	board.story_banner.show_record(selected, "M%d   /   %s" % [selected + 1, entry.type], entry.title)
	board.contract_progress.visible = ending == 0 and not ready
	board.contract_progress.max_value = Q.LENGTH[selected]
	board.contract_progress.value = data.steps[selected]
	board.story_contact.text = Story.CONTACTS[entry.contact].name.to_upper()
	board.story_portrait.texture = StorySites.portrait(entry.contact)
	if ready and blocker.is_empty():
		blocker = board.sector.station_blocker("to choose an outcome")
	var blocked := not blocker.is_empty() or combat.station_pending or combat.inventory.is_empty()
	action.visible = ending == 0 and not ready
	action.disabled = blocked
	action.text = "PAUSE QUEST" if tracked else ("TRACK QUEST" if data.tracked < 0 else "SWITCH QUEST  /  KEEP PROGRESS")
	for i in choices.size():
		var button := choices[i]
		button.visible = ready
		button.disabled = blocked
		var verb: String = entry.choices[i]
		button.text = "%s%s    /    %s" % ["Confirm   ·   " if armed == i + 1 else "", verb, payment(selected, i + 1)]
	if ready:
		board.contract_objective.text = "Debrief   /   Choose an outcome"
		board.story_briefing.text = entry.decision
		board.story_tip.text = "Select an option twice to make it permanent."
	elif ending != 0:
		board.contract_objective.text = "Resolved   /   " + entry.choices[ending - 1]
		board.story_briefing.text = entry.after[ending - 1]
		board.story_tip.text = Dialogue.epilogue(data) if done == Q.JOBS.size() else "Roll Call   /   Resolve all three cases to read the last entry."
		board.contract_reward.text = "Paid   /   " + payment(selected, ending)
	else:
		board.contract_objective.text = entry.task
		board.story_briefing.text = entry.brief
		board.story_tip.text = entry.tip
		board.contract_reward.text = "Choose at debrief   /   " + payment(selected, 1) + "   or   " + payment(selected, 2)
	board.contract_reward.visible = not ready
	if waiting and int(combat.inventory.get("revision", 0)) > requested_revision:
		waiting = false
	board.contract_status.text = blocker if not blocker.is_empty() else (combat.station_message if waiting else "")
	board.contract_status.visible = not board.contract_status.text.is_empty()


func listen(log_only := false) -> void:
	var data := state()
	var paths: Array[String] = []
	if log_only:
		for i in data.steps[selected]:
			paths.append(Dialogue.flight(selected, i))
	else:
		paths = Dialogue.panel(selected, data)
	if not paths.is_empty():
		board.sector.story_sites.radio.listen(paths)
